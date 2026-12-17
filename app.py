"""CloudVault - a minimal file-management web application.

Uploaded files are stored flat in DATA_DIR (default: /data). This is a
coursework application, not a hardened production service: there is no
authentication and uploads are intentionally limited to a simple flat store.
"""

from __future__ import annotations

import os
import tempfile
from datetime import datetime, timezone
from pathlib import Path

from flask import Flask, abort, jsonify, redirect, render_template, request, send_from_directory, url_for
from werkzeug.exceptions import RequestEntityTooLarge
from werkzeug.utils import secure_filename

DEFAULT_DATA_DIR = "/data"
DEFAULT_MAX_UPLOAD_MB = 32
MAX_FILENAME_LENGTH = 255
TEMP_PREFIX = ".upload-"


def _read_max_upload_mb() -> int:
    """Read MAX_UPLOAD_MB from the environment, falling back to 32 MB."""
    raw = os.environ.get("MAX_UPLOAD_MB", str(DEFAULT_MAX_UPLOAD_MB))
    try:
        value = int(raw)
    except ValueError:
        return DEFAULT_MAX_UPLOAD_MB
    return value if value > 0 else DEFAULT_MAX_UPLOAD_MB


def validate_filename(raw_name: str | None) -> tuple[str | None, str | None]:
    """Validate a client-supplied filename and return (safe_name, error).

    Path-like names are rejected outright; everything else is normalised
    with Werkzeug's ``secure_filename`` so only a flat, safe basename is
    ever written to disk.
    """
    if raw_name is None or not raw_name.strip():
        return None, "Please choose a file to upload."

    if "/" in raw_name or "\\" in raw_name or "\x00" in raw_name:
        return None, "Invalid filename: path separators are not allowed."

    candidate = raw_name.strip()
    if candidate in {".", ".."}:
        return None, "Invalid filename."

    safe_name = secure_filename(candidate)
    if not safe_name or safe_name in {".", ".."}:
        return None, "Invalid filename: it is empty or contains only unsupported characters."

    if len(safe_name) > MAX_FILENAME_LENGTH:
        return None, f"Filename is too long (maximum {MAX_FILENAME_LENGTH} characters)."

    return safe_name, None


def create_app() -> Flask:
    app = Flask(__name__)

    data_dir = Path(os.environ.get("DATA_DIR", DEFAULT_DATA_DIR)).resolve()
    max_upload_mb = _read_max_upload_mb()
    max_upload_bytes = max_upload_mb * 1024 * 1024

    # Automatically create the storage directory if it does not exist.
    data_dir.mkdir(parents=True, exist_ok=True)

    app.config.update(
        DATA_DIR=data_dir,
        MAX_CONTENT_LENGTH=max_upload_bytes,
        MAX_UPLOAD_MB=max_upload_mb,
        MAX_UPLOAD_BYTES=max_upload_bytes,
    )

    def list_files() -> list[dict[str, object]]:
        files: list[dict[str, object]] = []
        for entry in sorted(os.scandir(data_dir), key=lambda item: item.name.lower()):
            # Hidden entries are in-progress upload temp files, never user files.
            if entry.name.startswith(".") or not entry.is_file(follow_symlinks=False):
                continue
            try:
                stat = entry.stat(follow_symlinks=False)
            except FileNotFoundError:
                # The file disappeared between listing and stat.
                continue
            files.append(
                {
                    "name": entry.name,
                    "size": stat.st_size,
                    "modified": datetime.fromtimestamp(stat.st_mtime, tz=timezone.utc),
                }
            )
        return files

    def render_index(*, error: str | None = None, notice: str | None = None, status: int = 200):
        if not data_dir.is_dir():
            return "CloudVault storage is unavailable.", 503
        files = list_files()
        if notice is None:
            uploaded = request.args.get("uploaded")
            if uploaded and any(item["name"] == uploaded for item in files):
                notice = f"Uploaded {uploaded} successfully."
        return (
            render_template(
                "index.html",
                files=files,
                error=error,
                notice=notice,
                max_upload_mb=max_upload_mb,
            ),
            status,
        )

    def too_large_response():
        message = f"File is too large. The maximum upload size is {max_upload_mb} MB."
        if request.path == "/upload":
            return render_index(error=message, status=413)
        return jsonify(error=message), 413

    @app.before_request
    def reject_declared_oversized_request():
        """Reject requests that declare a body larger than the limit before parsing."""
        content_length = request.content_length
        if content_length is not None and content_length > max_upload_bytes:
            return too_large_response()
        return None

    @app.get("/")
    def index():
        return render_index()

    @app.post("/upload")
    def upload():
        upload_file = request.files.get("file")
        if upload_file is None:
            return render_index(
                error="No file was selected. Please choose a file and try again.",
                status=400,
            )

        safe_name, filename_error = validate_filename(upload_file.filename)
        if filename_error is not None:
            return render_index(error=filename_error, status=400)

        destination = data_dir / safe_name
        temp_path: Path | None = None
        try:
            # Stream to a temporary file first so a failed or empty upload
            # never truncates an existing file with the same name.
            with tempfile.NamedTemporaryFile(
                mode="wb", dir=data_dir, prefix=TEMP_PREFIX, suffix=".tmp", delete=False
            ) as temp_file:
                temp_path = Path(temp_file.name)
                upload_file.save(temp_file)

            if temp_path.stat().st_size == 0:
                temp_path.unlink(missing_ok=True)
                return render_index(
                    error="The uploaded file is empty. Only non-empty files are accepted.",
                    status=400,
                )

            os.replace(temp_path, destination)
            temp_path = None
        except OSError:
            app.logger.exception("Failed to store upload %r", safe_name)
            return render_index(
                error="The file could not be stored. Please try again.",
                status=500,
            )
        finally:
            if temp_path is not None:
                temp_path.unlink(missing_ok=True)

        return redirect(url_for("index", uploaded=safe_name), code=303)

    @app.get("/files/<path:name>")
    def download(name: str):
        safe_name, filename_error = validate_filename(name)
        # Only serve exact, canonical filenames that the app itself would store.
        if filename_error is not None or safe_name != name:
            abort(404)

        file_path = (data_dir / safe_name).resolve()
        # Defend against symlinks or anything resolving outside the data directory.
        if file_path.parent != data_dir or not file_path.is_file():
            abort(404)

        return send_from_directory(
            data_dir,
            safe_name,
            as_attachment=True,
            download_name=safe_name,
        )

    @app.get("/health")
    def health():
        if not data_dir.is_dir() or not os.access(data_dir, os.W_OK):
            return jsonify(status="unhealthy", detail="storage directory unavailable"), 503
        return jsonify(status="ok"), 200

    @app.errorhandler(RequestEntityTooLarge)
    def handle_request_entity_too_large(_error):
        return too_large_response()

    @app.errorhandler(404)
    def handle_not_found(_error):
        if request.path.startswith("/files/"):
            return jsonify(error="File not found."), 404
        return jsonify(error="Not found."), 404

    return app


app = create_app()


if __name__ == "__main__":
    app.run(
        host=os.environ.get("HOST", "0.0.0.0"),
        port=int(os.environ.get("PORT", "8080")),
        debug=False,
    )
