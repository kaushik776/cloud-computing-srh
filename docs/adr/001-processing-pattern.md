# ADR 001: Use a lightweight Lambda pattern over Kappa

## Status
Replaced by ADR 007

Date: 2026-11-23

## Context
Shipper: Helix Pharma (`SHP07`), air-only temperature-controlled medicines.
Targets: 60-second freshness, 99% on-time reliability on every lane, $60/month budget.

All three lanes currently miss the 99% reliability target because of one underperforming carrier per lane (all other carriers hit 100%):
- `HKG → LAX`: 97.7% on-time (`AQL` at 83.3%, 11.5h avg delay)
- `ICN → FRA`: 97.0% on-time (`SKY` at 85.7%, 5.4h avg delay)
- `SIN → LHR`: 97.6% on-time (`AQL` at 83.3%, 6.5h avg delay)

Flight status events must trigger delay alerts within 60 seconds, while bookings, carrier rate cards, and monthly scorecards arrive as daily CSV files.

## Options considered
1. **Lambda (batch + speed layer):** Process live flight events through a serverless speed layer (`Pub/Sub` + `Cloud Run`) for 60-second alerting, while loading daily bookings and rates CSVs in batch from `Cloud Storage` to `BigQuery`.
2. **Kappa (single stream):** Route every dataset—including daily CSVs—through one streaming pipeline and replay the log whenever historical reprocessing is needed.

## Decision
We chose **Lambda**, because only flight status events need 60-second freshness. Keeping daily bookings and rate cards on scheduled batch loads avoids turning inherently batch files into streams while staying well within the $60/month budget.

## Consequences
- **Cost:** Roughly $0–$10/month against the $60 budget. Serverless `Pub/Sub` (10 GiB/month free), `Cloud Run` (2M requests/month free), `Cloud Storage` (5 GB free), and `BigQuery` (10 GiB storage and 1 TiB queries/month free) scale to zero instead of running always-on streaming clusters.
- **Freshness:** Live flight delays hit BigQuery and trigger alerts in seconds (meeting the 60-second target); bookings and rate cards update daily.
- **Complexity:** Two ingestion paths to build, deploy, and monitor (a live `Pub/Sub` → `Cloud Run` service plus a scheduled batch loader).
- **What gets harder:** Keeping schemas and deduplication logic consistent between the live and batch tables so they join cleanly in BigQuery.