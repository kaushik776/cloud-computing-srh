# What v2 provides, and what it promises

The services each shipper pays for, from [v2.md](../docs/architecture/v2.md) and [impact.md](../docs/redesign/impact.md). A promise is only listed if something measures it.

| Service | Promise | Measured by |
|---|---|---|
| Carrier intake: the webhook for air and ocean events | Answers 99.5% of minutes over 30 days | Uptime check every minute from Europe, the USA and Asia; SLO "v2: carrier intake" |
| Ops view: each shipper's live_status | Readable 99.5% of minutes over 30 days | Helix's delay check reads it every minute; SLO "v2: ops view" |
| Freshness | Helix: an event is in the ops view within 60 seconds while Dataflow runs | Measured in v1 (docs/metrics.md); not yet measured in v2 |
| Carrier report | Each shipper's own carriers, last 30 days, always current | carrier_report view, refreshed with each read |
| Helix delay alert | A named person acknowledges within 10 minutes; escalation after 10 | Delay check every minute; drill on 15 Dec 2026 |
| Raw archive | At most 1 hour of events lost if Frankfurt fails (15 minutes planned) | Copied to Belgium with turbo replication |
| Helix audit archive | Kept 7 years, cannot be deleted | Retention policy on its bucket |
| Budget | $100 a shipper on average; an email at 50%, 90% and forecast 100% | Budgets "v2: all shippers" and "v2: Helix Pharma (SHP07)" |
| Market benchmark | Each shipper's carriers per lane against the average of all shippers on that lane; only lanes with 5 or more shippers, no names; refreshed daily | View benchmark in each shipper's dataset; job v2-nightly-benchmark |

99.5% allows about 3 hours 39 minutes of failure a month. An alert goes to the person on call when about 5 of the last 60 minutes failed.

The budgets count what carries the label platform=v2 (or shipper=shp07): Dataflow, the datasets, the archives and, since 16 Dec 2026, the BigQuery queries of the nightly rebuild and the delay check. Monitoring, logging and network carry no labels, so in this shared course project the budget sees most of the bill but not all of it. In production v2 runs in its own Google Cloud project ([v2.md](../docs/architecture/v2.md)), and the platform budget filters by that project, so it counts everything.

The Helix budget counts only Helix's own parts (its dataset, archive folder, audit archive and delay check). It warns if one shipper's own parts grow towards the per-shipper average.

## Not provided

- A second region running all the time: a lost region is rebuilt with Terraform, back within 1 hour.
- Data from other shippers. Each shipper sees only its own.
- Yet: the API.
