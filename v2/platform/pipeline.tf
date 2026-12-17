# Change 10: Terraform starts the pipeline itself, from a Flex Template.
# The image is built from v2/pipeline (Dockerfile, cloudbuild.yaml); the
# template file below says which image to run. With pipeline_image = null
# the job is started by hand with v2/pipeline/run-on-dataflow.sh, as before.

variable "pipeline_image" {
  description = "The pipeline's Flex Template image; null means Terraform does not start the job"
  type        = string
  default     = null
}

resource "google_storage_bucket_object" "pipeline_template" {
  count  = var.pipeline_image == null ? 0 : 1
  bucket = google_storage_bucket.dataflow.name
  name   = "templates/pipeline.json"
  content = jsonencode({
    image   = var.pipeline_image
    sdkInfo = { language = "PYTHON" }
  })
}

# The job's start-up VM runs as the pipeline's account and pulls the image.
resource "google_artifact_registry_repository_iam_member" "dataflow_pulls" {
  location   = google_artifact_registry_repository.v2.location
  repository = google_artifact_registry_repository.v2.name
  role       = "roles/artifactregistry.reader"
  member     = local.dataflow_worker
}

resource "google_dataflow_flex_template_job" "pipeline" {
  count    = var.pipeline_image == null ? 0 : 1
  provider = google-beta

  name                    = "freight-${var.env}"
  region                  = var.region
  container_spec_gcs_path = "gs://${google_storage_bucket.dataflow.name}/${google_storage_bucket_object.pipeline_template[0].name}"
  service_account_email   = google_service_account.dataflow.email
  temp_location           = "gs://${google_storage_bucket.dataflow.name}/temp"
  staging_location        = "gs://${google_storage_bucket.dataflow.name}/staging"
  machine_type            = "e2-standard-2"
  num_workers             = 1
  max_workers             = 1 # load tests, 17 Dec 2026: 3 workers were not faster
  labels                  = local.labels

  parameters = {
    source            = "live"
    env               = var.env
    subscription      = google_pubsub_subscription.dataflow.id
    dead_letter_topic = google_pubsub_topic.dead_letters.id
    shippers          = join(",", keys(var.shippers))
  }

  # Removing the job drains it: it finishes the events it has already taken.
  on_delete = "drain"

  depends_on = [
    google_project_iam_member.dataflow_worker,
    google_bigquery_dataset_iam_member.dataflow_writes,
    google_pubsub_subscription_iam_member.dataflow_reads,
    google_pubsub_topic_iam_member.dataflow_dead_letters,
    google_storage_bucket_iam_member.dataflow_temp,
    google_artifact_registry_repository_iam_member.dataflow_pulls,
  ]
}
