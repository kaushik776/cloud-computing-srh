# Migration plan

From today's platform ([v1](../architecture/v1.md)) to the redesign ([v2](../architecture/v2.md)), without losing data. Launch customer: Helix Pharma (SHP07).

Today only Helix is a paying customer, so only its data has to move while it keeps working. The other 24 shippers join straight onto v2, one Terraform entry each.

## Phases

| Phase | What changes | What keeps running meanwhile | How you know it worked | How you'd undo it |
|---|---|---|---|---|
| 1. Week 1 | Staging project, Terraform state in a bucket, deploys only through the pipeline | All of v1 | The pipeline's `terraform plan` shows no changes to production | Go back to the local state file, kept as a copy |
| 2. Week 2 | The Cloud Run webhook, next to App Engine, publishing to the same topic with a shipper tag. Airlines move one at a time | App Engine, for every airline not moved yet | Events per airline in Pub/Sub are the same as before the move | Give that airline the App Engine address again |
| 3. Week 2 | The new raw archive, one folder per shipper in two regions, written straight from Pub/Sub | Dataflow's old archive | For 7 days, the same `event_id`s land in both archives, hour by hour | Delete the new subscriptions; the old archive is complete |
| 4. Weeks 3-4 | A second Dataflow job with the new parser and dead letters, writing one dataset per shipper | The old job and `live_events`, which the ops view still reads | Per shipper and hour, the same number of distinct `event_id`s in the old table, the new dataset and the archive, for 3 days in a row. Only dead letters may differ, each one explained | Stop the new job |
| 5. Week 4 | **The riskiest step:** Helix's ops view reads the new dataset and the latest status table | The old job, for one more week | Helix's screen shows the same shipments as before, and its freshness stays under 60 seconds | Point the view back to `live_events` |
| 6. Weeks 4-6 | Helix's audit archive, delay check and PagerDuty, first in shadow: alerts reach only us for 2 weeks | Today's email alert | Every late Helix shipment in those 2 weeks raised an alert within 10 minutes | Switch PagerDuty off; the email alert still works |
| 7. Weeks 5-7 | Ocean carriers send to the webhook. Then GKE and Kafka are deleted | Kafka, until no new event has arrived there for 7 days | Kafka's offsets stop growing while ocean events keep reaching the new datasets | Before the cluster is deleted: point the carriers back to Kafka |

The riskiest step in detail, and the top 3 risks with what we measured: [risks.md](risks.md).

## The data

- **What moves, and how:** the old archive and `live_events` hold every shipper's events in one place. A one-off replay of the raw archive through the new parser fills each shipper's dataset and archive folder, the same way as my Kappa replay in session 8, which wrote 17,479 rows with 0 duplicates. That replay also showed that today's parser drops partner-feed (schema v2) events; the new parser reads them, so the new datasets get events that `live_events` never had. Events from before the archive existed are copied from `live_events`, split by `shipper_id`.
- **How you check nothing was lost:** for each shipper and each day, the number of distinct `event_id`s in the old table, the new dataset and the archive. They must agree, apart from dead letters and the schema v2 events the old table never had, and every difference must be explained before the next phase starts.
- **What you delete, and when:** the old job is stopped one week after phase 5. `live_events` and the old mixed archive are deleted 30 days after that, once every check has passed. Kafka's data is already in the archive, so the cluster can go after phase 7. A shipper that leaves during the migration is deleted from both paths, old and new, within its 30 days.

## Cost while you migrate

Two things run twice for a while:

- **A second Dataflow job,** for about 2 weeks in phases 4 and 5: $4.96 a day, so about $69.
- **GKE and Kafka, until phase 7:** $6.90 a day. That isn't new spending, because v1 runs them today; deleting them in week 7 saves $209.90 a month from then on.

The month with the most overlap costs about $430: v1's $360.78 plus the second Dataflow job. That is well under the $2,500 the redesign may cost each month.
