# Staging: the same Terraform as production, with its own names and its own
# Terraform workspace, in Belgium. Built from nothing, it also shows how fast
# v2 comes back in a second region (ADR 004). Runbook: v2/runbooks/staging.md
#
#   terraform workspace select staging
#   terraform apply -var-file=terraform.tfvars -var-file=staging.tfvars
#
# terraform.tfvars (not in Git) still gives the project, emails and images.
env    = "v2stg"
region = "europe-west1"

# No Helix delay check in staging: it would page the person on call.
delay_check_image = null
