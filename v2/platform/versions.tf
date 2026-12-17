terraform {
  required_version = ">= 1.5"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 7.0"
    }
    # Only the Dataflow Flex Template job (pipeline.tf) needs it.
    google-beta = {
      source  = "hashicorp/google-beta"
      version = "~> 7.0"
    }
  }

  # The state lives in the bucket from bootstrap/, not in this folder.
  backend "gcs" {
    bucket = "cc-kaushik-515115-tfstate"
    prefix = "v2/platform"
  }
}

provider "google" {
  project = var.project_id
  region  = var.region
}

provider "google-beta" {
  project = var.project_id
  region  = var.region
}
