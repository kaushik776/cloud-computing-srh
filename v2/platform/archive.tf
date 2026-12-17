# The raw archive (ADR 004): kept in Frankfurt and Belgium, with new files
# copied to Belgium within 15 minutes (turbo replication).
resource "google_storage_bucket" "archive" {
  name                        = "${var.project_id}-${var.env}-archive"
  location                    = "EU"
  rpo                         = "ASYNC_TURBO"
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"

  custom_placement_config {
    data_locations = ["EUROPE-WEST3", "EUROPE-WEST1"]
  }

  # A shipper that has left: every file in its folder written up to the day it
  # left is deleted. Google runs lifecycle rules about once a day.
  dynamic "lifecycle_rule" {
    for_each = var.departed_shippers
    content {
      condition {
        matches_prefix = ["${lifecycle_rule.key}/"]
        created_before = formatdate("YYYY-MM-DD", timeadd("${lifecycle_rule.value}T00:00:00Z", "24h"))
      }
      action {
        type = "Delete"
      }
    }
  }

  labels     = local.labels
  depends_on = [google_project_service.services]
}

resource "google_storage_bucket_iam_member" "archive_writer" {
  for_each = toset(["roles/storage.objectCreator", "roles/storage.legacyBucketReader"])

  bucket = google_storage_bucket.archive.name
  role   = each.value
  member = local.pubsub_agent
}

# One subscription per shipper writes its events, exactly as they arrived,
# into its own folder. Deleting a shipper means deleting one folder.
resource "google_pubsub_subscription" "archive" {
  for_each = var.shippers

  name   = "${var.env}-archive-${lower(each.key)}"
  topic  = google_pubsub_topic.events.id
  filter = "attributes.shipper_id = \"${each.key}\""

  cloud_storage_config {
    bucket          = google_storage_bucket.archive.name
    filename_prefix = "${each.key}/"
    filename_suffix = ".jsonl"
    max_duration    = "300s" # one file per 5 minutes, not hundreds of tiny ones
  }

  labels     = merge(local.labels, { shipper = lower(each.key) })
  depends_on = [google_storage_bucket_iam_member.archive_writer]
}
