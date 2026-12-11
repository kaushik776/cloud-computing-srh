# Cost estimate

Launch customer: **Helix Pharma (SHP07)** (budget **$200 per month**, raised from $60 on 11 Dec 2026). Targets: 99% on time on every lane, 60-second freshness. Lanes: ICN-FRA, SIN-LHR, HKG-LAX, all AIR, so their events arrive through the App Engine webhook and Pub/Sub, not Kafka.

My billing account is in euros; I treat €1 ≈ $1, as the workshop suggests. The budget "Freight platform" was €60 until 11 Dec 2026, then €200.

## What you've spent so far

From **Billing → Reports**: project `cc-kaushik-515115`, 16 Nov to 9 Dec 2026, grouped by **Service**, all savings (promotional credits, spending-based discounts) switched off.

| Service | Spent so far | What it was |
|---|---|---|
| Compute Engine | €1.92 | The GKE node (1 × e2-standard-4) when the cluster was awake, Dataflow and Dataproc worker disks |
| Kubernetes Engine | €14.59 | Management fee for the zonal cluster `freight`, about €2.19 a day **even with 0 nodes** |
| Dataflow | €0.38 | Streaming job `freight-live` and the Kappa replay |
| Dataproc | not listed | One ~3-minute batch job (~$0.03 in session 8); not in this account's report |
| BigQuery | €0.00 | Dataset `freight`: inside the free tier (storage < 10 GB, queries < 1 TB) |
| Cloud Storage | €0.01 | Raw bucket (1,902 archive files), Dataproc staging bucket |
| Pub/Sub | €0.00 | Topic `air-events` and 3 subscriptions: inside the free tier |
| App Engine | not listed | Webhook `POST /events`: inside the free tier |
| Networking | €1.52 | Cluster networking and traffic between Dataflow and Kafka |
| Cloud Monitoring | €0.10 | Metrics ingestion |
| **Total** | **€18.51** | |

**Why the report starts on 2 December:** Reports for this billing account (`0191F3-…`) shows no spend before 2 Dec, although I ran GKE and Kafka from 23 Nov. The project was most likely billed to a different billing account before then, which I can't read. So €18.51 covers **2-9 Dec only**; the real total since 16 Nov is higher.

**Forecast:** Billing Reports forecasts **€62.62** without credits by 31 Dec, **over the old €60 budget**, about a third of the new €200 budget, with everything switched off between sessions. The reason is the GKE fee: about €2.19 every day, nodes or not. With credits counted, my bill is €0: the free trial pays it. The GKE free tier also covers the fee for one zonal cluster, but the budget excludes all credits, so it still counts it.

**Budget alert:** the email "100% of budget expected to be reached" (forecasted spend, €60) arrived on 9 Dec 2026, the same day I created the budget. No extra charge: the free-trial credits still pay the bill, but at the current rate the platform costs more than Helix Pharma's budget even while switched off.

## What it would cost for a month in production

The workshops switch everything off after each session; Helix Pharma's platform has to run every hour of a 30-day month (730 hours). GKE fee: measured (€2.19 a day). Dataflow: measured in session 8 (the replay cost ~$0.06 for ~17 worker-minutes ≈ $0.21 per worker-hour). Everything else: list prices for europe-west3.

| Part of your platform | What runs | Per month |
|---|---|---|
| GKE control plane | Zonal cluster `freight`, $0.10/hour | ~€66 at list price (€0 if the GKE free tier for one zonal cluster applies) |
| Kafka on GKE | 1 × e2-standard-4 node all month + 3 broker disks | ~€115 |
| Speed layer: Dataflow streaming job | 1 worker (2 vCPU) all month, Pub/Sub → BigQuery, 3-5 s behind | ~€155 (more with Streaming Engine) |
| Networking | Cluster networking, Dataflow ↔ Kafka traffic | ~€5 (€1.52 measured over 8 mostly idle days) |
| Ingest: App Engine webhook + Pub/Sub | Standard instance, small air-event volume | ~€0-5 (mostly free tier) |
| BigQuery + Cloud Storage | < 10 GB storage, < 1 TB queries, archive | ~€0-2 |
| Monitoring alert, dashboard, budget | Session 10 | ~€0-1 |
| **Total as built** (GKE + Kafka + Dataflow) | | **~€340** |
| **Helix only** (no GKE, Kafka, Dataflow kept) | | **~€165** |
| **Helix lean** (no GKE, no Dataflow: Pub/Sub BigQuery subscription + view) | | **~€5-10** |

## Against the budget

Helix's budget was raised from $60 to **$200 per month** on 11 Dec 2026 (`project/shippers.md`). Where a section above says €60, that was the budget I measured against at the time.

- **As built, still over: ~€340 a month against $200, about 1.7 times the budget.** Switched off between sessions, the December forecast (€62.62) is about a third of it.
- **Helix only, keeping Dataflow (~€165), is now under the budget**, with about €35 to spare. The 60-second speed layer is affordable; what pushes the platform over is GKE and Kafka (~€180), which Helix doesn't use.
- **The most expensive parts:**
  - **Dataflow** (~€155): it's there for the 60-second freshness target; a streaming job must run every hour to keep the ops view 3-5 seconds behind.
  - **GKE and Kafka** (~€180 together): Helix doesn't need them, because its lanes are AIR and air events come through Pub/Sub. Kafka serves the ocean shippers.
- **What I'd change first:**
  1. **Delete the GKE cluster for Helix**, rather than scaling it to 0. Even empty, it costs €2.19 a day (79% of my real spend so far).
  2. **Keep Dataflow for Helix.** At $200 it fits, and one pipeline gives deduplication, windows and the raw archive together (ADR 003).
  3. **Keep the lean option as the fallback:** the Pub/Sub BigQuery subscription that already exists (`air-events-to-bigquery` → `freight.air_events_raw`, 38-125 ms ingest), plus a view that parses the JSON, removes duplicates (`ROW_NUMBER()` over `event_id`) and computes on time per lane: ~€5-10 a month, still well inside 60 seconds. I'd switch to it if the budget were cut again.
- **What Helix would lose with the lean option:** Beam's windowing and the per-event archive in Cloud Storage. A Pub/Sub Cloud Storage subscription can replace the archive cheaply, and its batching also eases the small-files problem (1,902 files today).
