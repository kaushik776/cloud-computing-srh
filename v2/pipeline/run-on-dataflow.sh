#!/usr/bin/env bash
# Starts the v2 pipeline on Dataflow. Run it from this folder, with ~/beam active.
#   ./run-on-dataflow.sh                       production (v2, Frankfurt)
#   ENV=v2stg REGION=europe-west1 ./run-on-dataflow.sh   staging (Belgium)
set -euo pipefail

PROJECT_ID=$(gcloud config get-value project 2>/dev/null)
ENV=${ENV:-v2}
REGION=${REGION:-europe-west3}
# The shippers come from Terraform, so adding one there reaches the pipeline too.
# Staging has its own Terraform workspace.
if [ "$ENV" = "v2" ]; then WORKSPACE=default; else WORKSPACE=staging; fi
SHIPPERS=$(cd ../platform && TF_WORKSPACE=$WORKSPACE terraform output -json shippers | tr -d '[]" \n')
echo "Environment: $ENV in $REGION. Shippers: $SHIPPERS"

# Always 1 worker. Load tests, 17 Dec 2026, 100,000 waiting events: 1 worker
# caught up in 16 min 45 s; letting it grow to 3 took 18 min 43 s, because
# the time goes on start-up and warm-up, and on moving work to new workers.
python pipeline.py \
  --source live \
  --env "$ENV" \
  --subscription "projects/$PROJECT_ID/subscriptions/$ENV-events-dataflow" \
  --dead-letter-topic "projects/$PROJECT_ID/topics/$ENV-dead-letters" \
  --shippers "$SHIPPERS" \
  --runner DataflowRunner \
  --project "$PROJECT_ID" \
  --region "$REGION" \
  --job_name "freight-$ENV" \
  --temp_location "gs://$PROJECT_ID-$ENV-dataflow/temp" \
  --staging_location "gs://$PROJECT_ID-$ENV-dataflow/staging" \
  --service_account_email "$ENV-dataflow@$PROJECT_ID.iam.gserviceaccount.com" \
  --worker_machine_type e2-standard-2 \
  --num_workers 1 \
  --max_num_workers 1 \
  --labels "platform=$ENV" \
  --setup_file ./setup.py \
  "$@"
