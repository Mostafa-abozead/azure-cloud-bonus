# CloudVault

CloudVault is a minimal file-management web application built with Python and Flask. It lets you upload files through a web page, list them, and download them again. Files are stored in `/data`, which is backed by a named Docker volume when run locally with Docker Compose. On the Azure bonus deployment, `/data` is backed by an attached Azure Managed Disk through the bind mount in `infra/azure/compose.azure.yaml`.

> **Azure bonus deployment (CSE363):** This same application is deployed on Microsoft Azure as an Ubuntu 24.04 Linux VM (`Standard_B1ms`) running the Docker image behind an admin-`/32`-restricted NSG, with a persistent Managed Disk at `/data`, snapshot recovery evidence, a private Blob Storage container accessed via Entra ID/user-delegation SAS, and least-privilege RBAC. See [`infra/azure/README.md`](infra/azure/README.md), [`report/azure-cloud-bonus-report.md`](report/azure-cloud-bonus-report.md), [`report/evidence-index.md`](report/evidence-index.md), [`report/submission-checklist.md`](report/submission-checklist.md), [`demo/DEMO_RUN_SHEET.md`](demo/DEMO_RUN_SHEET.md), and [`PROJECT_STATUS.md`](PROJECT_STATUS.md).

> **Scope:** This is a coursework/demo application. It has **no authentication** and is **not production-grade**. The Docker container runs the app with **Gunicorn** (2 worker processes, 4 threads each), while local development can use Flask's built-in development server. Do not expose it to untrusted networks as-is.

## Architecture

```
Browser / curl
      |
      v
Gunicorn (Docker) / Flask dev server (local)  -- listens on 0.0.0.0:8080
      |
      v
Flask app (app.py)
  |-- GET  /                 -> renders templates/index.html (file list + upload form)
  |-- POST /upload           -> validates the upload and stores it in DATA_DIR
  |-- GET  /files/<name>     -> serves a stored file as an attachment
  |-- GET  /health           -> JSON health check (200 when healthy, 503 otherwise)
      |
      v
DATA_DIR (default: /data)   <-- Docker named volume "cloudvault_data"
  |-- flat storage of uploaded files (no subdirectories)
```

- **One app, two pinned dependencies:** one Flask application (`app.py`) and two Python packages from `requirements.txt`: `Flask` (web framework) and `Gunicorn` (container WSGI server).
- **Container runtime vs local development:** the Docker image starts Gunicorn (`app:app`) with 2 worker processes, 4 threads per worker, a 60-second timeout, `--no-control-socket` (avoids an unwritable control-socket error in the minimal container user's home), and access logs written to stdout. Running `python app.py` directly uses Flask's built-in development server, which is intended for local development only.
- **Server-rendered UI:** `templates/index.html` is a self-contained page (inline CSS, no JavaScript or external assets).
- **Flat storage:** every uploaded file lives directly under `DATA_DIR`. Metadata (size, upload time) comes from the filesystem, so no database is needed.
- **Container:** `Dockerfile` builds a small image on `python:3.12.16-slim` and runs Gunicorn as the unprivileged user `cloudvault` (UID/GID `10001`). `compose.yaml` builds that Dockerfile, publishes port `8080`, mounts the named volume at `/data`, adds a health check, and sets `restart: unless-stopped`.

## Requirements

- Docker Engine with the Compose plugin (`docker compose`).
  - Verified with Docker `29.10.2` and Docker Compose `v5.8.1`.
- Optional, only for running without Docker: Python 3.12+ and `pip`.

No Azure account, cloud resources, or credentials are needed for local runs; the Azure deployment is documented in `infra/azure/README.md`.

## Configuration

| Variable | Default | Purpose |
| --- | --- | --- |
| `DATA_DIR` | `/data` | Directory where uploaded files are stored. Created automatically if it does not exist. Used by both Gunicorn and local runs. |
| `HOST` | `0.0.0.0` | Interface read by `python app.py` (Flask development server) for local runs. The container's Gunicorn command binds `0.0.0.0:8080` explicitly. |
| `PORT` | `8080` | Port read by `python app.py` (Flask development server) for local runs. The container's Gunicorn command binds `0.0.0.0:8080` explicitly. |
| `MAX_UPLOAD_MB` | `32` | Maximum request body size in MB (see below). Used by both Gunicorn and local runs. |

### Maximum upload size

The limit is **32 MB** by default (`MAX_UPLOAD_MB=32`, applied as Flask's `MAX_CONTENT_LENGTH = 32 * 1024 * 1024` bytes). It applies to the **whole multipart request**, so the form overhead means a single file must be slightly smaller than 32 MB. Requests over the limit are rejected with HTTP `413` and a message on the page; no partial file is stored. To change it, edit `MAX_UPLOAD_MB` in `compose.yaml` (or the environment for a non-Docker run).

## Build and run

```bash
docker compose build
docker compose up -d --wait
docker compose ps
```

Then open <http://localhost:8080> in a browser. `--wait` returns once the container's health check reports `healthy`.

Inside the container, Gunicorn is the WSGI server; Flask's development server is not used. The container command is:

```bash
gunicorn --bind 0.0.0.0:8080 --workers 2 --threads 4 --timeout 60 --no-control-socket --access-logfile - app:app
```

Access logs go to the container's stdout, so `docker compose logs -f cloudvault` shows requests.

### Run locally without Docker (optional)

There are two ways to run outside Docker: with Flask's development server for quick local development, or with Gunicorn to mirror the container runtime.

The app defaults to `DATA_DIR=/data`. On a normal workstation `/data` may be a real system directory, so override `DATA_DIR` for local runs:

```bash
python3 -m venv .venv
. .venv/bin/activate
pip install -r requirements.txt
DATA_DIR=./data python app.py
```

`./data` is created automatically and is ignored by Git and Docker. The app still listens on `0.0.0.0:8080` and prints a warning that the Flask development server is in use. **This Flask development server is for local development only and is not what the Docker container runs.**

To run locally with Gunicorn instead (same server options as the container, bound to loopback for local use):

```bash
DATA_DIR=./data gunicorn --bind 127.0.0.1:8080 --workers 2 --threads 4 --timeout 60 --no-control-socket --access-logfile - app:app
```

## Uploading and downloading

### In the browser

1. Open <http://localhost:8080>.
2. Use **Choose file** + **Upload** to upload a file. The page redirects back to the file list with a confirmation message.
3. Click **Download** next to any stored file.

### With `curl`

Upload (multipart form field name must be `file`):

```bash
curl -i -F "file=@/path/to/report.pdf" http://localhost:8080/upload
# HTTP/1.1 303 SEE OTHER
# Location: /?uploaded=report.pdf
```

Download:

```bash
curl -fO http://localhost:8080/files/report.pdf
```

Health check:

```bash
curl -i http://localhost:8080/health
# HTTP/1.1 200 OK
# {"status":"ok"}
```

### Endpoints and behavior

| Method & path | Behavior |
| --- | --- |
| `GET /` | Lists stored files (name, size, UTC upload time) with download links and the upload form. `200`, or `503` if the data directory is unavailable. |
| `POST /upload` | Accepts form field `file`. On success stores the file and redirects `303` to `/?uploaded=<name>`. |
| `GET /files/<name>` | Downloads the file as an attachment (`Content-Disposition: attachment`). `404` if it does not exist or the name is not valid. |
| `GET /health` | `200` with `{"status":"ok"}` when `DATA_DIR` exists and is writable; `503` with `{"status":"unhealthy",...}` otherwise. |

Upload handling details:

- **Max size:** request bodies over 32 MB get `413`. The check happens before the body is parsed, and also on unexpected chunked requests via Flask.
- **Filename sanitisation:** names containing `/`, `\`, or NUL are rejected with `400`. Accepted names are normalised with Werkzeug's `secure_filename`, so spaces and unsupported characters may be replaced or removed (for example `my report (final).txt` becomes `my_report_final.txt`). Names that normalise to nothing are rejected. The redirect shows the stored name.
- **Flat storage:** files are always written directly in `DATA_DIR`; path traversal sequences cannot escape it. Downloads only serve canonical names that resolve to a regular file directly inside `DATA_DIR` (symlinks pointing elsewhere get `404`).
- **Empty uploads:** a missing `file` field, an empty filename, or a zero-byte file is rejected with `400`. Uploads are streamed to a hidden temporary file first and atomically moved into place, so a rejected or failed upload never overwrites an existing file.
- **Duplicate names:** uploading a file whose sanitised name already exists **replaces** that file.
- **Other responses:** unknown routes and missing files return `404` (JSON), wrong methods return `405`, and malformed non-multipart upload requests return `400`.

## Persistence

`compose.yaml` mounts the named volume `cloudvault_data` at `/data`:

```yaml
volumes:
  - cloudvault_data:/data
```

- Uploaded files live in the Docker volume, not in the container's writable layer. `docker compose restart`, `docker compose down` followed by `docker compose up -d`, and container recreation all keep the files.
- The volume is created automatically on first `docker compose up`. The image creates `/data` owned by `cloudvault` (UID `10001`), and a fresh named volume inherits that ownership, so the non-root container user can write to it.
- Removing the volume deletes all stored files: `docker compose down -v` (or `docker volume rm <project>_cloudvault_data`).
- If you later swap the named volume for a host bind mount (for example `./data:/data`), make sure the host directory is writable by UID `10001`.
- The app also calls `mkdir(parents=True, exist_ok=True)` on `DATA_DIR` at startup, so the directory is created automatically when it does not exist.

To inspect the volume from the host:

```bash
docker compose exec cloudvault ls -la /data
```

## Stopping the application

```bash
docker compose stop          # stop the container, keep it and the data volume
docker compose down          # stop and remove the container + network, keep the data volume
docker compose down -v       # stop and remove everything, including all uploaded files
```

## Running the unit tests

The application has a standard-library `unittest` suite in `tests/test_app.py` (no extra test dependency beyond `requirements.txt`):

```bash
python3 -m venv .venv
. .venv/bin/activate
pip install -r requirements.txt
python -m unittest discover -s tests -v   # 13 tests; expects all OK
```

## Running the verification steps

These commands build and start the app, then check health, upload, download integrity, persistence across a container restart, and error handling. They use only a temporary directory on the host and a test file that is removed afterwards.

```bash
# 1. Build and start
docker compose build
docker compose up -d --wait
docker compose ps

# 2. Health endpoint
curl -sS -o /dev/null -w 'health: HTTP %{http_code}\n' http://localhost:8080/health

# 3. Upload a test file and verify the listing
TMP="$(mktemp -d)"
printf 'hello cloudvault\n' > "$TMP/hello.txt"
curl -sS -o /dev/null -w 'upload: HTTP %{http_code}\n' \
  -F "file=@$TMP/hello.txt;filename=hello.txt" http://localhost:8080/upload
curl -sS http://localhost:8080/ | grep -o 'hello.txt' | head -1

# 4. Download and compare contents
curl -sS -o "$TMP/downloaded.txt" -w 'download: HTTP %{http_code}\n' \
  http://localhost:8080/files/hello.txt
cmp "$TMP/hello.txt" "$TMP/downloaded.txt" && echo 'contents match'

# 5. Restart the container and confirm the file is still there
docker compose restart
until [ "$(docker inspect -f '{{.State.Health.Status}}' cloudvault)" = "healthy" ]; do sleep 1; done
curl -sS -o "$TMP/after-restart.txt" -w 'after restart: HTTP %{http_code}\n' \
  http://localhost:8080/files/hello.txt
cmp "$TMP/hello.txt" "$TMP/after-restart.txt" && echo 'still matches after restart'

# 6. Invalid and missing-file cases
curl -sS -o /dev/null -w 'traversal upload: HTTP %{http_code}\n' \
  -F "file=@$TMP/hello.txt;filename=../../evil.txt" http://localhost:8080/upload   # expect 400
: > "$TMP/empty.txt"
curl -sS -o /dev/null -w 'empty upload: HTTP %{http_code}\n' \
  -F "file=@$TMP/empty.txt;filename=empty.txt" http://localhost:8080/upload        # expect 400
curl -sS -o /dev/null -w 'missing file: HTTP %{http_code}\n' \
  http://localhost:8080/files/does-not-exist.txt                                  # expect 404
curl -sS -o /dev/null -w 'traversal download: HTTP %{http_code}\n' \
  --path-as-is http://localhost:8080/files/../../etc/passwd                       # expect 404

# 7. Oversized upload (expect 413; needs ~33 MB of free space in /tmp)
head -c $((33 * 1024 * 1024)) /dev/zero > "$TMP/big.bin"
curl -sS -o /dev/null -w 'oversized upload: HTTP %{http_code}\n' \
  -F "file=@$TMP/big.bin;filename=big.bin" http://localhost:8080/upload           # expect 413

# 8. Clean up only the test data created above
docker compose exec cloudvault rm -f /data/hello.txt
rm -rf "$TMP"
```

To stop the app and remove the test volume as well:

```bash
docker compose down -v
```

## Project structure

```
.
├── app.py              # Flask application (routes, validation, health check)
├── templates/
│   └── index.html      # File list, upload form, and download links
├── tests/
│   └── test_app.py     # Unit tests (upload/download, validation, limits, health)
├── requirements.txt    # Pinned Python dependencies (Flask, Gunicorn)
├── Dockerfile          # Image build (python:3.12.16-slim, Gunicorn, non-root user, health check)
├── compose.yaml        # Local Compose: service, port mapping, named volume, health check
├── infra/azure/        # Terraform, cloud-init, Azure Compose, deployment runbook
├── report/             # Technical report (MD/PDF), evidence index, submission checklist
├── screenshots/        # Sanitized Azure/CLI/browser evidence screenshots
├── demo/               # Demo run sheet and existing partial recording
├── PROJECT_STATUS.md   # Completion matrix, Azure state, fixes, tests, remaining tasks
├── .dockerignore       # Keeps caches, secrets, and local data out of the image
├── .gitignore          # Ignores Python caches, virtualenvs, local data, editor files
└── README.md
```

The Azure deployment uses `infra/azure/compose.azure.yaml` instead of the local `compose.yaml` so `/data` is bind-mounted from the attached Azure Managed Disk; see `infra/azure/README.md` for the architecture, Terraform resource list, deployment runbook, and evidence.

## Security notes and limitations

- **No authentication or authorization.** Anyone who can reach port `8080` can list, upload, and download files. There is no user separation and no delete/rename feature.
- **Not production-grade.** The Docker image uses Gunicorn as its WSGI server, but the application still lacks HTTPS, authentication, rate limiting, malware scanning, backups, and other hardening expected of a production service. The Flask development server is only for local development.
- Path traversal and unsafe filenames are rejected or sanitised, and the container runs as a non-root user. These reduce risk but are not a complete security model.
- Uploads are stored as ordinary files and served only as downloads with `Content-Disposition: attachment`; never execute or trust uploaded content.
- **Azure bonus deployment:** NSG rules restrict TCP 22 and TCP 8080 to the administrator's single `/32`, and the storage account disables shared key/anonymous public access with a default-Deny firewall. The app itself still has no authentication or TLS; do not widen the NSG allow-list or upload sensitive data. See `infra/azure/README.md` and `PROJECT_STATUS.md`.
