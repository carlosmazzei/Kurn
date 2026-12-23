"""The written Ask corpora are compiled, sound and invented, and QMSum is read as its format says."""

import json
import os
import sys
import tempfile
import unittest

ROOT = os.path.join(os.path.dirname(__file__), "..", "..")
for folder in ("ask_corpora", "public_datasets", "synthetic_meetings"):
    sys.path.insert(0, os.path.join(ROOT, "Tools", "evaluation", folder))

import build  # noqa: E402
import fetch_qmsum  # noqa: E402


class WrittenCorporaTests(unittest.TestCase):
    def setUp(self):
        self.files = build.compiled()
        self.questions = json.loads(self.files["knowledge-questions/questions.json"])["questions"]
        self.fixtures = {name: json.loads(text) for name, text in self.files.items() if name.startswith("knowledge/")}

    def test_the_committed_files_are_the_compiled_ones(self):
        self.assertEqual(build.main(["--check"]), 0)

    def test_a_stale_copy_is_reported(self):
        with tempfile.TemporaryDirectory() as folder:
            self.assertEqual(build.main(["--out", folder]), 0)
            self.assertEqual(build.main(["--out", folder, "--check"]), 0)
            with open(os.path.join(folder, "knowledge-questions", "questions.json"), "a", encoding="utf-8") as handle:
                handle.write(" ")
            self.assertEqual(build.main(["--out", folder, "--check"]), 1)

    def test_every_organization_is_marked_as_an_example(self):
        for fixture in self.fixtures.values():
            for entity in fixture["expected"]["entities"]:
                if entity["kind"] == "organization":
                    self.assertTrue(entity["name"].startswith("Example "), entity["name"])
            for source in fixture["sources"]:
                self.assertTrue(source["organization"] is None or source["organization"].startswith("Example "))

    def test_both_languages_ask_every_hard_kind(self):
        kinds = {"fact", "temporal", "contrast", "list", "relation", "conflict", "attribution", "absence",
                 "followup", "document"}
        for language in ("en", "pt-BR"):
            asked = [q for q in self.questions if q["language"] == language]
            self.assertGreaterEqual(len(asked), 40)
            self.assertEqual({q["kind"] for q in asked}, kinds)
            self.assertTrue(any("paraphrase" in q.get("traits", []) for q in asked))

    def test_a_follow_up_carries_the_exchange_it_follows_and_nothing_else_does(self):
        for question in self.questions:
            self.assertEqual("earlier" in question, question["kind"] == "followup", question["id"])
            if question["kind"] == "document":
                self.assertGreaterEqual(len(question["expected"]), 3, question["id"])
            keys = [key for group in question.get("answerKeys", {}).values() for key in group]
            earlier = question.get("earlier", {}).get("answer", "")
            self.assertFalse([key for key in keys if key in earlier], f"{question['id']}: the earlier answer gives it away")

    def test_an_answer_key_never_matches_a_tempting_claim_nor_settles_who_or_what_list(self):
        for question in self.questions:
            keys = {key for group in question.get("answerKeys", {}).values() for key in group}
            if not keys:
                continue
            expected = self.fixtures[f"knowledge/{question['fixture']}.json"]["expected"]
            tempting = {key for index in question["forbidden"] for key in expected["mustNotAssert"][index].get("keys", [])}
            self.assertEqual(keys & tempting, set(), question["id"])
            self.assertNotEqual(question["kind"], "list", question["id"])
            if question["forbidden"]:
                self.assertTrue(tempting, f"{question['id']}: a tempting claim no key can catch needs the judge")

    def test_a_long_version_keeps_the_facts_of_the_short_one(self):
        short = {q["id"]: q for q in self.questions}
        files = build.compiled(long=True)
        for question in json.loads(files["knowledge-questions/questions.json"])["questions"]:
            if not question["fixture"].endswith("-long"):
                continue
            twin = short[question["id"].replace("-long-", "-", 1)]
            self.assertEqual((question["question"], question["expected"]), (twin["question"], twin["expected"]))
        for name, text in files.items():
            if name.startswith("knowledge/"):
                lines = [s["text"] for source in json.loads(text)["sources"] for s in source["segments"] if len(s["text"].split()) > 7]
                self.assertEqual(len(lines), len(set(lines)), "talk that repeats makes the evidence stand out")

    def test_the_corpora_written_long_hold_what_the_written_ones_do(self):
        files = build.compiled(long=True)
        questions = json.loads(files["knowledge-questions/questions.json"])["questions"]
        written = [q for q in questions if not q["fixture"].endswith("-long")]
        self.assertGreaterEqual(len({q["fixture"] for q in written}), 6)
        for question in written:
            expected = json.loads(files[f"knowledge/{question['fixture']}.json"])["expected"]
            tempting = {key.lower() for index in question["forbidden"] for key in expected["mustNotAssert"][index].get("keys", [])}
            keys = {key.lower() for group in question.get("answerKeys", {}).values() for key in group}
            self.assertFalse([k for k in keys if any(k in t or t in k for t in tempting)], question["id"])
            self.assertFalse([k for k in keys if k in question.get("earlier", {}).get("answer", "").lower()], question["id"])
            self.assertEqual(question["mustRefuse"], not question["expected"], question["id"])
        for name in {q["fixture"] for q in written}:
            fixture = json.loads(files[f"knowledge/{name}.json"])
            for source in fixture["sources"]:
                self.assertGreater(source["segments"][-1]["endMs"], 75 * 60_000, name)
                self.assertFalse([s["id"] for s in source["segments"] if "Example " in s["text"]], name)
            for entity in fixture["expected"]["entities"]:
                self.assertTrue(entity["kind"] != "organization" or entity["name"].startswith("Example "), entity["name"])

    def test_a_long_version_without_a_labelled_line_is_refused(self):
        sections = {"meetings": [("m1 | 2026-01-01T10:00:00 |", ["#a Ann: It is done."])], "questions": ["q | fact", "r | fact"]}
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "m1.txt")
            with open(path, "w", encoding="utf-8") as handle:
                handle.write("Bo: Hi.\n\n#a Ann: It is done.\n")
            with open(os.path.join(folder, "drop.txt"), "w", encoding="utf-8") as handle:
                handle.write("r")
            changed = build.lengthened(sections, "x", folder)
            self.assertEqual((len(changed["meetings"][0][1]), changed["questions"]), (2, ["q | fact"]))
            with open(path, "w", encoding="utf-8") as handle:
                handle.write("Bo: Hi.\n#a Ann: It was done.\n")
            with self.assertRaises(build.CorpusError):
                build.lengthened(sections, "x", folder)

    def test_a_label_or_quote_that_is_not_there_is_refused(self):
        text = ("[language]\nen\n[summary]\nx\n[entities]\np | project | P |\n[meeting m1 | 2026-01-01T10:00:00 |]\n"
                "#a Ann: It is done.\n[facts]\nf | p | hasStatus | enum:completed | reported/internalStatusReport | {} | {}\n"
                "[questions]\nq | fact | f | | | | Done?\n")
        with tempfile.TemporaryDirectory() as folder:
            for label, quote, sound in (("a", "It is done", True), ("b", "It is done", False), ("a", "It was done", False)):
                path = os.path.join(folder, "x.txt")
                with open(path, "w", encoding="utf-8") as handle:
                    handle.write(text.format(label, quote))
                if sound:
                    self.assertEqual(build.compile_corpus(path)[1][0]["citable"], ["m1/s1"])
                else:
                    with self.assertRaises(build.CorpusError):
                        build.compile_corpus(path)


class QMSumTests(unittest.TestCase):
    def test_marks_are_removed_and_each_span_becomes_a_group_of_its_turns(self):
        record = {"meeting_transcripts": [{"speaker": "A", "content": "{vocalsound} Okay ."},
                                          {"speaker": "B", "content": "{disfmarker}"},
                                          {"speaker": "A", "content": "The remote {gap} costs twelve euros , right ?"}],
                  "specific_query_list": [{"query": "Cost? ", "answer": "", "relevant_text_span": [["0", "1"], ["2", "2"]]},
                                          {"query": "Empty?", "answer": "", "relevant_text_span": [["1", "1"]]}]}
        fixture, questions, turns = fetch_qmsum.corpus("test", [record])
        self.assertEqual([s["text"] for s in fixture["sources"][0]["segments"]], ["Okay.", "The remote costs twelve euros, right?"])
        self.assertEqual([q["evidence"] for q in questions], [[["m1/s1"], ["m1/s3"]]])
        self.assertEqual(turns, ["The remote costs twelve euros, right?"])

    def test_the_source_is_pinned(self):
        self.assertRegex(fetch_qmsum.COMMIT, "^[0-9a-f]{40}$")
        self.assertTrue(all(len(digest) == 64 for digest in fetch_qmsum.DIGESTS.values()))


if __name__ == "__main__":
    unittest.main()
