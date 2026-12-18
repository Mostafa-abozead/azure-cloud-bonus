# CloudVault container image
FROM python:3.12.16-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    DATA_DIR=/data \
    HOST=0.0.0.0 \
    PORT=8080 \
    MAX_UPLOAD_MB=32

WORKDIR /app

# Install dependencies in a separate layer so rebuilds stay fast.
COPY requirements.txt ./
RUN pip install --no-cache-dir -r requirements.txt

COPY app.py ./
COPY templates ./templates

# Run as an unprivileged user. /data is created and owned by that user so
# that a freshly created named volume mounted at /data inherits write access.
RUN groupadd --gid 10001 cloudvault \
    && useradd --uid 10001 --gid cloudvault --no-create-home --shell /usr/sbin/nologin cloudvault \
    && mkdir -p /data \
    && chown cloudvault:cloudvault /data

USER cloudvault

EXPOSE 8080

HEALTHCHECK --interval=30s --timeout=5s --start-period=5s --retries=3 \
    CMD ["python", "-c", "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8080/health', timeout=3)"]

CMD ["gunicorn", "--bind", "0.0.0.0:8080", "--workers", "2", "--threads", "4", "--timeout", "60", "--no-control-socket", "--access-logfile", "-", "app:app"]
