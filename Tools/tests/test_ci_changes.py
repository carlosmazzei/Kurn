import re
import unittest
from pathlib import Path

from Tools import ci_changes

ROOT = Path(__file__).resolve().parents[2]
WORKFLOW = ROOT / ".github/workflows/swift.yml"


class CIChangesTests(unittest.TestCase):
    def test_documentation_only_changes_skip_the_app_jobs(self):
        paths = ["README.md", "docs/roadmap.md", "docs/design/diagram.png", "catalog/README.md",
                 "Packages/AgentHarness/README.md", ".github/PULL_REQUEST_TEMPLATE.md", "LICENSE"]
        self.assertFalse(ci_changes.needs_app_jobs(paths))

    def test_any_other_file_keeps_the_app_jobs(self):
        for path in ("Kurn/KurnApp.swift", "Kurn.xcodeproj/project.pbxproj", ".github/workflows/swift.yml",
                     "catalog/model-catalog-v1.json", "Tools/xccov_to_lcov.py", "Tools/coverage_report.py",
                     ".github/actions/prepare-simulator/action.yml", "codecov.yml"):
            with self.subTest(path=path):
                self.assertTrue(ci_changes.needs_app_jobs(["README.md", path]))

    def test_linux_only_tooling_skips_the_app_jobs(self):
        paths = ["Tools/check_static_policy.py", "Tools/tests/test_ci_changes.py", "fastlane/Fastfile",
                 "fastlane/metadata/en-US/name.txt", ".github/workflows/codeql.yml", "scripts/screenshots/render.js"]
        self.assertFalse(ci_changes.needs_app_jobs(paths))

    def test_what_the_macos_jobs_run_keeps_the_app_jobs(self):
        for path in sorted(ci_changes.APP_JOB_FILES):
            with self.subTest(path=path):
                self.assertTrue((ROOT / path).is_file())
                self.assertTrue(ci_changes.needs_app_jobs([path]))

    def test_markdown_inside_a_target_or_package_code_is_not_documentation(self):
        for path in ("Kurn/Resources/Help.md", "KurnTests/Fixtures/meeting.md",
                     "Packages/KurnCore/Tests/KurnCoreTests/Fixtures/note.md",
                     "Packages/KurnCore/Sources/KurnCore/Prompt.md"):
            with self.subTest(path=path):
                self.assertTrue(ci_changes.needs_app_jobs([path]))

    def test_an_empty_diff_keeps_the_app_jobs(self):
        self.assertTrue(ci_changes.needs_app_jobs([]))

    def test_target_directories_match_the_project(self):
        for directory in ci_changes.TARGET_DIRECTORIES:
            with self.subTest(directory=directory):
                self.assertTrue((ROOT / directory).is_dir())
        project = (ROOT / "Kurn.xcodeproj/project.pbxproj").read_text(encoding="utf-8")
        self.assertNotRegex(project, r"\bdocs/|\.md\b")

    def test_tags_schedule_and_manual_runs_never_skip_and_the_aggregate_check_stays_strict(self):
        workflow = WORKFLOW.read_text(encoding="utf-8")
        changes = workflow.split("\n  changes:\n", 1)[1].split("\n  build-for-testing:\n", 1)[0]
        self.assertIn("if [ \"$EVENT_NAME\" != \"pull_request\" ]; then", changes)
        self.assertIn("push to main", changes)
        self.assertNotIn("IS_DRAFT", changes)
        self.assertIn("git diff --name-only --no-renames HEAD^1 HEAD", changes)
        build = workflow.split("\n  build-for-testing:\n", 1)[1].split("\n    steps:\n", 1)[0]
        self.assertIn("needs: changes", build)
        self.assertIn("if: needs.changes.outputs.app == 'true'", build)
        aggregate = workflow.split("\n  ui-accessibility-tests:\n", 1)[1].split("\n  kurncore-linux:\n", 1)[0]
        self.assertIn("if: always()", aggregate)
        self.assertNotIn("!cancelled()", aggregate)
        self.assertRegex(aggregate, re.compile(r'"\$APP_CHANGED" = "false" \] && \[ "\$SHARDS_RESULT" = "skipped"'))


if __name__ == "__main__":
    unittest.main()
