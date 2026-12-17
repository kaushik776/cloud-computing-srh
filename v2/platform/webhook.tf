# The v2 webhook on Cloud Run (change 3: staying up). Cloud Run spreads its
# instances over the region's zones, and Terraform can build it again in
# another region; App Engine was fixed to one region for good.

# Where the webhook's container image is kept.
resource "google_artifact_registry_repository" "v2" {
  location      = var.region
  repository_id = var.env
  format        = "DOCKER"
  labels        = local.labels
  depends_on    = [google_project_service.services]
}

# Cloud Build runs as the Compute Engine default service account. Let it
# push images to this repository.
resource "google_artifact_registry_repository_iam_member" "build_pushes" {
  location   = google_artifact_registry_repository.v2.location
  repository = google_artifact_registry_repository.v2.name
  role       = "roles/artifactregistry.writer"
  member     = "serviceAccount:${data.google_project.this.number}-compute@developer.gserviceaccount.com"
}

# Unreadable or unplaceable events: kept, with the reason, never guessed.
resource "google_pubsub_topic" "dead_letters" {
  name                       = "${var.env}-dead-letters"
  message_retention_duration = "604800s"
  labels                     = local.labels
  depends_on                 = [google_project_service.services]
}

resource "google_pubsub_subscription" "dead_letters_review" {
  name                       = "${var.env}-dead-letters-review"
  topic                      = google_pubsub_topic.dead_letters.id
  message_retention_duration = "604800s"
  labels                     = local.labels

  expiration_policy {
    ttl = ""
  }
}

# For checking by hand what the webhook publishes. Keeps one day.
resource "google_pubsub_subscription" "events_debug" {
  name                       = "${var.env}-events-debug"
  topic                      = google_pubsub_topic.events.id
  message_retention_duration = "86400s"
  enable_message_ordering    = true
  labels                     = local.labels

  expiration_policy {
    ttl = ""
  }
}

# The webhook runs as its own service account, which may publish to its two
# topics and nothing else.
resource "google_service_account" "webhook" {
  account_id   = "${var.env}-webhook"
  display_name = "${var.env}: the carrier webhook"
}

resource "google_pubsub_topic_iam_member" "webhook_publishes" {
  for_each = {
    events       = google_pubsub_topic.events.name
    dead_letters = google_pubsub_topic.dead_letters.name
  }

  topic  = each.value
  role   = "roles/pubsub.publisher"
  member = "serviceAccount:${google_service_account.webhook.email}"
}

# The service itself, once its image exists (step 3b builds it).
resource "google_cloud_run_v2_service" "webhook" {
  count = var.webhook_image == null ? 0 : 1

  name                = "${var.env}-webhook"
  location            = var.region
  ingress             = "INGRESS_TRAFFIC_ALL"
  deletion_protection = false

  template {
    service_account = google_service_account.webhook.email

    scaling {
      min_instance_count = var.webhook_min_instances
      max_instance_count = 5
    }

    containers {
      image = var.webhook_image

      env {
        name  = "PROJECT_ID"
        value = var.project_id
      }
      env {
        name  = "PUBSUB_TOPIC"
        value = google_pubsub_topic.events.name
      }
      env {
        name  = "DEAD_LETTER_TOPIC"
        value = google_pubsub_topic.dead_letters.name
      }
      # Adding a shipper to var.shippers reaches the webhook on the next apply.
      env {
        name  = "SHIPPERS"
        value = join(",", keys(var.shippers))
      }

      resources {
        limits = {
          cpu    = "1"
          memory = "512Mi"
        }
      }
    }
  }

  labels     = local.labels
  depends_on = [google_pubsub_topic_iam_member.webhook_publishes]
}

# Carriers call the webhook from the internet, as they did in v1.
resource "google_cloud_run_v2_service_iam_member" "public" {
  count = var.webhook_image == null ? 0 : 1

  name     = google_cloud_run_v2_service.webhook[0].name
  location = google_cloud_run_v2_service.webhook[0].location
  role     = "roles/run.invoker"
  member   = "allUsers"
}
