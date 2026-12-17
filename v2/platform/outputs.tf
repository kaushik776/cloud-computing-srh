output "shippers" {
  description = "The shippers v2 serves"
  value       = keys(var.shippers)
}

output "datasets" {
  description = "One BigQuery dataset per shipper"
  value       = { for id, d in google_bigquery_dataset.shipper : id => d.dataset_id }
}

output "archive_bucket" {
  value = google_storage_bucket.archive.name
}

output "audit_bucket" {
  value = local.prod ? google_storage_bucket.audit[0].name : null
}

output "webhook_url" {
  description = "Where carriers send their events"
  value       = var.webhook_image == null ? null : google_cloud_run_v2_service.webhook[0].uri
}

output "image_repository" {
  value = "${var.region}-docker.pkg.dev/${var.project_id}/${google_artifact_registry_repository.v2.repository_id}"
}
