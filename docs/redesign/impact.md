# Impact of the evolution brief

Launch customer: Helix Pharma (SHP07)

The design treats the company as real: paid plans for software, no free trials, and Google Cloud costed at list price. Budget: $100 per shipper, $2,500 a month for 25.

## Requirement by requirement

| Requirement | What it touches in today's platform | Keep, change, add or remove | Priority |
|---|---|---|---|
| 1. From one shipper to 25 | `live_events` and `live_status` hold all shippers in one table; the archive mixes all shippers in one folder; the pipeline drops the schema v2 feed | **Keep** one shared pipeline. **Change** to one BigQuery dataset and one archive folder per shipper. **Add** onboarding by one new entry in Terraform, a parser that turns every incoming format into one, and a delete job per shipper | **Now** |
| 2. Cost per shipper | GKE and Kafka ($209.90 a month), Dataflow ($150.88), the budget alert | **Remove** GKE and Kafka; ocean events use Pub/Sub, like air. **Add** a cost label per shipper. **Change** the budget alert to the new total | **Now** |
| 3. Staying up | GKE runs in one zone, and so does part of the Dataflow job; the archive is in one region; App Engine can't move to another region | **Change** the webhook to Cloud Run and the archive to two regions with 15-minute replication. **Add** an alert and a tested restart for Dataflow, and a tested rebuild in the second region | **Now** |
| 4. A bigger team | One project, Terraform state in Cloud Shell, CI that only checks | **Add** a staging project, remote Terraform state, deployment by pipeline after approval, and a runbook for each alert. **Change** GitHub to a paid plan | **Now** |
| 5. An API for shippers | Nothing today; it would read the per-shipper datasets | **Add** a Cloud Run API: sign-in per shipper, a request limit per shipper, small pages, and answers from a summary table instead of raw events | **Later:** month 4 |
| 6. A market benchmark | `carrier_reliability_batch` has on-time results, but no report | **Add** a daily report of each shipper's own carriers and the market average, only for lanes with 5 or more shippers and 20 or more shipments ([ADR 009](../adr/009-market-benchmark-from-launch.md)) | **Now** (was month 5) |
| Helix 1: every event and change kept 7 years, audited | The archive has no retention rule; `live_events` has no record of changes; nothing shows who changed a figure | **Keep** the raw archive as the source. **Add** a locked 7-year archive for Helix, a history table where rows are only added, the source event and code version on each reported figure, and audit logs | **Now** |
| Helix 2: a person answers within 10 minutes | One email alert to me, about late data, not late shipments; it took 9 min 40 s and went to spam | **Add** a check for delayed Helix shipments and a paid on-call tool that calls the next person after 10 minutes | **Now** |

## Recovery targets

| If we lose | Data lost at most (RPO) | Back within (RTO) | How |
|---|---|---|---|
| One zone | 0 | Minutes | Pub/Sub, BigQuery and Cloud Run cover several zones; Dataflow starts new workers in another zone, or we restart the job and refill from the archive |
| The region | 1 hour (15 minutes planned) | 1 hour | Rebuild with Terraform in the second region, then reload from the copied archive |

99.5% allows about 3 hours 39 minutes of downtime a month, so one region loss still fits. The 1 hour is a target until we rehearse it.

## Push back

**Deleting all of Helix's data within 30 days.** Helix's own audit rule needs 7 years of records, so both can't be true. For Helix I delete the ops view, dashboards and access within 30 days, and keep the locked audit archive until the 7 years end. This must be written in Helix's contract. The other 24 shippers get full deletion in 30 days.

## Not doing

- **A second region running all the time.** A copied archive and a rebuild plan meet the one-hour limit for much less.
- **Kafka for ocean events.** One way in is cheaper and has no servers for us to run.
- **Databricks.** It was an experiment on a free edition, and BigQuery covers what Helix needs.

## Where the requirements pull against each other

- **Deletion in 30 days against 7 years of history.** Decision: separate storage for Helix's audit records, with its own retention, as above.
- **Isolation against the benchmark.** Shippers may be competitors, and a lane with one or two gives them away. Decision: no shipper names, only averages, and only with 5 or more shippers and 20 or more shipments on the lane; on from launch, held back per lane by that rule (ADR 009).
- **Staying up against cost.** Decision: protect against losing a zone automatically, and against losing a region with a rebuild.

## What I assume

- Every Helix shipment is temperature-controlled, because events carry no temperature field.
- The person on call is in our team; Helix gives us a contact for each lane.
- Ocean carriers can send events to our webhook instead of Kafka.
- 25 shippers send about four times today's events, as the brief says.
