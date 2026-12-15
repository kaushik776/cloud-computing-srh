# ADR 003: One dataset and one archive folder per shipper

## Status
Proposed

Date: 2026-12-13

## Context
Launch customer: Helix Pharma (`SHP07`). The platform grows from 1 shipper to 25, for an average of $100 per shipper a month. The [evolution brief](../redesign/impact.md) adds two rules: no shipper may ever see another's data, and a shipper that leaves must have all its data deleted within 30 days.

Today every shipper's events sit in one table, `live_events`, and in one archive folder. A single wrong query could show one shipper another's shipments, and nothing in the archive can be deleted per shipper.

## Options considered
1. **One shared table with a rule per row:** BigQuery shows each shipper only the rows with its `shipper_id`. One table to look after, but one wrong rule exposes everybody. The rule also doesn't reduce what a query reads: every refresh would read all 25 shippers' rows, about $11,000 a month for the ops views instead of $441, unless every query also filters by shipper.
2. **One dataset and one archive folder per shipper:** access is given on the whole dataset, so a query can't reach another shipper by mistake. Pub/Sub, Dataflow and the webhook stay shared.
3. **One Google Cloud project per shipper, each with its own pipeline:** the strongest separation, but 25 Dataflow jobs cost $3,772 a month, more than the whole $2,500 budget.

## Decision
We chose **one dataset and one archive folder per shipper, with a shared pipeline**, because access and deletion then work on a whole dataset or folder instead of on rows, and sharing the pipeline keeps the cost at $36.05 per shipper.

The webhook tags every event with its shipper. Dataflow uses the tag to pick the dataset; an event with an unknown shipper goes to the dead letters, never to a guess.

## Consequences
- **Cost:** $901.28 a month for 25 shippers against $2,500; the 26th adds $23.55. The datasets themselves cost nothing extra. A folder per shipper needs its own Pub/Sub subscription, which adds $57 a month compared with one shared folder.
- **Freshness:** unchanged, because the pipeline is the same. Helix keeps its 60 seconds.
- **Adding a shipper:** one new entry in Terraform, through a pull request. No redesign and no downtime.
- **Deleting a shipper:** delete its dataset and its folder. Google keeps deleted data recoverable for up to 14 days, so we start by day 14 to finish within 30. Helix's locked audit archive is the exception: 7 years.
- **Complexity:** a change to a table must reach 25 datasets, so it's only done through Terraform. A test sends events for two shippers and checks that neither can read the other's.
- **What gets harder:** the market benchmark has to read across datasets. One job gets that access, and it only publishes averages for lanes with 5 or more shippers.
