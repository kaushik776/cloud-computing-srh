# v1 and v2, compared

v1 is the platform as built for Helix Pharma in sessions 1 to 10, run end to end on 11 Dec 2026. v2 is the redesign for 25 shippers ([v2.md](../architecture/v2.md)), built in [v2/](../../v2/) and tested from 15 to 17 Dec 2026. Both run in the same project; every v2 resource has v2 in its name. Every number below was measured on 15 Dec 2026 unless it gives another date.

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
| The webhook breaks (drill, 16 Dec) | Never tested | Email "carrier intake is failing" 8 min after the break; fixed by Terraform in 1 minute | 3 |
| Dataflow's zone fails (16 Dec) | One zone, never tested | Restarted in europe-west3-b: writing resumed after 3 min 24 s; 1,440 of 1,440 events, 0 duplicates; the webhook accepted every event meanwhile | 3 |
| 10 times the events (load test, 17 Dec) | Not measured | 100,000 events: Pub/Sub took 4,200 a second, one Dataflow worker about 600 a second after a 10-minute warm-up; 0 lost, 0 duplicates | 3 |
| Up to 3 Dataflow workers (load test 2, 17 Dec) | Not possible | Grew from 1 to 3 workers by itself, best rate about 800 a second, but writing paused 3.5 minutes while work moved to the new workers: 18 min 43 s to catch up against 16 min 45 s with 1. Kept at 1 worker | 3 |
| The region fails (drill, 17 Dec) | Never tested; App Engine can't move | Staging built from nothing in Belgium and 16 Dec replayed from the archive: all 5,777 events back, 0 duplicates, about 8 minutes after `terraform apply` started. Found one bug (views created before their tables), fixed | 3 (ADR 004) |
| Terraform starts Dataflow (17 Dec, staging) | Started by hand | A Flex Template job started by `terraform apply`; a test event reached BigQuery 2 minutes after it was sent | 4 |
| Tests on every push (17 Dec) | v1 tests only | GitHub Actions also runs the v2 pipeline, webhook and delay check tests: 17 tests, green | 4 |
| A new shipper (16 Dec) | Code changes in the pipeline and the table | One line in Terraform: 11 resources; its first event in its own archive folder 4 minutes later | 1 |
| A shipper leaves (16 and 17 Dec) | Its rows sit in the shared table | One line: dataset and access gone at once, archive folder empty the next day; an event for it goes to the dead letters | 1 |
| Market benchmark (16 Dec) | None | 9 of 10 ocean lanes shown, the 10th had fewer than 5 shippers (from 17 Dec a lane also needs 20 shipments; still 9 shown); no air lane, as air has 4 shippers; Helix's reader gets its own view (27 rows) and Access Denied on the market table and on SHP01's view | 6 |
| Budget alert (drill, 15 Dec) | Email only, never tested | A 1 euro drill budget: email 11 minutes after it was created | 2 |
| A Helix shipment is delayed (drill 2, 17 Dec) | Email about late data after 9 min 40 s, in spam | Log-based alert instead of metric-based: found 58 s after it was sent, email after about 1 minute, acknowledged after about 2 (first drill, 15 Dec: email after 6 min 42 s) | Helix 8 |
| On time per lane (simulation, 17 Dec) | 4 shipments, too few to tell | 900 Helix shipments in staging, a known number late: v2 reported 99.0%, 99.3% and 98.0% per lane, exactly as injected, 0 duplicates. The carrier report groups by carrier, not lane, so a per-lane view is needed | Helix |
| The delay check stops (drill, 16 Dec) | Nothing would notice | Email about 10 minutes after the check was paused | Helix 8 |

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
| Total | $360.78 as built: $150.88 for Helix's part, $209.90 for Kafka on GKE | $904.46 |
| Per shipper | $360.78 | $36.18, against a budget of $100 |
| Ops view at 25 shippers, after one month of data | $2,297, and growing | $440.67, flat |

Google's list prices for Frankfurt, times 730 hours; details in [cost-estimate.md](../cost-estimate.md).

## Built differently from the design, or not built

- The webhook runs 0 instances when idle; the design keeps 1 running ($59.92 a month) so carriers never wait for a start. Set webhook_min_instances to 1.
- PagerDuty and GitHub Team aren't bought. Google's email alerts stand in, so the escalation is time-based: it fires after 10 minutes even if someone acknowledged.
- Helix's audit retention isn't locked, because a lock can never be undone; it is locked in production after staging (migration plan, phase 6).
- Staging and production share one project; they are kept apart by their names (v2stg, v2) and Terraform workspaces.
- Terraform starts the Dataflow job in staging; production still starts it with run-on-dataflow.sh until its image is built there.
- The drill's two events were written straight into BigQuery, marked schema_version drill, because Dataflow was drained by then.
- The API comes later, in month 4. The market benchmark is built.
- Dataflow stays at 1 worker: more workers were tested and weren't faster at catching up.
- Kafka and GKE still exist; they are deleted after the board.

## Time

Steps 1 to 6 took about 2 h 25 min, 17:05 to about 19:30 UTC on 15 Dec, against a plan of 11 h 45 min. The code was written with AI help and tested locally before each deployment, so most steps worked the first time; the waiting was cloud services, not bugs.
