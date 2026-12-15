# Helix Pharma (SHP07) — Lane Delay Metrics

**Targets:** 99% on time on every lane (<= 24 hours late) | 60-second freshness | $200/month budget (raised from $60 on 11 Dec 2026)

| Mode | Origin | Destination | Trade Lane | Shipments | Avg Delay (hrs) | On-Time Rate (%) | Target (%) | Status |
|---|---|---|---|---:|---:|---:|---:|---|
| AIR | ICN | FRA | Asia-Europe | 33 | 2.0 | 97.0% | 99.0% | Misses |
| AIR | SIN | LHR | Asia-Europe | 42 | 1.3 | 97.6% | 99.0% | Misses |
| AIR | HKG | LAX | Transpacific | 43 | 2.4 | 97.7% | 99.0% | Misses |

## Failing Lanes & Carriers
All three lanes miss the 99% reliability target due to a single underperforming carrier per lane (all other carriers hit 100% on-time):
- **HKG → LAX (97.7%):** **AQL** at 83.3% on-time (11.5h avg delay across 6 shipments).
- **ICN → FRA (97.0%):** **SKY** at 85.7% on-time (5.4h avg delay across 7 shipments).
- **SIN → LHR (97.6%):** **AQL** at 83.3% on-time (6.5h avg delay across 6 shipments).

The table above is from the session 3 data: 118 shipments.

## Latest run: 11 Dec 2026

The whole platform ran end to end, with the generators sending air and ocean events.

| Check | Target | Result |
|---|---|---|
| Freshness: event to ops view | 60 s | 0-1 s for air, 3-4 s for ocean |
| Completeness | Every air event | 200 of 200 air events in `live_events`, 0 duplicates |
| Helix's events | | 33 events for 9 shipments, 4 of them on its three lanes |
| On time, ICN-FRA | 99% | 1 shipment, 0 late |
| On time, SIN-LHR | 99% | No shipment in this run |
| On time, HKG-LAX | 99% | 3 shipments, 0 late |

Nothing was late, but 4 shipments are far too few to prove 99%: at 99%, a lane may have 1 late shipment in 100. The session 3 table is still the best evidence, and it says AQL and SKY keep every lane below 99%.

**Next:** measure per lane and carrier every day from the archive, so a run of AQL or SKY delays shows up within a day, not only as a total.
