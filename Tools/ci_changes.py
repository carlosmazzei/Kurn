#!/usr/bin/env python3
#
# Decides whether a pull request can skip the macOS build and simulator test jobs of `iOS CI`: when every
# changed path is documentation or Linux-only tooling (see NON_APP_DIRECTORIES).
#
# Reads the changed paths (one per line) from stdin and prints `app=false` when every one of them is
# documentation that no Xcode target compiles, bundles or reads in a test; `app=true` otherwise, and also
# when the list is empty, so a diff this cannot read never skips a test. The Linux jobs (lint, static
# policy, package tests) always run: they are cheap, and some of them read documentation
# (`Tools/check_native_harness_contracts.py` checks `docs/contracts`).
#
# The app targets are file-system-synchronized groups, so any file under a target directory may be bundled:
# a Markdown file there is not documentation for this purpose.

from __future__ import annotations

import re
import sys

TARGET_DIRECTORIES = {
    "Kurn", "KurnWatch", "KurnLiveActivityExtension",
    "KurnTests", "KurnSwiftDataTests", "KurnUITests", "KurnWatchUITests",
}
PACKAGE_CODE = re.compile(r"^Packages/[^/]+/(Sources|Tests)/")
DOCUMENTATION_FILES = {"LICENSE", ".github/CODEOWNERS", ".github/FUNDING.yml"}
DOCUMENTATION_DIRECTORIES = ("docs/", ".github/ISSUE_TEMPLATE/")
# Files no Xcode target compiles and no macOS job runs: the Linux-only repository tooling, release
# automation and the other workflows. The exceptions are what the macOS jobs themselves execute
# (the workflow, the coverage/crash-report scripts their jobs and composite actions call);
# `Tools/tests/test_ci_changes.py` reads swift.yml and fails when this list and those jobs diverge.
NON_APP_DIRECTORIES = ("Tools/", "fastlane/", "scripts/", ".github/workflows/")
APP_JOB_FILES = {
    ".github/workflows/swift.yml",
    "Tools/xccov_to_lcov.py", "Tools/coverage_report.py", "Tools/coverage_gate.py", "Tools/lcov.py",
    "Tools/summarize_crash_reports.py",
}


def is_documentation(path: str) -> bool:
    if path in DOCUMENTATION_FILES or path.startswith(DOCUMENTATION_DIRECTORIES):
        return True
    if path.startswith(NON_APP_DIRECTORIES):
        return path not in APP_JOB_FILES
    if not path.endswith(".md"):
        return False
    return path.split("/", 1)[0] not in TARGET_DIRECTORIES and not PACKAGE_CODE.match(path)


def needs_app_jobs(paths: list[str]) -> bool:
    return not paths or not all(is_documentation(path) for path in paths)


def main() -> int:
    paths = [line.strip() for line in sys.stdin if line.strip()]
    print(f"app={'true' if needs_app_jobs(paths) else 'false'}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
