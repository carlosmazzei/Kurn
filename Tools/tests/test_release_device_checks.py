import json
import unittest
from pathlib import Path

from Tools import check_release_device_checks as checker

ROOT = Path(__file__).resolve().parents[2]


def document(**changes) -> str:
    record = {"date": "2027-01-04", "device": "iPhone 15 Pro", "os": "iOS 26.3", "build": "57",
              "checks": {name: "passed" for name in checker.CHECKS}}
    record.update(changes)
    return json.dumps({"format": checker.FORMAT, "versions": {"2.5.0": record}})


class ReleaseDeviceCheckTests(unittest.TestCase):
    def test_a_complete_record_passes_for_its_own_version_only(self):
        self.assertEqual(checker.check(document(), "2.5.0"), [])
        self.assertEqual(len(checker.check(document(), "2.5.1")), 1)

    def test_a_missing_failed_or_unexplained_check_is_refused(self):
        passed = {name: "passed" for name in checker.CHECKS}
        for value in (None, "failed", "", "waived", "waived: no"):
            with self.subTest(value=value):
                self.assertEqual(len(checker.check(document(checks={**passed, "phone_call": value}), "2.5.0")), 1)
        waived = {**passed, "watch_reconnect": "waived: no Watch available this week"}
        self.assertEqual(checker.check(document(checks=waived), "2.5.0"), [])
        self.assertEqual(len(checker.check(document(checks={**passed, "typo": "passed"}), "2.5.0")), 1)
        self.assertEqual(len(checker.check(document(checks=None), "2.5.0")), len(checker.CHECKS))

    def test_the_device_and_date_are_required(self):
        for change in ({"device": ""}, {"os": " "}, {"build": ""}, {"date": "today"}):
            with self.subTest(change=change):
                self.assertEqual(len(checker.check(document(**change), "2.5.0")), 1)

    def test_a_broken_file_is_refused(self):
        for text in ("", "[]", "{}", '{"format": "other", "versions": {}}'):
            with self.subTest(text=text):
                self.assertEqual(len(checker.check(text, "2.5.0")), 1)

    def test_the_repository_file_is_well_formed_and_the_checklist_names_every_check(self):
        self.assertEqual(checker.check(checker.RECORDS.read_text(encoding="utf-8")), [])
        checklist = (ROOT / "docs/release-physical-checklist.md").read_text(encoding="utf-8")
        for name in checker.CHECKS:
            self.assertIn(f"`{name}`", checklist)

    def test_both_submission_paths_run_the_check_before_submitting(self):
        for workflow in ("swift.yml", "app-store-submit.yml"):
            with self.subTest(workflow=workflow):
                text = (ROOT / ".github/workflows" / workflow).read_text(encoding="utf-8")
                self.assertIn("git show FETCH_HEAD:docs/release-device-checks.json", text)
                self.assertLess(text.index("check_release_device_checks.py"), text.index("fastlane submit_review"))


if __name__ == "__main__":
    unittest.main()
