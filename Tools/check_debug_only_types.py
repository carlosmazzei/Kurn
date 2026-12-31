#!/usr/bin/env python3
"""Fails when code compiled in Release names a type that only exists in Debug.

`Kurn/DebugSupport/` is wrapped in `#if DEBUG`, so a use outside `#if DEBUG` builds in every pull request (all of them
build Debug) and breaks the Release configuration: the weekly hardening lane could not compile its Release tests for
six weeks because one test named `UITestLaunchOptions`. Reads top-level type names and the `#if DEBUG` nesting only.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DEBUG_SUPPORT = "Kurn/DebugSupport"
SCANNED = ("Kurn", "KurnTests", "KurnSwiftDataTests")
TYPE = re.compile(
    r"^(?:(?:public|internal|private|fileprivate|final|indirect|nonisolated|@\w+(?:\([^)]*\))?)\s+)*"
    r"(?:struct|class|enum|protocol|actor|typealias)\s+(\w+)"
)
STRING = re.compile(r'"(?:[^"\\]|\\.)*"')


def release_lines(text: str) -> list[tuple[int, str]]:
    """The lines a Release build compiles, as far as `#if DEBUG`, `#if !DEBUG` and their `#else` decide."""
    # Per open condition: True while the current branch exists only in Debug, and what `#else` makes it.
    stack: list[tuple[bool, bool]] = []
    kept = []
    for number, line in enumerate(text.splitlines(), start=1):
        stripped = line.strip()
        if stripped.startswith("#if"):
            condition = stripped[3:].split("//", 1)[0].strip()
            stack.append((condition == "DEBUG", condition == "!DEBUG"))
        elif stripped.startswith("#else"):  # `#else` and `#elseif`
            if stack:
                stack[-1] = (stack[-1][1], False)
        elif stripped.startswith("#endif"):
            if stack:
                stack.pop()
        elif not any(debug_only for debug_only, _ in stack):
            kept.append((number, line))
    return kept


def debug_only_types(root: Path) -> set[str]:
    everywhere, in_release = set(), set()
    for path in sorted((root / DEBUG_SUPPORT).rglob("*.swift")):
        text = path.read_text(encoding="utf-8")
        everywhere.update(match.group(1) for match in map(TYPE.match, text.splitlines()) if match)
        in_release.update(match.group(1) for match in (TYPE.match(line) for _, line in release_lines(text)) if match)
    return everywhere - in_release


def check(root: Path = ROOT) -> list[str]:
    names = debug_only_types(root)
    if not names:
        return []
    use = re.compile(r"\b(" + "|".join(sorted(names)) + r")\b")
    errors = []
    for directory in SCANNED:
        for path in sorted((root / directory).rglob("*.swift")):
            for number, line in release_lines(path.read_text(encoding="utf-8")):
                match = use.search(STRING.sub('""', line).split("//", 1)[0])
                if match:
                    errors.append(
                        f"::error file={path.relative_to(root)},line={number}::[debug-only-type] {match.group(1)} exists "
                        "only in Debug builds; wrap this use in #if DEBUG so the Release configuration compiles"
                    )
    return errors


if __name__ == "__main__":
    found = check()
    print("\n".join(found) if found else "Debug-only type check passed.")
    sys.exit(1 if found else 0)
