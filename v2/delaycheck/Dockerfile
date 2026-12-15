# Helix's delay check as a container for Cloud Run.
FROM python:3.12-slim
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY main.py .
CMD exec gunicorn -b :$PORT --workers 1 --threads 2 main:app
