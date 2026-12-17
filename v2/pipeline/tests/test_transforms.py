import json
from pathlib import Path

from transforms import dedupe_key, normalise, parse_event, table_for, to_row

SHIPPERS = {"SHP01", "SHP07"}
GOOD = {
    "schema_version": 1,
    "event_id": "e-1",
    "shipment_id": "LIVE-SHP07-000001",
    "shipper_id": "SHP07",
    "mode": "AIR",
    "event_type": "DEPARTED",
    "event_time": "2026-12-15T18:00:00+00:00",
    "location": "ICN",
    "carrier": "AQL",
}
V1_SAMPLE = Path(__file__).parents[3] / "sessions/07-dataflow/starter/pipeline/sample-events.jsonl"


def test_a_good_event_is_kept():
    event, reason = parse_event(json.dumps(GOOD), {}, SHIPPERS)
    assert reason is None and event["shipment_id"] == "LIVE-SHP07-000001"


def test_schema_v2_gets_the_v1_names():
    v2 = dict(GOOD, schema_version=2, occurred_at=GOOD["event_time"], carrier_code="SKY")
    del v2["event_time"], v2["carrier"]
    event, reason = parse_event(json.dumps(v2).encode(), {}, SHIPPERS)
    assert reason is None
    assert event["event_time"] == GOOD["event_time"] and event["carrier"] == "SKY"


def test_v1_is_unchanged_by_normalise():
    assert normalise(GOOD) == GOOD


def test_customs_hold_is_known_now():
    assert parse_event(json.dumps(dict(GOOD, event_type="CUSTOMS_HOLD")), {}, SHIPPERS)[1] is None


def test_the_shipper_comes_from_the_attribute():
    body = dict(GOOD)
    del body["shipper_id"]
    event, _ = parse_event(json.dumps(body), {"shipper_id": "SHP07"}, SHIPPERS)
    assert event["shipper_id"] == "SHP07"


def test_bad_events_come_back_with_the_reason():
    assert parse_event("{broken", {}, SHIPPERS) == (None, "not JSON")
    assert parse_event("[1, 2]", {}, SHIPPERS) == (None, "not one JSON object")
    no_time = dict(GOOD)
    del no_time["event_time"]
    assert parse_event(json.dumps(no_time), {}, SHIPPERS)[1] == "missing fields: event_time"
    assert parse_event(json.dumps(dict(GOOD, event_type="TELEPORTED")), {}, SHIPPERS)[1] == "unknown event type: TELEPORTED"
    assert parse_event(json.dumps(dict(GOOD, shipper_id="SHP99")), {}, SHIPPERS)[1] == "unknown shipper: SHP99"
    assert parse_event(json.dumps(dict(GOOD, event_time="yesterday")), {}, SHIPPERS)[1] == "unreadable event_time: yesterday"


def test_each_row_goes_to_its_shippers_table():
    row = to_row(parse_event(json.dumps(GOOD), {}, SHIPPERS)[0])
    assert table_for(row, "my-project") == "my-project:v2_shp07.events"
    assert table_for(row, "my-project", "v2stg") == "my-project:v2stg_shp07.events"
    assert row["schema_version"] == "1"


def test_the_v1_sample_file_still_has_3_bad_lines_and_17_duplicates():
    results = [parse_event(line) for line in V1_SAMPLE.read_text().splitlines()]
    events = [event for event, _ in results if event]
    assert len(results) - len(events) == 3
    assert len(events) - len({dedupe_key(e) for e in events}) == 17
