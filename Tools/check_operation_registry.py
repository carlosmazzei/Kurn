#!/usr/bin/env python3
#
# OF0: an operation the person waits for must tell them how it ended and leave
# a reliability event. `Tools/operation_registry.json` lists the coordinators
# that do; this check fails when a listed coordinator stops publishing an
# `OperationOutcome` or stops recording its operation through `OperationScope`,
# or when its operation name no longer appears in it. It reads source text,
# like `check_static_policy.py`, so it proves the wiring exists, not that the
# outcome is right (the coordinators' own tests do that).

from __future__ import annotations

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
REGISTRY = ROOT / "Tools" / "operation_registry.json"

PUBLISHES = re.compile(r"\bOperationOutcome\b")
RECORDS = re.compile(r"\bOperationScope\.begin\(")


def strip_comments(source: str) -> str:
    return "\n".join(line.split("//", 1)[0] for line in source.splitlines())


def check(registry_path: Path = REGISTRY, root: Path = ROOT) -> list[str]:
    try:
        registry = json.loads(registry_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as error:
        return [f"::error file={registry_path}::[operation-registry] unreadable registry: {error}"]
    if registry.get("format") != "kurn.operation-registry" or registry.get("version") != 1:
        return [f"::error file={registry_path}::[operation-registry] unknown format or version"]
    problems: list[str] = []
    seen: set[str] = set()
    for entry in registry.get("operations", []):
        operation = entry.get("operation", "")
        coordinator = entry.get("coordinator", "")
        if not operation or not coordinator:
            problems.append(f"::error file={registry_path}::[operation-registry] an entry needs operation and coordinator")
            continue
        if operation in seen:
            problems.append(f"::error file={registry_path}::[operation-registry] duplicate operation {operation}")
        seen.add(operation)
        path = root / coordinator
        if not path.is_file():
            problems.append(f"::error file={registry_path}::[operation-registry] {operation}: {coordinator} does not exist")
            continue
        code = strip_comments(path.read_text(encoding="utf-8"))
        if not PUBLISHES.search(code):
            problems.append(f"::error file={coordinator}::[operation-registry] {operation} never publishes an OperationOutcome")
        if not RECORDS.search(code):
            problems.append(f"::error file={coordinator}::[operation-registry] {operation} never records an OperationScope event")
        if f'"{operation}"' not in code:
            problems.append(f"::error file={coordinator}::[operation-registry] the operation name \"{operation}\" is not used here")
    return problems


def main() -> int:
    problems = check()
    for problem in problems:
        print(problem)
    if problems:
        print(f"\noperation registry check failed with {len(problems)} problem(s).", file=sys.stderr)
        return 1
    print("Operation registry check passed.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
