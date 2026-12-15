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
  value = google_storage_bucket.audit.name
}
