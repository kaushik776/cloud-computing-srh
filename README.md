# Cloud Computing and Data Architectures — SRH Hamburg, Winter 2026

Over five weeks you build a freight-analytics data platform on Google Cloud, layer by layer, then redesign it and defend it at an architecture board.

Sessions run 16:30–19:00 in seminar room 1.4.

## Start here
1. Read the [course overview](COURSE_OVERVIEW.md)
2. [Set up Google Cloud](setup/gcp.md)
3. [Set up Databricks Free Edition](setup/databricks.md)
4. Fork this repo in session 3: your fork holds your own project, and it's what you hand in.

## Schedule
| # | Date | Session |
|---|---|---|
| 01 | 2026-11-16 | [Cloud architecture and GCP fundamentals](sessions/01-cloud-architecture-and-gcp-fundamentals) |
| 02 | 2026-11-18 | [Storing data in the cloud](sessions/02-storing-data-in-the-cloud) |
| 03 | 2026-11-20 | [Batch, streams and architecture patterns](sessions/03-batch-streams-and-architecture-patterns) |
| 04 | 2026-11-23 | [Docker and Kubernetes on GKE](sessions/04-docker-and-kubernetes-on-gke) |
| 05 | 2026-11-25 | [Kafka on GKE](sessions/05-kafka-on-gke) |
| 06 | 2026-11-30 | [Pub/Sub and App Engine](sessions/06-pub-sub-and-app-engine) |
| 07 | 2026-12-02 | [Dataflow](sessions/07-dataflow) |
| 08 | 2026-12-03 | [Spark on Dataproc](sessions/08-spark-on-dataproc) |
| 09 | 2026-12-04 | [Databricks](sessions/09-databricks) |
| 10 | 2026-12-09 | [Production readiness and project lab](sessions/10-production-readiness-and-project-lab) |
| 11 | 2026-12-10 | [Evolution brief](sessions/11-evolution-brief) |
| 12 | 2026-12-11 | [Redesign lab](sessions/12-redesign-lab) |
| 13 | 2026-12-14 | [Architecture board: shippers 1-3](sessions/13-architecture-board-shippers-1-3) |
| 14 | 2026-12-16 | [Architecture board: shippers 4-6](sessions/14-architecture-board-shippers-4-6) |
| 15 | 2026-12-18 | [Architecture board: shipper 7, then recap and AI foundations](sessions/15-recap-and-ai-foundations) |

## Repo layout
- `setup/` — account setup guides
- `sessions/` — one folder per session: slides, workshop, starter code, notes
- `project/` — brief, report template, marking criteria
- `architecture/` — reference architecture
- `event-generator/` — the shipment event generator used from session 2

---

## My platform: Helix Pharma (SHP07)

Air events for Helix Pharma's three AIR lanes (ICN-FRA, SIN-LHR, HKG-LAX) arrive through the App Engine webhook into Pub/Sub; a Dataflow job writes them to BigQuery for the ops view. Targets: 99% on time per lane, 60-second freshness, $200 per month (raised from $60 on 11 Dec 2026).

### How I'd hear that the platform has stopped being fresh

A Cloud Monitoring alert, **"Air events are waiting too long"** (Terraform in `sessions/10-production-readiness-and-project-lab/starter`), emails me when the oldest unread air event in the `air-events-dataflow` subscription is older than **1 minute** for at least a minute. Helix's target is 60 seconds and 1 minute is the shortest Pub/Sub reports, so the alert fires *at* the target, never before it. A dashboard, "Freight platform", shows the backlog, the age of the oldest event against the alert line, and Dataflow's system lag.

**Drill (9 Dec 2026, threshold 3 minutes):** test event published 17:42:28; threshold crossed 17:45:28; incident opened and email sent 17:52, **about 9 min 40 s after the event, 6 min 42 s after the threshold was crossed** (metric delay + 60 s duration + evaluation). With the real 1-minute threshold I'd hear about a stale ops view about 7-8 minutes after it starts. The first email went to spam: the sender is now marked "not spam"; in production I'd add a second channel.

A budget, "Freight platform" (€200 ≈ $200/month since 11 Dec 2026, €60 before; credits excluded), emails at 50% and 90%, and when spend is forecast to pass 100%. Billing Reports forecasts €62.62 for December (over the old €60, about a third of the new €200), mostly the GKE management fee (€2.19/day even with 0 nodes). Cost estimate: [docs/cost-estimate.md](docs/cost-estimate.md).

### CI

`.github/workflows/ci.yml` runs on every push and pull request: `terraform fmt -check`, `terraform validate` in every Terraform folder, the event generator's tests and the session 7 pipeline tests (13). Its first catch was my own session 1 stretch code (unformatted, fixed before CI went in). PR #1 went red on a badly formatted line, then green after `terraform fmt`, and was merged.
