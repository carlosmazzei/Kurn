import sys
import unittest
from pathlib import Path

DIR = Path(__file__).resolve().parents[2] / "Tools/evaluation/synthetic_meetings"
sys.path.insert(0, str(DIR))

import generate  # noqa: E402
import validate  # noqa: E402


def corpus(seed=7, meetings=6, **options):
    options.setdefault("min_minutes", 30)
    options.setdefault("max_minutes", 60)
    return generate.generate(seed=seed, meetings=meetings, **options)


def edits(a, b):
    """Optimal-string-alignment distance: insertions, deletions, substitutions and adjacent transpositions
    each count as a single edit, matching what `misspell` does to a word."""
    rows = [list(range(len(b) + 1))]
    for i, ca in enumerate(a, 1):
        row = [i]
        for j, cb in enumerate(b, 1):
            cost = min(rows[-1][j] + 1, row[j - 1] + 1, rows[-1][j - 1] + (ca != cb))
            if i > 1 and j > 1 and ca == b[j - 2] and a[i - 2] == cb:
                cost = min(cost, rows[-2][j - 2] + 1)
            row.append(cost)
        rows.append(row)
    return rows[-1][-1]


class IdentityMentionTests(unittest.TestCase):
    def test_seed_7_mentions_cover_all_three_forms(self):
        fixture, _ = corpus()
        forms = {m["form"] for m in fixture["identity"]["mentions"]}
        self.assertEqual(forms, {"canonical", "alias", "misspelling"})

    def test_every_mention_is_verbatim_in_a_cited_segment(self):
        fixture, _ = corpus()
        texts = {(s["id"], seg["id"]): seg["text"] for s in fixture["sources"] for seg in s["segments"]}
        for mention in fixture["identity"]["mentions"]:
            cited = [texts[(mention["source"], sid)] for sid in mention["segmentIDs"]]
            self.assertTrue(cited)
            self.assertTrue(any(mention["surface"] in text for text in cited),
                            f"{mention['surface']!r} not in {mention['segmentIDs']}")

    def test_people_are_never_varied(self):
        fixture, _ = corpus()
        people = {e["ref"] for e in fixture["expected"]["entities"] if e["kind"] == "person"}
        self.assertTrue(people)
        for mention in fixture["identity"]["mentions"]:
            if mention["entity"] in people:
                self.assertEqual(mention["form"], "canonical")

    def test_alias_surfaces_are_listed_on_the_entity(self):
        fixture, _ = corpus()
        entities = {e["ref"]: e for e in fixture["expected"]["entities"]}
        for mention in fixture["identity"]["mentions"]:
            if mention["form"] == "alias":
                self.assertIn(mention["surface"], entities[mention["entity"]]["aliases"])

    def test_misspellings_are_one_edit_off_the_canonical_name(self):
        fixture, _ = corpus()
        entities = {e["ref"]: e for e in fixture["expected"]["entities"]}
        for mention in fixture["identity"]["mentions"]:
            if mention["form"] == "misspelling":
                self.assertEqual(edits(mention["surface"], entities[mention["entity"]]["name"]), 1,
                                 mention["surface"])

    def test_the_first_mention_of_an_entity_is_canonical(self):
        fixture, _ = corpus()
        seen = set()
        for mention in fixture["identity"]["mentions"]:
            if mention["entity"] not in seen:
                self.assertEqual(mention["form"], "canonical", mention)
            seen.add(mention["entity"])

    def test_generation_is_byte_identical_across_runs(self):
        first_fixture, first_questions = corpus()
        second_fixture, second_questions = corpus()
        self.assertEqual(first_fixture, second_fixture)
        self.assertEqual(first_questions, second_questions)

    def test_echo_mentions_name_only_projects_and_teams(self):
        fixture, _ = corpus()
        kinds = {e["ref"]: e["kind"] for e in fixture["expected"]["entities"]}
        echoes = [m for m in fixture["identity"]["mentions"] if m.get("echo")]
        self.assertTrue(echoes)
        self.assertTrue(all(kinds[m["entity"]] in ("project", "team") for m in echoes))
        self.assertTrue(all(m["form"] == "canonical" for m in fixture["identity"]["mentions"]
                            if not m.get("echo") and kinds[m["entity"]] == "person"))

    def test_echo_segments_carry_no_fact(self):
        fixture, _ = corpus()
        cited = {(e["source"], sid) for a in fixture["expected"]["assertions"]
                 for e in a["evidence"] for sid in e["segmentIDs"]}
        cited |= {(f["source"], sid) for f in fixture["expected"]["mustNotAssert"] for sid in f["segmentIDs"]}
        for mention in fixture["identity"]["mentions"]:
            if mention.get("echo"):
                keys = {(mention["source"], sid) for sid in mention["segmentIDs"]}
                self.assertTrue(keys.isdisjoint(cited), mention)

    def test_echoes_give_the_holdout_enough_variants(self):
        # The identity workflow plants 20 storylines: the echoes follow the projects and teams they name.
        fixture, _ = corpus(seed=7, meetings=16, storylines=20)
        from collections import Counter
        forms = Counter(m["form"] for m in fixture["identity"]["mentions"])
        self.assertGreaterEqual(forms["alias"], 10, forms)
        self.assertGreaterEqual(forms["misspelling"], 6, forms)

    def test_the_generated_corpus_validates_cleanly(self):
        fixture, questions = corpus()
        self.assertEqual(validate.problems(fixture, questions), [])


if __name__ == "__main__":
    unittest.main()
