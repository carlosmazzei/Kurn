import io
import re
import json
import sys
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path

DIR = Path(__file__).resolve().parents[2] / "Tools/evaluation/anonymize"
sys.path.insert(0, str(DIR))

import anonymize  # noqa: E402

# Invented on purpose: no test may carry the words of a real meeting.
SAMPLE = """# Title that identifies the meeting

**Duration:** 10:00

**[0:00] Ana:** Good morning. Zorblax reached forty five percent and Quentra said the deadline is 12 March.
**[0:20] Bruno:** Right, but Project Tulipa depends on the MCP. Twelve hundred cases were opened in 2025.
**[1:05:10] Ana:** Done. Zorblax goes to 61.5% in April, call me on 4155.
"""


def run(*argv):
    out, err = io.StringIO(), io.StringIO()
    with redirect_stdout(out), redirect_stderr(err):
        code = anonymize.main(list(argv))
    return code, out.getvalue(), err.getvalue()


class PseudonymizeTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.dir = Path(self.tmp.name)
        self.source = self.dir / "meeting.md"
        self.source.write_text(SAMPLE, encoding="utf-8")

    def tearDown(self):
        self.tmp.cleanup()

    def pseudonymize(self, seed=1, **extra):
        out, mapping = self.dir / "out.md", self.dir / "private" / "map.json"
        mapping.parent.mkdir(exist_ok=True)
        args = ["pseudonymize", "--in", str(self.source), "--out", str(out), "--map", str(mapping), "--seed", str(seed)]
        for key, value in extra.items():
            args += [f"--{key}", str(value)]
        code, _, _ = run(*args)
        self.assertEqual(code, 0)
        return out.read_text(encoding="utf-8"), mapping

    def test_names_figures_and_dates_are_replaced_and_the_header_is_dropped(self):
        text, _ = self.pseudonymize()
        for original in ("Zorblax", "Quentra", "Tulipa", "MCP", "2025", "61.5", "4155", "March", "April", "Title that", "Duration"):
            self.assertNotIn(original, text)
        self.assertIn("Speaker 1", text)
        self.assertNotIn("Ana", text)
        self.assertNotIn("Bruno", text)
        self.assertIn("[1:05:10]", text)  # the clock survives, it carries the shape of the meeting

    def test_a_name_is_the_same_everywhere_and_the_output_depends_only_on_the_seed(self):
        first, mapping = self.pseudonymize(1)
        stand_in = json.loads(mapping.read_text(encoding="utf-8"))["zorblax"]  # read before the next run rewrites it
        again, _ = self.pseudonymize(1)
        other, _ = self.pseudonymize(2)
        self.assertEqual(first, again)
        self.assertNotEqual(first, other)
        self.assertEqual(first.count(stand_in), 2)  # said twice, replaced the same way both times

    def test_number_words_percent_and_days_keep_their_shape(self):
        text, _ = self.pseudonymize()
        self.assertNotIn("forty", text)
        self.assertNotIn("hundred", text)
        self.assertRegex(text, r"\b\d{2}\b percent")
        self.assertRegex(text, r"\b([1-9]|1\d|2[0-8]) \w+\.")

    def test_the_mapping_is_refused_inside_a_repository_and_never_in_the_output(self):
        (self.dir / ".git").mkdir()
        code, _, err = run("pseudonymize", "--in", str(self.source), "--out", str(self.dir / "o.md"),
                           "--map", str(self.dir / "map.json"))
        self.assertEqual(code, 2)
        self.assertIn("refusing", err)

    def test_the_mapping_holds_the_originals_outside_the_output(self):
        text, mapping = self.pseudonymize()
        names = json.loads(mapping.read_text(encoding="utf-8"))
        self.assertIn("zorblax", names)
        self.assertNotIn("zorblax", text.casefold())

    def test_extra_terms_catch_lowercase_names_and_keep_protects_words(self):
        self.source.write_text("**[0:00] A:** we use the frobnicator and Berlin daily.\n", encoding="utf-8")
        text, _ = self.pseudonymize(terms=self.write("terms.txt", "frobnicator"), keep=self.write("keep.txt", "Berlin"))
        self.assertNotIn("frobnicator", text)
        self.assertIn("Berlin", text)

    def write(self, name, content):
        path = self.dir / name
        path.write_text(content, encoding="utf-8")
        return path


class AuditTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.dir = Path(self.tmp.name)

    def tearDown(self):
        self.tmp.cleanup()

    def audit(self, original, candidate, *extra):
        (self.dir / "o.md").write_text(original, encoding="utf-8")
        (self.dir / "c.md").write_text(candidate, encoding="utf-8")
        return run("audit", "--original", str(self.dir / "o.md"), "--candidate", str(self.dir / "c.md"), *extra)

    def test_a_remaining_name_or_figure_fails_and_is_only_shown_on_request(self):
        original = "**[0:00] A:** Zorblax grew to 4155 units after Quentra approved it.\n"
        code, out, _ = self.audit(original, "**[0:00] A:** Zorblax grew to 9921 units.\n")
        self.assertEqual(code, 1)
        self.assertIn("distinctive words", out)
        self.assertNotIn("Zorblax", out)
        code, out, _ = self.audit(original, "**[0:00] A:** Zorblax grew to 9921 units.\n", "--show")
        self.assertIn("zorblax", out)

    def test_wording_copied_from_the_original_fails_even_with_every_name_replaced(self):
        original = "**[0:00] A:** the committee reviewed the budget again and decided to postpone the final decision until spring.\n"
        code, out, _ = self.audit(original, original.replace("committee", "board"))
        self.assertEqual(code, 1)
        self.assertIn("rewrite", out)

    def test_a_real_rewrite_passes_the_mechanical_checks(self):
        original = "**[0:00] A:** Zorblax grew to 4155 units after Quentra approved the revised budget in March.\n"
        code, out, _ = self.audit(original, "**[0:00] A:** The pilot is done and the team plans a larger rollout next quarter.\n")
        self.assertEqual(code, 0)
        self.assertIn("passed", out)


class FixtureTests(unittest.TestCase):
    def fixture(self):
        return anonymize.scaffold([(0, "Speaker 1", "The pilot is done."), (30, "Speaker 2", "Rollout next quarter.")],
                                  "x", "en", "2026-11-06T12:00:00Z")

    def test_scaffold_has_the_fixture_shape_and_increasing_times(self):
        fixture = self.fixture()
        segments = fixture["sources"][0]["segments"]
        self.assertEqual(fixture["format"], "kurn.knowledge-fixture")
        self.assertEqual([s["id"] for s in segments], ["s1", "s2"])
        self.assertEqual((segments[0]["startMs"], segments[0]["endMs"], segments[1]["startMs"]), (0, 30_000, 30_000))
        self.assertGreater(segments[1]["endMs"], segments[1]["startMs"])

    def test_problems_name_a_quote_that_is_not_verbatim_and_an_unresolvable_reference(self):
        fixture = self.fixture()
        fixture["expected"]["entities"] = [{"ref": "e1", "kind": "project", "name": "Pilot", "aliases": []}]
        fixture["expected"]["assertions"] = [{"ref": "a1", "subject": "e1", "object": "e9", "evidence": [
            {"source": "m1", "segmentIDs": ["s1"], "quote": "The pilot has finished"}]}]
        questions = {"questions": [{"id": "q1", "fixture": "x", "expected": ["a2"], "forbidden": [3], "citable": ["m1/s7"]}]}
        found = anonymize.fixture_problems(fixture, questions)
        self.assertIn("a1: unknown object", found)
        self.assertIn("a1: quote not verbatim in m1/s1", found)
        self.assertIn("q1: unknown expected a2", found)
        self.assertIn("q1: unknown forbidden 3", found)
        self.assertIn("q1: unresolvable citation m1/s7", found)

    def test_a_sound_fixture_has_no_problems(self):
        fixture = self.fixture()
        fixture["expected"]["entities"] = [{"ref": "e1", "kind": "project", "name": "Pilot", "aliases": []}]
        fixture["expected"]["assertions"] = [{"ref": "a1", "subject": "e1", "evidence": [
            {"source": "m1", "segmentIDs": ["s1"], "quote": "The pilot is done"}]}]
        questions = {"questions": [{"id": "q1", "fixture": "x", "expected": ["a1"], "forbidden": [], "citable": ["m1/s1"]}]}
        self.assertEqual(anonymize.fixture_problems(fixture, questions), [])


if __name__ == "__main__":
    unittest.main()
