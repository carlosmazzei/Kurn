#!/usr/bin/env python3
"""Check localization table parity and literal localization references."""

import argparse
import ast
import plistlib
import re
from pathlib import Path


LANGUAGES = ("en", "pt-BR", "es", "fr", "de", "it", "zh-Hans")
RESOURCE_ROOTS = (
    Path("Kurn/Resources"),
    Path("KurnWatch"),
    Path("KurnLiveActivityExtension"),
)
CODE_SOURCE_ROOTS = {
    "Kurn": (Path("Kurn"), Path("Packages/KurnCore/Sources"), Path("Packages/KurnKnowledge/Sources")),
    "KurnWatch": (Path("KurnWatch"),),
    "KurnLiveActivityExtension": (Path("KurnLiveActivityExtension"),),
}
CODE_RESOURCE_ROOTS = {
    "Kurn": Path("Kurn/Resources"),
    "KurnWatch": Path("KurnWatch"),
    "KurnLiveActivityExtension": Path("KurnLiveActivityExtension"),
}

_SHARED_THEME = tuple(
    Path("Kurn/DesignSystem") / name for name in ("Theme.swift", "Theme+Layout.swift", "Theme+Stage.swift")
)
# These app sources have explicit file references in Kurn.xcodeproj/project.pbxproj.
SHARED_SOURCE_TARGETS = {
    "KurnLiveActivityExtension": (
        Path("Kurn/Infrastructure/RecordingActivityAttributes.swift"),
        Path("Kurn/AppIntents/StartRecordingIntent.swift"),
        Path("Kurn/AppIntents/RecordingControlIntent.swift"),
        *_SHARED_THEME,
    ),
    "KurnWatch": (
        Path("Kurn/Services/WatchSessionProtocol.swift"),
        Path("Kurn/Services/RecordingControl/WatchRemoteSession.swift"),
        *_SHARED_THEME,
    ),
}

_QUOTED_STRING = r'"(?:\\.|[^"\\])*"'
_ENTRY = re.compile(rf'^\s*({_QUOTED_STRING})\s*=\s*({_QUOTED_STRING})\s*;\s*$')
_SWIFT_STRING = re.compile(_QUOTED_STRING)
_CODE_KEY_PATTERNS = (
    re.compile(rf'NSLocalizedString\s*\(\s*(?P<literal>{_QUOTED_STRING})'),
    re.compile(rf'String\s*\(\s*localized\s*:\s*(?P<literal>{_QUOTED_STRING})'),
    re.compile(rf'LocalizedStringResource\s*\(\s*(?P<literal>{_QUOTED_STRING})'),
    re.compile(rf':\s*LocalizedStringResource\s*=\s*(?P<literal>{_QUOTED_STRING})'),
    re.compile(rf'IntentDescription\s*\(\s*(?P<literal>{_QUOTED_STRING})'),
    re.compile(rf'shortTitle\s*:\s*(?P<literal>{_QUOTED_STRING})'),
)
_SWIFTUI_KEY_PATTERNS = (
    re.compile(rf'\bText\s*\(\s*(?P<literal>{_QUOTED_STRING})'),
    re.compile(rf'\bLocalizedStringKey\s*\(\s*(?P<literal>{_QUOTED_STRING})'),
)
_SWIFTUI_LOCALIZATION_KEY = re.compile(r"^[a-z0-9_]+(?:\.[A-Za-z0-9_]+)+$")
_ACCESSIBILITY_ID_CALL = re.compile(rf'\.accessibilityIdentifier\s*\(\s*{_QUOTED_STRING}\s*\)')
_KEY_LITERAL_ANYWHERE = re.compile(r'"([a-z0-9_]+(?:\.[A-Za-z0-9_]+)+)"')
_CONCAT_PREFIX = re.compile(r'"([a-z0-9_]+(?:\.[A-Za-z0-9_]+)*\.)"\s*\+')
_INTERP_PREFIX = re.compile(r'"([a-z0-9_]+(?:\.[A-Za-z0-9_]+)*\.)\\\(')
_PLURAL_HELPER = re.compile(r'\\\([^)]+\)\.(?:(?:one|other)"|\\\([^)]*"one"[^)]*"other")')
_PHRASES_ARRAY = re.compile(r'phrases\s*:\s*\[(.*?)\]', re.DOTALL)
_APPLICATION_NAME = r"\(.applicationName)"
_APPLICATION_NAME_MARKER = "${applicationName}"


def _root_path(root):
    return Path(root).resolve()


def _locale_directories(base):
    return {
        path.name[:-6]: path
        for path in base.glob("*.lproj")
        if path.is_dir() and path.name != "Base.lproj"
    }


def _relative_path(path, root):
    try:
        return Path(path).resolve().relative_to(_root_path(root)).as_posix()
    except ValueError:
        return Path(path).as_posix()


def _strip_comments(contents):
    output = []
    index = 0
    state = "normal"
    while index < len(contents):
        current = contents[index]
        following = contents[index + 1] if index + 1 < len(contents) else ""
        if state == "string":
            output.append(current)
            if current == "\\" and following:
                output.append(following)
                index += 2
                continue
            if current == '"':
                state = "normal"
        elif state == "line":
            if current == "\n":
                output.append(current)
                state = "normal"
            else:
                output.append(" ")
        elif state == "block":
            if current == "*" and following == "/":
                output.extend((" ", " "))
                index += 2
                state = "normal"
                continue
            output.append("\n" if current == "\n" else " ")
        elif current == '"' :
            output.append(current)
            state = "string"
        elif current == "/" and following == "/":
            output.extend((" ", " "))
            index += 2
            state = "line"
            continue
        elif current == "/" and following == "*":
            output.extend((" ", " "))
            index += 2
            state = "block"
            continue
        else:
            output.append(current)
        index += 1
    return "".join(output)


def _decode_string(token):
    try:
        return ast.literal_eval(token)
    except (SyntaxError, ValueError):
        return token[1:-1]


def parse_strings(contents):
    """Return parsed key/value pairs and source-line parse/duplicate errors."""
    parsed = {}
    problems = []
    for line_number, line in enumerate(_strip_comments(contents).splitlines(), 1):
        if not line.strip():
            continue
        match = _ENTRY.fullmatch(line)
        if not match:
            problems.append(f"line {line_number}: expected a quoted key/value entry")
            continue
        key = _decode_string(match.group(1))
        value = _decode_string(match.group(2))
        if key in parsed:
            problems.append(f"line {line_number}: duplicate key {key!r}")
        parsed[key] = value
    return parsed, problems


def _load_strings(path, root, problems):
    if not path.is_file():
        problems.append((_relative_path(path, root), "missing .strings file"))
        return {}
    try:
        contents = path.read_text(encoding="utf-8")
    except OSError as error:
        problems.append((_relative_path(path, root), f"cannot read file: {error}"))
        return {}
    parsed, parse_problems = parse_strings(contents)
    for problem in parse_problems:
        problems.append((_relative_path(path, root), problem))
    for key, value in parsed.items():
        if value == "":
            problems.append((_relative_path(path, root), f"empty value for key {key!r}"))
    return parsed


def check_tables(root):
    root = _root_path(root)
    problems = []
    for resource_root in RESOURCE_ROOTS:
        base = root / resource_root
        english_directory = base / "en.lproj"
        if not english_directory.is_dir():
            problems.append((_relative_path(english_directory, root), "missing en.lproj directory"))
            continue

        english_tables = {path.name: path for path in english_directory.glob("*.strings")}
        english_values = {
            name: _load_strings(path, root, problems)
            for name, path in english_tables.items()
        }

        localized_directories = _locale_directories(base)
        for language in LANGUAGES:
            if language not in localized_directories:
                directory = base / f"{language}.lproj"
                problems.append((_relative_path(directory, root), "missing localization directory"))

        for language, directory in sorted(localized_directories.items()):
            if language == "en":
                continue
            localized_tables = {path.name: path for path in directory.glob("*.strings")}
            for table_name in sorted(english_tables.keys() - localized_tables.keys()):
                problems.append((
                    _relative_path(directory / table_name, root),
                    f"missing table present in en.lproj: {table_name}",
                ))
            for table_name in sorted(localized_tables.keys() - english_tables.keys()):
                problems.append((
                    _relative_path(localized_tables[table_name], root),
                    f"table is missing from en.lproj: {table_name}",
                ))
            for table_name in sorted(english_tables.keys() & localized_tables.keys()):
                localized_values = _load_strings(localized_tables[table_name], root, problems)
                english_keys = set(english_values[table_name])
                localized_keys = set(localized_values)
                if english_keys != localized_keys:
                    missing = sorted(english_keys - localized_keys)
                    extra = sorted(localized_keys - english_keys)
                    details = []
                    if missing:
                        details.append(f"missing keys: {', '.join(missing)}")
                    if extra:
                        details.append(f"extra keys: {', '.join(extra)}")
                    problems.append((
                        _relative_path(localized_tables[table_name], root),
                        f"key set differs from en.lproj/{table_name} ({'; '.join(details)})",
                    ))
    return problems


def _english_localizable_keys(root, resource_root, problems):
    path = root / resource_root / "en.lproj" / "Localizable.strings"
    return set(_load_strings(path, root, problems))


def _swift_literal_value(token):
    return _decode_string(token)


def _target_source_files(root, problems=None):
    target_sources = {}
    for target, source_roots in CODE_SOURCE_ROOTS.items():
        target_sources[target] = sorted(
            source
            for source_root in source_roots
            for source in (root / source_root).rglob("*.swift")
        )

    for target, shared_paths in SHARED_SOURCE_TARGETS.items():
        for shared_path in shared_paths:
            full_path = root / shared_path
            if not full_path.is_file():
                if problems is not None:
                    problems.append((_relative_path(full_path, root), "listed shared source file does not exist"))
            elif full_path not in target_sources[target]:
                target_sources[target].append(full_path)
    return target_sources


def check_code_keys(root):
    root = _root_path(root)
    problems = []
    target_sources = _target_source_files(root, problems)

    for target, source_files in target_sources.items():
        resource_root = CODE_RESOURCE_ROOTS[target]
        english_keys = _english_localizable_keys(root, resource_root, problems)
        for source in source_files:
            try:
                contents = source.read_text(encoding="utf-8")
            except OSError as error:
                problems.append((_relative_path(source, root), f"cannot read source file: {error}"))
                continue
            for patterns, key_only in (
                (_CODE_KEY_PATTERNS, False),
                (_SWIFTUI_KEY_PATTERNS, True),
            ):
                for pattern in patterns:
                    for match in pattern.finditer(contents):
                        token = match.group("literal")
                        if r"\(" in token or contents[match.end():].lstrip().startswith("+"):
                            continue
                        key = _swift_literal_value(token)
                        if key_only and not _SWIFTUI_LOCALIZATION_KEY.fullmatch(key):
                            continue
                        if key not in english_keys:
                            problems.append((
                                _relative_path(source, root),
                                f"literal localization key {key!r} is missing from "
                                f"{resource_root}/en.lproj/Localizable.strings",
                            ))
    return problems


def check_unused_keys(root):
    """Return warning tuples for Localizable.strings keys not referenced in Swift sources."""
    root = _root_path(root)
    warnings = []
    target_sources = _target_source_files(root)

    for target, source_files in target_sources.items():
        resource_root = CODE_RESOURCE_ROOTS[target]
        english_path = root / resource_root / "en.lproj" / "Localizable.strings"
        if not english_path.is_file():
            continue
        parsed, _ = parse_strings(english_path.read_text(encoding="utf-8"))
        if not parsed:
            continue

        literals = set()
        dynamic_prefixes = set()
        has_plural_helper = False
        for source in source_files:
            try:
                contents = source.read_text(encoding="utf-8")
            except OSError:
                continue
            searchable = _ACCESSIBILITY_ID_CALL.sub("", contents)
            for match in _KEY_LITERAL_ANYWHERE.finditer(searchable):
                literals.add(match.group(1))
            for match in _CONCAT_PREFIX.finditer(searchable):
                dynamic_prefixes.add(match.group(1))
            for match in _INTERP_PREFIX.finditer(searchable):
                dynamic_prefixes.add(match.group(1))
            if _PLURAL_HELPER.search(searchable):
                has_plural_helper = True

        relative_english = _relative_path(english_path, root)
        for key in sorted(parsed):
            if key in literals:
                continue
            if any(key.startswith(prefix) for prefix in dynamic_prefixes):
                continue
            if has_plural_helper and (key.endswith(".one") or key.endswith(".other")):
                stem = key.rsplit(".", 1)[0]
                if stem in literals:
                    continue
            warnings.append((
                relative_english,
                f"unused localization key {key!r} is not referenced in {target} Swift sources",
            ))
    return warnings


def check_info_plist(root):
    root = _root_path(root)
    problems = []
    plist_path = root / "Kurn/Info.plist"
    try:
        with plist_path.open("rb") as plist_file:
            plist = plistlib.load(plist_file)
    except (OSError, plistlib.InvalidFileException, ValueError) as error:
        problems.append((_relative_path(plist_path, root), f"cannot read Info.plist: {error}"))
        return problems
    expected = {
        key: value
        for key, value in plist.items()
        if key.endswith("UsageDescription")
    }
    expected_keys = set(expected)
    resource_root = root / "Kurn/Resources"
    locales = _locale_directories(resource_root)
    for language in sorted(set(LANGUAGES) | set(locales)):
        path = locales.get(language, resource_root / f"{language}.lproj") / "InfoPlist.strings"
        actual = _load_strings(path, root, problems)
        actual_keys = set(actual)
        if expected_keys != actual_keys:
            missing = sorted(expected_keys - actual_keys)
            extra = sorted(actual_keys - expected_keys)
            details = []
            if missing:
                details.append(f"missing keys: {', '.join(missing)}")
            if extra:
                details.append(f"extra keys: {', '.join(extra)}")
            problems.append((
                _relative_path(path, root),
                f"key set differs from UsageDescription keys in Kurn/Info.plist ({'; '.join(details)})",
            ))
        if language == "en":
            for key in sorted(expected_keys & actual_keys):
                if actual[key] != expected[key]:
                    problems.append((
                        _relative_path(path, root),
                        f"value for {key!r} differs from Kurn/Info.plist",
                    ))
    return problems


def check_app_shortcuts(root):
    root = _root_path(root)
    problems = []
    phrases = set()
    for source in sorted((root / "Kurn").rglob("*.swift")):
        contents = source.read_text(encoding="utf-8")
        for array_match in _PHRASES_ARRAY.finditer(contents):
            for string_match in _SWIFT_STRING.finditer(array_match.group(1)):
                phrase = _swift_literal_value(
                    string_match.group(0).replace(_APPLICATION_NAME, _APPLICATION_NAME_MARKER)
                )
                phrases.add(phrase)

    english_path = root / "Kurn/Resources/en.lproj/AppShortcuts.strings"
    english = _load_strings(english_path, root, problems)
    english_keys = set(english)
    if phrases != english_keys:
        missing = sorted(phrases - english_keys)
        extra = sorted(english_keys - phrases)
        details = []
        if missing:
            details.append(f"missing keys: {', '.join(missing)}")
        if extra:
            details.append(f"extra keys: {', '.join(extra)}")
        problems.append((
            _relative_path(english_path, root),
            f"key set differs from Swift App Shortcut phrases ({'; '.join(details)})",
        ))

    resource_root = root / "Kurn/Resources"
    locales = _locale_directories(resource_root)
    for language in sorted(set(LANGUAGES) | set(locales)):
        directory = locales.get(language, resource_root / f"{language}.lproj")
        path = directory / "AppShortcuts.strings"
        values = _load_strings(path, root, problems)
        for key, value in values.items():
            if _APPLICATION_NAME_MARKER not in key:
                problems.append((
                    _relative_path(path, root),
                    f"phrase key {key!r} is missing {_APPLICATION_NAME_MARKER}",
                ))
            if _APPLICATION_NAME_MARKER not in value:
                problems.append((
                    _relative_path(path, root),
                    f"phrase value for {key!r} is missing {_APPLICATION_NAME_MARKER}",
                ))
    return problems


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parents[1])
    arguments = parser.parse_args(argv)
    root = _root_path(arguments.root)
    problems = []
    problems.extend(check_tables(root))
    problems.extend(check_code_keys(root))
    problems.extend(check_info_plist(root))
    problems.extend(check_app_shortcuts(root))
    warnings = check_unused_keys(root)
    for path, message in warnings:
        print(f"::warning file={path}::{message}")
    if problems:
        for path, message in problems:
            print(f"::error file={path}::{message}")
        return 1
    if warnings:
        print(
            f"Localization checks passed: tables, code keys, Info.plist, and App Shortcuts "
            f"({len(warnings)} unused key warning(s))."
        )
    else:
        print("Localization checks passed: tables, code keys, Info.plist, and App Shortcuts.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
