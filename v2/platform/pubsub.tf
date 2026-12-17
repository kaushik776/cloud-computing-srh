# One topic for every carrier and every shipper. The webhook (step 3) puts
# the shipper on each message as the attribute shipper_id; everything after
# it uses that attribute to keep shippers apart.
resource "google_pubsub_topic" "events" {
  name                       = "${var.env}-events"
  message_retention_duration = "604800s" # 7 days, so a subscriber can catch up after an outage

  labels     = local.labels
  depends_on = [google_project_service.services]
}

data "google_project" "this" {}

locals {
  # Pub/Sub's own service agent writes the archive files.
  pubsub_agent = "serviceAccount:service-${data.google_project.this.number}@gcp-sa-pubsub.iam.gserviceaccount.com"
}
