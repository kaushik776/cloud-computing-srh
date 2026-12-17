# Helix's delay check (change 8): every minute, find delayed Helix shipments,
# email the named person on call at once, and the escalation person if the
# delay is still open 10 minutes later. Runbook: v2/runbooks/helix-delay.md

resource "google_service_account" "delay_check" {
  account_id   = "${var.env}-delay-check"
  display_name = "${var.env}: Helix delay check"
}

# It reads Helix's dataset only.
resource "google_bigquery_dataset_iam_member" "delay_check_reads" {
  dataset_id = google_bigquery_dataset.shipper["SHP07"].dataset_id
  role       = "roles/bigquery.dataViewer"
  member     = "serviceAccount:${google_service_account.delay_check.email}"
}

resource "google_project_iam_member" "delay_check_jobs" {
  project = var.project_id
  role    = "roles/bigquery.jobUser"
  member  = "serviceAccount:${google_service_account.delay_check.email}"
}

# The check, once its image exists. Not public: only the scheduler may call it.
resource "google_cloud_run_v2_service" "delay_check" {
  count = var.delay_check_image == null ? 0 : 1

  name                = "${var.env}-delay-check"
  location            = var.region
  ingress             = "INGRESS_TRAFFIC_ALL"
  deletion_protection = false

  template {
    service_account = google_service_account.delay_check.email

    scaling {
      min_instance_count = 0
      max_instance_count = 1
    }

    containers {
      image = var.delay_check_image

      env {
        name  = "PROJECT_ID"
        value = var.project_id
      }
      env {
        name  = "SHIPPER"
        value = "SHP07"
      }

      resources {
        limits = {
          cpu    = "1"
          memory = "512Mi"
        }
      }
    }
  }

  labels = local.labels
}

resource "google_cloud_run_v2_service_iam_member" "delay_check_invoker" {
  count = var.delay_check_image == null ? 0 : 1

  name     = google_cloud_run_v2_service.delay_check[0].name
  location = google_cloud_run_v2_service.delay_check[0].location
  role     = "roles/run.invoker"
  member   = "serviceAccount:${google_service_account.delay_check.email}"
}

resource "google_cloud_scheduler_job" "delay_check" {
  count = var.delay_check_image == null ? 0 : 1

  name             = "${var.env}-helix-delay-check"
  region           = var.region
  schedule         = "* * * * *"
  time_zone        = "Etc/UTC"
  attempt_deadline = "60s"

  http_target {
    http_method = "POST"
    uri         = "${google_cloud_run_v2_service.delay_check[0].uri}/check"

    oidc_token {
      service_account_email = google_service_account.delay_check.email
      audience              = google_cloud_run_v2_service.delay_check[0].uri
    }
  }

  depends_on = [google_cloud_run_v2_service_iam_member.delay_check_invoker]
}

# One count per ERROR line, that is per delayed Helix shipment per minute.
resource "google_logging_metric" "helix_delayed" {
  name   = "${var.env}-helix-delayed-shipments"
  filter = "resource.type=\"cloud_run_revision\" AND resource.labels.service_name=\"${var.env}-delay-check\" AND jsonPayload.check=\"delay-check\" AND jsonPayload.delayed_shipment:*"

  metric_descriptor {
    metric_kind  = "DELTA"
    value_type   = "INT64"
    unit         = "1"
    display_name = "${var.env}: delayed Helix shipments found"
  }
}

# Who is called. Both addresses are in terraform.tfvars, not in Git.
resource "google_monitoring_notification_channel" "oncall" {
  display_name = "${var.env}: person on call"
  type         = "email"
  labels       = { email_address = var.oncall_email }
  user_labels  = local.labels
}

resource "google_monitoring_notification_channel" "escalation" {
  display_name = "${var.env}: escalation"
  type         = "email"
  labels       = { email_address = coalesce(var.escalation_email, var.oncall_email) }
  user_labels  = local.labels
}

locals {
  delayed_filter = "resource.type=\"cloud_run_revision\" AND metric.type=\"logging.googleapis.com/user/${google_logging_metric.helix_delayed.name}\""
}

# Fast: a Helix shipment has been found delayed for one minute.
resource "google_monitoring_alert_policy" "helix_delay" {
  display_name = "${local.prod ? "" : "${var.env}: "}Helix shipment delayed"
  combiner     = "OR"
  severity     = "CRITICAL"

  conditions {
    display_name = "A Helix shipment's latest status is DELAYED or CUSTOMS_HOLD"

    condition_threshold {
      filter                  = local.delayed_filter
      comparison              = "COMPARISON_GT"
      threshold_value         = 0
      duration                = "60s"
      evaluation_missing_data = "EVALUATION_MISSING_DATA_INACTIVE"

      aggregations {
        alignment_period     = "60s"
        per_series_aligner   = "ALIGN_SUM"
        cross_series_reducer = "REDUCE_SUM"
      }
    }
  }

  alert_strategy {
    auto_close = "1800s"
  }

  documentation {
    mime_type = "text/markdown"
    content   = file("${path.module}/../runbooks/helix-delay.md")
  }

  notification_channels = [google_monitoring_notification_channel.oncall.id]
  user_labels           = local.labels
}

# Escalation: the delay is still open 10 minutes later.
resource "google_monitoring_alert_policy" "helix_delay_escalation" {
  display_name = "${local.prod ? "" : "${var.env}: "}Helix delay not fixed after 10 minutes"
  combiner     = "OR"
  severity     = "CRITICAL"

  conditions {
    display_name = "A Helix shipment has been delayed for 10 minutes"

    condition_threshold {
      filter                  = local.delayed_filter
      comparison              = "COMPARISON_GT"
      threshold_value         = 0
      duration                = "600s"
      evaluation_missing_data = "EVALUATION_MISSING_DATA_INACTIVE"

      aggregations {
        alignment_period     = "120s"
        per_series_aligner   = "ALIGN_SUM"
        cross_series_reducer = "REDUCE_SUM"
      }
    }
  }

  alert_strategy {
    auto_close = "1800s"
  }

  documentation {
    mime_type = "text/markdown"
    content   = "Escalation: a Helix shipment has been delayed for 10 minutes and the delay is still open. Check the first alert, \"Helix shipment delayed\", and follow v2/runbooks/helix-delay.md."
  }

  notification_channels = [google_monitoring_notification_channel.escalation.id]
  user_labels           = local.labels
}
