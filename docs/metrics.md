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