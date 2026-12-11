# ADR 002: Pub/Sub, not Kafka, for Helix Pharma's air events

## Status
Accepted

Date: 2026-12-07

## Context
Shipper: Helix Pharma (`SHP07`). Targets: 99% on time on every lane (no more than 24 hours late), 60-second freshness, $60/month budget. All three lanes are air (ICN-FRA, SIN-LHR, HKG-LAX), so air events are Helix's entire data stream.

Ocean events already go through Kafka on GKE (topic `ocean-events`: 3 brokers, 3 partitions, replication factor 3, `min.insync.replicas=2`, 30-day retention). Air events arrive from airlines as HTTP calls. In session 6 I measured Helix's live air events: 82 events, 34 (41%) from AQL and 23 (28%) from SKY, the two carriers that make all three lanes miss 99%. These are the events Helix most needs to see quickly and must not lose.

## Options considered
1. **Pub/Sub:** an App Engine webhook validates each event (rejects non-AIR with `400`) and publishes it to topic `air-events`, with the shipment ID as ordering key; a BigQuery subscription and the Dataflow pipeline read from it.
2. **Kafka, like ocean events:** the webhook (or the airlines) writes air events to a Kafka topic on the existing GKE cluster.
3. **Pub/Sub in front, bridged into Kafka:** keep the webhook and Pub/Sub, then copy events into Kafka so every event lives in one log.

## Decision
We chose **Pub/Sub**, because it meets the 60-second target with a large margin, scales to zero, and needs no cluster, while Kafka would cost more than Helix's whole budget on its own.

## Consequences
- **Cost:** App Engine and Pub/Sub sit in the free tier at this volume (€0.00 for Pub/Sub in Billing Reports, 2-9 Dec). A single always-on Kafka node (e2-standard-4) costs roughly $110-145/month, plus the GKE management fee (measured €2.19/day even with 0 nodes): more than the $60 budget before any processing.
- **Freshness:** 38-125 ms from event to Pub/Sub (typically ~90 ms), far inside 60 seconds; freshness is decided by the processing stage, not by ingest.
- **Complexity:** no brokers, disks or restarts to run (Kafka took ~11 minutes and manual restarts after each scale-up in session 5). A dead-letter topic keeps undeliverable events instead of losing them. Ordering keys keep each shipment's events in order, as Kafka's partition key does.
- **What gets harder:**
  - **Replay** works only within retention configured in advance (7 days on `air-events-debug`, via `seek`), while Kafka keeps 30 days by default. I would extend retention, or rely on the raw archive, if Helix needed longer replay.
  - **Duplicates:** Pub/Sub delivers at least once, and carriers resend (18 duplicates in 200 messages, each with its own message ID), so every consumer must deduplicate on `event_id`.
  - **Two ingest paths:** the platform now has two ingest paths (Kafka for ocean, Pub/Sub for air), so the processing layer must read and merge both.

**Update, 2026-12-11:** Helix's budget was raised from $60 to $200/month. The decision still holds: Kafka on GKE (~$110-145 for one node, plus ~€66 a month GKE fee) would take most or all of the new budget, while Pub/Sub costs almost nothing at Helix's volume.
