"""Tests for the delay check. BigQuery is replaced by a list:

    cd v2/delaycheck && python -m pytest tests -q
"""

import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import main  # noqa: E402

DELAYED = {"shipment_id": "LIVE-SHP07-x-000001", "event_type": "DELAYED",
           "event_time": "2026-12-15 19:00:00+00", "location": "ICN",
           "carrier": "AQL", "delay_hours": 12}


def run_check(monkeypatch, capsys, rows):
    monkeypatch.setattr(main, "delayed_shipments", lambda: rows)
    response = main.app.test_client().post("/check")
    lines = [json.loads(line) for line in capsys.readouterr().out.splitlines()]
    return response, lines


def test_no_delay_writes_one_info_line(monkeypatch, capsys):
    response, lines = run_check(monkeypatch, capsys, [])
    assert response.json["delayed"] == []
    assert [line["severity"] for line in lines] == ["INFO"]


def test_each_delayed_shipment_writes_an_error_line(monkeypatch, capsys):
    response, lines = run_check(monkeypatch, capsys, [DELAYED])
    assert response.json["delayed"] == ["LIVE-SHP07-x-000001"]
    error = lines[0]
    assert error["severity"] == "ERROR"
    assert error["delayed_shipment"] == "LIVE-SHP07-x-000001"
    assert error["check"] == "delay-check"
    assert "DELAYED at ICN" in error["message"]


def test_the_summary_line_has_no_shipment(monkeypatch, capsys):
    _, lines = run_check(monkeypatch, capsys, [DELAYED, dict(DELAYED, shipment_id="LIVE-SHP07-x-000002")])
    assert [line["severity"] for line in lines] == ["ERROR", "ERROR", "INFO"]
    assert "delayed_shipment" not in lines[-1]
