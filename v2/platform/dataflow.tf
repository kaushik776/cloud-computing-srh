# What the v2 pipeline needs to run on Dataflow. The job itself is started by
# v2/pipeline/run-on-dataflow.sh, from code in the repo.

# Dataflow's workers are Compute Engine VMs.
resource "google_project_service" "compute" {
  service            = "compute.googleapis.com"
  disable_on_destroy = false
}

# The workers run as their own account, with only what the pipeline needs.
resource "google_service_account" "dataflow" {
  account_id   = "${var.env}-dataflow"
  display_name = "${var.env}: the Dataflow pipeline"
}

locals {
  dataflow_worker = "serviceAccount:${google_service_account.dataflow.email}"
}

resource "google_project_iam_member" "dataflow_worker" {
  project = var.project_id
  role    = "roles/dataflow.worker"
  member  = local.dataflow_worker
}

# Where Dataflow stages the code and keeps temporary files, for 7 days.
resource "google_storage_bucket" "dataflow" {
  name                        = "${var.project_id}-${var.env}-dataflow"
  location                    = var.region
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  force_destroy               = true

  # Temporary files: no need to keep deleted ones for 7 days.
  soft_delete_policy {
    retention_duration_seconds = 0
  }

  lifecycle_rule {
    condition {
      age            = 7
      matches_prefix = ["temp/", "staging/"] # not templates/
    }
    action {
      type = "Delete"
    }
  }

  labels     = local.labels
  depends_on = [google_project_service.services]
}

resource "google_storage_bucket_iam_member" "dataflow_temp" {
  bucket = google_storage_bucket.dataflow.name
  role   = "roles/storage.objectAdmin"
  member = local.dataflow_worker
}

# The pipeline's own subscription, so it gets every event without taking
# them from the archive or the debug subscription.
resource "google_pubsub_subscription" "dataflow" {
  name                 = "${var.env}-events-dataflow"
  topic                = google_pubsub_topic.events.id
  ack_deadline_seconds = 60
  labels               = local.labels

  expiration_policy {
    ttl = ""
  }
}

resource "google_pubsub_subscription_iam_member" "dataflow_reads" {
  for_each = toset(["roles/pubsub.subscriber", "roles/pubsub.viewer"])

  subscription = google_pubsub_subscription.dataflow.name
  role         = each.value
  member       = local.dataflow_worker
}

# It writes each shipper's rows into that shipper's dataset...
resource "google_bigquery_dataset_iam_member" "dataflow_writes" {
  for_each = var.shippers

  dataset_id = google_bigquery_dataset.shipper[each.key].dataset_id
  role       = "roles/bigquery.dataEditor"
  member     = local.dataflow_worker
}

# ...and what it can't use into the dead letters, with the reason.
resource "google_pubsub_topic_iam_member" "dataflow_dead_letters" {
  topic  = google_pubsub_topic.dead_letters.name
  role   = "roles/pubsub.publisher"
  member = local.dataflow_worker
}
