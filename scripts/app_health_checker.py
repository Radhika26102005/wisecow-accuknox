#!/usr/bin/env python3
"""Check HTTP/HTTPS application uptime using response status codes."""

import argparse
import json
import logging
import ssl
import sys
import time
import urllib.error
import urllib.request
from dataclasses import asdict, dataclass
from pathlib import Path
from typing import List, Optional


@dataclass
class CheckResult:
    url: str
    status: str  # "up" or "down"
    http_code: Optional[int]
    response_time_ms: float
    detail: str


def is_healthy_status(code: int) -> bool:
    """Treat 2xx and 3xx responses as functioning ('up')."""
    return 200 <= code < 400


def check_endpoint(
    url: str,
    timeout: float = 5.0,
    retries: int = 1,
    insecure: bool = False,
) -> CheckResult:
    """Probe a URL and return its status ('up' or 'down') with HTTP code and latency."""
    ssl_ctx = None
    if insecure and url.lower().startswith("https://"):
        ssl_ctx = ssl.create_default_context()
        ssl_ctx.check_hostname = False
        ssl_ctx.verify_mode = ssl.CERT_NONE

    last_result: Optional[CheckResult] = None

    for attempt in range(retries + 1):
        start = time.monotonic()
        req = urllib.request.Request(url, method="GET")
        try:
            with urllib.request.urlopen(req, timeout=timeout, context=ssl_ctx) as resp:
                elapsed_ms = round((time.monotonic() - start) * 1000, 2)
                code = resp.getcode()
                status = "up" if is_healthy_status(code) else "down"
                result = CheckResult(
                    url=url,
                    status=status,
                    http_code=code,
                    response_time_ms=elapsed_ms,
                    detail=f"HTTP {code}",
                )
        except urllib.error.HTTPError as err:
            elapsed_ms = round((time.monotonic() - start) * 1000, 2)
            # HTTPError is raised for 4xx/5xx responses (and unhandled redirects).
            status = "up" if is_healthy_status(err.code) else "down"
            result = CheckResult(
                url=url,
                status=status,
                http_code=err.code,
                response_time_ms=elapsed_ms,
                detail=f"HTTP {err.code} {err.reason}",
            )
        except (urllib.error.URLError, TimeoutError, OSError) as err:
            elapsed_ms = round((time.monotonic() - start) * 1000, 2)
            reason = getattr(err, "reason", err)
            result = CheckResult(
                url=url,
                status="down",
                http_code=None,
                response_time_ms=elapsed_ms,
                detail=f"Connection failed: {reason}",
            )

        last_result = result
        if result.status == "up":
            return result
        if attempt < retries:
            time.sleep(0.5)

    assert last_result is not None
    return last_result


def configure_logging(log_file: Optional[str]) -> logging.Logger:
    logger = logging.getLogger("app_health_checker")
    logger.setLevel(logging.INFO)
    logger.handlers.clear()

    formatter = logging.Formatter("%(asctime)s [%(levelname)s] %(message)s")

    stream_handler = logging.StreamHandler(sys.stdout)
    stream_handler.setFormatter(formatter)
    logger.addHandler(stream_handler)

    if log_file:
        path = Path(log_file)
        path.parent.mkdir(parents=True, exist_ok=True)
        file_handler = logging.FileHandler(path, encoding="utf-8")
        file_handler.setFormatter(formatter)
        logger.addHandler(file_handler)

    return logger


def load_urls(cli_urls: List[str], urls_file: Optional[str]) -> List[str]:
    urls = list(cli_urls)
    if urls_file:
        for line in Path(urls_file).read_text(encoding="utf-8").splitlines():
            stripped = line.strip()
            if stripped and not stripped.startswith("#"):
                urls.append(stripped)
    return urls


def parse_args(argv: Optional[List[str]] = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Check application uptime using HTTP status codes."
    )
    parser.add_argument(
        "--url",
        action="append",
        default=[],
        help="Target URL to check (can be passed multiple times).",
    )
    parser.add_argument(
        "--urls-file",
        help="File containing one URL per line.",
    )
    parser.add_argument(
        "--timeout",
        type=float,
        default=5.0,
        help="Request timeout in seconds (default: 5.0).",
    )
    parser.add_argument(
        "--retries",
        type=int,
        default=1,
        help="Retries before marking an endpoint down (default: 1).",
    )
    parser.add_argument(
        "--insecure",
        action="store_true",
        help="Skip TLS certificate verification (useful for self-signed certs).",
    )
    parser.add_argument(
        "--log-file",
        default="logs/app_health.log",
        help="Path to write health check logs (default: logs/app_health.log).",
    )
    parser.add_argument(
        "--json",
        action="store_true",
        help="Print JSON output instead of formatted log lines.",
    )
    return parser.parse_args(argv)


def main(argv: Optional[List[str]] = None) -> int:
    args = parse_args(argv)
    urls = load_urls(args.url, args.urls_file)
    if not urls:
        urls = ["http://localhost:4499"]

    results = [
        check_endpoint(
            url,
            timeout=args.timeout,
            retries=args.retries,
            insecure=args.insecure,
        )
        for url in urls
    ]

    if args.json:
        print(json.dumps([asdict(r) for r in results], indent=2))
    else:
        logger = configure_logging(args.log_file)
        for res in results:
            level = logging.INFO if res.status == "up" else logging.ERROR
            logger.log(
                level,
                "%s -> %s (%s, %.2f ms)",
                res.url,
                res.status.upper(),
                res.detail,
                res.response_time_ms,
            )

    return 0 if all(r.status == "up" for r in results) else 1


if __name__ == "__main__":
    sys.exit(main())
