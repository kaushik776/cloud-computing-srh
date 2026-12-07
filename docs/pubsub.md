# Session 6: Air events through Pub/Sub

Air events take the managed path: the generator (acting as an airline) calls a webhook on
App Engine, which validates each event and publishes it to the Pub/Sub topic `air-events`
with the shipment ID as ordering key. A BigQuery subscription writes every message into
`freight.air_events_raw`, with no pipeline code.

```
Airline (generator) --HTTP POST--> App Engine webhook --publish--> Pub/Sub topic air-events
                                                                     |-- air-events-debug (pull, ordered, dead-letter after 5 tries)
                                                                     |-- air-events-to-bigquery --> freight.air_events_raw
```

## Webhook

URL: `https://cc-kaushik-515115.ey.r.appspot.com`

### Bad request (mode OCEAN) is rejected

```
HTTP/2 400
content-type: application/json
x-cloud-trace-context: 6cec6bb45d23ac306bd657d7e53e4391;o=1
date: Mon, 07 Dec 2026 17:11:27 GMT
server: Google Frontend
content-length: 86

{"error":"mode must be AIR, got 'OCEAN': ocean events go to Kafka, not this webhook"}
```

### Good request (mode AIR) is accepted

```
HTTP/2 202
content-type: application/json
x-cloud-trace-context: 38d995e0d7c57edcfba38955bc5338fb;o=1
date: Mon, 07 Dec 2026 17:12:58 GMT
server: Google Frontend
content-length: 35

{"message_id":"23704364103078999"}
```

The webhook rejects any event whose `mode` isn't `AIR` with a `400`, because ocean events
belong on Kafka. Rejecting before publishing keeps bad events out of Pub/Sub and BigQuery,
and a 400 tells the sender not to retry. A valid air event gets a `202 Accepted` with the
Pub/Sub message ID, which means Pub/Sub has stored it durably.

## Events in BigQuery

After sending 200 air events (plus my test events), events per type in `air_events_raw`:

```
event_type  events
BOOKED      60
RECEIVED    51
DEPARTED    39
ARRIVED     29
DELIVERED   21
DELAYED     2
```

Delay from the event happening (`event_time`) to Pub/Sub receiving it (`publish_time`)
was 38-125 ms, typically about 90 ms. The ingest path adds only about a tenth of a second,
so the freshness of the data is decided by the processing stage later, not by Pub/Sub.

Pulling from `air-events-debug` showed per-shipment ordering: shipment
`LIVE-SHP05-d71398-000017` arrived as BOOKED, then RECEIVED, with the shipment ID as
ordering key, while events of different shipments were interleaved.

## Duplicates

Sent 200 air events with `--duplicates 0.1`, then counted the last 15 minutes:

```
messages  pubsub_message_ids  distinct_events
200       200                 182
```

18 of the 200 messages were duplicates. Every duplicate got its own Pub/Sub message ID,
so Pub/Sub can't tell that two messages carry the same event; only `event_id` can.
Pub/Sub can also redeliver a message on its own (at-least-once delivery). So whatever
reads this stream must deduplicate on `event_id`, i.e. be idempotent; otherwise counts
and spend would be about 10% too high.

## Replay with seek

`gcloud pubsub subscriptions seek air-events-debug --time=<10 minutes ago>` brought back
messages I had already acknowledged. This works only because the debug subscription
retains acked messages for 7 days. It is the same idea as Kafka's `--reset-offsets`, but in
Kafka keeping the log is the default, while in Pub/Sub retention has to be set up per
subscription before you need it.

## My launch customer's live air events

Helix Pharma's (SHP07) events in `air_events_raw`, by lane and carrier:

```
trade_lane          carrier  events
Asia-Europe         AQL      19
Transpacific        SKY      14
Transpacific        MER      11
Asia-Europe         SKY      9
Transpacific        FAL      7
Middle East-Europe  AQL      6
Asia-Europe         FAL      5
Transpacific        AQL      5
Transatlantic       AQL      4
Middle East-Europe  MER      2
```

34 of its 82 live events (about 41%) come from AQL and 23 (about 28%) from SKY, the two
carriers that make all three of its lanes miss the 99% on-time target in my session 3
metrics. These are the events Helix Pharma most needs to see quickly, so the ingest path
must be fresh (60-second target) and must not lose events. The live stream also contains
lanes not in the October batch data (Middle East-Europe, Transatlantic), because the
live generator picks lanes more broadly.

## Pub/Sub or Kafka for my launch customer's air events?

My launch customer is **Helix Pharma (SHP07)**: 99% on time on every lane (no more than
24 hours late), 60-second freshness, and a $60/month budget. All of its lanes are air
(ICN-FRA, SIN-LHR, HKG-LAX), so air events are its entire business.

I would keep its air events on Pub/Sub. **Cost:** a single always-on Kafka node
(e2-standard-4) costs roughly $110-145 a month on its own, well over the $60 budget, while
App Engine and Pub/Sub scale to zero and charge per message, which at this volume is a few
dollars. **Freshness:** I measured 38-125 ms from event to Pub/Sub, far inside the
60-second target. **Effort and reliability:** there are no brokers, disks or restarts to
manage (Kafka took about 11 minutes and manual restarts after each scale-up in session 5),
and the dead-letter topic keeps undeliverable events instead of losing them.
**Ordering:** ordering keys keep each shipment's events in order, like Kafka's partition
key. **Replay:** Pub/Sub only replays within the retention configured in advance (7 days on
the debug subscription), while Kafka keeps 30 days by default; that is the trade-off I
accept, and I would extend the subscription's retention if Helix Pharma needed longer
replay. Because Pub/Sub delivers at least once and carriers resend (18 duplicates in 200
messages), any consumer must deduplicate on `event_id`.