# Runbook: a shipper leaves

The contract: all of a shipper's data is deleted within 30 days of leaving. Helix Pharma is the exception: its audit archive is kept for 7 years ([impact.md](../../docs/redesign/impact.md)), and its contract says so.

## Steps, as one pull request

1. In `v2/platform/variables.tf`, delete the shipper's line from `shippers` and add it to `departed_shippers` with today's date.
2. `terraform plan` should destroy 11 resources (its dataset with 4 tables and views, its reader with 2 permissions, its archive subscription, the nightly and Dataflow write permissions) and update 3 (the webhook's shipper list, the nightly job, the archive bucket's lifecycle rules).
3. Apply after a second person has approved.
4. If Dataflow runs, restart it with `v2/pipeline/run-on-dataflow.sh`: it takes the shipper list from Terraform.
5. Check: `bq show v2_shpNN` says Not found, and an event for the shipper goes to the dead letters as "unknown shipper".
6. The next day: `gcloud storage ls gs://<project>-v2-archive/SHPNN/` finds nothing.

## When each copy is gone

| Where | Deleted | Recoverable until |
|---|---|---|
| BigQuery dataset | At once | 7 days (time travel), then 7 more in Google's fail-safe |
| Archive folder | Within 1 day (lifecycle rule) | 7 days (soft delete) |
| Pub/Sub topic v2-events | After 7 days (message retention) | — |
| Subscription v2-events-debug | After 1 day | — |
| Dead letters | After 7 days | — |
| **All of it** | **At most 15 days** | **inside the 30** |

Logs keep no event contents: the webhook only logs a shipment ID when publishing fails, and logs are kept 30 days.

## Tested

16 Dec 2026, with SHP08: onboarded with one line at 12:33 UTC, its first event in its archive folder at 12:37 and in v2_shp08 during the zone drill; removed the same day.
