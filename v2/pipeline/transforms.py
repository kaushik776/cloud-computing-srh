"""The logic of the v2 pipeline, as plain Python functions (tested in tests/).

Changed from v1:
- one format: schema v2 (occurred_at, carrier_code) is turned into the v1
  names before anything else, so both carriers' feeds are read the same way;
- nothing is dropped silently: an event the pipeline can't use comes back
  with the reason, and pipeline.py sends it to the dead letters;
- every event belongs to a known shipper, and its row goes to that
  shipper's own dataset (ADR 003).
"""

import json
from datetime import datetime

REQUIRED = ("event_id", "shipment_id", "shipper_id", "event_type", "event_time", "location")

OCEAN = ["BOOKED", "GATE_IN", "LOADED", "DEPARTED", "ARRIVED", "DISCHARGED", "GATE_OUT"]
AIR = ["BOOKED", "RECEIVED", "DEPARTED", "ARRIVED", "DELIVERED"]
# CUSTOMS_HOLD came with schema v2. v1 didn't know it and dropped it.
KNOWN_EVENT_TYPES = set(OCEAN) | set(AIR) | {"DELAYED", "CUSTOMS_HOLD"}

# Schema v2 name -> the one name the pipeline uses.
RENAMED = {"occurred_at": "event_time", "carrier_code": "carrier"}


def normalise(event):
    """Give a schema v2 event the v1 field names. A v1 event comes back unchanged."""
    event = dict(event)
    for new, old in RENAMED.items():
        if new in event and old not in event:
            event[old] = event.pop(new)
    return event


def event_timestamp(event):
    """When the event happened, as Unix seconds."""
    return datetime.fromisoformat(event["event_time"].replace("Z", "+00:00")).timestamp()


def parse_event(raw, attributes=None, shippers=None):
    """One raw message -> (event, None) if usable, or (None, reason) if not.

    attributes are the Pub/Sub attributes; the webhook puts the shipper there.
    shippers is the set of shippers we serve; None accepts any.
    """
    if isinstance(raw, bytes):
        raw = raw.decode("utf-8", errors="replace")
    try:
        event = json.loads(raw)
    except (ValueError, TypeError):
        return None, "not JSON"
    if not isinstance(event, dict):
        return None, "not one JSON object"

    event = normalise(event)
    shipper = (attributes or {}).get("shipper_id") or event.get("shipper_id")
    if shipper:
        event["shipper_id"] = shipper

    missing = [field for field in REQUIRED if not event.get(field)]
    if missing:
        return None, "missing fields: " + ", ".join(missing)
    if event["event_type"] not in KNOWN_EVENT_TYPES:
        return None, f"unknown event type: {event['event_type']}"
    if shippers is not None and shipper not in shippers:
        return None, f"unknown shipper: {shipper}"
    try:
        event_timestamp(event)
    except (AttributeError, ValueError):
        return None, f"unreadable event_time: {event['event_time']}"
    return event, None


def dedupe_key(event):
    """Two copies of the same event share their event_id."""
    return event["event_id"]


def to_row(event):
    """One row of a shipper's events table."""
    version = event.get("schema_version")
    return {
        "event_id": event["event_id"],
        "shipment_id": event["shipment_id"],
        "shipper_id": event["shipper_id"],
        "mode": event.get("mode"),
        "event_type": event["event_type"],
        "event_time": event["event_time"],
        "location": event["location"],
        "carrier": event.get("carrier"),
        "origin": event.get("origin"),
        "destination": event.get("destination"),
        "trade_lane": event.get("trade_lane"),
        "delay_hours": event.get("delay_hours"),
        "schema_version": None if version is None else str(version),
    }


def table_for(row, project, env="v2"):
    """The shipper's own table: SHP07 -> <project>:v2_shp07.events

    env is the environment: v2 is production, v2stg the staging copy.
    """
    return f"{project}:{env}_{row['shipper_id'].lower()}.events"
