#!/usr/bin/env python3
"""Prints the UDID of the simulator named $DEVICE_NAME on the newest installed runtime that has it."""

from __future__ import annotations

import json
import os
import subprocess
import sys


def find(name: str, listing: dict) -> str | None:
    """Ordered by the runtime's stated version: its identifier may name a device (`…iOS-iPhone19…`), not a version."""
    runtimes = sorted(
        (runtime for runtime in listing["runtimes"] if runtime["isAvailable"]),
        key=lambda runtime: [int(part) for part in runtime["version"].split(".")],
        reverse=True,
    )
    for runtime in runtimes:
        for device in listing["devices"].get(runtime["identifier"], []):
            if device["name"] == name and device.get("isAvailable", True):
                return device["udid"]
    return None


def main() -> int:
    name = os.environ["DEVICE_NAME"]
    udid = find(name, json.loads(subprocess.check_output(["xcrun", "simctl", "list", "-j"])))
    if udid is None:
        print(f"::error::no available simulator named {name!r}", file=sys.stderr)
        return 1
    print(udid)
    return 0


if __name__ == "__main__":
    sys.exit(main())
