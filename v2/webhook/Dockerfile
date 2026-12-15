# The v2 webhook as a container for Cloud Run.
FROM python:3.13-slim
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY main.py .
# Cloud Run tells the container which port to listen on in $PORT.
CMD exec gunicorn -b :$PORT --workers 1 --threads 8 main:app
