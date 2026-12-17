# The ops view and the carrier report, per shipper (change 2: cost per shipper).
#
# v1's live_status view read every stored event on each refresh, so its cost
# grew with every day of history. v2 keeps each shipment's latest status in a
# small table, rebuilt every night, and the view adds only the last two days
# of events on top. A refresh reads the small table and two day-partitions.

locals {
  nightly_sql = join("\n", [for id in keys(var.shippers) : <<-SQL
    BEGIN TRANSACTION;
    DELETE FROM `${var.project_id}.${var.env}_${lower(id)}.latest_status` WHERE TRUE;
    INSERT INTO `${var.project_id}.${var.env}_${lower(id)}.latest_status`
    SELECT * EXCEPT (rn) FROM (
      SELECT *, ROW_NUMBER() OVER (PARTITION BY shipment_id ORDER BY event_time DESC) AS rn
      FROM `${var.project_id}.${var.env}_${lower(id)}.events`
    ) WHERE rn = 1;
    COMMIT TRANSACTION;
  SQL
  ])
}

# Each shipment's latest event, as of last night. Same columns as events.
resource "google_bigquery_table" "latest_status" {
  for_each = var.shippers

  dataset_id          = google_bigquery_dataset.shipper[each.key].dataset_id
  table_id            = "latest_status"
  deletion_protection = false
  description         = "Each shipment's latest event, rebuilt every night by v2-nightly-status"
  clustering          = ["shipment_id"]
  schema              = google_bigquery_table.events[each.key].schema

  labels = merge(local.labels, { shipper = lower(each.key) })
}

# What the ops screen reads: last night's table plus the last two days.
resource "google_bigquery_table" "live_status" {
  for_each = var.shippers

  dataset_id          = google_bigquery_dataset.shipper[each.key].dataset_id
  table_id            = "live_status"
  deletion_protection = false
  description         = "Where every shipment is now"

  view {
    use_legacy_sql = false
    query          = <<-SQL
      SELECT * EXCEPT (rn) FROM (
        SELECT *, ROW_NUMBER() OVER (PARTITION BY shipment_id ORDER BY event_time DESC) AS rn
        FROM (
          SELECT * FROM `${var.project_id}.${var.env}_${lower(each.key)}.latest_status`
          UNION ALL
          SELECT * FROM `${var.project_id}.${var.env}_${lower(each.key)}.events`
          WHERE event_time >= TIMESTAMP_SUB(TIMESTAMP_TRUNC(CURRENT_TIMESTAMP(), DAY), INTERVAL 1 DAY)
        )
      ) WHERE rn = 1
    SQL
  }

  labels     = merge(local.labels, { shipper = lower(each.key) })
  depends_on = [google_bigquery_table.latest_status, google_bigquery_table.events]
}

# The shipper's own carriers over the last 30 days: how many shipments each
# carried and how many of them were delayed. Only the shipper's own data.
resource "google_bigquery_table" "carrier_report" {
  for_each = var.shippers

  dataset_id          = google_bigquery_dataset.shipper[each.key].dataset_id
  table_id            = "carrier_report"
  deletion_protection = false
  description         = "${each.value}'s carriers, last 30 days"

  view {
    use_legacy_sql = false
    query          = <<-SQL
      SELECT
        carrier,
        COUNT(DISTINCT shipment_id) AS shipments,
        COUNT(DISTINCT IF(event_type = 'DELAYED', shipment_id, NULL)) AS delayed_shipments,
        ROUND(100 * SAFE_DIVIDE(COUNT(DISTINCT IF(event_type = 'DELAYED', shipment_id, NULL)),
                                COUNT(DISTINCT shipment_id)), 1) AS pct_delayed,
        ROUND(AVG(IF(event_type = 'DELAYED', delay_hours, NULL)), 1) AS avg_delay_hours
      FROM `${var.project_id}.${var.env}_${lower(each.key)}.events`
      WHERE event_time >= TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL 30 DAY)
      GROUP BY carrier
      ORDER BY shipments DESC
    SQL
  }

  labels = merge(local.labels, { shipper = lower(each.key) })
  # A view can only be created once the table it reads exists. Found when
  # staging was built from nothing on 17 Dec 2026: 6 of 7 reports failed.
  depends_on = [google_bigquery_table.events]
}

# The nightly rebuild runs as its own account.
resource "google_service_account" "nightly" {
  account_id   = "${var.env}-nightly"
  display_name = "${var.env}: rebuilds latest_status every night"
}

resource "google_bigquery_dataset_iam_member" "nightly_writes" {
  for_each = var.shippers

  dataset_id = google_bigquery_dataset.shipper[each.key].dataset_id
  role       = "roles/bigquery.dataEditor"
  member     = "serviceAccount:${google_service_account.nightly.email}"
}

resource "google_project_iam_member" "nightly_jobs" {
  project = var.project_id
  role    = "roles/bigquery.jobUser"
  member  = "serviceAccount:${google_service_account.nightly.email}"
}

# At 02:00 UTC, Cloud Scheduler asks BigQuery to run the rebuild.
resource "google_cloud_scheduler_job" "nightly_status" {
  name      = "${var.env}-nightly-status"
  region    = var.region
  schedule  = "0 2 * * *"
  time_zone = "Etc/UTC"

  http_target {
    http_method = "POST"
    uri         = "https://bigquery.googleapis.com/bigquery/v2/projects/${var.project_id}/jobs"
    headers     = { "Content-Type" = "application/json" }
    body = base64encode(jsonencode({
      jobReference  = { projectId = var.project_id, location = var.region }
      configuration = { labels = { platform = var.env, job = "nightly-status" }, query = { query = local.nightly_sql, useLegacySql = false } }
    }))

    oauth_token {
      service_account_email = google_service_account.nightly.email
      scope                 = "https://www.googleapis.com/auth/bigquery"
    }
  }

  depends_on = [
    google_project_service.services,
    google_bigquery_dataset_iam_member.nightly_writes,
    google_bigquery_table.latest_status,
  ]
}

# For the isolation test only: lets the person in var.tester act as Helix's
# reader, to show it can read v2_shp07 and nothing else.
resource "google_service_account_iam_member" "tester_is_helix_reader" {
  count = var.tester == null ? 0 : 1

  service_account_id = google_service_account.reader["SHP07"].name
  role               = "roles/iam.serviceAccountTokenCreator"
  member             = var.tester
}
