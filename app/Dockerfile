# Build from the repository root:  docker build -t filedrop:<tag> app/
FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1 \
    PORT=8080 \
    DATA_DIR=/data

WORKDIR /app

# Dependencies first: this layer is rebuilt only when requirements.txt changes.
# gunicorn is the production HTTP server. It is installed here rather than added to
# the provided requirements.txt, so the application directory stays untouched.
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt "gunicorn==27.0.1"

COPY app.py .

# The application runs as a fixed non-root user; /data is where uploaded files live.
RUN useradd --uid 1000 --create-home app \
    && mkdir -p /data \
    && chown app:app /data

USER app

EXPOSE 8080

# "app:app" is the module app.py and its Flask object `app`. Two workers serve
# requests; they share the data directory and the database, nothing in-memory.
# --preload loads the application once in the master before forking. app.py creates
# its table at import time, and two workers importing it together race on
# CREATE TABLE IF NOT EXISTS (PostgreSQL rejects the second one), so both crash.
CMD ["gunicorn", "--bind", "0.0.0.0:8080", "--workers", "2", "--threads", "4", \
     "--timeout", "60", "--preload", "--no-control-socket", "--access-logfile", "-", "app:app"]
