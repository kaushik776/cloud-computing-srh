"""v2 carrier webhook: air AND ocean events, each tagged with its shipper.

Carriers call POST /events with one event as JSON. The webhook checks it,
finds its shipper and publishes it to the Pub/Sub topic v2-events, with the
shipper as the attribute shipper_id. Everything after it (archive folders,
datasets, the audit archive) keeps shippers apart by that attribute.

Changed from v1 (App Engine, air only):
- ocean events come here too, so Kafka isn't needed (ADR 005);
- every message carries its shipper (ADR 003);
- an event for a shipper we don't know goes to v2-dead-letters with the
  reason, never to a guessed shipper.
"""

import json
import os

from flask import Flask, jsonify, request

PROJECT_ID = os.environ.get("PROJECT_ID", "")
TOPIC = os.environ.get("PUBSUB_TOPIC", "v2-events")
DEAD_LETTER_TOPIC = os.environ.get("DEAD_LETTER_TOPIC", "v2-dead-letters")
SHIPPERS = {s for s in os.environ.get("SHIPPERS", "").split(",") if s}
REQUIRED_FIELDS = ("event_id", "shipment_id", "event_type", "mode")
MODES = ("AIR", "OCEAN")

app = Flask(__name__)
_publisher = None


def publisher():
    """One Pub/Sub client per instance, created on first use."""
    global _publisher
    if _publisher is None:
        from google.cloud import pubsub_v1

        _publisher = pubsub_v1.PublisherClient(
            publisher_options=pubsub_v1.types.PublisherOptions(enable_message_ordering=True)
        )
    return _publisher


def publish(topic, event, ordering_key, **attributes):
    """Publish one event and wait for Pub/Sub to confirm it. Returns the message ID."""
    client = publisher()
    topic_path = client.topic_path(PROJECT_ID, topic)
    try:
        future = client.publish(
            topic_path, json.dumps(event).encode(), ordering_key=ordering_key, **attributes
        )
        return future.result(timeout=10)
    except Exception:
        # After a failed publish, Pub/Sub pauses that ordering key so later
        # events can't overtake the failed one. Resume it and let the caller retry.
        client.resume_publish(topic_path, ordering_key)
        raise


@app.get("/")
def health():
    return "v2 carrier webhook is up\n"


@app.post("/events")
def receive_event():
    event = request.get_json(silent=True)
    if not isinstance(event, dict):
        return jsonify(error="the body must be one JSON object"), 400

    missing = [field for field in REQUIRED_FIELDS if not event.get(field)]
    if missing:
        return jsonify(error=f"missing fields: {', '.join(missing)}"), 400
    if event["mode"] not in MODES:
        return jsonify(error=f"mode must be AIR or OCEAN, got {event['mode']!r}"), 400

    attributes = {
        "mode": event["mode"],
        "event_type": str(event["event_type"]),
        "carrier": str(event.get("carrier") or event.get("carrier_code") or request.headers.get("X-Carrier", "")),
        "schema_version": str(event.get("schema_version", "")),
    }
    shipper = event.get("shipper_id")
    try:
        if shipper not in SHIPPERS:
            reason = f"unknown shipper: {shipper!r}"
            message_id = publish(DEAD_LETTER_TOPIC, event, event["shipment_id"], reason=reason, **attributes)
            # Accepted, so the carrier doesn't resend it for ever: we keep it and look at it.
            return jsonify(message_id=message_id, dead_letter=reason), 202
        message_id = publish(TOPIC, event, event["shipment_id"], shipper_id=shipper, **attributes)
    except Exception as error:
        app.logger.error("publish failed for %s: %s", event["shipment_id"], error)
        return jsonify(error="could not publish, please retry"), 503

    return jsonify(message_id=message_id, shipper_id=shipper), 202
