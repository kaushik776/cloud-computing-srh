# Session 5: Kafka on GKE

Three-broker Kafka cluster (Strimzi, KRaft dual-role nodes) on my GKE cluster, with the
`generator:v2` image producing ocean events into the topic `ocean-events`
(3 partitions, replication factor 3, `min.insync.replicas=2`, 30-day retention).

## Topic while broker 1 was down

Output of `kafka-topics.sh --describe` straight after `kubectl -n kafka delete pod freight-dual-1`:

```
Topic: ocean-events  TopicId: vHc2ZL4hQI-RAm9uTx6_eg  PartitionCount: 3  ReplicationFactor: 3  Configs: min.insync.replicas=2,retention.ms=2592000000
    Topic: ocean-events  Partition: 0  Leader: 2  Replicas: 2,0,1  Isr: 0,2
    Topic: ocean-events  Partition: 1  Leader: 0  Replicas: 0,1,2  Isr: 0,2
    Topic: ocean-events  Partition: 2  Leader: 2  Replicas: 1,2,0  Isr: 0,2
```

Producer log during the outage: the count kept going up, so no writes failed.

```
kafka sink: 3920 events sent to ocean-events
kafka sink: 3940 events sent to ocean-events
kafka sink: 3960 events sent to ocean-events
kafka sink: 3980 events sent to ocean-events
kafka sink: 4000 events sent to ocean-events
```

Topic after broker 1 recovered:

```
    Topic: ocean-events  Partition: 0  Leader: 2  Replicas: 2,0,1  Isr: 0,1,2
    Topic: ocean-events  Partition: 1  Leader: 0  Replicas: 0,1,2  Isr: 0,1,2
    Topic: ocean-events  Partition: 2  Leader: 1  Replicas: 1,2,0  Isr: 0,1,2
```

## Consumer group ops-dashboard before the reset

After reading 50 events as `ops-dashboard`:

```
GROUP           TOPIC           PARTITION  CURRENT-OFFSET  LOG-END-OFFSET  LAG
ops-dashboard   ocean-events    0          50              1635            1585
ops-dashboard   ocean-events    1          0               1584            1584
ops-dashboard   ocean-events    2          0               1493            1493
```

About 30 seconds later, with nobody reading, the lag grew:

```
GROUP           TOPIC           PARTITION  CURRENT-OFFSET  LOG-END-OFFSET  LAG
ops-dashboard   ocean-events    0          50              1883            1833
ops-dashboard   ocean-events    1          0               1822            1822
ops-dashboard   ocean-events    2          0               1713            1713
```

The current offsets stayed the same, but the producer kept writing, so the lag grew by
about 700 events in 30 seconds. Growing lag means the consumers are falling behind and the
data they serve is getting stale.

## Consumer group ops-dashboard after the reset

After `kafka-consumer-groups.sh --reset-offsets --to-earliest --execute`:

```
GROUP           TOPIC           PARTITION  CURRENT-OFFSET  LOG-END-OFFSET  LAG
ops-dashboard   ocean-events    0          0               2155            2155
ops-dashboard   ocean-events    1          0               2080            2080
ops-dashboard   ocean-events    2          0               1924            1924
```

The group's position went back to offset 0 on every partition, so its lag is now the whole
topic (6,159 events). No data was changed: Kafka keeps events for the retention period
(30 days) whether or not they have been read, and a consumer group is only a saved position
that can be moved. This is what the Kappa architecture relies on: fix the processing code,
then replay the log to rebuild its output.

A second group, `exec-report`, read 20 events from the beginning without moving
`ops-dashboard`'s offsets. Each group keeps its own position.

## Which partition my shipment landed on, and why

All events for shipment `LIVE-SHP01-5f68a9-000019` (shipper SHP01, Singapore → Antwerp,
Asia-North Europe, carrier ORS) landed on **partition 0**. The producer uses the shipment ID
as the message key, and Kafka chooses the partition from a hash of the key, so the same key
always maps to the same partition. This keeps every event of one shipment in the order it was
written (BOOKED → GATE_IN → LOADED → DEPARTED → ARRIVED), while different shipments are spread
across the three partitions so they can be processed in parallel. There is no ordering
guarantee between partitions.

## What happened when the broker died

When I deleted `freight-dual-1`, broker 1 dropped out of the ISR of all three partitions
(`Isr: 0,2`), and partition 2, which broker 1 led, elected broker 2 as its new leader within
seconds. The producer didn't fail: the topic requires `min.insync.replicas=2`, and two in-sync
replicas (brokers 0 and 2) were still available, so writes were still accepted, and the
producer's client switched to the new leader. Its log kept counting up during the outage.
Strimzi recreated the pod on its existing persistent disk. The broker caught up on the events
it had missed, rejoined the ISR (`Isr: 0,1,2`), and took back leadership of partition 2 as its
preferred leader. No data was lost and nothing was restarted by hand.