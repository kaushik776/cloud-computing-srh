# Week 3: speed layer, batch layer, lakehouse

Launch customer: **Helix Pharma (SHP07)**: 99% on time per lane (<= 24 h late), 60-second
freshness, $60/month. All lanes AIR (ICN-FRA, SIN-LHR, HKG-LAX), events via Pub/Sub.

## Both versions work

| | Lambda | Kappa |
| --- | --- | --- |
| Speed layer | Dataflow (`freight-live`): Kafka (ocean) + Pub/Sub (air) -> `live_events`, `departures_by_port`, raw archive in GCS. 3-5 s behind (session 7) | The same Dataflow job: it is the only pipeline |
| Batch / rebuild | Spark on Dataproc reads the raw archive (1,902 files) -> `carrier_reliability_batch` | Replay the Kafka log through the same Dataflow code (`--replay`, new consumer group) -> `replay_events`, then BigQuery -> `carrier_reliability_stream` |
| Rebuild time / cost (2026-12-07) | about 8 min, about $0.03 | about 22 min, about $0.06 |
| Code to maintain | Pipeline + a second reader in Spark | Pipeline only |

Both built the carrier reliability table from the same `reliability.sql` on 2026-12-07.

## What the comparison showed

- **Session 8:** 18 of 19 carrier/day rows identical. The only difference: a batch-only row
  with carrier NULL and date NULL (87 arrivals). Cause: the new `partner-feed` sends schema v2
  (`occurred_at`, `carrier_code`). Spark kept those events without a carrier; the Dataflow
  parser dropped all 809 of them, so the live view was missing that carrier too.
  Same query, different paths, different validation.
- **Session 9 (gold, Databricks):** 18 rows, 2,165 arrivals: **identical to the stream table**
  on every carrier/day row; only batch has the NULL row with 87. Three engines (Spark on
  Dataproc, Dataflow + BigQuery, Databricks), one answer: where they differ, it's the
  validation rules, not the engine or the query. Silver's TODO 1 keeps only rows with
  `event_time` and `carrier`, so it makes the same choice as the Dataflow parser.
  Bronze **18,588** messages (18,288 ocean = the whole Kafka log, 300 air) -> silver **17,779**
  (= distinct events): **809 thrown away**, all of them the partner feed's v2 messages (with
  their duplicates and the 9 `CUSTOMS_HOLD`). The duplicates deserved to go; the rest were
  **real shipments** whose fields are only named differently.
- **What gold adds:** the three stages make the rules visible and fixable. Bronze keeps every
  message, so the dropped v2 events are still there and silver can be fixed and rebuilt
  (`COALESCE(event_time, occurred_at)`, `COALESCE(carrier, carrier_code)`) without going back
  to the source. Delta time travel undid my deliberate overwrite of silver (ATL only, 3,584
  rows): `DESCRIBE HISTORY` showed version 1 had only *marked* version 0's file as removed, and
  `RESTORE TABLE ... TO VERSION AS OF 0` brought back all 17,779 rows, as a new version, so the
  mistake stays visible in the history.
- **First model** (will this arrived ocean shipment report a delay?, 2,165 shipments, 46%
  delayed; logistic regression, 30% test split, tracked in MLflow):

  | Run | Test accuracy | Test balanced accuracy | Training ROC AUC |
  | --- | --- | --- | --- |
  | Always "on time" | 0.545 | 0.500 | n/a |
  | Lane only | 0.500 | 0.493 | 0.575 |
  | With carrier | **0.729** | **0.727** | **0.833** |

  The lane alone is *worse* than always guessing "on time": it carries no signal. The carrier
  is what predicts a delay (HRZ is never delayed, ATL nearly always). So the second model is
  useful to a **shipper choosing a carrier at booking time**, not to an ops team, which
  already sees each shipment's live events, `DELAYED` included.

## Lakehouse or BigQuery for Helix Pharma?

**BigQuery, for now.**

- Helix's data is small (a few thousand air events a month) and already lands in BigQuery
  within seconds through the Pub/Sub BigQuery subscription. A lakehouse would mean copying the
  data to a second platform and keeping it fresh there, for no gain at this size.
- The $60/month budget fits one serverless warehouse; a second platform adds cost and another
  thing to operate.
- BigQuery covers the lakehouse features I used today: SQL over the same tables, and time
  travel (up to 7 days) to undo a mistake.

Where a lakehouse **would** fit: if Helix wanted models on its own shipments (delay
prediction per lane and carrier, like today's), if data scientists needed the raw events and
notebooks in one place, or if the data had to stay in open formats (Delta/Parquet) to move
between clouds. Then I'd keep BigQuery for the live view and put the archive and the models in
the lakehouse.
