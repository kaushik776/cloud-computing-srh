"""Tests for the v2 webhook. Pub/Sub is replaced by a list, so they run in a second:

    cd v2/webhook && python -m pytest tests -q
"""

import os
import sys

import pytest

os.environ["SHIPPERS"] = "SHP01,SHP07"
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import main  # noqa: E402

EVENT = {
    "event_id": "e-1",
    "shipment_id": "LIVE-SHP07-test-000001",
    "shipper_id": "SHP07",
    "mode": "AIR",
    "event_type": "DEPARTED",
    "event_time": "2026-12-15T18:00:00Z",
    "carrier": "AQL",
}


@pytest.fixture
def sent(monkeypatch):
    messages = []

    def fake_publish(topic, event, ordering_key, **attributes):
        messages.append((topic, event, ordering_key, attributes))
        return str(len(messages))

    monkeypatch.setattr(main, "publish", fake_publish)
    return messages


def post(event):
    return main.app.test_client().post("/events", json=event)


def test_air_event_is_tagged_with_its_shipper(sent):
    assert post(EVENT).status_code == 202
    topic, _, key, attributes = sent[0]
    assert topic == "v2-events"
    assert key == "LIVE-SHP07-test-000001"
    assert attributes["shipper_id"] == "SHP07"
    assert attributes["carrier"] == "AQL"


def test_ocean_events_are_accepted_now(sent):
    assert post(dict(EVENT, mode="OCEAN", shipper_id="SHP01")).status_code == 202
    assert sent[0][3]["shipper_id"] == "SHP01"


def test_schema_v2_carrier_code_becomes_the_carrier(sent):
    event = dict(EVENT, schema_version=2, carrier_code="SKY")
    del event["carrier"]
    post(event)
    assert sent[0][3]["carrier"] == "SKY"
    assert sent[0][3]["schema_version"] == "2"


def test_unknown_shipper_goes_to_dead_letters(sent):
    response = post(dict(EVENT, shipper_id="SHP99"))
    assert response.status_code == 202
    topic, _, _, attributes = sent[0]
    assert topic == "v2-dead-letters"
    assert "SHP99" in attributes["reason"]
    assert "shipper_id" not in attributes


def test_missing_fields_are_refused(sent):
    event = dict(EVENT)
    del event["shipment_id"]
    assert post(event).status_code == 400
    assert sent == []


def test_other_modes_are_refused(sent):
    assert post(dict(EVENT, mode="RAIL")).status_code == 400
    assert sent == []
