# Runbook: a Helix shipment is delayed

The alert "Helix shipment delayed" means the delay check (every minute) found
a Helix shipment whose latest status is DELAYED or CUSTOMS_HOLD. Helix's
contract says a named person acknowledges this within 10 minutes.

## 1. Acknowledge, within 10 minutes

Open the incident from the email, or Monitoring, Alerting, Incidents, and
click Acknowledge. That records who took it and when.

If the delay is still open 10 minutes after the alert, a second alert,
"Helix delay not fixed after 10 minutes", goes to the escalation person.

## 2. Find the shipment

Logs Explorer, with this query, shows one line per delayed shipment:

    resource.labels.service_name="v2-delay-check" AND severity=ERROR

Or in Cloud Shell:

    bq query --use_legacy_sql=false "SELECT * FROM v2_shp07.live_status WHERE event_type IN ('DELAYED', 'CUSTOMS_HOLD')"

## 3. Act

Call the carrier named in the line, then tell Helix's operations contact
the shipment, where it is, the carrier and the expected delay in hours.
For a medicine shipment, ask Helix whether the goods need checking.

## 4. Close

The alert closes by itself once no Helix shipment is delayed, that is when
the carrier sends the next event for it. Note in the incident what was done.

## Known limits

- The escalation is time-based: it fires if the delay is still open after
  10 minutes, even if someone acknowledged it. The paid on-call tool in the
  design (PagerDuty) escalates only when nobody acknowledged, and phones.
  Until it is bought, Google's email alerts stand in.
- If the check itself stops running, nothing alerts. Watch for the line
  "delay check: 0 delayed" every minute in the same logs.
