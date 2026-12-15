#!/usr/bin/env bash
# Starts the v2 pipeline on Dataflow. Run it from this folder, with ~/v2beam active.
set -euo pipefail

PROJECT_ID=$(gcloud config get-value project 2>/dev/null)
REGION=europe-west3
# The shippers come from Terraform, so adding one there reaches the pipeline too.
SHIPPERS=$(cd ../platform && terraform output -json shippers | tr -d '[]" \n')
echo "Shippers: $SHIPPERS"

python pipeline.py \
  --source live \
  --subscription "projects/$PROJECT_ID/subscriptions/v2-events-dataflow" \
  --dead-letter-topic "projects/$PROJECT_ID/topics/v2-dead-letters" \
  --shippers "$SHIPPERS" \
  --runner DataflowRunner \
  --project "$PROJECT_ID" \
  --region "$REGION" \
  --job_name freight-v2 \
  --temp_location "gs://$PROJECT_ID-v2-dataflow/temp" \
  --staging_location "gs://$PROJECT_ID-v2-dataflow/staging" \
  --service_account_email "v2-dataflow@$PROJECT_ID.iam.gserviceaccount.com" \
  --worker_machine_type e2-standard-2 \
  --num_workers 1 \
  --max_num_workers 1 \
  --labels platform=v2 \
  --setup_file ./setup.py \
  "$@"
