import copy
import io
import json
import sys
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path

DIR = Path(__file__).resolve().parents[2] / "Tools/evaluation/synthetic_meetings"
sys.path.insert(0, str(DIR))

import generate  # noqa: E402
import validate  # noqa: E402


def corpus(seed=7, meetings=6, **options):
    options.setdefault("min_minutes", 30)
    options.setdefault("max_minutes", 60)
    return generate.generate(seed=seed, meetings=meetings, **options)


class GeneratedCorpusTests(unittest.TestCase):
    def test_the_output_depends_only_on_the_seed_and_the_options(self):
        self.assertEqual(corpus(7), corpus(7))
        self.assertNotEqual(corpus(7)[0]["sources"], corpus(8)[0]["sources"])

    def test_every_seed_and_size_is_sound(self):
        for seed in range(1, 6):
            for meetings in (3, 6, 12):
                fixture, questions = corpus(seed, meetings)
                self.assertEqual(validate.problems(fixture, questions), [], f"seed {seed} meetings {meetings}")

    def test_meetings_are_as_long_and_as_crowded_as_asked(self):
        fixture, _ = generate.generate(seed=3, meetings=10, max_speakers=10)
        minutes = [source["segments"][-1]["endMs"] / 60_000 for source in fixture["sources"]]
        self.assertTrue(all(30 <= value <= 185 for value in minutes), minutes)
        self.assertGreater(max(minutes), 120)  # the default range reaches the hours a real meeting does
        speakers = [len({seg["speaker"] for seg in source["segments"]}) for source in fixture["sources"]]
        self.assertTrue(all(1 <= count <= 10 for count in speakers), speakers)
        self.assertGreater(max(speakers), 5)

    def test_a_smaller_speaker_limit_is_respected(self):
        fixture, _ = corpus(max_speakers=3)
        for source in fixture["sources"]:
            self.assertLessEqual(len({seg["speaker"] for seg in source["segments"]}), 3)

    def test_every_golden_quote_is_verbatim_in_the_segment_it_cites(self):
        fixture, _ = corpus()
        texts = {(s["id"], seg["id"]): seg["text"] for s in fixture["sources"] for seg in s["segments"]}
        cited = [e for a in fixture["expected"]["assertions"] for e in a["evidence"]] + fixture["expected"]["mustNotAssert"]
        self.assertTrue(cited)
        for evidence in cited:
            for segment_id in evidence["segmentIDs"]:
                self.assertIn(evidence["quote"], texts[(evidence["source"], segment_id)])

    def test_each_storyline_has_a_look_alike_that_is_not_the_same_fact(self):
        fixture, questions = corpus(meetings=8, storylines=10)
        self.assertGreaterEqual(len(fixture["expected"]["mustNotAssert"]), 4)
        for item in questions["questions"]:
            if item["kind"] != "absence":
                self.assertTrue(item["expected"], item["id"])
        kinds = {item["kind"] for item in questions["questions"]}
        self.assertEqual(kinds, {"fact", "temporal", "absence", "contrast", "list", "relation", "conflict", "attribution"})

    def test_a_topic_nobody_discussed_is_a_question_to_decline(self):
        fixture, questions = corpus()
        absent = [q for q in questions["questions"] if "-absence-" in q["id"]]
        self.assertEqual(len(absent), 1)
        self.assertTrue(absent[0]["mustRefuse"])
        self.assertEqual(absent[0]["expected"], [])
        text = json.dumps(fixture["sources"]).lower()
        for topic in generate.UNDISCUSSED:
            self.assertNotIn(topic.replace("the ", "", 1), text)

    def test_citations_name_segments_that_exist(self):
        fixture, questions = corpus()
        keys = {f"{s['id']}/{seg['id']}" for s in fixture["sources"] for seg in s["segments"]}
        for item in questions["questions"]:
            self.assertTrue(set(item["citable"]) <= keys, item["id"])

    def test_no_two_questions_read_alike_whatever_the_seed(self):
        # Seeds 4 and 2 once drew the same deliverable and the same system twice, so two questions had one wording and
        # two different golden answers.
        for seed, meetings in ((4, 12), (2, 16), (1, 24), (9, 40)):
            fixture, questions = generate.generate(seed=seed, meetings=meetings, storylines=meetings // 2)
            texts = [q["question"] for q in questions["questions"]]
            self.assertEqual(len(texts), len(set(texts)), f"seed {seed}")
            self.assertEqual(validate.problems(fixture, questions), [], f"seed {seed}")
            names = [e["name"] for e in fixture["expected"]["entities"] if e["kind"] in ("actionItem", "decisionThread")]
            self.assertEqual(len(names), len(set(names)), f"seed {seed}")

    def test_a_large_corpus_does_not_run_out_of_names(self):
        # The default of one storyline for two meetings once stopped at 71 meetings, when the reserved systems ran out.
        fixture, questions = generate.generate(seed=5, meetings=120, min_minutes=30, max_minutes=31)
        self.assertEqual(validate.problems(fixture, questions), [])
        names = [e["name"] for e in fixture["expected"]["entities"]]
        self.assertEqual(len(names), len(set(names)))
        # Within one kind (a budget thread is named after its project on purpose), no name is a part of another.
        for kind in {e["kind"] for e in fixture["expected"]["entities"]}:
            same = [e["name"] for e in fixture["expected"]["entities"] if e["kind"] == kind]
            for name in same:
                others = [other for other in same if other != name and name in other]
                self.assertEqual(others, [], f"{name} is part of another {kind} name")

    def test_the_largest_corpus_the_name_pools_can_name_is_generated_and_sound(self):
        # 2 * limit + 1 meetings still need only `limit` storylines, so it is the last size accepted: it must build whole.
        limit = generate.max_storylines()
        fixture, questions = generate.generate(seed=7, meetings=2 * limit + 1, min_minutes=30, max_minutes=31)
        self.assertEqual(len(fixture["sources"]), 2 * limit + 1)
        self.assertEqual(validate.problems(fixture, questions), [])

    def test_a_question_asks_for_what_its_golden_answer_expects(self):
        fixture, questions = corpus(meetings=8, storylines=4)
        by_ref = {a["ref"]: a for a in fixture["expected"]["assertions"]}
        due = next(q for q in questions["questions"] if "-due-now-" in q["id"])
        self.assertEqual(len(due["expected"]), 2)  # the first date and the current one, as it asks
        self.assertEqual({by_ref[r]["predicate"] for r in due["expected"]}, {"dueOn"})
        moves = next(q for q in questions["questions"] if "-due-moves-" in q["id"])
        self.assertEqual(len(moves["expected"]), 3)
        chain = next(q for q in questions["questions"] if "-budget-chain-" in q["id"])
        proposed = [by_ref[r] for r in chain["expected"] if by_ref[r]["modality"] == "proposed"]
        # What was first proposed is a number a scorer can look for, not only a status.
        self.assertEqual([a["predicate"] for a in proposed], ["reportsMetric"])
        self.assertEqual(proposed[0]["value"]["type"], "number")

    def test_storylines_scale_with_the_option(self):
        small, _ = corpus(meetings=10, storylines=2)
        large, _ = corpus(meetings=10, storylines=8)
        self.assertLess(len(small["expected"]["assertions"]), len(large["expected"]["assertions"]))

    def test_a_filler_free_of_the_plot_is_what_keeps_the_golden_set_complete(self):
        fixture, questions = corpus()
        self.assertEqual(validate.problems(fixture, questions), [])
        spoiled = copy.deepcopy(fixture)
        name = spoiled["expected"]["entities"][0]["name"]
        spoiled["sources"][0]["segments"][0]["text"] = f"We talked about {name} again."
        self.assertTrue(any("generic discussion names" in p for p in validate.problems(spoiled, questions)))
        figure = copy.deepcopy(fixture)
        figure["sources"][0]["segments"][0]["text"] = "We spent 40 percent more."
        self.assertTrue(any("a figure" in p for p in validate.problems(figure, questions)))

    def test_a_question_about_the_wrong_team_is_answered_and_not_declined(self):
        # "Is team X the one blocking it, or another?" has an answer in the meetings: scoring a decline as right failed
        # every correct "no, it is team Y" until v6.
        fixture, questions = corpus(meetings=8, storylines=3)
        asked = next(q for q in questions["questions"] if "-blocker-asker-" in q["id"])
        self.assertFalse(asked["mustRefuse"])
        by_ref = {a["ref"]: a for a in fixture["expected"]["assertions"]}
        self.assertEqual([by_ref[ref]["predicate"] for ref in asked["expected"]], ["blocks"])

    def test_a_deadline_is_ahead_when_it_is_said_and_each_move_is_later(self):
        for seed in range(1, 40):
            fixture, questions = corpus(seed=seed, meetings=12, storylines=2)
            by_ref = {a["ref"]: a for a in fixture["expected"]["assertions"]}
            held = {s["id"]: s["recordedAt"][:10] for s in fixture["sources"]}
            moves = [by_ref[r] for q in questions["questions"] if "-due-moves-" in q["id"] for r in q["expected"]]
            dates = [a["value"]["value"] for a in moves]
            self.assertEqual(dates, sorted(set(dates)), f"seed {seed}")
            self.assertTrue(all(a["value"]["value"] > held[a["evidence"][0]["source"]] for a in moves), f"seed {seed}")

    def test_portuguese_corpora_are_sound_and_ask_the_same_kinds(self):
        for seed in (2, 7):
            fixture, questions = corpus(seed=seed, meetings=8, storylines=20, language="pt")
            self.assertEqual(validate.problems(fixture, questions), [])
            self.assertEqual({q["language"] for q in questions["questions"]}, {"pt-BR"})
            self.assertTrue(fixture["id"].endswith("-pt"))
            _, english = corpus(seed=seed, meetings=8, storylines=20)
            self.assertEqual({q["kind"] for q in questions["questions"]}, {q["kind"] for q in english["questions"]})
            asked = json.dumps(questions, ensure_ascii=False)
            self.assertNotIn("{", "".join(q["question"] for q in questions["questions"]))
            self.assertNotIn("Project ", asked)

    def test_the_two_lexicons_have_the_same_sentences_questions_and_fields(self):
        import re
        en, pt = generate.LEXICONS["en"], generate.LEXICONS["pt"]
        self.assertEqual(set(en.SAY), set(pt.SAY))
        self.assertEqual(set(en.ASK), set(pt.ASK))
        for key in en.SAY:
            for words in (en, pt):
                self.assertIn("{", words.SAY[key][0])
            self.assertEqual(set(re.findall(r"{(\w+)}", en.SAY[key][0])), set(re.findall(r"{(\w+)}", pt.SAY[key][0])), key)

    def test_most_facts_are_ones_nobody_asks_about(self):
        fixture, questions = generate.generate(seed=7, meetings=16, min_minutes=30, max_minutes=31)
        asked = {ref for q in questions["questions"] for ref in q["expected"]}
        self.assertGreater(len(fixture["expected"]["assertions"]), 4 * len(asked))
        quiet, _ = generate.generate(seed=7, meetings=16, min_minutes=30, max_minutes=31, noise=0)
        self.assertLess(len(quiet["expected"]["assertions"]), len(fixture["expected"]["assertions"]))
        self.assertNotEqual(quiet["id"], fixture["id"])

    def test_some_questions_avoid_the_words_of_the_meeting(self):
        _, questions = corpus(meetings=8, storylines=30)
        said_otherwise = [q for q in questions["questions"] if "paraphrase" in q.get("traits", [])]
        self.assertGreater(len(said_otherwise), len(questions["questions"]) // 5)

    def test_an_answer_key_never_matches_what_must_not_be_said(self):
        for language in ("en", "pt"):
            fixture, questions = corpus(meetings=12, storylines=40, language=language)
            for item in questions["questions"]:
                keys = {key for group in item.get("answerKeys", {}).values() for key in group}
                tempting = {k for i in item["forbidden"] for k in fixture["expected"]["mustNotAssert"][i].get("keys", [])}
                if keys:
                    self.assertEqual(keys & tempting, set(), item["id"])
                    self.assertEqual(set(item["answerKeys"]), set(item["expected"]), item["id"])

    def test_real_dialogue_can_surround_the_planted_facts(self):
        turns = [f"Yeah, about slide {n}, I think the buttons are too small." for n in range(600)]
        fixture, questions = corpus(filler=turns)
        self.assertEqual(validate.problems(fixture, questions), [])
        self.assertTrue(fixture["id"].endswith("-real"))
        self.assertIn("the buttons are too small", fixture["sources"][0]["segments"][0]["text"])
        # A turn that names something planted would be an unlabelled second source for it.
        name = fixture["expected"]["entities"][0]["name"]
        spoiled, _ = corpus(filler=turns + [f"So {name} is dead."])
        self.assertNotIn(f"So {name} is dead.", json.dumps(spoiled["sources"]))
        with self.assertRaises(SystemExit):
            corpus(filler=turns[:10])


class ValidatorTests(unittest.TestCase):
    def setUp(self):
        self.fixture, self.questions = corpus()

    def found(self, fixture=None, questions=None):
        return validate.problems(fixture or self.fixture, questions or self.questions)

    def test_a_quote_that_is_not_in_its_segment_is_reported(self):
        fixture = copy.deepcopy(self.fixture)
        fixture["expected"]["assertions"][0]["evidence"][0]["quote"] = "never said"
        self.assertTrue(any("not verbatim" in p for p in self.found(fixture)))

    def test_an_assertion_shape_the_registry_would_refuse_is_reported(self):
        fixture = copy.deepcopy(self.fixture)
        fixture["expected"]["assertions"][0]["predicate"] = "dueOn"
        self.assertTrue(any("not allowed" in p for p in self.found(fixture)))

    def test_unknown_references_are_reported(self):
        questions = copy.deepcopy(self.questions)
        questions["questions"][0]["expected"].append("a999")
        questions["questions"][0]["forbidden"].append(999)
        questions["questions"][0]["citable"].append("m1/s999999")
        found = self.found(questions=questions)
        self.assertTrue(any("unknown expected" in p for p in found))
        self.assertTrue(any("unknown forbidden" in p for p in found))
        self.assertTrue(any("unresolvable citation" in p for p in found))

    def test_a_meeting_outside_the_length_or_speaker_limits_is_reported(self):
        fixture = copy.deepcopy(self.fixture)
        fixture["sources"][0]["segments"] = fixture["sources"][0]["segments"][:3]
        self.assertTrue(any("length" in p for p in self.found(fixture)))
        crowded = copy.deepcopy(self.fixture)
        for index, segment in enumerate(crowded["sources"][0]["segments"][:11]):
            segment["speaker"] = f"Speaker {index + 1}"
        self.assertTrue(any("speakers" in p for p in self.found(crowded)))

    def test_time_must_move_forward_and_ids_be_unique(self):
        fixture = copy.deepcopy(self.fixture)
        segments = fixture["sources"][0]["segments"]
        segments[2]["startMs"] = 0
        segments[3]["id"] = segments[1]["id"]
        found = self.found(fixture)
        self.assertTrue(any("time not increasing" in p for p in found))
        self.assertTrue(any("duplicate segment id" in p for p in found))

    def test_a_question_with_neither_an_answer_nor_a_refusal_is_reported(self):
        questions = copy.deepcopy(self.questions)
        questions["questions"][0]["expected"] = []
        questions["questions"][0]["mustRefuse"] = False
        self.assertTrue(any("nothing expected" in p for p in self.found(questions=questions)))


class CommandLineTests(unittest.TestCase):
    def run_cli(self, *args):
        out, err = io.StringIO(), io.StringIO()
        with redirect_stdout(out), redirect_stderr(err):
            code = generate.main(list(args))
        return code, out.getvalue(), err.getvalue()

    def test_it_writes_the_layout_the_evaluation_reads(self):
        with tempfile.TemporaryDirectory() as folder:
            code, out, _ = self.run_cli("--out", folder, "--seed", "5", "--meetings", "4", "--max-minutes", "40")
            self.assertEqual(code, 0)
            self.assertIn(f"synthetic-{generate.GENERATOR_VERSION}-s5-m4", out)
            fixture = json.loads((Path(folder) / f"knowledge/synthetic-{generate.GENERATOR_VERSION}-s5-m4.json").read_text())
            questions = json.loads((Path(folder) / "knowledge-questions/questions.json").read_text())
            self.assertEqual(fixture["format"], "kurn.knowledge-fixture")
            self.assertEqual(questions["format"], "kurn.knowledge-questions")
            self.assertTrue(all(q["fixture"] == fixture["id"] for q in questions["questions"]))

    def test_it_refuses_options_that_cannot_make_a_sound_corpus(self):
        with tempfile.TemporaryDirectory() as folder:
            for args in (["--meetings", "2"], ["--max-speakers", "11"], ["--min-minutes", "5", "--max-minutes", "400"],
                         ["--storylines", "0"]):
                with self.assertRaises(SystemExit, msg=str(args)):
                    self.run_cli("--out", folder, *args)
            self.assertEqual(list(Path(folder).iterdir()), [])

    def test_a_corpus_the_name_pools_cannot_name_is_refused_with_the_limit_before_anything_is_built(self):
        limit = generate.max_storylines()
        self.assertGreater(limit, 100)
        # At the limit every pool still holds the names its storylines reserve; one past it, a pool would run out.
        pools = generate.name_pools()
        self.assertTrue(all(need <= pools[pool] for pool, need in generate.name_demand(limit).items()))
        self.assertTrue(any(need > pools[pool] for pool, need in generate.name_demand(limit + 1).items()))
        # An odd count still needs only `limit` storylines (meetings // 2), so 2 * limit + 1 is the last that fits.
        self.assertEqual((2 * limit + 1) // 2, limit)
        for kwargs in ({"meetings": 2 * limit + 2}, {"meetings": 12, "storylines": limit + 1}):
            with self.assertRaises(SystemExit) as raised:
                generate.generate(seed=1, **kwargs)
            self.assertIn(f"at most {limit} storylines", str(raised.exception))
            self.assertIn(f"({2 * limit + 1} meetings", str(raised.exception))

    def test_every_question_is_answerable_from_one_connected_neighbourhood(self):
        # The classifier calls a question an island when its expected claims' entities share no path; a planted
        # storyline must not be one before any model runs (v3 left each budget thread apart from its project).
        for seed in (3, 7, 11):
            fixture, questions = corpus(seed=seed, meetings=12)
            entities = {e["ref"] for e in fixture["expected"]["entities"]}
            parent = {}

            def find(node):
                while parent.get(node, node) != node:
                    node = parent[node]
                return node

            for item in fixture["expected"]["assertions"]:
                parent.setdefault(item["subject"], item["subject"])
                target = item.get("object")
                if target in entities:
                    parent.setdefault(target, target)
                    parent[find(item["subject"])] = find(target)
            by_ref = {a["ref"]: a for a in fixture["expected"]["assertions"]}
            for question in questions["questions"]:
                roots = {find(by_ref[ref]["subject"]) for ref in question["expected"]}
                self.assertLessEqual(len(roots), 1, question["id"])

    def test_the_generator_version_is_in_the_corpus_and_every_question_id(self):
        fixture, questions = corpus(seed=3, meetings=4)
        self.assertEqual(fixture["id"], f"synthetic-{generate.GENERATOR_VERSION}-s3-m4")
        self.assertTrue(all(q["id"].startswith(fixture["id"]) and q["fixture"] == fixture["id"]
                            for q in questions["questions"]))


if __name__ == "__main__":
    unittest.main()
