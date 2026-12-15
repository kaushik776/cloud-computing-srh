# ADR 005: Remove Kafka; ocean events come through the webhook too

## Status
Proposed

Date: 2026-12-15

## Context
Launch customer: Helix Pharma (`SHP07`), all air, so Helix never uses Kafka. In v1, ocean events go through Kafka on a GKE cluster in one zone: $209.90 a month even when no event arrives, and I run the brokers myself. In session 5, scaling the cluster took about 11 minutes and restarts by hand. At 25 shippers we plan for 20 events a second in total.

## Options considered
1. **Keep Kafka on GKE, across three zones:** it already works and keeps days of events for replay, but three nodes cost about $483.70 a month, and I still run the brokers.
2. **Google's managed Kafka service:** Google runs the brokers, but it is a cluster of at least 3 vCPUs billed every hour, and a second way in next to Pub/Sub.
3. **Remove Kafka; ocean carriers send to the webhook like the airlines:** one way in, through Pub/Sub.

## Decision
We chose **removing Kafka**, because the raw archive already gives us replay, it saves $209.90 a month, and at our scale Pub/Sub alone is enough: one way in for every carrier.

## Consequences
- **Cost:** saves $209.90 a month. The extra Pub/Sub traffic costs cents.
- **Freshness:** the same as air events today: 0-1 s to the ops view in my 11 Dec run.
- **Replay:** from the raw archive, as in my session 8 Kappa replay (17,479 rows, 0 duplicates).
- **Order:** Pub/Sub keeps each shipment's events in order with an ordering key, as Kafka did with its partition key.
- **Scale:** Pub/Sub grows by itself, with no brokers or partitions to plan. 20 events a second is far below its limits.
- **What gets harder:** ocean carriers must send HTTPS calls instead of writing to Kafka. If a large carrier can only write to Kafka, a small bridge that forwards to the webhook is cheaper than a cluster; we decide that when it happens.
