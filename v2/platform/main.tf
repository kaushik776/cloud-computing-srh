locals {
  # v2 is production. Any other name, such as v2stg, is a copy for testing:
  # same code, its own names, and none of the production-only parts below.
  prod = var.env == "v2"

  labels = {
    platform = var.env
  }
}

# The services v2 uses. v1 already switched most of them on; the new ones
# are Cloud Run (the webhook) and Cloud Scheduler (the delay check).
resource "google_project_service" "services" {
  for_each = toset([
    "run.googleapis.com",
    "cloudscheduler.googleapis.com",
    "artifactregistry.googleapis.com",
    "cloudbuild.googleapis.com",
    "pubsub.googleapis.com",
    "bigquery.googleapis.com",
    "storage.googleapis.com",
    "dataflow.googleapis.com",
    "monitoring.googleapis.com",
  ])
  service            = each.value
  disable_on_destroy = false
}
