"""Tests for Tools/check_localization.py."""

import contextlib
import io
import os
import plistlib
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import check_localization as cl  # noqa: E402


LANGUAGES = cl.LANGUAGES
SHORTCUTS = (
    "Start recording in ${applicationName}",
    "${applicationName} start recording",
)


def make_repo(root):
    root = Path(root)
    for target in ("Kurn/Resources", "KurnWatch", "KurnLiveActivityExtension"):
        for language in LANGUAGES:
            directory = root / target / f"{language}.lproj"
            directory.mkdir(parents=True)
            table = "app" if target == "Kurn/Resources" else target
            (directory / "Localizable.strings").write_text(
                f'"{table}.title" = "Title";\n',
                encoding="utf-8",
            )

    app_resources = root / "Kurn/Resources"
    info = {
        "NSCameraUsageDescription": "Camera.",
        "NSFaceIDUsageDescription": "Face ID.",
        "NSMicrophoneUsageDescription": "Microphone.",
        "NSSpeechRecognitionUsageDescription": "Speech.",
    }
    (root / "Kurn/Info.plist").parent.mkdir(parents=True, exist_ok=True)
    with (root / "Kurn/Info.plist").open("wb") as plist_file:
        plistlib.dump(info, plist_file)

    shortcut_text = "".join(f'"{phrase}" = "{phrase}";\n' for phrase in SHORTCUTS)
    for language in LANGUAGES:
        directory = app_resources / f"{language}.lproj"
        (directory / "InfoPlist.strings").write_text(
            "".join(f'"{key}" = "{value}";\n' for key, value in info.items()),
            encoding="utf-8",
        )
        (directory / "AppShortcuts.strings").write_text(shortcut_text, encoding="utf-8")

    app_intent = root / "Kurn/AppIntents/StartRecordingIntent.swift"
    app_intent.parent.mkdir(parents=True, exist_ok=True)
    app_intent.write_text(
        'struct TestIntent {\n'
        '    let title = LocalizedStringResource("app.title")\n'
        '    let shortTitle = "app.title"\n'
        '    let shortcut = AppShortcut(\n'
        '        phrases: [\n'
        '        "Start recording in \\(.applicationName)",\n'
        '        "\\(.applicationName) start recording"\n'
        '        ]\n'
        '    )\n'
        '}\n',
        encoding="utf-8",
    )

    for relative in (
        "Kurn/Infrastructure/RecordingActivityAttributes.swift",
        "Kurn/AppIntents/RecordingControlIntent.swift",
        "Kurn/Services/WatchSessionProtocol.swift",
        "Kurn/Services/RecordingControl/WatchRemoteSession.swift",
        "Kurn/DesignSystem/Theme.swift",
        "Kurn/DesignSystem/Theme+Layout.swift",
        "Kurn/DesignSystem/Theme+Stage.swift",
    ):
        path = root / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text("", encoding="utf-8")
    return root


class CheckLocalizationTests(unittest.TestCase):
    def setUp(self):
        self.temporary_directory = tempfile.TemporaryDirectory()
        self.root = make_repo(self.temporary_directory.name)

    def tearDown(self):
        self.temporary_directory.cleanup()

    def test_missing_key_in_language_fails(self):
        path = self.root / "Kurn/Resources/pt-BR.lproj/Localizable.strings"
        path.write_text('"app.other" = "Other";\n', encoding="utf-8")

        problems = cl.check_tables(self.root)

        self.assertTrue(any("key set differs" in message for _, message in problems))

    def test_discovered_locale_missing_key_fails(self):
        directory = self.root / "Kurn/Resources/ja.lproj"
        directory.mkdir()
        english_directory = self.root / "Kurn/Resources/en.lproj"
        for table in ("InfoPlist.strings", "AppShortcuts.strings"):
            (directory / table).write_text(
                (english_directory / table).read_text(encoding="utf-8"),
                encoding="utf-8",
            )
        (directory / "Localizable.strings").write_text(
            '"app.other" = "Other";\n',
            encoding="utf-8",
        )

        problems = cl.check_tables(self.root)

        self.assertTrue(any(
            path.endswith("ja.lproj/Localizable.strings") and "app.title" in message
            for path, message in problems
        ))
        self.assertFalse(any("extra locale" in message for _, message in problems))

    def test_duplicate_key_fails(self):
        path = self.root / "Kurn/Resources/de.lproj/Localizable.strings"
        path.write_text('"app.title" = "Title";\n"app.title" = "Again";\n', encoding="utf-8")

        problems = cl.check_tables(self.root)

        self.assertTrue(any("duplicate key" in message for _, message in problems))

    def test_extra_table_in_non_english_language_fails(self):
        path = self.root / "Kurn/Resources/pt-BR.lproj/Extra.strings"
        path.write_text('"extra" = "Extra";\n', encoding="utf-8")

        problems = cl.check_tables(self.root)

        self.assertTrue(any("table is missing from en.lproj" in message for _, message in problems))

    def test_empty_value_fails(self):
        path = self.root / "Kurn/Resources/es.lproj/Localizable.strings"
        path.write_text('"app.title" = "";\n', encoding="utf-8")

        problems = cl.check_tables(self.root)

        self.assertTrue(any("empty value" in message for _, message in problems))

    def test_missing_literal_code_key_fails(self):
        path = self.root / "Kurn/Services/Example.swift"
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text('let title = NSLocalizedString("app.missing", comment: "")\n', encoding="utf-8")

        problems = cl.check_code_keys(self.root)

        self.assertTrue(any("app.missing" in message for _, message in problems))

    def test_kurn_core_missing_literal_key_fails_against_app(self):
        path = self.root / "Packages/KurnCore/Sources/Example.swift"
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(
            'let title = NSLocalizedString("core.missing", comment: "")\n',
            encoding="utf-8",
        )

        problems = cl.check_code_keys(self.root)

        self.assertTrue(any(
            "core.missing" in message
            and "Kurn/Resources/en.lproj/Localizable.strings" in message
            for _, message in problems
        ))

    def test_swiftui_text_key_is_checked_and_plain_text_ignored(self):
        path = self.root / "KurnWatch/WatchRecorderView.swift"
        path.write_text(
            'Text("watch.missing")\n'
            'Text("Hello")\n'
            'LocalizedStringKey("watch.localized_missing")\n',
            encoding="utf-8",
        )

        problems = cl.check_code_keys(self.root)

        messages = [message for _, message in problems]
        self.assertTrue(any("watch.missing" in message for message in messages))
        self.assertTrue(any("watch.localized_missing" in message for message in messages))
        self.assertFalse(any("Hello" in message for message in messages))

    def test_swiftui_live_activity_camel_case_key_is_checked(self):
        path = self.root / "KurnLiveActivityExtension/RecordingLiveActivityWidget.swift"
        path.write_text('Text("widget.startRecording.missing")\n', encoding="utf-8")

        problems = cl.check_code_keys(self.root)

        self.assertTrue(any(
            "widget.startRecording.missing" in message
            and "KurnLiveActivityExtension/en.lproj/Localizable.strings" in message
            for _, message in problems
        ))

    def test_interpolated_code_key_is_ignored(self):
        path = self.root / "Kurn/Services/Example.swift"
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text('let title = NSLocalizedString("app.\\(name)", comment: "")\n', encoding="utf-8")

        problems = cl.check_code_keys(self.root)

        self.assertFalse(any("app.\\(name)" in message for _, message in problems))

    def test_shared_source_key_is_checked_against_extension(self):
        shared = self.root / "Kurn/Infrastructure/RecordingActivityAttributes.swift"
        shared.write_text('let title = NSLocalizedString("app.shared", comment: "")\n', encoding="utf-8")
        app_localizable = self.root / "Kurn/Resources/en.lproj/Localizable.strings"
        app_localizable.write_text(
            app_localizable.read_text(encoding="utf-8") + '"app.shared" = "Shared";\n',
            encoding="utf-8",
        )

        problems = cl.check_code_keys(self.root)

        self.assertTrue(any(
            "KurnLiveActivityExtension/en.lproj/Localizable.strings" in message
            for _, message in problems
        ))

    def test_info_plist_usage_key_without_entry_fails(self):
        path = self.root / "Kurn/Resources/en.lproj/InfoPlist.strings"
        path.write_text(
            path.read_text(encoding="utf-8").replace('"NSMicrophoneUsageDescription" = "Microphone.";\n', ""),
            encoding="utf-8",
        )

        problems = cl.check_info_plist(self.root)

        self.assertTrue(any("NSMicrophoneUsageDescription" in message for _, message in problems))

    def test_app_shortcut_phrase_missing_from_english_fails(self):
        path = self.root / "Kurn/AppIntents/StartRecordingIntent.swift"
        path.write_text(
            path.read_text(encoding="utf-8").replace(
                '"Start recording in \\(.applicationName)"',
                '"Capture notes in \\(.applicationName)"',
            ),
            encoding="utf-8",
        )

        problems = cl.check_app_shortcuts(self.root)

        self.assertTrue(any("Capture notes in ${applicationName}" in message for _, message in problems))

    def test_shortcut_translation_without_application_name_fails(self):
        path = self.root / "Kurn/Resources/pt-BR.lproj/AppShortcuts.strings"
        path.write_text(
            path.read_text(encoding="utf-8").replace(
                '"Start recording in ${applicationName}" = "Start recording in ${applicationName}";',
                '"Start recording in ${applicationName}" = "Começar gravação";',
            ),
            encoding="utf-8",
        )

        problems = cl.check_app_shortcuts(self.root)

        self.assertTrue(any("phrase value" in message for _, message in problems))

    def test_unused_key_warns_without_failing_main(self):
        for language in LANGUAGES:
            path = self.root / "Kurn/Resources" / f"{language}.lproj/Localizable.strings"
            path.write_text(
                path.read_text(encoding="utf-8") + '"app.unused" = "Unused";\n',
                encoding="utf-8",
            )
            ext_path = self.root / "KurnLiveActivityExtension" / f"{language}.lproj/Localizable.strings"
            ext_path.write_text(
                ext_path.read_text(encoding="utf-8") + '"app.title" = "Title";\n',
                encoding="utf-8",
            )
        view = self.root / "Kurn/Views/AccessibilityOnly.swift"
        view.parent.mkdir(parents=True, exist_ok=True)
        view.write_text('Text("Hello").accessibilityIdentifier("app.unused")\n', encoding="utf-8")

        warnings = cl.check_unused_keys(self.root)

        self.assertTrue(any("app.unused" in message for _, message in warnings))
        output = io.StringIO()
        with contextlib.redirect_stdout(output):
            exit_code = cl.main(["--root", str(self.root)])
        self.assertEqual(exit_code, 0)
        self.assertIn("::warning file=Kurn/Resources/en.lproj/Localizable.strings::", output.getvalue())
        self.assertIn("'app.unused'", output.getvalue())

    def test_dynamic_prefix_and_plural_stem_keys_do_not_warn(self):
        for language in LANGUAGES:
            path = self.root / "Kurn/Resources" / f"{language}.lproj/Localizable.strings"
            path.write_text(
                path.read_text(encoding="utf-8")
                + '"prefix.item" = "Item";\n'
                + '"interp.item" = "Interp";\n'
                + '"count.thing.one" = "%d thing";\n'
                + '"count.thing.other" = "%d things";\n',
                encoding="utf-8",
            )
        source = self.root / "Kurn/Services/Dynamic.swift"
        source.parent.mkdir(parents=True, exist_ok=True)
        source.write_text(
            'let a = NSLocalizedString("prefix." + key, comment: "")\n'
            'let b = NSLocalizedString("interp.\\(key)", comment: "")\n'
            'let c = "\\(stem).\\(count == 1 ? "one" : "other")"\n'
            'let d = helper("count.thing")\n',
            encoding="utf-8",
        )

        warnings = cl.check_unused_keys(self.root)
        messages = [message for _, message in warnings]
        for key in ("prefix.item", "interp.item", "count.thing.one", "count.thing.other"):
            self.assertFalse(any(key in message for message in messages))

    def test_real_repository_passes_main(self):
        repository_root = Path(__file__).resolve().parents[2]

        self.assertEqual(cl.main(["--root", str(repository_root)]), 0)


if __name__ == "__main__":
    unittest.main()
