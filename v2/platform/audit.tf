# Helix's audit archive (ADR 006): every Helix event, kept for 7 years.
# The retention policy stops anyone deleting or changing a file before then.
# It is NOT locked: a lock can never be undone, so we lock only in production,
# after checking the settings in staging (migration plan, phase 6).
resource "google_storage_bucket" "audit" {
  count                       = local.prod ? 1 : 0
  name                        = "${var.project_id}-${var.env}-audit-shp07"
  location                    = "EU"
  rpo                         = "ASYNC_TURBO"
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"

  custom_placement_config {
    data_locations = ["EUROPE-WEST3", "EUROPE-WEST1"]
  }

  retention_policy {
    retention_period = 220924800 # 7 years: 2,557 days in seconds
    is_locked        = false
  }

  labels     = merge(local.labels, { shipper = "shp07" })
  depends_on = [google_project_service.services]
}

resource "google_storage_bucket_iam_member" "audit_writer" {
  for_each = local.prod ? toset(["roles/storage.objectCreator", "roles/storage.legacyBucketReader"]) : toset([])

  bucket = google_storage_bucket.audit[0].name
  role   = each.value
  member = local.pubsub_agent
}

resource "google_pubsub_subscription" "audit" {
  count  = local.prod ? 1 : 0
  name   = "${var.env}-audit-shp07"
  topic  = google_pubsub_topic.events.id
  filter = "attributes.shipper_id = \"SHP07\""

  cloud_storage_config {
    bucket          = google_storage_bucket.audit[0].name
    filename_prefix = "events/"
    filename_suffix = ".jsonl"
    max_duration    = "300s"
  }

  labels     = merge(local.labels, { shipper = "shp07" })
  depends_on = [google_storage_bucket_iam_member.audit_writer]
}

# The audit archive is production only: its 7-year retention would stop a
# test copy from ever being deleted. Before environments, these had no index.
moved {
  from = google_storage_bucket.audit
  to   = google_storage_bucket.audit[0]
}

moved {
  from = google_pubsub_subscription.audit
  to   = google_pubsub_subscription.audit[0]
}
