# What we promise, and the measurement behind it (v2/SERVICES.md).
# Both services promise 99.5% over 30 days: about 3 h 39 min of failure a month.

# Carrier intake: Google calls the webhook every minute from 3 continents.
resource "google_monitoring_uptime_check_config" "webhook" {
  count            = var.webhook_image == null ? 0 : 1
  display_name     = "${var.env}: carrier webhook"
  period           = "60s"
  timeout          = "10s"
  selected_regions = ["EUROPE", "USA_VIRGINIA", "ASIA_PACIFIC"]

  http_check {
    path         = "/"
    port         = 443
    use_ssl      = true
    validate_ssl = true
  }

  monitored_resource {
    type = "uptime_url"
    labels = {
      project_id = var.project_id
      host       = trimprefix(google_cloud_run_v2_service.webhook[0].uri, "https://")
    }
  }

  content_matchers {
    content = "v2 carrier webhook is up"
  }

  user_labels = local.labels
}

resource "google_monitoring_custom_service" "v2" {
  for_each     = { intake = "${var.env}: carrier intake", ops-view = "${var.env}: ops view" }
  service_id   = "${var.env}-${each.key}"
  display_name = each.value
}

# 99.5% of minutes, at least one of the 3 regions got the right answer.
resource "google_monitoring_slo" "intake" {
  count               = var.webhook_image == null ? 0 : 1
  service             = google_monitoring_custom_service.v2["intake"].service_id
  slo_id              = "availability"
  display_name        = "99.5% of minutes the webhook answers, over 30 days"
  goal                = 0.995
  rolling_period_days = 30

  windows_based_sli {
    window_period = "60s"
    good_bad_metric_filter = join(" AND ", [
      "metric.type=\"monitoring.googleapis.com/uptime_check/check_passed\"",
      "resource.type=\"uptime_url\"",
      "metric.labels.check_id=\"${google_monitoring_uptime_check_config.webhook[0].uptime_check_id}\"",
    ])
  }
}

# The ops view: the delay check reads Helix's live_status every minute, so
# each of its answers is a measured read of the ops view. A failed read
# returns HTTP 500.
resource "google_monitoring_slo" "ops_view" {
  count               = var.delay_check_image == null ? 0 : 1
  service             = google_monitoring_custom_service.v2["ops-view"].service_id
  slo_id              = "availability"
  display_name        = "99.5% of the minute reads of Helix's ops view succeed, over 30 days"
  goal                = 0.995
  rolling_period_days = 30

  request_based_sli {
    good_total_ratio {
      good_service_filter = join(" AND ", [
        "metric.type=\"run.googleapis.com/request_count\"",
        "resource.type=\"cloud_run_revision\"",
        "resource.labels.service_name=\"${var.env}-delay-check\"",
        "metric.labels.response_code_class=\"2xx\"",
      ])
      total_service_filter = join(" AND ", [
        "metric.type=\"run.googleapis.com/request_count\"",
        "resource.type=\"cloud_run_revision\"",
        "resource.labels.service_name=\"${var.env}-delay-check\"",
      ])
    }
  }
}

locals {
  slos = merge(
    var.webhook_image == null ? {} : { "carrier intake" = google_monitoring_slo.intake[0].name },
    var.delay_check_image == null ? {} : { "ops view" = google_monitoring_slo.ops_view[0].name },
  )
}

# Burning the error budget 14.4 times too fast for an hour uses 2% of the
# month's budget: about 5 failed minutes in the last hour.
resource "google_monitoring_alert_policy" "slo_burn" {
  for_each     = local.slos
  display_name = "${var.env}: ${each.key} is failing (99.5% at risk)"
  # Both windows must burn: the hour proves it is serious, the last 5 minutes
  # prove it is still happening. Webhook drill, 16 Dec 2026: with the hour alone
  # the alert stayed open about an hour after the fix.
  combiner = "AND"
  severity = "ERROR"

  conditions {
    display_name = "${each.key}: error budget burning 14.4x too fast over 1 hour"
    condition_threshold {
      filter          = "select_slo_burn_rate(\"${each.value}\", \"3600s\")"
      comparison      = "COMPARISON_GT"
      threshold_value = 14.4
      duration        = "0s"
    }
  }

  conditions {
    display_name = "${each.key}: and still burning over the last 5 minutes"
    condition_threshold {
      filter          = "select_slo_burn_rate(\"${each.value}\", \"300s\")"
      comparison      = "COMPARISON_GT"
      threshold_value = 14.4
      duration        = "0s"
    }
  }

  documentation {
    mime_type = "text/markdown"
    content   = "The ${each.key} has failed for about 5 of the last 60 minutes, and is still failing now, so its 99.5% promise is at risk. The alert closes about 5 minutes after the fix. What is promised and how it is measured: v2/SERVICES.md. Check Cloud Run (v2-webhook, v2-delay-check) and BigQuery."
  }

  notification_channels = [google_monitoring_notification_channel.oncall.id]
  user_labels           = local.labels
}

# A check that stops running fails silently: no calls means no failures for
# the SLO to count. Found on 16 Dec 2026: the delay check's Scheduler had been
# paused for 4 hours. This alert fires when it hasn't been called for 5 minutes.
resource "google_monitoring_alert_policy" "delay_check_silent" {
  count        = var.delay_check_image == null ? 0 : 1
  display_name = "${var.env}: Helix delay check has stopped running"
  combiner     = "OR"
  severity     = "CRITICAL"

  conditions {
    display_name = "No calls to v2-delay-check for 5 minutes"
    # Drill on 16 Dec 2026: an absence condition sent nothing in 31 minutes.
    # Instead: fewer than 1 call in 5 minutes, and no data counts as a failure.
    condition_threshold {
      filter                  = "metric.type=\"run.googleapis.com/request_count\" AND resource.type=\"cloud_run_revision\" AND resource.labels.service_name=\"${var.env}-delay-check\""
      comparison              = "COMPARISON_LT"
      threshold_value         = 1
      duration                = "60s"
      evaluation_missing_data = "EVALUATION_MISSING_DATA_ACTIVE"
      aggregations {
        alignment_period     = "300s"
        per_series_aligner   = "ALIGN_SUM"
        cross_series_reducer = "REDUCE_SUM"
      }
    }
  }

  documentation {
    mime_type = "text/markdown"
    content   = "Helix's delay check has not run for 5 minutes, so delayed Helix shipments are not being found. Check the Scheduler job v2-helix-delay-check (gcloud scheduler jobs describe v2-helix-delay-check --location europe-west3) and resume it if it is PAUSED."
  }

  notification_channels = [google_monitoring_notification_channel.oncall.id]
  user_labels           = local.labels
}
