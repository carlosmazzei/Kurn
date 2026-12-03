import os
import io
import re
import json
import sys
import tempfile
import unittest
from unittest import mock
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


class ReviewFixesTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.dir = Path(self.tmp.name)
        self.addCleanup(self.tmp.cleanup)

    def test_a_highlighted_segment_is_still_a_segment(self):
        self.assertEqual(anonymize.parse("⭐ **[0:05] Speaker 1:** keep this line"), [(5, "Speaker 1", "keep this line")])

    def test_a_number_ending_in_one_is_replaced_whole_and_a_figure_is_replaced_the_same_way_each_time(self):
        text, _ = anonymize.pseudonymize_text("we had twenty one cases and 4500 cases then 4500 again", seed=3)
        self.assertNotRegex(text, r"\bone\b")
        figures = re.findall(r"\b\d{4}\b", text)
        self.assertEqual(len(figures), 2)
        self.assertEqual(figures[0], figures[1])

    def test_an_early_repeat_of_a_prefix_does_not_hide_a_long_copied_run(self):
        original = " ".join(["a b c d e pausa"] * 25) + " a b c d e f g h i"
        candidate = "a b c d e f g h i " + " ".join(f"novo{n}" for n in range(300))
        result = anonymize.audit(original, candidate, strict=False)
        self.assertEqual(result["longest_run"], 9)

    def test_an_audit_with_no_recognised_segments_fails_instead_of_passing(self):
        original = self.dir / "o.md"
        original.write_text("**[0:00] Speaker 1:** some words here\n", encoding="utf-8")
        flowing = self.dir / "c.md"
        flowing.write_text("some words here without headers\n", encoding="utf-8")
        code, _, err = run("audit", "--original", str(original), "--candidate", str(flowing))
        self.assertEqual(code, 1)
        self.assertIn("no segments", err)
        code, _, err = run("audit", "--original", str(flowing), "--candidate", str(original))
        self.assertEqual(code, 1)

    def test_the_mapping_is_private_from_the_moment_it_exists(self):
        source = self.dir / "in.md"
        source.write_text("**[0:00] Speaker 1:** Zorblax joined.\n", encoding="utf-8")
        (self.dir / "map.json").write_text("old", encoding="utf-8")
        (self.dir / "map.json").chmod(0o644)  # a pre-existing, readable file must not be written into
        old = os.umask(0o022)
        try:
            code, _, _ = run("pseudonymize", "--in", str(source), "--out", str(self.dir / "o.md"),
                             "--map", str(self.dir / "map.json"))
        finally:
            os.umask(old)
        self.assertEqual(code, 0)
        self.assertEqual((self.dir / "map.json").stat().st_mode & 0o777, 0o600)

    def sound(self):
        fixture = anonymize.scaffold([(0, "S1", "The pilot is done."), (30, "S2", "Rollout next quarter.")],
                                     "x", "en", "2026-11-06T12:00:00Z")
        fixture["expected"]["entities"] = [{"ref": "e1", "kind": "project", "name": "Pilot", "aliases": []}]
        fixture["expected"]["assertions"] = [{"ref": "a1", "subject": "e1", "evidence": [
            {"source": "m1", "segmentIDs": ["s1", "s2"], "quote": "Rollout next"}]}]
        return fixture

    def test_a_quote_in_one_of_the_cited_segments_is_accepted_and_duplicates_are_caught(self):
        questions = {"questions": []}
        fixture = self.sound()
        self.assertEqual(anonymize.fixture_problems(fixture, questions), [])
        fixture["expected"]["assertions"].append(dict(fixture["expected"]["assertions"][0]))
        fixture["expected"]["entities"].append(dict(fixture["expected"]["entities"][0]))
        fixture["sources"].append({"id": "m1", "segments": []})
        found = anonymize.fixture_problems(fixture, questions)
        for label in ("duplicate assertion ref", "duplicate entity ref", "duplicate source id"):
            self.assertIn(label, found)

    def test_evidence_that_cites_no_segment_is_a_problem(self):
        fixture = self.sound()
        fixture["expected"]["assertions"][0]["evidence"][0]["segmentIDs"] = []
        self.assertIn("a1: evidence cites no segment", anonymize.fixture_problems(fixture, {"questions": []}))


    def test_english_and_one_is_not_swallowed_but_a_portuguese_quantity_is(self):
        text, _ = anonymize.pseudonymize_text("we invited twenty and one declined, e vinte e um casos", seed=3)
        self.assertIn("and one declined", text)
        self.assertNotRegex(text, r"vinte|\bum\b")

    def test_the_same_date_is_replaced_the_same_way(self):
        text, _ = anonymize.pseudonymize_text("em 12 de março de 2025 e de novo 12 de março de 2025", seed=5)
        days = re.findall(r"(\d+) de \w+ de (\d{4})", text)
        self.assertEqual(len(days), 2)
        self.assertEqual(days[0], days[1])

    def test_cited_segments_must_be_consecutive_and_in_order(self):
        fixture = anonymize.scaffold([(0, "S", "We will"), (5, "S", "not"), (9, "S", "approve the pilot")],
                                     "x", "en", "2026-11-06T12:00:00Z")
        fixture["expected"]["entities"] = [{"ref": "e1", "kind": "project", "name": "Pilot", "aliases": []}]
        for ids, ok in ((["s1", "s2", "s3"], True), (["s1", "s3"], False), (["s3", "s2"], False)):
            fixture["expected"]["assertions"] = [{"ref": "a1", "subject": "e1", "evidence": [
                {"source": "m1", "segmentIDs": ids, "quote": "approve the pilot"}]}]
            found = anonymize.fixture_problems(fixture, {"questions": []})
            self.assertEqual("a1: cited segments are not consecutive and in order" in found, not ok)


    def test_a_day_written_with_or_without_a_leading_zero_is_replaced_alike(self):
        text, _ = anonymize.pseudonymize_text("em 05 de março e de novo 5 de março", seed=5)
        first, second = re.findall(r"(\d+) de \w+", text)
        self.assertEqual(int(first), int(second))


    def test_distinct_days_stay_distinct_and_a_write_protected_map_is_never_replaced(self):
        text, _ = anonymize.pseudonymize_text("dia 3 de março, dia 4 de março, dia 5 de março e dia 6 de março", seed=7)
        days = re.findall(r"dia (\d+) de", text)
        self.assertEqual(len(set(days)), 4)
        source = self.dir / "in.md"
        source.write_text("**[0:00] Speaker 1:** Zorblax joined.\n", encoding="utf-8")
        existing = self.dir / "map.json"
        existing.write_text("first meeting", encoding="utf-8")
        existing.chmod(0o400)
        # root ignores file modes, so state the protection the way the tool asks for it
        with mock.patch.object(anonymize.os, "access", return_value=False):
            code, _, err = run("pseudonymize", "--in", str(source), "--out", str(self.dir / "o.md"), "--map", str(existing))
        self.assertEqual(code, 2)
        self.assertIn("write-protected", err)
        self.assertEqual(existing.read_text(encoding="utf-8"), "first meeting")

    def test_a_refusal_may_cite_separate_segments_but_an_assertion_may_not(self):
        fixture = anonymize.scaffold([(0, "S", "Close the project?"), (5, "S", "Other topic"), (9, "S", "It was not approved")],
                                     "x", "en", "2026-11-06T12:00:00Z")
        fixture["expected"]["mustNotAssert"] = [{"source": "m1", "segmentIDs": ["s1", "s3"], "quote": "Close the project"}]
        self.assertEqual(anonymize.fixture_problems(fixture, {"questions": []}), [])


    def test_a_directory_as_the_map_is_refused_and_a_refusal_quote_cannot_skip_a_segment(self):
        source = self.dir / "in.md"
        source.write_text("**[0:00] Speaker 1:** Zorblax joined.\n", encoding="utf-8")
        folder = self.dir / "private"
        folder.mkdir()
        code, _, err = run("pseudonymize", "--in", str(source), "--out", str(self.dir / "o.md"), "--map", str(folder))
        self.assertEqual(code, 2)
        self.assertEqual([p.name for p in self.dir.iterdir() if p.name.endswith(".tmp")], [])
        fixture = anonymize.scaffold([(0, "S", "The project was"), (5, "S", "not"), (9, "S", "approved after talks")],
                                     "x", "en", "2026-11-06T12:00:00Z")
        for quote, ok in (("The project was", True), ("approved after", True), ("The project was approved", False)):
            fixture["expected"]["mustNotAssert"] = [{"source": "m1", "segmentIDs": ["s1", "s3"], "quote": quote}]
            self.assertEqual(anonymize.fixture_problems(fixture, {"questions": []}) == [], ok)


    def test_a_failed_swap_leaves_no_temporary_copy_and_the_previous_map_intact(self):
        source = self.dir / "in.md"
        source.write_text("**[0:00] Speaker 1:** Zorblax joined.\n", encoding="utf-8")
        existing = self.dir / "map.json"
        existing.write_text("first meeting", encoding="utf-8")
        with mock.patch.object(anonymize.os, "replace", side_effect=OSError("disk")):
            with self.assertRaises(OSError):
                run("pseudonymize", "--in", str(source), "--out", str(self.dir / "o.md"), "--map", str(existing))
        self.assertEqual(existing.read_text(encoding="utf-8"), "first meeting")
        self.assertEqual([p.name for p in self.dir.iterdir() if p.name.endswith(".tmp")], [])


if __name__ == "__main__":
    unittest.main()
