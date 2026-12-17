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

The workshops switch everything off after each session; Helix Pharma's platform has to run every hour of the month (730 hours). These are Google's list prices for Frankfurt (europe-west3) times the sizes in my code, so they replace my earlier estimates. Check: session 8 measured about $0.21 per worker-hour for Dataflow; the list price gives $0.207.

| Part of your platform | What runs | Per month |
|---|---|---|
| Dataflow | 1 × e2-standard-2 worker, 30 GB disk, IP address | $150.88 |
| Webhook, Pub/Sub, BigQuery | Inside Google Cloud's free monthly amounts | $0 |
| **Helix only** | | **$150.88** |
| GKE management fee | Zonal cluster `freight` | $73.00 |
| Kafka's machine | 1 × e2-standard-4 | $126.05 |
| Kafka's disks and IP address | 60 GB in total | $10.85 |
| **Total as built** | | **$360.78** |

Network, monitoring and the raw archive depend on traffic and aren't included. Together they were €1.63 on my bill for 2-9 Dec 2026.

## Against the budget

Helix's budget was raised from $60 to **$200 a month** on 11 Dec 2026 (`project/shippers.md`). Where a section above says €60, that was the budget at the time.

- **Helix only: $150.88, so $49.12 under budget.**
- **Everything as built: $360.78, so $160.78 over.** The reason is Kafka on GKE, $209.90 a month. Helix doesn't use it, because its lanes are all air.
- **Most expensive part Helix needs:** Dataflow. It keeps the ops view inside 60 seconds, so one worker has to run every hour.
- **What I'd change first:** delete the GKE cluster. Scaling it to 0 isn't enough, because the management fee stays: €2.19 a day on my bill.
- **If the budget were cut again:** stop Dataflow and use the Pub/Sub to BigQuery subscription that already exists, with a view that removes duplicates. Helix would lose Beam's windows and the raw archive that Dataflow writes.

## Cost at 25 shippers

For the [redesign](architecture/v2.md). Budget: half of Helix's $200, so an average of **$100 per shipper, $2,500 a month** for 25.

| Part | Shared or per shipper | Per month, all 25 | Per shipper |
|---|---|---|---|
| Dataflow: 1 worker, plus its charge per GB | Shared | $152.84 | $6.11 |
| PagerDuty Professional: 6 people × $21 | Shared | $126.00 | $5.04 |
| Webhook on Cloud Run: 1 vCPU, 0.5 GiB, always on | Shared | $59.92 | $2.40 |
| GitHub Team: 6 people × $4 | Shared | $24.00 | $0.96 |
| Staging: Dataflow for 40 test hours | Shared | $8.27 | $0.33 |
| Pub/Sub: into the topic and on to Dataflow | Shared | $3.82 | $0.15 |
| Ops view: one refresh a minute, day and night | Per shipper | $440.67 | $17.63 |
| Raw archive: two regions, after one year | Per shipper | $71.11 | $2.84 |
| BigQuery: writes, and storage after one year | Per shipper | $5.16 | $0.21 |
| Report on the shipper's own carriers, daily | Per shipper | $1.59 | $0.06 |
| Delay check, every minute | Helix only | $5.06 | $0.20 |
| Audit archive, after one year | Helix only | $2.84 | $0.11 |
| Market benchmark: the daily market table, and each shipper reading its view | Shared and per shipper | $3.18 | $0.13 |
| **Total** | | **$904.46** | **$36.18** |

- **Against the budget:** $1,595.54 a month under. It leaves room for the API, which isn't costed yet.
- **The 26th shipper adds $23.68 a month:** $17.63 for its ops view, $5.33 for the raw archive and $0.72 for the rest. The shared parts don't grow.
- **The benchmark costs $3.18:** the nightly market table reads the same columns over 30 days as the 25 carrier reports together ($1.59), and each shipper reading its own view once a day costs the same again.
- **What I had to change to get here:** today's `live_status` view reads every stored event on each refresh. With 25 shippers that would cost $2,297 a month after one month of data, and more every month. A small table with each shipment's latest status, plus today's events, stays at $440.67.
- **First cut if we go over:** refresh the other 24 shippers' screens every 5 minutes instead of every minute. That saves $338 a month, and Helix keeps its 60 seconds.

**What I assume:** four times today's events is 20 a second (the generators send 5 today), about 345 bytes each, and the same number for every shipper. One Dataflow worker is enough for that: in a load test on 17 Dec 2026 it handled about 600 events a second. Google's free amounts aren't deducted. Prices were read on 13 Dec 2026.
