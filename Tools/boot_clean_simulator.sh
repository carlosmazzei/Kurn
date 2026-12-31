#!/bin/bash
# Erases the simulator named $DEVICE_NAME, boots it and waits until it is ready. Run it on macOS after the build and
# before UI tests: on a cold simulator the first launch can stall until XCTest gives up, which says nothing about them.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
udid=$(python3 "$root/.github/actions/prepare-simulator/find_simulator.py")
xcrun simctl shutdown "$udid" 2>/dev/null || true
xcrun simctl erase "$udid"
xcrun simctl boot "$udid" || true
xcrun simctl bootstatus "$udid" -b
