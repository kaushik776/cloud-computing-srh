# Session 8: one table, two ways (Lambda vs Kappa)

**Table:** carrier reliability per day: of the ocean shipments that arrived, how many
reported a delay. Built from one query, [`reliability.sql`](reliability.sql), run two ways:

- **Lambda (batch):** Spark on Dataproc (`freight-spark`, single node, e2-standard-4,
  image 2.2-debian12) reads the raw archive `gs://cc-kaushik-515115-raw/events/` and writes
  `freight.carrier_reliability_batch`.
- **Kappa (replay):** the session 7 Dataflow pipeline, run again with `--replay` (new consumer
  group `replay-1796682133`, from the first offset of `ocean-events`), writes
  `freight.replay_events`; BigQuery runs the same query into `freight.carrier_reliability_stream`.

Input for both: the Kafka log `ocean-events`, **18,288 messages** (6,245 + 6,045 + 5,998 over
3 partitions), all of which the live job had archived before either path ran (lag 0, drained).

## What I measured (2026-12-07)

| | Lambda: batch job | Kappa: replay |
| --- | --- | --- |
| How long to rebuild the table? | Cluster create **3 min 21 s** (22:10:55 to 22:14:16) + Spark job **3 min 13 s** to the table written (22:14:49 to 22:18:02; 4 min 26 s with the second read for printing) = **about 7 to 8 min** | Packaging and submitting **5 min** (22:22:09 to 22:27:28) + worker start, reading all 18,288 messages and drain (Drained at 22:44:25) + BigQuery query **under 1 s** = **about 22 min** |
| What does it cost to run? | e2-standard-4 + Dataproc fee, about $0.18/h, for about 10 min until I deleted it = **about $0.03**. Job used 948 vCPU-seconds | Dataflow e2-standard-2 worker, about $0.20/h, for about 17 min (22:27:28 to 22:44:25) = **about $0.06**, plus streaming inserts of 17,479 rows (fractions of a cent) and a BigQuery query of a few MB (free tier) |
| How much code to maintain? | `reliability.sql` + `spark/reliability_job.py` (~60 lines) + `run-batch.sh` + the cluster's settings. Its own reading of the raw JSON (schema inferred by Spark), so **a second set of parsing rules** to keep in step with the pipeline | `reliability.sql` + `run-replay.sh` (6 lines) + `build-stream-table.sh`. **No new pipeline code**: the replay is the same `pipeline.py` / `transforms.py` as the live job |
| Do the tables match? | **19 rows, 2,252 arrivals**: the 18 carrier/day rows **plus one row with carrier NULL and date NULL: 87 arrived, 44 delayed** | **18 rows, 2,165 arrivals**: the same 18 carrier/day rows, **identical** to batch (arrived, delayed, on-time share) |

Other numbers:

- Archive: **1,902 files** for 18,288 Kafka messages plus the air events, many of them tiny:
  one 5-minute window alone has 156 files, written while the live job caught up on a backlog.
  Reading them all with `gcloud storage cat` took over 10 minutes from Cloud Shell; Spark listed
  them in about 1 s and read them in parallel.
- Spark's plan: three `Exchange` (shuffles: `DISTINCT` in `delayed`, then two for the two
  `COUNT(DISTINCT ...)` and the `GROUP BY`) and one `BroadcastExchange`: `delayed` was small, so
  Spark copied it to the executor instead of shuffling `arrivals` for the join.
- Replay: **17,479 rows written** of 18,288 messages, **0 duplicates** (rows = unique `event_id`),
  **0 rows without a carrier**. **809 messages (4.4%) dropped.**
- Same SQL, different types: `on_time_share` is `NUMERIC` from Spark (`1`) and `FLOAT64` from
  BigQuery (`1.0`). Same values, but a strict comparison across engines has to allow for it.
- On this data, batch was faster (8 vs 22 min) and cheaper ($0.03 vs $0.06). Most of the
  replay's time is fixed overhead (packaging, worker start, a 10-minute drain); reading the
  18,288 messages took only a few minutes. With a month of data the reading part grows and
  the overhead doesn't, so the gap would narrow.

## Why the tables didn't match

`compare.sql`: 18 of 19 rows identical. The only difference is row 1, `carrier NULL,
arrival_date NULL, batch_arrived 87, stream_arrived NULL`.

The query is the same; the path is not. The difference is the second
carrier feed onboarded this week, `partner-feed`, which sends **schema v2**: `event_time` is renamed `occurred_at` and `carrier` is renamed `carrier_code`.
It also sends ~5% duplicates and ~5% late events, and a new event type, `CUSTOMS_HOLD`.

- **Batch (Spark)** reads every line and infers one schema from all files. For v2 lines,
  `carrier` and `event_time` are NULL, so all of the partner feed's arrivals land in one row with
  **carrier NULL and arrival_date NULL: 87 arrived, 44 delayed**. They are counted, but against
  no carrier and no day.
- **Replay (Dataflow)**: `parse_event` requires `event_time`, so it **drops every v2 event
  silently**: the 809 missing messages. The partner feed's 87 arrivals simply don't exist in
  `replay_events`. The same code runs the live job, so **`live_events` and the ops view have been
  missing this carrier too**.
- **Duplicates make no difference**, because the query counts `DISTINCT shipment_id`. With
  `COUNT(*)` the batch numbers would be higher than the replay's.

Neither table is right: one shows the partner feed's shipments without a carrier, the other
doesn't show them at all. The lesson from the lecture: validation has to keep up with the
data, or the two paths disagree.

Evidence I collected:

    Kafka log end offsets: 6245 + 6045 + 5998 = 18,288 messages
    replay_events: 17,479 rows, 17,479 unique event_id, 0 without carrier -> 809 dropped
    archive, newest file (21:40-21:45 window): 16 lines with "occurred_at"
    batch table: carrier NULL, arrival_date NULL, 87 arrived, 44 delayed, on time 0.494

## What went wrong on the way (operations lessons)

- **GKE replaced my node** while it was waking up, and its internal IP changed from
  `10.156.0.10` to `10.156.0.12`. The first live job was launched with the old address from a
  stale status and could never read; I cancelled it, waited for Strimzi to report the new
  address (`open-kafka-to-vpc.sh`) and relaunched. The Kafka VPC listener is tied to one node's
  IP: a risk for any path that depends on Dataflow reaching Kafka, and the replay is such a path.
- **The v3 generator image was never pushed** (`docker push` from Cloud Shell failed with
  `connection refused`), so both producers sat in `ImagePullBackOff` and sent nothing, while the
  live job showed lag 0. I built and pushed the image with Cloud Build instead
  (`gcloud builds submit`). Lag 0 says the consumer is caught up, not that the producers work.
- Dataproc warned that the default network's firewall allows ingress from `0.0.0.0/0`. A
  production cluster would go on a private subnet with internal IPs only.

## My choice for Helix Pharma (SHP07)

Helix Pharma: 99% on time per lane (<= 24 h late), 60-second freshness, $60/month budget.
All three of its lanes are **AIR** (ICN-FRA, SIN-LHR, HKG-LAX), and its air events come in
through **Pub/Sub**, not Kafka.

**I'd keep the Kappa way, with the raw archive as a safety net.** Reasons:

1. **One codebase, one set of rules.** The reliability table is built by the same code that
   feeds the ops view, so the exec report and the dashboard can't disagree with each other.
   Today's mismatch is exactly what Lambda causes: two readers of the same data with different
   rules. (Kappa is not more *correct* by itself: it dropped the partner feed. But a fix in
   `parse_event` fixes the live view and the rebuild at once.)
2. **Cost and speed are not the deciding factors.** Batch was faster and cheaper today
   (8 min and $0.03 vs 22 min and $0.06), but both are a few cents and well within a report
   that can be hours old. The 60-second freshness is for the ops view, which the live pipeline
   already meets at 3-5 s behind. Neither path threatens $60/month, as long as I drain jobs and
   delete clusters when I'm done.
3. **Less to look after.** No cluster to size, start and delete.

Limits I accept, and how I cover them:

- **A replay only reaches as far back as retention.** Kafka keeps 30 days; Pub/Sub, which
  carries Helix's air events, can't replay a month at all. So for Helix the replayable sources
  are the raw archive and `freight.air_events_raw`, not the message bus. For anything older
  than retention, or a backfill after a bug, I'd run a one-off batch job over the archive. The
  Spark job stays in the repo for that, but it isn't a second pipeline I run every day.
- **Fix the parser first.** Before Helix's numbers can be trusted, `parse_event` must map
  schema v2 (`occurred_at` -> `event_time`, `carrier_code` -> `carrier`) instead of dropping it,
  and the live job must be redeployed. Otherwise a carrier that changes its feed, like AQL or
  SKY on Helix's lanes, would silently disappear from Helix's on-time numbers.
- **Lay out the archive by date** (`events/date=2026-12-07/...`) and write bigger files, so a
  rebuild of one day reads one day's files, not 1,902 small ones.

Next step: an AIR version of this table per lane and carrier, so Helix's AQL (83.3% on time)
and SKY (85.7%) problems show up per day, not only as a total.