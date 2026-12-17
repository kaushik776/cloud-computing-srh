# ADR 004: Survive a region loss by rebuilding, not by running two regions

## Status
Proposed

Date: 2026-12-15

## Context
Launch customer: Helix Pharma (`SHP07`). The [evolution brief](../redesign/impact.md) promises the ops view 99.5% of every month, which allows about 3 hours 39 minutes of downtime. One zone going down must not take the platform down, and losing the whole region may cost at most 1 hour of data.

In v1 everything is in Frankfurt: GKE runs in one zone, App Engine can't move to another region, and the raw archive is in one region.

## Options considered
1. **A second copy of the platform running all the time in Belgium:** back within minutes, but it adds $210.80 a month and doubles everything to look after.
2. **Archive in two regions with fast copying, and rebuild when needed:** the raw archive is kept in Frankfurt and Belgium and new files reach Belgium within 15 minutes. If Frankfurt is lost, Terraform builds the platform in Belgium and refills it from the archive.
3. **Archive in two regions with Google's normal copying:** the same as option 2, but Google only promises the copy within 12 hours, so up to 12 hours of data could be lost.

## Decision
We chose **the archive in two regions with fast copying, and rebuilding when needed**, because it meets the 1-hour rule for under a dollar a month. Normal copying would break that rule, and a second running platform costs $210.80 a month to be back in minutes when about an hour already fits in 3 hours 39 minutes.

For one zone: Pub/Sub, BigQuery and Cloud Run already run across zones, and Dataflow starts its worker in another zone. If the job's own state was in the lost zone, we restart it and refill the gap from the archive.

## Consequences
- **Cost:** fast copying adds about $0.68 a month (17 GiB of new files at $0.04 per GiB), inside the $71.11 archive cost.
- **Data lost:** at most 15 minutes. The target is 1 hour.
- **Back within:** a target of 1 hour. Rehearsed on 17 Dec 2026: staging built from nothing in Belgium with Terraform, then a day of events replayed from the archive (v2/recovery/replay_archive.py): all 5,777 back, 0 duplicates, about 8 minutes after `terraform apply` started. We repeat it every three months (runbook: v2/runbooks/staging.md).
- **Freshness:** normal outside an outage. After a rebuild, the ops view comes back first for open shipments, from the last 30 days of the archive; older history follows.
- **What gets harder:** BigQuery's own data stays in Frankfurt. If that region is lost, the history is rebuilt from the archive, which takes longer than the ops view.
