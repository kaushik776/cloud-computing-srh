# Freight Platform Architecture — Helix Pharma (SHP07)

**Targets:** 60-second freshness | 99% on-time reliability (air only) | $60/month budget

```mermaid
flowchart LR
  subgraph LIVE_PATH["LIVE Path (<= 60s freshness)"]
    A[Air Carrier Flight & Schedule Events<br/>LIVE] --> B[Cloud Pub/Sub<br/>LIVE]
    B --> C[Cloud Run Delay Evaluator<br/>LIVE]
    C --> D[Alerting / Ops Notification<br/>AQL & SKY Delay Alerts<br/>LIVE]
    C --> E[(BigQuery Operational Tables<br/>LIVE)]
  end

  subgraph BATCH_PATH["BATCH Path (Daily Schedule)"]
    F[Daily Bookings & Rates CSVs<br/>BATCH] --> G[Cloud Storage Raw Bucket<br/>BATCH]
    G --> H[Scheduled BigQuery Load<br/>BATCH]
    H --> E
  end

  E --> I[Helix Pharma SLA Dashboard<br/>LIVE / Near Real-Time]
  E --> J[Monthly Carrier Scorecard & Spend<br/>BATCH]