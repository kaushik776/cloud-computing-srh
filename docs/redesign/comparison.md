# v1 and v2, compared

v1 is the platform as built for Helix Pharma in sessions 1 to 10, run end to end on 11 Dec 2026. v2 is the redesign for 25 shippers ([v2.md](../architecture/v2.md)), built in [v2/](../../v2/) and tested on 15 Dec 2026. Both run in the same project; every v2 resource has v2 in its name. Every number below was measured on 15 Dec 2026 unless it says otherwise.

## What was measured

| Test | v1 | v2 | Change |
|---|---|---|---|
| An SHP01 ocean event sent to the webhook | HTTP 400: "ocean events go to Kafka" | HTTP 202, tagged SHP01 | Kafka removed (ADR 005) |
| 100 schema v2 events, pipeline run locally | 0 rows, and no error | 94 kept, 6 resent copies dropped | Carrier schema change |
| 120 events on Dataflow, schema v1 and v2, 2 resent | Schema v2 dropped | 118 rows, as predicted; 51 of them schema v2 | Carrier schema change |
| Events the pipeline can't use | Dropped without a trace | Dead letters with the reason: "unknown event type: TELEPORTED", "missing fields: event_time, location" | 25 shippers |
| Where a shipper's rows are | One shared table, freight.live_events | One dataset per shipper, v2_shp01 to v2_shp07 | 1 (ADR 003) |
| Helix's reader account | Only through the shared table, which holds every shipper's rows | Reads v2_shp07 (19 rows); Access Denied on v2_shp01 and on freight.live_events | 1 (ADR 003) |
| Raw archive | One folder, one region, written by Dataflow | A folder per shipper in Frankfurt and Belgium, written by Pub/Sub; an event with no shipper is archived nowhere | 1 and 3 (ADR 004) |
| Deleting a Helix record | Anyone with access can | HTTP 403: retention policy, until 15 Dec 2033 | Helix 7 (ADR 006) |
| Ops view, each refresh | Reads every stored event | Reads last night's latest-status table and 2 days of events; same answer, 72 of 72 shipments | 2 |
| Carrier report | None | Per shipper, its own carriers only; SHP05: BLC 1 of 2 shipments delayed, 46 hours | 6 |
| Alert | Air events waiting over 1 minute; email 9 min 40 s after the test (9 Dec drill) | Delayed Helix shipment: email 6 min 42 s after the delay, acknowledged, escalated | Helix 8 |
| Terraform state | A local file in each session folder | One versioned bucket | 4 |

## The Helix delay drill, 15 Dec 2026 (UTC)

| Time | What happened | After the delay |
|---|---|---|
| 19:09:18 | A Helix shipment reported 12 hours late (carrier SKY, at FRA) | 0:00 |
| 19:10:06 | The delay check found it | 0:48 |
| 19:16 | Email to the person on call, with the runbook | 6:42 |
| about 19:20 | Acknowledged in the incident | about 10:40 |
| 19:24 | Escalation email: still delayed 10 minutes on | about 14:40 |
| 19:27:55 | The shipment arrived | 18:37 |
| 19:28:05 | Delay check: 0 delayed | 18:47 |
| 19:33 | Both incidents closed by themselves | about 23:40 |

Most of the 6 minutes before the email are Google's: the log-based metric and the alert each add a few minutes. The check itself finds a delay within a minute.

## Cost per month

| | v1 | v2 |
|---|---|---|
| Serves | Helix only | 25 shippers |
| Total | $360.78 as built: $150.88 for Helix's part, $209.90 for Kafka on GKE | $901.28 |
| Per shipper | $360.78 | $36.05, against a budget of $100 |
| Ops view at 25 shippers, after one month of data | $2,297, and growing | $440.67, flat |

Google's list prices for Frankfurt, times 730 hours; details in [cost-estimate.md](../cost-estimate.md).

## Built differently from the design, or not built

- The webhook runs 0 instances when idle; the design keeps 1 running ($59.92 a month) so carriers never wait for a start. Set webhook_min_instances to 1.
- PagerDuty and GitHub Team aren't bought. Google's email alerts stand in, so the escalation is time-based: it fires after 10 minutes even if someone acknowledged.
- Helix's audit retention isn't locked, because a lock can never be undone; it is locked in production after staging (migration plan, phase 6).
- One project and no staging environment yet.
- The archive is in two regions, but rebuilding in Belgium (ADR 004) wasn't tested.
- The Dataflow job is started by a script in the repo, not by Terraform.
- The drill's two events were written straight into BigQuery, marked schema_version drill, because Dataflow was drained by then.
- The API and the market benchmark come later.
- Kafka and GKE still exist; they are deleted after the board.

## Time

Steps 1 to 6 took about 2 h 25 min, 17:05 to about 19:30 UTC on 15 Dec, against a plan of 11 h 45 min. The code was written with AI help and tested locally before each deployment, so most steps worked the first time; the waiting was cloud services, not bugs.
