"""The logic of the pipeline, as plain Python functions.

pipeline.py wires these into a Beam graph. Keeping them here means you can
test them in a second with pytest, without starting a pipeline at all:

    python -m pytest tests -q

There are three TODOs. Each has tests in tests/test_transforms.py that fail
until you finish it.
"""

import json
from datetime import datetime

# The fields every event must have before the pipeline lets it through.
REQUIRED = ("event_id", "shipment_id", "event_type", "event_time", "location")

OCEAN = ["BOOKED", "GATE_IN", "LOADED", "DEPARTED", "ARRIVED", "DISCHARGED", "GATE_OUT"]
AIR = ["BOOKED", "RECEIVED", "DEPARTED", "ARRIVED", "DELIVERED"]
KNOWN_EVENT_TYPES = set(OCEAN) | set(AIR) | {"DELAYED"}


def parse_event(raw):
    """Turn one raw message into an event dict, or None if it's unusable.

    Bad messages are dropped here instead of raising: a streaming pipeline that
    raises on one bad message retries it for ever and stops making progress.
    """
    if isinstance(raw, bytes):
        raw = raw.decode("utf-8", errors="replace")
    try:
        event = json.loads(raw)
    except (ValueError, TypeError):  # broken or cut-off JSON
        return None
    if not isinstance(event, dict):  # valid JSON, but not one object (e.g. a list)
        return None
    if any(not event.get(field) for field in REQUIRED):  # missing or empty field
        return None
    if not isinstance(event["event_type"], str) or event["event_type"] not in KNOWN_EVENT_TYPES:
        return None
    return event

def event_timestamp(event):
    """The time the event happened, as Unix seconds (a float).

    Beam windows by this, so it must be event time (when the ship left),
    not processing time (when the message reached the pipeline).
    """
    event_time = event["event_time"].replace("Z", "+00:00")
    return datetime.fromisoformat(event_time).timestamp()

def dedupe_key(event):
    """The key two copies of the same event share.

    event_id is unique per real event, and a resent copy keeps it.
    shipment_id would wrongly merge different events of the same shipment.
    """
    return event["event_id"]


def to_live_row(event):
    """One row of the live_events table."""
    return {
        "event_id": event["event_id"],
        "shipment_id": event["shipment_id"],
        "shipper_id": event.get("shipper_id"),
        "mode": event.get("mode"),
        "event_type": event["event_type"],
        "event_time": event["event_time"],
        "location": event["location"],
        "carrier": event.get("carrier"),
        "origin": event.get("origin"),
        "destination": event.get("destination"),
        "trade_lane": event.get("trade_lane"),
        "delay_hours": event.get("delay_hours"),
    }


def departure_row(port, count, window_start, window_end):
    """One row of the departures_by_port table: departures from one port in one window."""
    return {
        "window_start": window_start,
        "window_end": window_end,
        "port": port,
        "departures": count,
    }
