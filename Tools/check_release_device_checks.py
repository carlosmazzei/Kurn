#!/usr/bin/env python3
"""Refuses to submit a version nobody recorded testing on a physical device.

`docs/release-device-checks.json` holds, per version, the device that ran it and the result of each required check.
The checks are the ones no simulator reproduces; docs/release-physical-checklist.md describes them. The release jobs run
this against the file on `main`, because the build being tested is the tag's, so its record is always written after it.

    python3 Tools/check_release_device_checks.py --version 2.5.0 [--file path]

Without `--version` it only checks that the file is well formed (static-policy does).
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

RECORDS = Path(__file__).resolve().parents[1] / "docs" / "release-device-checks.json"
FORMAT = "kurn.release-device-checks"
CHECKS = (
    "phone_call",
    "screen_lock",
    "force_quit",
    "storage_full",
    "bluetooth_disconnect",
    "watch_reconnect",
    "long_background_recording",
    "first_model_load",
)
WAIVER = re.compile(r"waived: \S.{9,}")


def record_errors(version: str, record) -> list[str]:
    if not isinstance(record, dict):
        return [f"{version}: the record must be an object"]
    errors = []
    if not re.fullmatch(r"\d{4}-\d{2}-\d{2}", str(record.get("date", ""))):
        errors.append(f"{version}: `date` must be yyyy-mm-dd")
    for field in ("device", "os", "build"):
        if not str(record.get(field, "")).strip():
            errors.append(f"{version}: `{field}` is missing")
    checks = record.get("checks")
    checks = checks if isinstance(checks, dict) else {}
    for name in CHECKS:
        result = checks.get(name)
        if result != "passed" and not (isinstance(result, str) and WAIVER.fullmatch(result)):
            errors.append(f"{version}: `{name}` must be \"passed\" or \"waived: <reason>\", got {result!r}")
    errors += [f"{version}: `{name}` is not a known check" for name in sorted(set(checks) - set(CHECKS))]
    return errors


def check(text: str, version: str | None = None) -> list[str]:
    try:
        document = json.loads(text)
    except ValueError as error:
        return [f"not valid JSON: {error}"]
    if not isinstance(document, dict) or document.get("format") != FORMAT or not isinstance(document.get("versions"), dict):
        return [f"expected an object with format {FORMAT!r} and `versions`"]
    versions = document["versions"]
    errors = [error for name, record in versions.items() for error in record_errors(name, record)]
    if version is not None:
        errors = [error for error in errors if error.startswith(f"{version}: ")]
        if version not in versions:
            errors = [f"{version}: no device test is recorded in docs/release-device-checks.json on main; run "
                      "docs/release-physical-checklist.md, record it, then re-run this job"]
    return errors


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--version")
    parser.add_argument("--file", type=Path, default=RECORDS)
    args = parser.parse_args()
    errors = check(args.file.read_text(encoding="utf-8"), args.version)
    for error in errors:
        print(f"::error::{error}")
    if not errors:
        print(f"Device checks {'recorded for ' + args.version if args.version else 'file is well formed'}.")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
