# Budgets: an email when spending passes 50% and 90%, and when the month is
# on track to pass 100%. A budget never stops anything (session 10).
# Amounts are in the billing account's currency, euros; we treat 1 EUR = 1 USD.

# The budgets API needs to know which project its calls count against, as in
# session 10. Only the budgets use this provider.
provider "google" {
  alias                 = "billing"
  project               = var.project_id
  region                = var.region
  user_project_override = true
  billing_project       = var.project_id
}

resource "google_project_service" "budgets" {
  count              = local.prod ? 1 : 0
  service            = "billingbudgets.googleapis.com"
  disable_on_destroy = false
}

locals {
  budgets = {
    # Everything labelled platform=v2: shared parts and every shipper's parts.
    platform = {
      name   = "v2: all shippers"
      amount = var.platform_budget
      labels = { platform = "v2" }
    }
    # Only Helix's own parts (shipper=shp07): dataset, archive, audit archive.
    # Its share of the shared parts is counted in the platform budget.
    helix = {
      name   = "v2: Helix Pharma (SHP07)"
      amount = var.helix_budget
      labels = { shipper = "shp07" }
    }
  }
}

resource "google_billing_budget" "v2" {
  for_each        = local.prod ? local.budgets : {}
  provider        = google.billing
  billing_account = var.billing_account
  display_name    = each.value.name

  budget_filter {
    projects = ["projects/${data.google_project.this.number}"]
    labels   = each.value.labels
    # Leave credits out to see what the platform really costs.
    credit_types_treatment = "EXCLUDE_ALL_CREDITS"
  }

  amount {
    specified_amount {
      units = tostring(each.value.amount)
    }
  }

  threshold_rules {
    threshold_percent = 0.5
  }
  threshold_rules {
    threshold_percent = 0.9
  }
  # Warns before it happens: on track to pass the budget by the end of the month.
  threshold_rules {
    threshold_percent = 1.0
    spend_basis       = "FORECASTED_SPEND"
  }

  all_updates_rule {
    monitoring_notification_channels = [google_monitoring_notification_channel.oncall.id]
  }

  depends_on = [google_project_service.budgets]
}

# Drill: a 1-euro budget on the whole project, which this month's spending has
# already passed, so its email proves the alert reaches the person on call.
# Set budget_drill = false after the email has come.
resource "google_billing_budget" "drill" {
  count           = local.prod && var.budget_drill ? 1 : 0
  provider        = google.billing
  billing_account = var.billing_account
  display_name    = "v2: drill, 1 euro"

  budget_filter {
    projects               = ["projects/${data.google_project.this.number}"]
    credit_types_treatment = "EXCLUDE_ALL_CREDITS"
  }

  amount {
    specified_amount {
      units = "1"
    }
  }

  threshold_rules {
    threshold_percent = 1.0
  }

  all_updates_rule {
    monitoring_notification_channels = [google_monitoring_notification_channel.oncall.id]
  }

  depends_on = [google_project_service.budgets]
}

moved {
  from = google_project_service.budgets
  to   = google_project_service.budgets[0]
}
