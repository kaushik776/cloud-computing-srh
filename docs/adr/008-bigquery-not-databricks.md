# ADR 008: BigQuery only; no Databricks yet

## Status
Accepted

Date: 2026-12-15

## Context
Launch customer: Helix Pharma (`SHP07`). Targets: 60-second freshness, 99% on time per lane, $200 a month. The platform keeps everything in BigQuery: Dataflow writes `live_events`, and the ops view and reports run there.

In session 9 I built the same data as bronze, silver and gold Delta tables in Databricks. Gold matched the batch and stream tables on all 18 carrier/day rows. My first model, "will this shipment be delayed?", scored 0.50 accuracy, below the 0.545 of always guessing "on time".

## Options considered
1. **BigQuery only:** one platform, paid per data scanned, no cluster to run. Simple models can be trained in SQL with BigQuery ML.
2. **BigQuery plus Databricks:** the strongest for data science, but two platforms, two copies of the data, and Databricks bills DBUs on top of Google's machines, plus a platform fee.
3. **Databricks only:** one platform, but we would rebuild what works, and refreshing the ops view every minute needs a warehouse running all the time.

## Decision
We chose **BigQuery only**, because one platform is enough and nothing needs Databricks yet.

## Consequences
- **Cost:** no extra platform. BigQuery writes and storage are $5.16 a month for 25 shippers after one year, plus the ops views in the [cost estimate](../cost-estimate.md).
- **Freshness:** unchanged; the ops view already meets 60 seconds.
- **Complexity:** one platform to secure, monitor and pay for.
- **Research:** the raw archive is plain files that any tool can read, so Databricks can be added later without moving data.
- **When we'd look again:** when we hire data scientists, or when a delay model beats "always on time" and needs more than BigQuery ML.
