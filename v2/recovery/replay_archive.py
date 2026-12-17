"""Replays events from the raw archive into a v2 topic (ADR 004).

After losing a region, Terraform rebuilds v2 in the other one and this script
sends the archived events back through the new pipeline. The archive is in
Frankfurt and Belgium, so it survives either. Dataflow drops any event it has
already written, so replaying too much is safe.

    python replay_archive.py --project <project> --topic v2stg-events \
        --since 2026-12-16T00:00 --until 2026-12-17T00:00

Files are named by the time they were written, so --since and --until pick
files, not single events. Events from load tests (carrier LOADTEST) are skipped.
"""

import argparse
import time
from collections import Counter


def file_time(name):
    """gs://.../SHP07/2026-12-16T14:00:51+00:00_d2f14a.jsonl -> 2026-12-16T14:00:51"""
    return name.rsplit("/", 1)[-1][:19]


def shipper_of(name):
    """The archive has one folder per shipper: SHP07/..."""
    return name.split("/")[-2]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--project", required=True)
    parser.add_argument("--bucket", help="default: <project>-v2-archive")
    parser.add_argument("--topic", required=True, help="e.g. v2-events, or v2stg-events for staging")
    parser.add_argument("--since", default="0000", help="first file time, e.g. 2026-12-16T00:00")
    parser.add_argument("--until", default="9999", help="files before this time")
    args = parser.parse_args()

    from google.cloud import pubsub_v1, storage

    bucket = storage.Client(project=args.project).bucket(args.bucket or f"{args.project}-v2-archive")
    publisher = pubsub_v1.PublisherClient(
        batch_settings=pubsub_v1.types.BatchSettings(max_messages=1000, max_latency=0.05)
    )
    topic = publisher.topic_path(args.project, args.topic)
    start, futures, sent, skipped = time.time(), [], Counter(), 0

    for blob in bucket.list_blobs():
        if not blob.name.endswith(".jsonl") or not args.since <= file_time(blob.name) < args.until:
            continue
        shipper = shipper_of(blob.name)
        for line in blob.download_as_text().splitlines():
            if not line.strip():
                continue
            if '"carrier": "LOADTEST"' in line:
                skipped += 1
                continue
            futures.append(publisher.publish(topic, line.encode(), shipper_id=shipper))
            sent[shipper] += 1
    for future in futures:
        future.result(timeout=120)

    print(f"DONE {time.strftime('%H:%M:%S')}: replayed {sum(sent.values())} events in "
          f"{time.time() - start:.0f} s, skipped {skipped} load-test events")
    for shipper, n in sorted(sent.items()):
        print(f"  {shipper}: {n}")


if __name__ == "__main__":
    main()
