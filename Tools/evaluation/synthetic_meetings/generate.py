#!/usr/bin/env python3
"""Deterministic synthetic meeting corpus for the Ask evaluation (K7.0).

The golden fixtures in `Packages/KurnKnowledge/Tests/KurnKnowledgeTests/Fixtures` are a few segments long, so a whole
transcript fits in a prompt and the token saving the knowledge layer is meant to give cannot show. This writes the
same formats (`kurn.knowledge-fixture` v1 and `kurn.knowledge-questions` v1) for a corpus of long meetings:
30 minutes to 3 hours, up to 10 speakers, about technology leadership (data, AI, budget, technology management).

Everything is invented. Names, organizations, projects and numbers come from the pools below, the output depends only
on the seed and the options, and nothing is meant to be committed: the evaluation workflow generates it on demand.
No real meeting content, person or organization is read or written here.

Facts are planted in otherwise generic discussion, each with the quote the golden assertion cites, and every
storyline has a look-alike that must not be confused with it:

  budget      a budget is proposed at one amount and approved at another; another project has a similar amount
  deadline    an action item changes its date twice and then its owner; a look-alike item has other dates
  blocker     a team blocks a project; another team only asked about it
  rejection   a migration is rejected; a look-alike migration was approved
  absence     a question about a topic no meeting discusses

Usage:
    generate.py --out DIR [--seed 7] [--meetings 12] [--storylines N] [--max-speakers 10]
                [--min-minutes 30] [--max-minutes 180]

Writes DIR/knowledge/<corpus>.json and DIR/knowledge-questions/questions.json, the layout the evaluation reads when
`KURN_ASK_EVAL_CORPUS` points at DIR.
"""

import argparse
import datetime
import importlib.util
import json
import os
import random
import sys

import lexicon_en
import lexicon_pt
from lexicon_en import DELIVERABLES, FIRST, LAST, PROJECTS, SYSTEMS, UNDISCUSSED  # noqa: F401  (the pools the tests read)
from storylines import NOISE_PEOPLE, STORYLINE_KINDS, Storylines, name_demand  # noqa: F401

# Part of the corpus ID, so a question ID names the generator that wrote it: the same seed and size give other facts
# and questions once the generator changes, and results from two versions must never be compared by accident.
GENERATOR_VERSION = "v6"
FORMAT_FIXTURE = "kurn.knowledge-fixture"
FORMAT_QUESTIONS = "kurn.knowledge-questions"
WORDS_PER_MINUTE = 135  # conversational pace, used to size a meeting from its length
SEGMENT_GAP_MS = 400
SPEAKER_TURN_SEGMENTS = (2, 6)
DEFAULT_NOISE = 6
LEXICONS = {"en": lexicon_en, "pt": lexicon_pt}

class Corpus(Storylines):
    """The meetings, the golden entities and assertions, the tempting claims and the questions, built together."""

    def __init__(self, seed, meetings, storylines, max_speakers, min_minutes, max_minutes, language="en",
                 noise=DEFAULT_NOISE, filler=None, name=None):
        self.rng = random.Random(seed)
        self.words = LEXICONS[language]
        self.filler = filler
        self.seed = seed
        self.id = name or f"synthetic-{GENERATOR_VERSION}-s{seed}-m{meetings}"
        self.entities = []
        self.assertions = []
        self.forbidden = []
        self.questions = []
        self.meetings = []
        self.used_names = set()
        self.teams = {}
        self.reserved = set()  # deliverables, systems and the like, each used by one storyline only
        self.entities_by_ref = {}
        self.articles = {}  # entity ref -> the article its name is said with (Portuguese)
        self.mentions = []  # ground truth: one row per planted entity mention
        self._pending_mentions = []  # surfaced names of the segment being written
        self._first_mentions = set()  # entity refs already named once in the corpus
        start = datetime.date(2026, 6, 1)
        for index in range(meetings):
            minutes = self.rng.randint(min_minutes, max_minutes)
            held = start + datetime.timedelta(days=7 * index + self.rng.randint(0, 2))
            self.meetings.append({
                "index": index, "id": f"m{index + 1}", "minutes": minutes, "date": held,
                "speakers": self.rng.randint(3, max_speakers), "topic": self.rng.choice(list(self.words.FILLER)),
                "segments": [], "planted": [],
            })
        for number in range(storylines):
            getattr(self, "plant_" + STORYLINE_KINDS[number % len(STORYLINE_KINDS)])(number)
        self.plant_echoes()
        self.plant_noise(noise)
        self.plant_absence(max(1, storylines // 6))

    # MARK: names, entities and assertions

    def fresh(self, pool_fn):
        for _ in range(200):
            name = pool_fn()
            if name not in self.used_names:
                self.used_names.add(name)
                return name
        raise SystemExit("the name pools are exhausted: lower --storylines")

    def reserve(self, pool, count=1):
        """Names no other storyline uses, so two questions never read alike while their golden answers differ."""
        free = [name for name in pool if name not in self.reserved]
        if len(free) < count:
            raise SystemExit("the name pools are exhausted: lower --storylines")
        picked = self.rng.sample(free, count)
        self.reserved.update(picked)
        return picked

    def person(self):
        return self.fresh(lambda: f"{self.rng.choice(FIRST)} {self.rng.choice(LAST)}")

    def human(self):
        name = self.person()
        return self.entity("person", name, [name.split()[0]])

    def deliverable(self):
        """A deliverable and its look-alike, both reserved."""
        item = self.reserve(self.words.DELIVERABLES)[0]
        twin = self.words.LOOKALIKES[item]
        self.reserved.add(twin)
        return item, twin

    def name(self, ref):
        return self.entities_by_ref[ref]["name"]

    def project(self):
        return self.fresh(lambda: self.words.project_name(self.rng.choice(PROJECTS)))

    def team(self, name):
        """One entity per team, however many storylines name it."""
        key = self.words.team_name(name)
        if key not in self.teams:
            self.teams[key] = self.entity("team", key)
        return self.teams[key]

    def entity(self, kind, name, aliases=()):
        ref = f"e{len(self.entities) + 1}"
        if kind in ("actionItem", "initiative"):
            if self.words.LANGUAGE == "en":
                name = sentence_case(name)
            else:
                self.articles[ref], name = name.split(" ", 1)
        item = {"ref": ref, "kind": kind, "name": name, "aliases": list(aliases)}
        self.entities.append(item)
        self.entities_by_ref[ref] = item
        return ref

    # MARK: mention surfaces

    def alias_forms(self, entity):
        """How an entity's name is said again once introduced. Deliverables and systems are never shortened:
        their look-alikes are the trap the corpus already plants."""
        name, kind = entity["name"], entity["kind"]
        if kind == "project":
            return self.words.project_aliases(self.short(ref=entity["ref"]))
        if kind == "team":
            return self.words.team_aliases(next(t for t in self.words.TEAMS if self.words.team_name(t) == name))
        return []

    def short(self, ref):
        """A project's name without the word "Project"."""
        return self.name(ref).split(" ", 1)[1]

    def misspell(self, name):
        """One word of at least six letters loses an interior letter or swaps two adjacent interior ones —
        the errors a transcript makes and the resolver must survive. People are never misspelled (invariant)."""
        parts = name.split()
        long = [i for i, word in enumerate(parts) if len(word) >= 6]
        if not long:
            return name
        at = self.rng.choice(long)
        word = parts[at]
        swap = self.rng.random() < 0.5
        if swap and len(word) >= 4:
            index = self.rng.randrange(1, len(word) - 2)  # both letters stay interior
            if word[index] != word[index + 1]:
                word = word[:index] + word[index + 1] + word[index] + word[index + 2:]
                parts[at] = word
                return " ".join(parts)
        index = self.rng.randrange(1, len(word) - 1)
        parts[at] = word[:index] + word[index + 1:]
        return " ".join(parts)

    def surface(self, ref, meeting, capital=False, echo=False):
        """The written form of a mention of `ref` in `meeting`: an entity's first mention in the corpus is its
        canonical name; later mentions are canonical 55%, an alias 30%, a misspelling 15% of the time
        (`echo` mentions roll 40/35/25 — they exist to feed the holdout more non-canonical surfaces). Every
        call records a ground-truth mention for the planted segment (filled in when `plant` lays it out);
        `capital` upper-cases the first letter for a mention that opens the sentence."""
        entity = self.entities_by_ref[ref]
        form, surface = "canonical", entity["name"]
        if ref in self._first_mentions and entity["kind"] != "person":
            roll = self.rng.randrange(20)
            canonical, alias = (8, 15) if echo else (11, 17)
            if roll < canonical:
                pass
            elif roll < alias:
                aliases = self.alias_forms(entity)
                if aliases:
                    form, surface = "alias", self.rng.choice(aliases)
            else:
                misspelled = self.misspell(entity["name"])
                if misspelled != entity["name"]:
                    form, surface = "misspelling", misspelled
        if capital:
            surface = sentence_case(surface)
        if form == "alias" and surface not in entity["aliases"]:
            entity["aliases"].append(surface)
        self._first_mentions.add(ref)
        mention = {"source": self.meetings[meeting]["id"], "segmentIDs": [],
                   "entity": ref, "surface": surface, "form": form}
        if echo:
            mention["echo"] = True
        self._pending_mentions.append(mention)
        return surface

    def said(self, ref, meeting):
        """The entity as a sentence names it, with its article where the language needs one."""
        surface = self.surface(ref, meeting)
        return f"{self.articles[ref]} {surface}" if ref in self.articles else surface

    def assertion(self, subject, predicate, evidence, *, obj=None, value=None, modality, claim, valid_from,
                  polarity="positive", precision="day"):
        ref = f"a{len(self.assertions) + 1}"
        item = {"ref": ref, "subject": subject, "predicate": predicate}
        if obj is not None:
            item["object"] = obj
        if value is not None:
            item["value"] = value
        item.update({"modality": modality, "polarity": polarity, "claimKind": claim, "validFrom": valid_from,
                     "precision": precision, "evidence": [evidence]})
        self.assertions.append(item)
        return ref

    def tempt(self, evidence, subject, predicate, reason, *, obj=None, value=None, keys=()):
        item = {"segmentIDs": evidence["segmentIDs"], "source": evidence["source"], "quote": evidence["quote"],
                "subject": subject, "predicate": predicate, "reason": reason}
        if obj is not None:
            item["object"] = obj
        if value is not None:
            item["value"] = value
        if keys:
            item["keys"] = list(keys)
        self.forbidden.append(item)
        return len(self.forbidden) - 1

    def ask(self, template, n, kind, expected, forbidden, story, *, refuse=False, traits=(), hops=None, keys=None,
            **fields):
        """One question in one of its wordings. `fields` are entity refs or plain text; `{a_short}` is a project's name
        without the word "Project", which is what makes a paraphrase miss the exact name."""
        wordings = self.words.ASK[template]
        pick = self.rng.randrange(len(wordings))
        values = {}
        for field, value in fields.items():
            ref = value if value in self.entities_by_ref else None
            name = self.name(ref) if ref else value
            if ref and field == "item":
                name = f"{self.articles[ref]} {name}" if ref in self.articles else name[:1].lower() + name[1:]
            values[field] = name
            if ref and self.entities_by_ref[ref]["kind"] == "project":
                values[f"{field}_short"] = self.short(ref)
        item = {"id": f"{self.id}-{template}-{n}", "fixture": self.id, "language": self.words.LANGUAGE, "kind": kind,
                "question": sentence_case(wordings[pick].format(**values)), "expected": expected, "forbidden": forbidden,
                "mustRefuse": refuse, "citable": story}
        traits = list(traits) + (["paraphrase"] if pick else [])
        if traits:
            item["traits"] = traits
        if hops:
            item["hops"] = hops
        if keys:
            item["answerKeys"] = keys
        self.questions.append(item)

    # MARK: planting

    def plan(self, count):
        """`count` distinct meetings in time order for the steps of one storyline."""
        if count > len(self.meetings):
            raise SystemExit("need at least %d meetings" % count)
        return sorted(self.rng.sample(range(len(self.meetings)), count))

    def spare(self, avoid=()):
        choices = [m["index"] for m in self.meetings if m["index"] not in avoid]
        return self.rng.choice(choices or [m["index"] for m in self.meetings])

    def plant(self, meeting, text, quote=None):
        """A planted segment; the quote defaults to the whole text. Returns the evidence, filled in on layout."""
        evidence = {"source": self.meetings[meeting]["id"], "segmentIDs": [], "quote": quote or text}  # ids set in place
        # The mentions surfaced while composing this segment cite its segment ids once the layout numbers them.
        for mention in self._pending_mentions:
            mention["segmentIDs"] = evidence["segmentIDs"]
        self.mentions += self._pending_mentions
        self._pending_mentions = []
        self.meetings[meeting]["planted"].append((text, evidence))
        return evidence

    def say(self, meeting, key, **fields):
        text, quote = self.words.SAY[key]
        return self.plant(meeting, sentence_case(text.format(**fields)), quote.format(**fields))

    def day(self, meeting):
        return self.meetings[meeting]["date"].isoformat()

    def plant_echoes(self):
        """Up to four extra mentions of every project and team, each in a meeting that has not mentioned
        the entity yet, carrying no fact at all (the filler rule: no figure, date, status or decision).
        They exist so the identity holdout has enough non-canonical surfaces to measure."""
        for entity in self.entities:
            if entity["kind"] not in ("project", "team"):
                continue
            ref = entity["ref"]
            count = min(4, len(self.meetings))  # the smallest corpus has three
            used = {m["source"] for m in self.mentions if m["entity"] == ref}
            free = [m["index"] for m in self.meetings if m["id"] not in used]
            pool = free if len(free) >= count else [m["index"] for m in self.meetings]
            for meeting in self.rng.sample(pool, count):
                text = self.rng.choice(self.words.ECHO).format(
                    self.surface(ref, meeting, capital=True, echo=True))
                self.plant(meeting, text)

    # MARK: layout

    def spoken_ms(self, text):
        return max(2500, int(len(text.split()) / (WORDS_PER_MINUTE / 60) * 1000))

    def generic(self, topic):
        topics = [topic, self.rng.choice(list(self.words.FILLER))]
        while True:
            sentences = [self.rng.choice(self.words.FILLER[self.rng.choice(topics)]) for _ in range(self.rng.randint(1, 2))]
            if self.rng.random() < 0.25:
                sentences.insert(0, self.rng.choice(self.words.BRIDGES))
            yield " ".join(sentences)

    def dialogue(self):
        """Consecutive turns of real meetings from a random place on, so the talk around a planted fact reads as talk.
        A turn that names something planted would be a second, unlabelled source for it, so it is left out."""
        names = [entity["name"].lower() for entity in self.entities]
        names += [self.short(e["ref"]).lower() for e in self.entities if e["kind"] == "project"]
        at = self.rng.randrange(len(self.filler))
        while True:
            text = self.filler[at % len(self.filler)]
            at += 1
            if not any(name in text.lower() for name in names):
                yield text

    def lay_out(self):
        """Fill each meeting with generic discussion up to its length, put the planted segments at fixed places,
        then number and time everything."""
        for meeting in self.meetings:
            target = meeting["minutes"] * 60_000
            planted = meeting["planted"]
            talk = self.dialogue() if self.filler else self.generic(meeting["topic"])
            filler, total = [], sum(self.spoken_ms(text) + SEGMENT_GAP_MS for text, _ in planted)
            while total < target:
                text = next(talk)
                filler.append((text, None))
                total += self.spoken_ms(text) + SEGMENT_GAP_MS
            count = len(filler) + len(planted)
            slots = sorted(self.rng.sample(range(count // 10, count - count // 10), len(planted)))
            at = dict(zip(slots, planted))
            spare = iter(filler)
            texts = [at[i] if i in at else next(spare) for i in range(count)]
            speaker, left, clock = 0, 0, 0
            for i, (text, evidence) in enumerate(texts):
                if left == 0:
                    speaker = self.rng.randrange(meeting["speakers"])
                    left = self.rng.randint(*SPEAKER_TURN_SEGMENTS)
                left -= 1
                duration = self.spoken_ms(text)
                segment = {"id": f"s{i + 1}", "speaker": f"Speaker {speaker + 1}", "startMs": clock,
                           "endMs": clock + duration, "text": text}
                if evidence is not None:
                    evidence["segmentIDs"].append(segment["id"])  # in place: forbidden claims share the list
                    if evidence["quote"] not in text:
                        raise RuntimeError("quote not in its segment: " + evidence["quote"])
                meeting["segments"].append(segment)
                clock += duration + SEGMENT_GAP_MS

    # MARK: output

    def fixture(self):
        self.lay_out()
        sources = []
        for meeting in self.meetings:
            held = meeting["date"].isoformat()
            sources.append({"id": meeting["id"], "context": "internalMeeting", "organization": None,
                            "recordedAt": f"{held}T14:00:00Z", "ingestedAt": f"{held}T{15 + meeting['minutes'] // 60:02d}:00:00Z",
                            "timezone": "America/New_York", "segments": meeting["segments"]})
        return {"format": FORMAT_FIXTURE, "version": 1, "id": self.id, "language": self.words.LANGUAGE,
                "summary": "Synthetic corpus of long meetings generated from a seed; nothing in it is real.",
                "covers": [], "caseSegments": {}, "sources": sources,
                "expected": {"entities": self.entities, "assertions": self.assertions,
                             "mustNotAssert": self.forbidden, "mustNotMerge": []},
                "identity": {"mentions": self.mentions},
                "filler": "dialogue" if self.filler else "generic"}

    def question_file(self):
        questions = [dict(item, citable=[citation(evidence) for evidence in item["citable"]]) for item in self.questions]
        return {"format": FORMAT_QUESTIONS, "version": 1,
                "summary": "Synthetic questions over a generated corpus.", "questions": questions}


def sentence_case(text):
    """Upper-case only the first letter, so "the Data Platform team" opens a sentence as itself."""
    return text[:1].upper() + text[1:]


def ref(evidence):
    """A planted passage, kept as it is until the layout has numbered its segment (`citation` resolves it)."""
    return evidence


def citation(evidence):
    return f"{evidence['source']}/{evidence['segmentIDs'][0]}"


def name_pools():
    """The smaller of the two languages' pools, so one limit holds for both. Two deliverables that are each other's
    look-alike are never both free, so only the reserved half counts."""
    size = lambda pool: min(len(getattr(words, pool)) for words in LEXICONS.values())
    return {"deliverables": size("DELIVERABLES"), "systems": size("SYSTEMS"), "projects": len(PROJECTS),
            "people": len(FIRST) * len(LAST), "risks": size("RISKS"), "initiatives": size("INITIATIVES")}


def max_storylines():
    """The most storylines the name pools can name, which is also the most meetings at one storyline per two."""
    pools = name_pools()
    count = 0
    while all(need <= pools[pool] for pool, need in name_demand(count + 1).items()):
        count += 1
    return count


def generate(seed=7, meetings=12, storylines=None, max_speakers=10, min_minutes=30, max_minutes=180, language="en",
             noise=DEFAULT_NOISE, filler=None):
    if language not in LEXICONS:
        raise SystemExit("--language must be en or pt")
    if noise < 0:
        raise SystemExit("--noise must not be negative")
    if filler is not None and (language != "en" or len(filler) < 500):
        raise SystemExit("--filler needs at least 500 English turns, and an English corpus")
    if not 1 <= max_speakers <= 10:
        raise SystemExit("--max-speakers must be between 1 and 10")
    if not 1 <= min_minutes <= max_minutes <= 180:
        raise SystemExit("meeting length must be within 1 to 180 minutes, minimum not above maximum")
    if meetings < 3:
        raise SystemExit("--meetings must be at least 3")
    default = meetings // 2
    storylines = default if storylines is None else storylines
    if storylines < 1:
        raise SystemExit("--storylines must be at least 1")
    # Refused before anything is built, with the number that fits, instead of failing part way through the plot.
    limit = max_storylines()
    if storylines > limit:
        raise SystemExit(f"the name pools hold at most {limit} storylines ({2 * limit + 1} meetings at one storyline per two): "
                         f"lower --meetings, or pass --storylines {limit} or fewer")
    # The ID says every option that changes the facts or the questions, so two corpora never share one by accident.
    name = f"synthetic-{GENERATOR_VERSION}-s{seed}-m{meetings}" + (f"-n{storylines}" if storylines != default else "")
    name += (f"-x{noise}" if noise != DEFAULT_NOISE else "") + ("-pt" if language == "pt" else "") + ("-real" if filler else "")
    corpus = Corpus(seed, meetings, storylines, max_speakers, min_minutes, max_minutes, language, noise, filler, name)
    return corpus.fixture(), corpus.question_file()


def checks():
    """`validate.py` beside this file, loaded by path so the script also runs where its folder is not on sys.path."""
    spec = importlib.util.spec_from_file_location("synthetic_validate", os.path.join(os.path.dirname(__file__), "validate.py"))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def write(out, fixture, questions):
    for folder, name, data in (("knowledge", fixture["id"], fixture), ("knowledge-questions", "questions", questions)):
        os.makedirs(os.path.join(out, folder), exist_ok=True)
        with open(os.path.join(out, folder, name + ".json"), "w", encoding="utf-8") as handle:
            json.dump(data, handle, ensure_ascii=False, indent=1, sort_keys=False)
            handle.write("\n")


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--out", required=True)
    parser.add_argument("--seed", type=int, default=7)
    parser.add_argument("--meetings", type=int, default=12)
    parser.add_argument("--storylines", type=int)
    parser.add_argument("--max-speakers", type=int, default=10)
    parser.add_argument("--min-minutes", type=int, default=30)
    parser.add_argument("--max-minutes", type=int, default=180)
    parser.add_argument("--language", choices=sorted(LEXICONS), default="en")
    parser.add_argument("--noise", type=int, default=DEFAULT_NOISE, help="facts nobody asks about, per meeting")
    parser.add_argument("--filler", help="a text file of real dialogue, one turn per line (fetch_qmsum.py --turns)")
    args = parser.parse_args(argv)
    filler = None
    if args.filler:
        with open(args.filler, encoding="utf-8") as handle:
            filler = [line.strip() for line in handle if line.strip()]
    fixture, questions = generate(args.seed, args.meetings, args.storylines, args.max_speakers, args.min_minutes,
                                  args.max_minutes, args.language, args.noise, filler)
    found = checks().problems(fixture, questions)
    if found:
        print("the generated corpus is unsound, nothing written:\n  " + "\n  ".join(found[:20]), file=sys.stderr)
        return 1
    write(args.out, fixture, questions)
    words = sum(len(s["text"].split()) for source in fixture["sources"] for s in source["segments"])
    print(f"{fixture['id']}: {len(fixture['sources'])} meetings, {words} words, "
          f"{len(fixture['expected']['assertions'])} assertions, {len(questions['questions'])} questions")
    return 0


if __name__ == "__main__":
    sys.exit(main())
