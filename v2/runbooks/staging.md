# Runbook: staging, and rebuilding v2 in another region

Staging is the same Terraform as production with `env = "v2stg"`, its own Terraform workspace and its own names (`v2stg-webhook`, `v2stg_shp07`, ...). It runs in Belgium (europe-west1), so building it from nothing is also the drill for losing Frankfurt (ADR 004). Production-only parts are left out: the budgets, and Helix's audit archive, whose 7-year retention would stop staging from ever being deleted. The delay check is off, so staging never pages anyone.

## Build it, or rebuild v2 after losing a region

```bash
cd v2/platform
terraform workspace select staging        # or: terraform workspace new staging
terraform apply -var-file=terraform.tfvars -var-file=staging.tfvars   # also starts Dataflow
cd ../recovery
python replay_archive.py --project <project> --topic v2stg-events --since <time of the last good data>
```

For a real region loss, the same steps run against production's names (`env = "v2"`, region europe-west1) and the copied archive.

If the pipeline image doesn't exist yet in that region, build it first (pipeline_image in staging.tfvars), or start the job by hand with `ENV=v2stg REGION=europe-west1 ./run-on-dataflow.sh`:

```bash
gcloud builds submit --region europe-west1 --config ../pipeline/cloudbuild.yaml \
  --substitutions _IMAGE=europe-west1-docker.pkg.dev/<project>/v2stg/pipeline:<n> ../pipeline
```

## Test a change

1. Apply the change to staging first, from the pull request's branch.
2. Send test events to the staging webhook and check they arrive in `v2stg_shp0N.events`.
3. Only then apply to production.

## Remove it

```bash
terraform workspace select staging
terraform destroy -var-file=terraform.tfvars -var-file=staging.tfvars
terraform workspace select default
```

Every API has `disable_on_destroy = false`, so removing staging never switches off a service production uses.
