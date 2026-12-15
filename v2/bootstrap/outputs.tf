output "state_bucket" {
  description = "Put this name in platform/versions.tf"
  value       = google_storage_bucket.tfstate.name
}
