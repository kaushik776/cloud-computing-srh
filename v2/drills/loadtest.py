"""Load test for board question 3: how many events a second does one Dataflow
worker handle? Publishes a backlog straight to v2-events, as the webhook
would, while Dataflow is stopped. Then Dataflow starts and the rate at which
the rows reach BigQuery is its capacity.

    python3 loadtest.py --project <project> --count 100000

Not Helix (SHP07): its events go to the 7-year audit archive. No origin or
destination, so the benchmark leaves these events out. Carrier LOADTEST, so
they're easy to find and delete afterwards.
"""

import argparse
import json
import time
from datetime import datetime, timezone

# Shipper: (mode, location)
SHIPPERS = {
    "SHP01": ("OCEAN", "HAM"),
    "SHP02": ("OCEAN", "RTM"),
    "SHP03": ("AIR", "FRA"),
    "SHP04": ("OCEAN", "VLC"),
    "SHP05": ("AIR", "MUC"),
    "SHP06": ("AIR", "CDG"),
}


def make_event(n, prefix, event_time):
    """Event number n, for the next shipper in turn."""
    shipper = list(SHIPPERS)[(n - 1) % len(SHIPPERS)]
    mode, location = SHIPPERS[shipper]
    return shipper, {
        "event_id": f"{prefix}-{n:06d}",
        "shipment_id": f"{prefix}-{shipper}-{n:06d}",
        "shipper_id": shipper,
        "mode": mode,
        "event_type": "DEPARTED",
        "event_time": event_time,
        "location": location,
        "carrier": "LOADTEST",
        "schema_version": "1",
    }


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--project", required=True)
    parser.add_argument("--count", type=int, default=100000)
    parser.add_argument("--prefix", default="lt")
    args = parser.parse_args()

    from google.cloud import pubsub_v1

    client = pubsub_v1.PublisherClient(
        batch_settings=pubsub_v1.types.BatchSettings(max_messages=1000, max_latency=0.05)
    )
    topic = client.topic_path(args.project, "v2-events")
    event_time = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    start, pending, failed = time.time(), [], 0

    def wait(futures):
        bad = 0
        for future in futures:
            try:
                future.result(timeout=120)
            except Exception:
                bad += 1
        return bad

    for n in range(1, args.count + 1):
        shipper, event = make_event(n, args.prefix, event_time)
        pending.append(client.publish(topic, json.dumps(event).encode(), shipper_id=shipper,
                                      mode=event["mode"], event_type="DEPARTED",
                                      carrier="LOADTEST", schema_version="1"))
        if len(pending) == 10000:
            failed += wait(pending)
            pending = []
            print(f"{time.strftime('%H:%M:%S')} published {n}", flush=True)
    failed += wait(pending)
    seconds = time.time() - start
    print(f"DONE {time.strftime('%H:%M:%S')}: published {args.count - failed}, "
          f"failed {failed}, in {seconds:.0f} s", flush=True)


if __name__ == "__main__":
    main()
