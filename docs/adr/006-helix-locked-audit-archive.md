# ADR 006: A locked 7-year audit archive for Helix

## Status
Proposed

Date: 2026-12-15

## Context
Launch customer: Helix Pharma (`SHP07`). Helix must keep every event and every change for 7 years, and show who changed what. The [evolution brief](../redesign/impact.md) also says any shipper that leaves must have its data deleted within 30 days. Both can't apply to the same data, and an auditor needs proof that nobody changed the records, including us.

## Options considered
1. **Keep Helix's normal archive folder for 7 years:** nothing new to build, but anyone with access could change or delete files, so it isn't proof. And it breaks the 30-day deletion if Helix leaves.
2. **A separate bucket for Helix with a retention lock for 7 years:** a Pub/Sub subscription copies Helix's events into their own bucket, and the lock stops anyone deleting or changing them.
3. **The same separate bucket with a retention policy but no lock:** protects against mistakes, but an admin could remove the policy, so it still isn't proof.

## Decision
We chose **a separate bucket with a retention lock**, because only a lock proves nobody changed the records. Helix's contract must say this data is kept for 7 years even if Helix leaves; everything else of Helix's is deleted within 30 days.

BigQuery keeps a history where rows are only added, and audit logs record who read or changed Helix's data.

## Consequences
- **Cost:** $2.84 a month after one year, about $5 after seven, because the archive grows.
- **Freshness:** none; the archive is not on the ops view's path.
- **Complexity:** the lock can never be undone. We test it in staging first, and lock production only after 2 weeks with the right settings (migration phase 6).
- **What gets harder:** a wrong event can't be removed. A correction is a new event that points to the old one.
