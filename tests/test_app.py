"""Unit tests for CloudVault's Flask application.

Uses only the Python standard library ``unittest`` module plus Flask's test
client, so no extra test dependency is required beyond requirements.txt.

Run with:
    DATA_DIR=... not required; each test sets its own temporary DATA_DIR.
    python -m unittest discover -s tests -v
"""

from __future__ import annotations

import importlib
import io
import os
import tempfile
import unittest
from pathlib import Path


class CloudVaultTestCase(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp = tempfile.TemporaryDirectory(prefix="cloudvault-test-")
        cls.data_dir = Path(cls._tmp.name) / "data"
        os.environ["DATA_DIR"] = str(cls.data_dir)
        cls.app_module = importlib.import_module("app")
        cls.app_module.app.config.update(TESTING=True)

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()
        os.environ.pop("DATA_DIR", None)

    def setUp(self) -> None:
        # Each test gets an empty data directory while the app keeps using
        # the same resolved DATA_DIR created at import time.
        for path in self.data_dir.iterdir():
            if path.is_file():
                path.unlink()
        self.client = self.app_module.app.test_client()

    def upload(self, filename: str, content: bytes = b"hello\n", field: str = "file"):
        return self.client.post(
            "/upload",
            data={field: (io.BytesIO(content), filename)},
            content_type="multipart/form-data",
        )

    def test_health_ok(self):
        response = self.client.get("/health")
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.get_json(), {"status": "ok"})

    def test_index_empty(self):
        response = self.client.get("/")
        self.assertEqual(response.status_code, 200)
        self.assertIn(b"CloudVault", response.data)
        self.assertIn(b"No files have been uploaded yet", response.data)

    def test_upload_download_roundtrip(self):
        response = self.upload("hello.txt", b"hello cloudvault\n")
        self.assertEqual(response.status_code, 303)
        self.assertIn("/?uploaded=hello.txt", response.headers["Location"])
        self.assertTrue((self.data_dir / "hello.txt").is_file())

        index = self.client.get(response.headers["Location"])
        self.assertIn(b"hello.txt", index.data)
        self.assertIn(b"Uploaded hello.txt successfully", index.data)

        download = self.client.get("/files/hello.txt")
        self.assertEqual(download.status_code, 200)
        self.assertEqual(download.data, b"hello cloudvault\n")
        self.assertIn("attachment", download.headers["Content-Disposition"])
        download.close()

    def test_filename_is_sanitized(self):
        response = self.upload("my report (final).txt", b"content")
        self.assertEqual(response.status_code, 303)
        self.assertIn("my_report_final.txt", response.headers["Location"])
        self.assertTrue((self.data_dir / "my_report_final.txt").is_file())

    def test_path_like_names_rejected(self):
        for bad_name in ("../../evil.txt", "dir/file.txt", ".."):
            response = self.upload(bad_name, b"x")
            self.assertEqual(response.status_code, 400, bad_name)
            self.assertFalse((Path(self._tmp.name) / "evil.txt").exists())

        # Some multipart parsers strip backslashes before the app sees them.
        # Either way the stored name must stay a flat basename inside DATA_DIR.
        response = self.upload("..\\evil.txt", b"x")
        self.assertIn(response.status_code, (303, 400))
        stored = list(self.data_dir.iterdir())
        for item in stored:
            self.assertEqual(item.parent, self.data_dir)
            self.assertNotIn("/", item.name)
            self.assertNotIn("\\", item.name)

    def test_validate_filename_direct(self):
        validate = self.app_module.validate_filename
        for bad_name in ("..\\evil.txt", "dir/file.txt", "bad\x00name.txt", "..", "", None):
            safe, error = validate(bad_name)
            self.assertIsNone(safe, repr(bad_name))
            self.assertIsNotNone(error, repr(bad_name))

    def test_empty_upload_rejected(self):
        response = self.upload("empty.txt", b"")
        self.assertEqual(response.status_code, 400)
        self.assertFalse((self.data_dir / "empty.txt").exists())

    def test_missing_file_field_rejected(self):
        response = self.upload("not-sent.txt", b"x", field="wrong_field")
        self.assertEqual(response.status_code, 400)

    def test_upload_replaces_existing_atomically(self):
        self.assertEqual(self.upload("same.txt", b"first").status_code, 303)
        self.assertEqual(self.upload("same.txt", b"second").status_code, 303)
        self.assertEqual((self.data_dir / "same.txt").read_bytes(), b"second")

    def test_download_missing_returns_404_json(self):
        response = self.client.get("/files/missing.txt")
        self.assertEqual(response.status_code, 404)
        self.assertEqual(response.get_json(), {"error": "File not found."})

    def test_download_noncanonical_name_rejected(self):
        (self.data_dir / "valid.txt").write_bytes(b"ok")
        for path in ("/files/../valid.txt", "/files/a/../valid.txt", "/files/..%2Fvalid.txt"):
            response = self.client.get(path)
            self.assertEqual(response.status_code, 404, path)

    def test_oversized_declared_request_returns_413(self):
        response = self.client.post(
            "/upload",
            data=b"",
            content_type="multipart/form-data; boundary=test",
            environ_overrides={"CONTENT_LENGTH": str(64 * 1024 * 1024)},
        )
        self.assertEqual(response.status_code, 413)
        self.assertIn(b"maximum upload size", response.data)

    def test_symlink_escape_rejected(self):
        outside = Path(self._tmp.name) / "outside.txt"
        outside.write_bytes(b"secret")
        link = self.data_dir / "escape.txt"
        try:
            link.symlink_to(outside)
        except (OSError, NotImplementedError):
            self.skipTest("symlinks unavailable")
        response = self.client.get("/files/escape.txt")
        self.assertEqual(response.status_code, 404)


if __name__ == "__main__":
    unittest.main()
