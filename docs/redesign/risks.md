# The riskiest step and the top 3 risks

Launch customer: Helix Pharma (SHP07). The full plan is in [migration-plan.md](migration-plan.md); the measurements in [comparison.md](comparison.md).

## The riskiest step: Helix's ops view switches to v2 (phase 5, week 4)

**Why this one:** every phase before it runs next to v1, and Helix sees nothing. Here Helix's screen changes source, from `live_events` to its own dataset and the latest status table. If the new data is wrong or late, Helix sees it at once, and the delay check, which reads the same view, could miss a late shipment.

**Before we switch:**
- For 3 days in a row, per hour, the same distinct `event_id`s for Helix in `live_events`, `v2_shp07.events` and the archive; every difference explained (phase 4).
- The switch tried in staging first, with the replayed archive (rehearsed on 17 Dec: 5,777 of 5,777 events, 0 duplicates).
- The old Dataflow job keeps running and keeps `live_events` current for one more week.

**How we know it worked, in the first hour:** Helix's screen shows the same open shipments as `live_events`, shipment by shipment, and the newest event is under 60 seconds old.

**Rollback:** point Helix's view back to `live_events`: one Terraform change, about 1 minute to apply (the webhook drill on 16 Dec was fixed by Terraform in 1 minute). Nothing is lost, because the old job never stopped writing. When: if any open shipment differs, or freshness is over 60 seconds for more than 5 minutes.

## Top 3 risks

| # | Risk | What we measured | What we do about it | Left over |
|---|---|---|---|---|
| 1 | **The on-call person answers too late.** Helix's promise: a person within 10 minutes | Drill, 15 Dec: email 6 min 42 s after the delay, acknowledged after about 10 min 40 s. Too late. Drill, 17 Dec, with a log-based alert instead of a metric-based one: email after about 1 minute, acknowledged after about 2 | Keep the log-based alert. Buy PagerDuty ($126 a month, 6 people): it calls the phone and goes to the next person on its own. 2 weeks in shadow first (phase 6) | Someone who isn't watching their email; PagerDuty's phone call covers that |
| 2 | **Dataflow restarts with a backlog.** Freshness is 60 seconds | Load tests, 17 Dec: 100,000 waiting events took 16 min 45 s with 1 worker; 3 workers were not faster (18 min 43 s). Zone failure, 16 Dec: writing resumed after 3 min 24 s | Pub/Sub keeps every event, so nothing is lost; an alert when writing stops; restart in another zone. Stay at 1 worker | After a restart, up to about 17 minutes over 60 seconds. At 99% on time, a month has about 7 hours to spare |
| 3 | **One shipper sees another's data.** Shippers may be competitors | Isolation test, 16 Dec: Helix's reader saw its own data and its own benchmark view, Access Denied on the market table and on SHP01's view | One dataset and one reader per shipper; the benchmark shows only lanes with 5+ shippers and 20+ shipments, no names (ADR 009); every access change goes through a pull request and staging | A mistake in a Terraform access rule. The isolation test should run in staging on every such change; today it is run by hand |

**Not in the top 3 any more:** losing the region. Rebuilt in Belgium on 17 Dec in about 8 minutes, with the archive replayed and nothing lost (ADR 004).
