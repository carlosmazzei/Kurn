import os
import re
import subprocess
import tempfile
import textwrap
import unittest
from pathlib import Path

from Tools import ci_changes

ROOT = Path(__file__).resolve().parents[2]
WORKFLOW = ROOT / ".github/workflows/swift.yml"
ACTIONS = ROOT / ".github/actions"
SCRIPT = re.compile(r"Tools/([A-Za-z0-9_]+\.py)")
LOCAL_IMPORT = re.compile(r"^\s*(?:import|from)\s+([A-Za-z0-9_]+)", re.MULTILINE)


def _jobs(workflow: str) -> dict:
    """Job id -> its text, read without a YAML dependency (the jobs are the two-space keys)."""
    body = workflow.split("\njobs:\n", 1)[1]
    parts = re.split(r"^  ([a-z0-9-]+):\s*$", body, flags=re.MULTILINE)
    return {parts[i]: parts[i + 1] for i in range(1, len(parts), 2)}


def _needs(job: str) -> list:
    match = re.search(r"^    needs:\s*(.+)$", job, re.MULTILINE)
    if not match:
        return []
    return re.findall(r"[a-z0-9-]+", match.group(1))


TAG_ONLY = re.compile(r"^    if: .*startsWith\(github\.ref, 'refs/tags/v'\)", re.MULTILINE)


def _gated_jobs(jobs: dict) -> set:
    """Jobs that need a macOS runner, or run only after one that does.

    A job that runs only on a release tag is left out: a tag never skips anything, so what it runs
    has no bearing on which pull requests need the macOS jobs.
    """
    jobs = {name: text for name, text in jobs.items() if not TAG_ONLY.search(text)}
    gated = {name for name, text in jobs.items() if re.search(r"^    runs-on:\s*(?:macos|xcode)", text, re.MULTILINE)}
    gated.update(name for name, text in jobs.items() if "needs.changes.outputs.app == 'true'" in text)
    changed = True
    while changed:
        changed = False
        for name, text in jobs.items():
            if name not in gated and any(need in gated for need in _needs(text)):
                gated.add(name)
                changed = True
    return gated


def _local_imports(script: str) -> set:
    names = set(LOCAL_IMPORT.findall((ROOT / "Tools" / script).read_text(encoding="utf-8")))
    return {f"{name}.py" for name in names if (ROOT / "Tools" / f"{name}.py").is_file()}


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
        changes = workflow.split("\n  changes:\n", 1)[1].split("\n  app-tests:\n", 1)[0]
        self.assertIn("if [ \"$EVENT_NAME\" != \"pull_request\" ]; then", changes)
        self.assertIn("push to main", changes)
        self.assertNotIn("IS_DRAFT", changes)
        self.assertIn("git diff --name-only --no-renames HEAD^1 HEAD", changes)
        build = workflow.split("\n  app-tests:\n", 1)[1].split("\n    steps:\n", 1)[0]
        self.assertIn("needs: changes", build)
        self.assertIn("if: needs.changes.outputs.app == 'true'", build)
        jobs = _jobs(workflow)
        for name, output in (("unit-tests", "unit"), ("ui-accessibility-tests", "ui")):
            with self.subTest(job=name):
                aggregate = jobs[name]
                self.assertIn("if: always()", aggregate)
                self.assertNotIn("!cancelled()", aggregate)
                self.assertIn(f"needs.app-tests.outputs.{output} }}}}", aggregate)
                self.assertRegex(aggregate, r'"\$APP_CHANGED" = "false" \] && \[ "\$JOB_RESULT" = "skipped"')
                self.assertRegex(aggregate, r'\[ "\$OUTCOME" = "success" \]\s')
        self.assertIn("app-tests", _needs(jobs["coverage-gate"]))

    def test_the_coverage_gate_fails_instead_of_being_skipped_when_a_test_job_fails(self):
        # GitHub counts a skipped required check as passed.
        gate = _jobs(WORKFLOW.read_text(encoding="utf-8"))["coverage-gate"]
        self.assertIn("\n    if: always()\n", "\n" + gate)
        step = gate.split("- name: Require the tests it measures to pass\n", 1)[1].split("\n      - name:", 1)[0]
        for variable, job in (("APP_RESULT", "app-tests"), ("UNIT_RESULT", "unit-tests"),
                              ("UI_RESULT", "ui-accessibility-tests"), ("PACKAGES_RESULT", "kurncore-linux")):
            self.assertIn(f"{variable}: ${{{{ needs.{job}.result }}}}", step)
        script = textwrap.dedent(step.split("        run: |\n", 1)[1])
        passed = dict(APP_RESULT="success", UNIT_RESULT="success", UI_RESULT="success", PACKAGES_RESULT="success")
        cases = [(passed, 0, "measure=true\n"), ({**passed, "APP_RESULT": "skipped"}, 0, "measure=false\n")]
        for variable in ("UNIT_RESULT", "UI_RESULT", "PACKAGES_RESULT"):
            for result in ("failure", "cancelled", "skipped"):
                cases.append(({**passed, variable: result}, 1, ""))
                cases.append(({**passed, "APP_RESULT": "skipped", variable: result}, 1, ""))
        for results, code, output in cases:
            with self.subTest(results=results), tempfile.TemporaryDirectory() as directory:
                written = Path(directory) / "output"
                written.touch()
                process = subprocess.run(["bash", "-eu", "-c", script], capture_output=True, text=True,
                                         env={**os.environ, **results, "GITHUB_OUTPUT": str(written)})
                self.assertEqual(process.returncode, code, process.stderr)
                self.assertEqual(written.read_text(encoding="utf-8"), output)
        for name in ("Checkout", "Download coverage reports", "Check coverage", "Rank files by uncovered lines"):
            following = gate.split(f"- name: {name}\n", 1)[1].split("\n", 1)[0]
            self.assertIn("steps.tests.outputs.measure == 'true'", following)

    def test_one_macos_runner_tests_the_app_and_one_captures_the_screenshots(self):
        # Hosted macOS runners are scarce enough that every extra request is another chance of the run
        # being cancelled in the queue, so a new macOS job or matrix here has to be a decision.
        jobs = _jobs(WORKFLOW.read_text(encoding="utf-8"))
        macos = {name for name, text in jobs.items() if re.search(r"^    runs-on:\s*(?:macos|xcode)", text, re.MULTILINE)}
        self.assertEqual(macos, {"app-tests", "beta"})
        capture = _jobs((WORKFLOW.parent / "screenshots.yml").read_text(encoding="utf-8"))
        macos = {name for name, text in capture.items() if re.search(r"^    runs-on:\s*(?:macos|xcode)", text, re.MULTILINE)}
        self.assertEqual(macos, {"screenshots"})
        self.assertNotIn("matrix:", capture["screenshots"] + jobs["app-tests"])

    def test_a_failed_capture_does_not_hold_the_release_but_a_failed_upload_does(self):
        submit = _jobs(WORKFLOW.read_text(encoding="utf-8"))["submit"]
        condition = re.search(r"^    if: (.+)$", submit, re.MULTILINE).group(1)
        for part in ("!cancelled()", "startsWith(github.ref, 'refs/tags/v')", "needs.beta.result == 'success'",
                     """contains(fromJSON('["replaced", "untouched"]'), needs.store-assets.outputs.images)"""):
            self.assertIn(part, condition)
        outcome = _jobs((WORKFLOW.parent / "screenshots.yml").read_text(encoding="utf-8"))["outcome"]
        self.assertIn("if: always()", outcome)
        script = textwrap.dedent(outcome.split("        run: |\n", 1)[1])
        for upload, images in (("success", "replaced"), ("skipped", "untouched"), ("failure", "unknown"),
                               ("cancelled", "unknown"), ("", "unknown")):
            with self.subTest(upload=upload), tempfile.TemporaryDirectory() as directory:
                written = Path(directory) / "output"
                subprocess.run(["bash", "-eu", "-c", script], check=True, capture_output=True,
                               env={**os.environ, "UPLOAD_RESULT": upload, "GITHUB_OUTPUT": str(written)})
                self.assertEqual(written.read_text(encoding="utf-8"), f"images={images}\n")

    def test_every_script_the_macos_jobs_run_is_listed_and_nothing_stale_is(self):
        # The skip decision lives in ci_changes.APP_JOB_FILES while what the macOS jobs run lives in
        # swift.yml and the composite actions: a script added to one and not the other would let a PR
        # that changes it skip the jobs that execute it (or keep a dead entry forever).
        jobs = _jobs(WORKFLOW.read_text(encoding="utf-8"))
        gated = _gated_jobs(jobs)
        self.assertIn("app-tests", gated)
        self.assertIn("unit-tests", gated)
        self.assertIn("ui-accessibility-tests", gated)
        self.assertIn("coverage-gate", gated)
        self.assertNotIn("submit", gated)
        self.assertNotIn("kurncore-linux", gated)
        self.assertNotIn("static-policy", gated)
        run_by_gated = set()
        for name in gated:
            run_by_gated.update(SCRIPT.findall(jobs[name]))
        for action in ACTIONS.glob("*/action.yml"):
            run_by_gated.update(SCRIPT.findall(action.read_text(encoding="utf-8")))
        pending = set(run_by_gated)
        while pending:
            for imported in _local_imports(pending.pop()):
                if imported not in run_by_gated:
                    run_by_gated.add(imported)
                    pending.add(imported)
        listed = {path.removeprefix("Tools/") for path in ci_changes.APP_JOB_FILES if path.startswith("Tools/")}
        self.assertEqual(run_by_gated - listed, set(), "run by a macOS-gated job but missing from APP_JOB_FILES")
        self.assertEqual(listed - run_by_gated, set(), "listed in APP_JOB_FILES but no macOS-gated job runs it")
        for script in sorted(run_by_gated):
            with self.subTest(script=script):
                self.assertTrue(ci_changes.needs_app_jobs([f"Tools/{script}"]))


if __name__ == "__main__":
    unittest.main()
