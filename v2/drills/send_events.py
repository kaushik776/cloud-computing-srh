"""Sends numbered test events to the v2 webhook, for the zone drill.

    python3 send_events.py https://<webhook>/events --rate 2 --minutes 15

Every event gets its own event_id (zt-00001, zt-00002, ...), one per shipper
in turn, so BigQuery can be checked afterwards for exactly which arrived.
Only valid events are sent: no duplicates, no schema v2, no dead letters.
"""

import argparse
import json
import time
import urllib.request
from datetime import datetime, timezone

# Shipper: (mode, origin, destination, carrier)
LANES = {
    "SHP01": ("OCEAN", "HAM", "NYC", "MER"),
    "SHP02": ("OCEAN", "RTM", "SHA", "MER"),
    "SHP03": ("AIR", "FRA", "ORD", "SKY"),
    "SHP04": ("OCEAN", "VLC", "NYC", "MER"),
    "SHP05": ("AIR", "MUC", "DTW", "BLC"),
    "SHP06": ("AIR", "CDG", "JFK", "FAL"),
    "SHP07": ("AIR", "ICN", "FRA", "SKY"),
    "SHP08": ("OCEAN", "HAM", "NYC", "MER"),
}


def make_event(n, prefix, shippers):
    """Event number n: the next shipper in turn, DEPARTED at its origin, now."""
    shipper = shippers[(n - 1) % len(shippers)]
    mode, origin, destination, carrier = LANES[shipper]
    return {
        "event_id": f"{prefix}-{n:05d}",
        "shipment_id": f"{prefix}-{shipper}-{n:05d}",
        "shipper_id": shipper,
        "mode": mode,
        "event_type": "DEPARTED",
        "event_time": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "location": origin,
        "carrier": carrier,
        "origin": origin,
        "destination": destination,
        "trade_lane": f"{origin}-{destination}",
        "schema_version": "1",
    }


def post(url, event):
    request = urllib.request.Request(url, data=json.dumps(event).encode(),
                                     headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(request, timeout=10) as response:
        return response.status


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("url")
    parser.add_argument("--rate", type=float, default=2, help="events per second")
    parser.add_argument("--minutes", type=float, default=15)
    parser.add_argument("--prefix", default="zt")
    parser.add_argument("--shippers", default=",".join(LANES))
    args = parser.parse_args()
    shippers = args.shippers.split(",")

    total = int(args.rate * args.minutes * 60)
    ok, failed = 0, []
    start = time.time()
    for n in range(1, total + 1):
        event = make_event(n, args.prefix, shippers)
        try:
            status = post(args.url, event)
        except Exception:
            try:
                status = post(args.url, event)  # one retry
            except Exception:
                status = None
        if status == 202:
            ok += 1
        else:
            failed.append(event["event_id"])
        if n % 120 == 0:
            print(f"{datetime.now(timezone.utc):%H:%M:%S} sent {n}, accepted {ok}", flush=True)
        time.sleep(max(0, start + n / args.rate - time.time()))
    print(f"DONE {datetime.now(timezone.utc):%H:%M:%S}: sent {total}, accepted {ok}, failed {len(failed)}")
    if failed:
        print("failed:", " ".join(failed))


if __name__ == "__main__":
    main()
