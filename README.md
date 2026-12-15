# Freight platform for Helix Pharma (SHP07)

My platform for the course Cloud Computing and Data Architectures at SRH Hamburg, winter 2026, on Google Cloud: project `cc-kaushik-515115`, region `europe-west3` (Frankfurt). The course material is in [sham100768/cloud-computing-srh](https://github.com/sham100768/cloud-computing-srh).

## What it does for Helix

Helix Pharma ships temperature-controlled medicines by air on three lanes: ICN-FRA, SIN-LHR and HKG-LAX. Airlines send flight events to a webhook. The platform shows each shipment's latest status within seconds, keeps a raw copy of every event, and measures on-time performance per lane and carrier.

| Target | Result in the 11 Dec 2026 run |
|---|---|
| Ops view at most 60 seconds behind | 0-1 s |
| 99% on time on every lane | 0 late of 4 shipments on its lanes: too few to prove 99%. See [metrics](docs/metrics.md) |
| $200 a month | $150.88 for Helix's part; $360.78 for everything as built. See [cost estimate](docs/cost-estimate.md) |

## Architecture

```mermaid
flowchart LR
  airlines["<b>Airlines</b><br/>air events"] --> webhook["<b>Webhook</b><br/>App Engine<br/>$0"]
  webhook --> pubsub["<b>Pub/Sub</b><br/>air-events<br/>$0"]
  pubsub --> dataflow["<b>Dataflow</b><br/>parse, drop duplicates<br/>1 worker · $150.88"]
  dataflow --> bigquery["<b>BigQuery</b><br/>live_events<br/>$0"]
  bigquery --> ops["<b>Ops view</b><br/>live_status"]
  dataflow -->|"before parsing"| archive["<b>Raw archive</b><br/>Cloud Storage<br/>by traffic"]
  ocean["<b>Ocean carriers</b><br/>ocean events"] -.-> kafka["<b>Kafka on GKE</b><br/>3 brokers<br/>$209.90"]
  kafka -.-> dataflow

  classDef main fill:#ffffff,stroke:#7c3aed,stroke-width:2px,color:#1c2530
  classDef side fill:#ffffff,stroke:#7c3aed,color:#1c2530,stroke-dasharray:5 4
  class airlines,webhook,pubsub,dataflow,bigquery,ops,archive main
  class ocean,kafka side
```

Solid: Helix's path. Dashed: the ocean path, for shippers with sea freight; Helix doesn't use it. Costs are per month, running every hour.

- **As built:** [architecture v1](docs/architecture/v1.md) and the [decisions (ADRs)](docs/adr/).
- **Redesign for 25 shippers:** [architecture v2](docs/architecture/v2.md), [impact](docs/redesign/impact.md) and [migration plan](docs/redesign/migration-plan.md).

## Deploy from scratch

In Cloud Shell, from `~/cloud-computing-srh`. In each Terraform folder, first copy `terraform.tfvars.example` to `terraform.tfvars` and fill it in (it's gitignored), then run `terraform init` and `terraform apply`.

| Step | Folder in `sessions/` | What to run | What it creates |
|---|---|---|---|
| 0 | none | `gcloud config set project cc-kaushik-515115`, then `gcloud app create --region=europe-west3` | The App Engine app, once per project |
| 1 | `01-cloud-architecture-and-gcp-fundamentals/starter` | Terraform | The raw bucket |
| 2 | `02-storing-data-in-the-cloud/starter` | Terraform, then `./load.sh` | BigQuery `freight` with rates, bookings and schedules |
| 3 | `04-docker-and-kubernetes-on-gke/starter` | Terraform; push the generator image; `kubectl apply -f k8s/generator.yaml` | The GKE cluster, Artifact Registry and the generator |
| 4 | `05-kafka-on-gke/starter` | `./install-strimzi.sh`, then `kubectl apply` for `kafka/kafka-cluster.yaml`, the topic, the client and `kafka/producer.yaml` | Kafka, `ocean-events` and the ocean producer |
| 5 | `06-pub-sub-and-app-engine/starter` | Terraform, then `gcloud app deploy` in `app/` | Pub/Sub `air-events`, its subscriptions and the webhook |
| 6 | `07-dataflow/starter` | `kafka/open-kafka-to-vpc.sh`, Terraform, then `./run-on-dataflow.sh` in `pipeline/` with its virtual environment | Dataflow `freight-live`, `live_events`, `live_status` and the archive |
| 7 | `10-production-readiness-and-project-lab/starter` | Terraform | The alert, the dashboard and the budget |

Spark on Dataproc (session 8) is created for a backfill and deleted afterwards; it isn't part of the running platform.

## Switch it off

The Dataflow job bills every hour it runs. Drain it, which finishes the work in flight and then stops, and scale the cluster to zero nodes:

```bash
JOB=$(gcloud dataflow jobs list --region europe-west3 --status=active --format='value(id)' --limit=1)
gcloud dataflow jobs drain $JOB --region europe-west3
cd ~/cloud-computing-srh/sessions/04-docker-and-kubernetes-on-gke/starter
terraform apply -var node_count=0
gcloud dataflow jobs list --region europe-west3 --status=active
gcloud compute instances list
```

The last two commands should list nothing. Still billed while off: the GKE management fee (about €2.19 a day), Kafka's disks and what's stored. App Engine, Pub/Sub and BigQuery charge only for what they handle. I never run `terraform destroy`: it would delete Kafka's log and the BigQuery history, and an App Engine app can't be created again in another region.

## Not in Terraform, and why

- **The App Engine app** (`gcloud app create`): created once by hand, as in session 6. Its region can never change.
- **Kubernetes objects:** the generator, Kafka and the producer are YAML files in the repo, applied with `kubectl`. In code, but not in Terraform.
- **The generator image:** built and pushed to Artifact Registry from the command line.
- **`terraform.tfvars`:** holds the alert email and the billing account, so it stays out of the repo.
- **GitHub Actions:** switched on by hand in the fork.
- **Terraform state:** a local file in Cloud Shell. The redesign moves it to a bucket.

## How I'd hear that the platform has stopped being fresh

A Cloud Monitoring alert, **"Air events are waiting too long"** (Terraform in `sessions/10-production-readiness-and-project-lab/starter`), emails me when the oldest unread air event in the `air-events-dataflow` subscription is older than **1 minute** for at least a minute. Helix's target is 60 seconds and 1 minute is the shortest Pub/Sub reports, so the alert fires *at* the target, never before it. A dashboard, "Freight platform", shows the backlog, the age of the oldest event against the alert line, and Dataflow's system lag.

**Drill (9 Dec 2026, threshold 3 minutes):** test event published 17:42:28; threshold crossed 17:45:28; incident opened and email sent 17:52, **about 9 min 40 s after the event, 6 min 42 s after the threshold was crossed** (metric delay + 60 s duration + evaluation). With the real 1-minute threshold I'd hear about a stale ops view about 7-8 minutes after it starts. The first email went to spam: the sender is now marked "not spam"; in production I'd add a second channel.

A budget, "Freight platform" (€200 ≈ $200/month since 11 Dec 2026, €60 before; credits excluded), emails at 50% and 90%, and when spend is forecast to pass 100%. Billing Reports forecasts €62.62 for December (over the old €60, about a third of the new €200), mostly the GKE management fee (€2.19/day even with 0 nodes). Cost estimate: [docs/cost-estimate.md](docs/cost-estimate.md).

## CI

`.github/workflows/ci.yml` runs on every push and pull request: `terraform fmt -check`, `terraform validate` in every Terraform folder, the event generator's tests and the session 7 pipeline tests (13). Its first catch was my own session 1 stretch code (unformatted, fixed before CI went in). PR #1 went red on a badly formatted line, then green after `terraform fmt`, and was merged.
