import io
import unittest
import urllib.error
from unittest.mock import patch

from app_health_checker import check_endpoint, main


class _FakeResponse:
    def __init__(self, code: int):
        self._code = code

    def getcode(self) -> int:
        return self._code

    def __enter__(self):
        return self

    def __exit__(self, exc_type, exc, tb):
        return False


class AppHealthCheckerTests(unittest.TestCase):
    def test_200_is_up(self):
        with patch("urllib.request.urlopen", return_value=_FakeResponse(200)):
            res = check_endpoint("http://localhost:4499", retries=0)
        self.assertEqual(res.status, "up")
        self.assertEqual(res.http_code, 200)

    def test_302_is_up(self):
        err = urllib.error.HTTPError(
            "http://localhost:4499", 302, "Found", {}, io.BytesIO(b"")
        )
        with patch("urllib.request.urlopen", side_effect=err):
            res = check_endpoint("http://localhost:4499", retries=0)
        self.assertEqual(res.status, "up")
        self.assertEqual(res.http_code, 302)

    def test_404_is_down(self):
        err = urllib.error.HTTPError(
            "http://localhost:4499/missing", 404, "Not Found", {}, io.BytesIO(b"")
        )
        with patch("urllib.request.urlopen", side_effect=err):
            res = check_endpoint("http://localhost:4499/missing", retries=0)
        self.assertEqual(res.status, "down")
        self.assertEqual(res.http_code, 404)

    def test_503_is_down(self):
        err = urllib.error.HTTPError(
            "http://localhost:4499", 503, "Service Unavailable", {}, io.BytesIO(b"")
        )
        with patch("urllib.request.urlopen", side_effect=err):
            res = check_endpoint("http://localhost:4499", retries=0)
        self.assertEqual(res.status, "down")
        self.assertEqual(res.http_code, 503)

    def test_connection_error_is_down(self):
        with patch(
            "urllib.request.urlopen",
            side_effect=urllib.error.URLError("Connection refused"),
        ):
            res = check_endpoint("http://localhost:4499", retries=0)
        self.assertEqual(res.status, "down")
        self.assertIsNone(res.http_code)

    def test_cli_exit_codes(self):
        with patch("urllib.request.urlopen", return_value=_FakeResponse(200)):
            rc_ok = main(["--url", "http://localhost:4499", "--retries", "0", "--json"])

        with patch(
            "urllib.request.urlopen",
            side_effect=urllib.error.URLError("Connection refused"),
        ):
            rc_fail = main(["--url", "http://localhost:4499", "--retries", "0", "--json"])

        self.assertEqual(rc_ok, 0)
        self.assertEqual(rc_fail, 1)


if __name__ == "__main__":
    unittest.main()
