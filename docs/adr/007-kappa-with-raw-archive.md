# ADR 007: Kappa with the raw archive, instead of Lambda

## Status
Accepted

Date: 2026-12-15

## Context
Launch customer: Helix Pharma (`SHP07`), all air. Targets: 60-second freshness, 99% on time per lane, $200 a month. [ADR 001](001-processing-pattern.md) chose Lambda: a live path plus a separate batch path.

In session 8 I built one table, carrier reliability per day, both ways ([lambda-vs-kappa.md](../lambda-vs-kappa.md)). The two tables didn't match. The Spark batch job put the partner feed's 87 arrivals under no carrier, and the Dataflow replay dropped those 809 schema v2 messages completely, because the two paths read the same data with different rules.

## Options considered
1. **Lambda, as in ADR 001:** a scheduled Spark job rebuilds reports from the archive. Faster and cheaper per rebuild (about 8 minutes, $0.03), but a second set of parsing rules to keep in step with the live pipeline.
2. **Pure Kappa, replaying the message bus:** one pipeline and one set of rules, but it only goes back as far as the bus keeps events: 30 days in Kafka, a week by default in Pub/Sub.
3. **Kappa with the raw archive:** one pipeline and one set of rules; rebuilds replay the raw archive through the same code, so there is no limit on how far back.

## Decision
We chose **Kappa with the raw archive**, because there is one set of rules and the archive replays everything. A fix in `parse_event` fixes the ops view and every rebuild at once.

## Consequences
- **Cost:** about $0.06 per rebuild on my session 8 data, against $0.03 for batch. Both are cents within $200 a month.
- **Freshness:** the ops view is unchanged at 0-1 s. A rebuild took about 22 minutes, mostly fixed start-up, which is fine for a report that can be hours old.
- **Complexity:** no cluster to size, start and delete. The Spark job stays in the repo for a one-off backfill, but it doesn't run every day.
- **What gets harder:** the parser must read schema v2 before Helix's numbers can be trusted, and the archive must be laid out by date, so rebuilding one day doesn't read all 1,902 small files.
- **Later:** the redesign removes Kafka ([ADR 005](005-remove-kafka.md)), which this choice allows, because replay no longer depends on the bus.
