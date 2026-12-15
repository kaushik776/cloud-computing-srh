# Terraform's state for v2, in a bucket instead of one person's Cloud Shell,
# so the whole team works from the same state.
resource "google_storage_bucket" "tfstate" {
  name                        = "${var.project_id}-tfstate"
  location                    = var.region
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"

  # Every change to the state keeps the old version, so a bad apply can be undone.
  versioning {
    enabled = true
  }

  # Keep the last 10 old versions of each state file, not every one for ever.
  lifecycle_rule {
    condition {
      num_newer_versions = 10
    }
    action {
      type = "Delete"
    }
  }

  labels = {
    platform = "v2"
  }

  lifecycle {
    prevent_destroy = true
  }
}
