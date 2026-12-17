# ADR 009: The market benchmark is on from launch, held back per lane by a rule

## Status
Accepted

Date: 2026-12-17

## Context
Launch customer: Helix Pharma (`SHP07`). The [evolution brief](../redesign/impact.md) asks for a market benchmark: each shipper's carriers on a lane against the market. The plan was the shipper's own carrier report now and the market average in month 5, because shippers may be competitors: on a lane with one or two others, an average gives their numbers away.

The market average was built and tested on 16 and 17 Dec 2026 (v2/platform/benchmark.tf). Every night at 02:30 UTC one job reads 30 days of events from all shippers into `v2_market.lane_benchmark`, which no shipper can read. Each shipper sees its own carriers next to the market only through a view in its own dataset. A lane gets a market average only with 5 or more shippers and 20 or more shipments; otherwise the view says so. In the test, Helix's reader saw its own view (27 rows) and got Access Denied on the market table and on another shipper's view.

## Options considered
1. **On from launch:** the benchmark runs every night from day 1, and the rule decides per lane, every night, when a lane is safe to show.
2. **Keep the plan:** remove the market average now and build it again in month 5.
3. **Built but switched off:** keep everything, pause the nightly job, and switch it on in month 5.

## Decision
We chose **on from launch**, because it fits this architecture best: the protection is in the rule, not in the calendar. Month 5 was only a guess at when lanes would have enough shippers; the rule checks exactly that, lane by lane, every night. Removing it would throw away tested work and mean building and testing it again in month 5. A paused job adds a second switch that protects nothing the rule doesn't, holds back lanes that are already safe, and can be forgotten, as our paused delay check showed on 16 Dec. The cost is small and inside the budget.

## Consequences
- **Cost:** $3.18 a month for 25 shippers (0.13% of the $2,500 budget): the nightly market table $1.59, each shipper reading its view once a day $1.59. See the [cost estimate](../cost-estimate.md).
- **Privacy:** no shipper names, only averages. With exactly 5 shippers, a shipper can take its own numbers out and see the average of the other 4, never one competitor alone.
- **At launch:** most lanes show "not enough shippers or shipments" until they fill; a lane appears the night after it passes the rule, with nothing for anyone to do.
- **Plan change:** requirement 6 moves from month 5 to now in [impact.md](../redesign/impact.md).
- **When we'd look again:** if a shipper complains it can be identified, raise the rule (for example to 7 shippers) with one change in benchmark.tf.
