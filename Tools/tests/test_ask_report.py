"""The Ask report's intervals, paired comparison and tolerance of a run that was cut off."""

import contextlib
import io
import json
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "evaluation"))

import ask_report  # noqa: E402


def row(variant, question, correct, **more):
    return {"variant": variant, "question": question, "fixture": "f", "language": "en", "kind": "fact", "traits": [],
            "model": "m", "judge": "j", "gradedBy": "key", "correct": correct, "claimsCited": True, "refusalHonoured": True,
            "precision": 1, "recall": 1, "forbiddenStated": 0, "toolCalls": 2, "inputTokens": 1000, "outputTokens": 10, **more}


class AskReportTests(unittest.TestCase):
    def report(self, *runs, tail=""):
        with tempfile.TemporaryDirectory() as folder:
            arguments = []
            for index, (label, rows) in enumerate(runs):
                path = os.path.join(folder, f"{index}.jsonl")
                with open(path, "w", encoding="utf-8") as handle:
                    handle.writelines(json.dumps({"key": "k", "result": r}) + "\n" for r in rows)
                    handle.write(json.dumps({"key": "answer-1", "answer": {"text": "x"}}) + "\n" + tail)
                arguments.append(f"{label}={path}" if label else path)
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                self.assertEqual(ask_report.main(arguments), 0)
            return out.getvalue()

    def test_intervals_and_the_sign_test_match_known_values(self):
        value, low, high = ask_report.wilson(8, 10)
        self.assertAlmostEqual(value, 0.8)
        self.assertAlmostEqual(low, 0.490, places=3)
        self.assertAlmostEqual(high, 0.943, places=3)
        self.assertEqual(ask_report.wilson(0, 0), (0.0, 0.0, 0.0))
        self.assertAlmostEqual(ask_report.sign_test(0, 5), 0.0625)
        self.assertEqual(ask_report.sign_test(3, 3), 1.0)
        self.assertEqual(ask_report.sign_test(0, 0), 1.0)

    def test_variants_are_compared_on_the_questions_both_scored(self):
        text = self.report(("", [row("sources", "1", True), row("sources", "2", True), row("sources", "3", True),
                                 row("knowledge", "1", False, failureClass="lostHop"), row("knowledge", "2", True)]))
        self.assertIn("| knowledge | sources | 2 | 0 | 1 | 1.00 |", text)
        self.assertIn("- knowledge: lostHop 1", text)
        self.assertIn("unknown", text)

    def test_two_runs_are_told_apart_and_a_cut_line_is_ignored(self):
        text = self.report(("before", [row("sources", "1", False, costUSD=0.5)]), ("after", [row("sources", "1", True, costUSD=0.25)]),
                           tail='{"key": "resu')
        self.assertIn("| before: sources | after: sources | 1 | 0 | 1 | 1.00 |", text)
        self.assertIn("$0.25", text)

    def test_a_document_that_was_never_written_is_counted(self):
        text = self.report(("", [row("sources", "1", True, kind="document", documents=1), row("sources", "2", True, kind="document", documents=0),
                                 row("sources", "3", True)]))
        self.assertIn("- sources: 1 of 2", text)
        self.assertNotIn("wrote one", self.report(("", [row("sources", "3", True)])))

    def test_an_empty_run_says_so(self):
        self.assertIn("No scored question", self.report(("", [])))


if __name__ == "__main__":
    unittest.main()
