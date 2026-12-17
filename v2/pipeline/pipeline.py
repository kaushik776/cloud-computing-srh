"""The v2 pipeline: Pub/Sub in, one dataset per shipper out.

    python pipeline.py --source file --input a.jsonl --input b.jsonl   (prints counts)
    ./run-on-dataflow.sh                                                (runs on Dataflow)

    read -> parse (one format) -+-> drop duplicates -> the shipper's own table
                                +-> dead letters, with the reason

Removed from v1: Kafka (ocean now comes through the webhook, ADR 005), the
archive (Pub/Sub writes it straight to the bucket, ADR 004) and departures
per port (no requirement uses it).
"""

import argparse
import logging

import apache_beam as beam
from apache_beam.options.pipeline_options import (
    GoogleCloudOptions, PipelineOptions, SetupOptions, StandardOptions)
from apache_beam.transforms.deduplicate import DeduplicatePerKey
from apache_beam.utils.timestamp import Duration

from transforms import dedupe_key, parse_event, table_for, to_row

DEDUPE_FOR = Duration(seconds=10 * 60)  # remember each event_id for 10 minutes

EVENTS_SCHEMA = ",".join([
    "event_id:STRING", "shipment_id:STRING", "shipper_id:STRING", "mode:STRING",
    "event_type:STRING", "event_time:TIMESTAMP", "location:STRING", "carrier:STRING",
    "origin:STRING", "destination:STRING", "trade_lane:STRING", "delay_hours:INTEGER",
    "schema_version:STRING",
])


def as_bytes(data):
    return data if isinstance(data, bytes) else data.encode("utf-8")


def print_counts(label, counts):
    for key, n in sorted(counts):
        print(f"{label} {key}: {n}")


def run(argv=None):
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", choices=["file", "live"], default="file")
    parser.add_argument("--input", action="append", help="file source; give it more than once")
    parser.add_argument("--subscription", help="projects/<project>/subscriptions/v2-events-dataflow")
    parser.add_argument("--dead-letter-topic", "--dead_letter_topic", dest="dead_letter_topic",
                        help="projects/<project>/topics/v2-dead-letters")
    parser.add_argument("--shippers", default="SHP01,SHP02,SHP03,SHP04,SHP05,SHP06,SHP07")
    parser.add_argument("--env", default="v2", help="v2 is production; v2stg writes to the staging datasets")
    args, beam_args = parser.parse_known_args(argv)
    shippers = set(args.shippers.split(","))

    options = PipelineOptions(beam_args)
    options.view_as(SetupOptions).save_main_session = True
    live = args.source == "live"
    options.view_as(StandardOptions).streaming = live
    project = options.view_as(GoogleCloudOptions).project

    p = beam.Pipeline(options=options)
    if live:
        messages = (
            p
            | "Read Pub/Sub" >> beam.io.ReadFromPubSub(subscription=args.subscription, with_attributes=True)
            | "Data and attributes" >> beam.Map(lambda m: (m.data, dict(m.attributes or {})))
        )
    else:
        files = [p | f"Read {i}" >> beam.io.ReadFromText(path) for i, path in enumerate(args.input)]
        messages = files | "All files" >> beam.Flatten() | "No attributes" >> beam.Map(lambda line: (line, {}))

    parsed = messages | "Parse" >> beam.Map(
        lambda m: (m, *parse_event(m[0], m[1], shippers)))
    good, dead = parsed | "Good or dead" >> beam.Partition(lambda x, n: 0 if x[1] else 1, 2)

    keyed = good | "Key by event_id" >> beam.Map(lambda x: (dedupe_key(x[1]), x[1]))
    if live:
        unique = keyed | "Drop duplicates" >> DeduplicatePerKey(processing_time_duration=DEDUPE_FOR) | beam.Values()
    else:
        unique = keyed | "Group duplicates" >> beam.GroupByKey() | "Keep one" >> beam.Map(lambda kv: list(kv[1])[0])
    rows = unique | "Row" >> beam.Map(to_row)

    if live:
        from apache_beam.io.gcp.pubsub import PubsubMessage

        rows | "Write to the shipper's table" >> beam.io.WriteToBigQuery(
            table=lambda row: table_for(row, project, args.env),
            schema=EVENTS_SCHEMA,
            create_disposition=beam.io.BigQueryDisposition.CREATE_NEVER,
            write_disposition=beam.io.BigQueryDisposition.WRITE_APPEND,
            method=beam.io.WriteToBigQuery.Method.STREAMING_INSERTS,
        )
        (
            dead
            | "Dead letter" >> beam.Map(lambda x: PubsubMessage(
                as_bytes(x[0][0]), {**x[0][1], "reason": x[2][:1000], "source": "pipeline"}))
            | "Write dead letters" >> beam.io.WriteToPubSub(args.dead_letter_topic, with_attributes=True)
        )
        p.run()
        print("Submitted. Watch it in the console: Dataflow, Jobs.")
    else:
        (rows | "Per shipper" >> beam.Map(lambda row: row["shipper_id"])
         | "Count rows" >> beam.combiners.Count.PerElement() | "Rows list" >> beam.combiners.ToList()
         | "Print rows" >> beam.Map(lambda counts: print_counts("rows", counts)))
        (dead | "Reason" >> beam.Map(lambda x: x[2].split(":")[0])
         | "Count dead" >> beam.combiners.Count.PerElement() | "Dead list" >> beam.combiners.ToList()
         | "Print dead" >> beam.Map(lambda counts: print_counts("dead letters", counts)))
        p.run().wait_until_finish()


if __name__ == "__main__":
    logging.getLogger().setLevel(logging.WARNING)
    run()
