variable "project_id" {
  description = "Your GCP project ID"
  type        = string
}

variable "region" {
  description = "Where the state bucket lives"
  type        = string
  default     = "europe-west3"
}
