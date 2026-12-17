# Change 6: the market benchmark. Each shipper sees how its own carriers do on
# each lane against the average of all shippers on that lane.
#
# Privacy (impact.md): no shipper names, only averages, and only for lanes with
# 5 or more shippers and 20 or more shipments: with fewer, one shipper's few
# shipments could be guessed, and the average means little. Unsafe lanes are
# never written to the market table at all.
# Shippers can't read the market table; they read a view in their own dataset
# that BigQuery authorises to read it (an authorised view).

locals {
  benchmark_min_shippers  = 5
  benchmark_min_shipments = 20

  benchmark_sql = <<-SQL
    BEGIN TRANSACTION;
    DELETE FROM `${var.project_id}.${var.env}_market.lane_benchmark` WHERE TRUE;
    INSERT INTO `${var.project_id}.${var.env}_market.lane_benchmark`
    WITH shipments AS (
      SELECT shipper_id, mode, origin, destination, shipment_id,
             LOGICAL_OR(event_type = 'DELAYED') AS delayed,
             MAX(IF(event_type = 'DELAYED', delay_hours, NULL)) AS delay_hours
      FROM (
        ${join("\n    UNION ALL\n", [for id in keys(var.shippers) : "SELECT shipper_id, mode, origin, destination, shipment_id, event_type, delay_hours FROM `${var.project_id}.${var.env}_${lower(id)}.events` WHERE event_time >= TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL 30 DAY)"])}
      )
      WHERE origin IS NOT NULL AND destination IS NOT NULL
      GROUP BY shipper_id, mode, origin, destination, shipment_id
    )
    SELECT mode, origin, destination,
           COUNT(DISTINCT shipper_id) AS shippers,
           COUNT(*) AS shipments,
           ROUND(100 * COUNTIF(delayed) / COUNT(*), 1) AS pct_delayed,
           ROUND(AVG(delay_hours), 1) AS avg_delay_hours,
           CURRENT_TIMESTAMP() AS built_at
    FROM shipments
    GROUP BY mode, origin, destination
    HAVING COUNT(DISTINCT shipper_id) >= ${local.benchmark_min_shippers}
       AND COUNT(*) >= ${local.benchmark_min_shipments};
    COMMIT TRANSACTION;
  SQL
}

# Shared by the platform, not by any shipper: no shipper label.
resource "google_bigquery_dataset" "market" {
  dataset_id    = "${var.env}_market"
  friendly_name = "Market benchmark (no shipper names)"
  location      = var.region
  labels        = local.labels
  depends_on    = [google_project_service.services]
}

resource "google_bigquery_table" "lane_benchmark" {
  dataset_id          = google_bigquery_dataset.market.dataset_id
  table_id            = "lane_benchmark"
  deletion_protection = false
  description         = "Per lane, last 30 days, only lanes with ${local.benchmark_min_shippers}+ shippers and ${local.benchmark_min_shipments}+ shipments; rebuilt daily by v2-nightly-benchmark"

  schema = jsonencode([
    { name = "mode", type = "STRING" },
    { name = "origin", type = "STRING" },
    { name = "destination", type = "STRING" },
    { name = "shippers", type = "INTEGER" },
    { name = "shipments", type = "INTEGER" },
    { name = "pct_delayed", type = "FLOAT" },
    { name = "avg_delay_hours", type = "FLOAT" },
    { name = "built_at", type = "TIMESTAMP" },
  ])

  labels = local.labels
}

# The nightly account rebuilds the market table too.
resource "google_bigquery_dataset_access" "market_nightly" {
  dataset_id    = google_bigquery_dataset.market.dataset_id
  role          = "WRITER"
  user_by_email = google_service_account.nightly.email
}

# What each shipper reads: its own carriers per lane, next to the market.
# A lane without 5 shippers and 20 shipments shows no market figure, only a note.
resource "google_bigquery_table" "benchmark" {
  for_each = var.shippers

  dataset_id          = google_bigquery_dataset.shipper[each.key].dataset_id
  table_id            = "benchmark"
  deletion_protection = false
  description         = "${each.value}'s carriers per lane against the market, last 30 days"

  view {
    use_legacy_sql = false
    query          = <<-SQL
      WITH own AS (
        SELECT mode, origin, destination, carrier, shipment_id,
               LOGICAL_OR(event_type = 'DELAYED') AS delayed
        FROM `${var.project_id}.${var.env}_${lower(each.key)}.events`
        WHERE event_time >= TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL 30 DAY)
          AND origin IS NOT NULL AND destination IS NOT NULL
        GROUP BY mode, origin, destination, carrier, shipment_id
      )
      SELECT o.mode, CONCAT(o.origin, '-', o.destination) AS lane, o.carrier,
             COUNT(*) AS my_shipments,
             ROUND(100 * COUNTIF(o.delayed) / COUNT(*), 1) AS my_pct_delayed,
             ANY_VALUE(m.pct_delayed) AS market_pct_delayed,
             IF(ANY_VALUE(m.pct_delayed) IS NULL, 'not enough shippers or shipments on this lane', 'market average') AS market
      FROM own AS o
      LEFT JOIN `${var.project_id}.${var.env}_market.lane_benchmark` AS m
        ON m.mode = o.mode AND m.origin = o.origin AND m.destination = o.destination
      GROUP BY o.mode, lane, o.carrier
      ORDER BY lane, o.carrier
    SQL
  }

  labels     = merge(local.labels, { shipper = lower(each.key) })
  depends_on = [google_bigquery_table.lane_benchmark, google_bigquery_table.events]
}

# The authorised view: each shipper's benchmark view may read the market table.
resource "google_bigquery_dataset_access" "benchmark_view" {
  for_each   = var.shippers
  dataset_id = google_bigquery_dataset.market.dataset_id

  view {
    project_id = var.project_id
    dataset_id = google_bigquery_dataset.shipper[each.key].dataset_id
    table_id   = google_bigquery_table.benchmark[each.key].table_id
  }
}

# Refreshed daily, after the nightly status rebuild.
resource "google_cloud_scheduler_job" "nightly_benchmark" {
  name      = "${var.env}-nightly-benchmark"
  region    = var.region
  schedule  = "30 2 * * *"
  time_zone = "Etc/UTC"

  http_target {
    http_method = "POST"
    uri         = "https://bigquery.googleapis.com/bigquery/v2/projects/${var.project_id}/jobs"
    headers     = { "Content-Type" = "application/json" }
    body = base64encode(jsonencode({
      jobReference  = { projectId = var.project_id, location = var.region }
      configuration = { labels = { platform = var.env, job = "benchmark" }, query = { query = local.benchmark_sql, useLegacySql = false } }
    }))

    oauth_token {
      service_account_email = google_service_account.nightly.email
      scope                 = "https://www.googleapis.com/auth/bigquery"
    }
  }

  depends_on = [google_bigquery_dataset_access.market_nightly, google_bigquery_table.lane_benchmark]
}
