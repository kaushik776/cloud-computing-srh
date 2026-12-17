# The pipeline as a Dataflow Flex Template (change 10): Terraform starts the
# job from this image, so no one has to run run-on-dataflow.sh by hand.
FROM gcr.io/dataflow-templates-base/python311-template-launcher-base:latest

WORKDIR /template
COPY setup.py pipeline.py transforms.py ./
RUN pip install --no-cache-dir "apache-beam[gcp]==2.61.0"

ENV FLEX_TEMPLATE_PYTHON_PY_FILE=/template/pipeline.py
ENV FLEX_TEMPLATE_PYTHON_SETUP_FILE=/template/setup.py
