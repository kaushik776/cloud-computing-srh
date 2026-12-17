"""On-time simulation: does v2 measure "99% on time on every lane" correctly?

Sends Helix (SHP07) shipments through a webhook, 300 per lane, with a known
number delayed on each lane, so the expected on-time rate is known exactly.
A shipment is late when it has a DELAYED event, as in the carrier report
and the delay check. 300 per lane is what it takes to show 99% (rule of three:
0 late in 300 gives 95% confidence the late rate is under 1%).

    python ontime_sim.py --url https://<webhook>/events

It proves the measurement, not the carriers: we decide how many are late.
"""

import argparse
import json
import time
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta, timezone

# Lane -> (origin, destination, carrier, shipments that will be late)
LANES = {
    "ICN-FRA": ("ICN", "FRA", "SKY", 3),  # 99.0%: passes, just
    "SIN-LHR": ("SIN", "LHR", "MER", 2),  # 99.3%: passes
    "HKG-LAX": ("HKG", "LAX", "BLC", 6),  # 98.0%: fails
}
PER_LANE = 300


def events_for(run, lane, n, late, now):
    origin, destination, carrier, _ = LANES[lane]
    shipment = f"OT-{run}-{lane}-{n:03d}"
    base = dict(shipment_id=shipment, shipper_id="SHP07", mode="AIR", carrier=carrier,
                origin=origin, destination=destination, trade_lane=lane)
    t0 = now - timedelta(hours=30)
    out = [dict(base, event_id=f"ot-{run}-{lane}-{n:03d}-dep", event_type="DEPARTED",
                event_time=t0.isoformat(), location=origin)]
    if late:
        out.append(dict(base, event_id=f"ot-{run}-{lane}-{n:03d}-del", event_type="DELAYED",
                        event_time=(t0 + timedelta(hours=10)).isoformat(), location=origin, delay_hours=12))
    out.append(dict(base, event_id=f"ot-{run}-{lane}-{n:03d}-arr", event_type="DELIVERED",
                    event_time=(t0 + timedelta(hours=24 if late else 12)).isoformat(), location=destination))
    return out


def send(url, event):
    req = urllib.request.Request(url, data=json.dumps(event).encode(),
                                 headers={"Content-Type": "application/json"}, method="POST")
    for attempt in range(5):
        try:
            with urllib.request.urlopen(req, timeout=30) as r:
                return r.status
        except Exception:
            time.sleep(2 ** attempt)
    return 0


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--url", required=True, help="the webhook's /events address")
    parser.add_argument("--run", default=time.strftime("%H%M"), help="a tag for this run's IDs")
    args = parser.parse_args()

    now = datetime.now(timezone.utc)
    events = []
    for lane, (_, _, _, late_count) in LANES.items():
        for n in range(PER_LANE):
            events += events_for(args.run, lane, n, n < late_count, now)

    start = time.time()
    with ThreadPoolExecutor(32) as pool:
        codes = list(pool.map(lambda e: send(args.url, e), events))
    ok = sum(1 for c in codes if 200 <= c < 300)
    print(f"run {args.run}: sent {len(events)} events for {PER_LANE * len(LANES)} shipments, "
          f"{ok} accepted, {len(events) - ok} failed, in {time.time() - start:.0f} s")
    for lane, (_, _, _, late_count) in LANES.items():
        print(f"  {lane}: {late_count} of {PER_LANE} late, expected {100 * (PER_LANE - late_count) / PER_LANE:.1f}% on time")


if __name__ == "__main__":
    main()
