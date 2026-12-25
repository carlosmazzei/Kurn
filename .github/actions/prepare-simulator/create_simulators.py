#!/usr/bin/env python3
"""Creates the simulators named in $DEVICES (one per line) that the runner image does not ship."""

from __future__ import annotations

import json
import os
import subprocess
import sys


def plan(names: list[str], listing: dict) -> list[tuple[str, str, str]]:
    """(name, device type, runtime) of each simulator to create on the newest runtime that supports it."""
    creations = []
    for name in names:
        device_type = next((t["identifier"] for t in listing["devicetypes"] if t["name"] == name), None)
        if device_type is None:
            raise ValueError(f"this Xcode has no simulator device type named {name!r}")
        runtimes = [
            runtime for runtime in listing["runtimes"]
            if runtime["isAvailable"]
            and any(t["identifier"] == device_type for t in runtime.get("supportedDeviceTypes", []))
        ]
        if not runtimes:
            raise ValueError(f"no installed simulator runtime supports {name!r}")
        newest = max(runtimes, key=lambda runtime: [int(part) for part in runtime["version"].split(".")])
        existing = listing["devices"].get(newest["identifier"], [])
        if not any(device["name"] == name and device.get("isAvailable", True) for device in existing):
            creations.append((name, device_type, newest["identifier"]))
    return creations


def main() -> int:
    names = [line.strip() for line in os.environ["DEVICES"].splitlines() if line.strip()]
    listing = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "-j"]))
    try:
        creations = plan(names, listing)
    except ValueError as error:
        print(f"::error::{error}")
        return 1
    for name, device_type, runtime in creations:
        subprocess.check_call(["xcrun", "simctl", "create", name, device_type, runtime])
        print(f"created {name} on {runtime}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
