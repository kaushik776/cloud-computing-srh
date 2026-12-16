"""Helix's delay check (change 8: a named person acknowledges within 10 minutes).

Cloud Scheduler calls POST /check every minute. The check reads Helix's ops
view and writes one ERROR log line for each shipment whose latest status is
DELAYED or CUSTOMS_HOLD. A log-based metric counts those lines, and an alert
emails the person on call, then the escalation person if it isn't fixed in
10 minutes (v2/platform/delaycheck.tf, runbook in v2/runbooks/).
"""

import json
import os

from flask import Flask, jsonify

PROJECT_ID = os.environ.get("PROJECT_ID", "")
SHIPPER = os.environ.get("SHIPPER", "SHP07")
LOCATION = os.environ.get("BQ_LOCATION", "europe-west3")
PROBLEMS = ("DELAYED", "CUSTOMS_HOLD")

app = Flask(__name__)
_client = None


def delayed_shipments():
    """The shipper's shipments whose latest event is a problem, oldest first."""
    global _client
    from google.cloud import bigquery

    if _client is None:
        _client = bigquery.Client(project=PROJECT_ID)
    query = f"""
        SELECT shipment_id, event_type, CAST(event_time AS STRING) AS event_time,
               location, carrier, delay_hours
        FROM `{PROJECT_ID}.v2_{SHIPPER.lower()}.live_status`
        WHERE event_type IN UNNEST(@problems)
        ORDER BY event_time
    """
    config = bigquery.QueryJobConfig(
        query_parameters=[bigquery.ArrayQueryParameter("problems", "STRING", list(PROBLEMS))],
        # Labels: the v2 budgets count this query (v2/platform/budget.tf).
        labels={"platform": "v2", "shipper": SHIPPER.lower(), "job": "delay-check"},
    )
    return [dict(row) for row in _client.query(query, job_config=config, location=LOCATION).result()]


def log(severity, message, **fields):
    """One structured log line. Cloud Run turns it into a log entry with this severity."""
    print(json.dumps({"severity": severity, "message": message, "check": "delay-check",
                      "shipper_id": SHIPPER, **fields}), flush=True)


@app.post("/check")
def check():
    rows = delayed_shipments()
    for row in rows:
        log("ERROR",
            f"{SHIPPER} shipment {row['shipment_id']} is {row['event_type']} at {row['location']}"
            f" (carrier {row['carrier']}, {row['delay_hours']} h, since {row['event_time']})",
            delayed_shipment=row["shipment_id"], event_type=row["event_type"],
            delay_hours=row["delay_hours"])
    log("INFO", f"delay check: {len(rows)} delayed", delayed=len(rows))
    return jsonify(shipper_id=SHIPPER, delayed=[row["shipment_id"] for row in rows])
