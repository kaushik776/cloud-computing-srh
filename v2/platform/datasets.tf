# One BigQuery dataset per shipper (ADR 003). Access is given on the whole
# dataset, so a query can't reach another shipper's data by mistake.
resource "google_bigquery_dataset" "shipper" {
  for_each = var.shippers

  dataset_id                 = "${var.env}_${lower(each.key)}"
  friendly_name              = each.value
  location                   = var.region
  delete_contents_on_destroy = true # removing a shipper from the list deletes its data

  labels     = merge(local.labels, { shipper = lower(each.key) })
  depends_on = [google_project_service.services]
}

# Every event of one shipper, deduplicated. The pipeline only adds rows.
resource "google_bigquery_table" "events" {
  for_each = var.shippers

  dataset_id          = google_bigquery_dataset.shipper[each.key].dataset_id
  table_id            = "events"
  deletion_protection = false
  description         = "Every event of ${each.value}, deduplicated, rows only added"

  time_partitioning {
    type  = "DAY"
    field = "event_time"
  }
  clustering = ["shipment_id"]

  schema = jsonencode([
    { name = "event_id", type = "STRING", mode = "REQUIRED" },
    { name = "shipment_id", type = "STRING", mode = "REQUIRED" },
    { name = "shipper_id", type = "STRING", mode = "REQUIRED" },
    { name = "mode", type = "STRING" },
    { name = "event_type", type = "STRING", mode = "REQUIRED" },
    { name = "event_time", type = "TIMESTAMP", mode = "REQUIRED" },
    { name = "location", type = "STRING" },
    { name = "carrier", type = "STRING" },
    { name = "origin", type = "STRING" },
    { name = "destination", type = "STRING" },
    { name = "trade_lane", type = "STRING" },
    { name = "delay_hours", type = "INTEGER" },
    { name = "schema_version", type = "STRING" },
  ])

  labels = merge(local.labels, { shipper = lower(each.key) })
}

# A reader for each shipper: it may read its own dataset and nothing else.
# The test in step 2 uses it to show that one shipper can't see another.
resource "google_service_account" "reader" {
  for_each = var.shippers

  account_id   = "${var.env}-reader-${lower(each.key)}"
  display_name = "${var.env}: reads ${each.value}'s data only"
}

resource "google_bigquery_dataset_iam_member" "reader" {
  for_each = var.shippers

  dataset_id = google_bigquery_dataset.shipper[each.key].dataset_id
  role       = "roles/bigquery.dataViewer"
  member     = "serviceAccount:${google_service_account.reader[each.key].email}"
}

# Running a query is a project-level permission; what it may read is not.
resource "google_project_iam_member" "reader_jobs" {
  for_each = var.shippers

  project = var.project_id
  role    = "roles/bigquery.jobUser"
  member  = "serviceAccount:${google_service_account.reader[each.key].email}"
}
