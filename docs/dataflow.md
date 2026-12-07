# Session 7: The speed layer on Dataflow

One Apache Beam pipeline, running on Dataflow (job `freight-live`, one e2-standard-2 worker),
reads ocean events from Kafka on my GKE cluster and air events from Pub/Sub, and writes an
archive, a live table and departures per port per 5 minutes.

## What the pipeline does, box by box

1. **Read Kafka**: ocean events from the `ocean-events` topic, through a second Kafka
   listener on the node's internal IP (`10.156.0.10:30270`), because Dataflow workers are
   VMs in my VPC, outside the cluster. On its first run the consumer group was new, so it
   replayed the whole log since session 5 before catching up.
2. **Read Pub/Sub**: air events from the subscription `air-events-dataflow`, the
   pipeline's own copy of the `air-events` topic fed by my App Engine webhook.
   Both streams are merged.
3. **Archive**: every raw message, exactly as it arrived (duplicates and broken lines
   included), is written as files to `gs://cc-kaushik-515115-raw/events/`, per 5 minutes.
   This is the lake: nothing is lost, so anything can be reprocessed.
4. **Parse**: each message becomes an event; unusable ones (broken JSON, not an object,
   missing or empty required fields, unknown event type) are dropped instead of raising,
   because a streaming pipeline that raises retries the same message for ever.
5. **Timestamp**: each event's own `event_time` becomes its Beam timestamp (event time,
   not processing time), so windows reflect when ships and planes actually left.
6. **Deduplicate**: on `event_id`, remembering IDs for 10 minutes, so resent events are
   written once. `shipment_id` would be wrong: one shipment has many real events.
7. **Write live_events**: every good, unique event goes to `freight.live_events`; the view
   `freight.live_status` shows the latest event per shipment.
8. **Window and count**: DEPARTED events are counted per port in fixed 5-minute windows and
   written to `freight.departures_by_port` once the watermark passes each window's end.
   Ocean ports (CNSHA, DEHAM, ...) and airports (PVG, FRA, HKG, ...) appear in the same table.

On the sample file (403 lines) the pipeline wrote 383 rows: 3 bad lines and 17 duplicates
were dropped, while the archive kept all 403. All 13 unit tests in `transforms.py` pass.

## Freshness

My launch customer, **Helix Pharma (SHP07)**, has a **60-second freshness** target.
I measured `seconds_behind` = **3-5 seconds** on `live_events` once the job had caught up
with the Kafka log, so the live table meets the target by a wide margin.

`seconds_behind` is closer to the job's **system latency** than to its **data freshness**:
rows reach `live_events` as soon as an event has passed through the pipeline. Data freshness
follows the watermark, which is held back by the 10-minute duplicate check. That is also
why `departures_by_port` lagged 10-15 minutes behind (latest window 18:55-19:00 while
`live_events` was already at 19:10): a window is only written after the watermark passes
its end. So Helix Pharma's alerts must come from `live_events` and `live_status`, not from
the windowed counts.

## The archive

The archive held 1,384 files after about an hour. The first files are dated 3 December
(session 5): on its first run the pipeline replayed the Kafka log from the beginning, and
each message kept its Kafka timestamp, so my session 5 history (for example
`LIVE-SHP05-5f68a9-000022`, the first event I read in session 5) is now in the lake,
exactly as it arrived. Each replayed 5-minute window needed only 3 files, but one live
window (19:20-19:25) was written as 181 files, because Dataflow writes a file for every
batch of work it finishes. Reading thousands of tiny files is slow and costly, so the
lake needs a compaction job: the Spark batch layer in the next session.

## One thing I would change for Helix Pharma

I would add a **staleness check** to the live status. In `live_status`, shipments from an
earlier producer run (`1534d1`) stay on `DELAYED` for ever, because their source stopped
sending: the view can't tell "delayed and still moving" from "carrier gone silent". Helix
Pharma ships medicine and needs 99% on time, and its unreliable carriers (AQL, SKY) are
exactly the ones likely to stop reporting. I would flag any shipment whose latest event is
older than a threshold (for example 6 hours) as "no update", and alert on it alongside
DELAYED events, within the 60-second freshness target.