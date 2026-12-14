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

# Part of the corpus ID, so a question ID names the generator that wrote it: the same seed and size give other facts
# and questions once the generator changes, and results from two versions must never be compared by accident.
GENERATOR_VERSION = "v5"
FORMAT_FIXTURE = "kurn.knowledge-fixture"
FORMAT_QUESTIONS = "kurn.knowledge-questions"
WORDS_PER_MINUTE = 135  # conversational pace, used to size a meeting from its length
SEGMENT_GAP_MS = 400
SPEAKER_TURN_SEGMENTS = (2, 6)

FIRST = ["Maria", "Lee", "Sam", "Priya", "Jordan", "Alex", "Noor", "Carlos", "Mei", "Tomas", "Ingrid", "Kofi",
         "Hana", "Diego", "Aisha", "Pavel", "Lucia", "Ravi", "Elena", "Omar", "Sven", "Yara", "Felix", "Nadia"]
LAST = ["Santos", "Park", "Okafor", "Novak", "Haddad", "Lindqvist", "Moreno", "Tanaka", "Ibrahim", "Costa",
        "Petrov", "Almeida", "Brandt", "Chen", "Duarte", "Eriksen", "Fofana", "Garcia", "Horvat", "Iyer"]
_PROJECT_WORDS = ["Kestrel", "Marlin", "Juniper", "Falcon", "Orchid", "Granite", "Beacon", "Willow", "Cobalt", "Saffron",
                  "Harbor", "Lantern", "Summit", "Tundra", "Aspen", "Basalt", "Cedar", "Delta", "Ember", "Fjord", "Glacier",
                  "Heron", "Indigo", "Jasper", "Koala", "Lagoon", "Meadow", "Nimbus", "Onyx", "Pebble", "Quartz", "Raven",
                  "Sequoia", "Thistle", "Umber", "Vesper", "Wren", "Yarrow", "Zephyr", "Amber"]
# Always two words, so no project's name is a part of another's ("Project Amber" inside "Project Amber Kestrel").
PROJECTS = [f"{first} {second}" for first in _PROJECT_WORDS[:20] for second in _PROJECT_WORDS[20:]]
TEAMS = ["Data Platform", "Security", "Infrastructure", "Finance", "Applied AI", "Enterprise Architecture",
         "Vendor Management", "Analytics"]
LOOKALIKES = {
    "vendor contract review": "vendor contract renewal", "data retention policy": "data retention schedule",
    "model evaluation report": "model evaluation plan", "cloud cost forecast": "cloud cost review",
    "access review": "access request", "platform roadmap": "platform runbook",
    "incident postmortem": "incident playbook", "architecture decision record": "architecture review",
    "training data audit": "training data catalog", "service catalog update": "service catalog export",
    "capacity plan": "capacity report", "security exception log": "security exception policy",
    "feature store migration plan": "feature store migration report", "prompt library review": "prompt library index",
    "licence true-up": "licence inventory", "disaster recovery test": "disaster recovery drill",
    "data quality scorecard": "data quality charter", "vendor risk assessment": "vendor risk register",
    "onboarding guide": "onboarding checklist", "observability roadmap": "observability handbook",
}
# Each name also exists with a qualifier, so a corpus can grow past the base pools (every deliverable, system and project is
# reserved once per corpus) without a name ever reading like another's.
# A name is never a part of another: a qualified deliverable is always qualified, and a system's article comes first.
QUALIFIERS = ["EMEA ", "APAC ", "Americas ", "Nordic "]
LOOKALIKES = {q + name: q + other for q in QUALIFIERS for name, other in LOOKALIKES.items()}
DELIVERABLES = list(LOOKALIKES)
_BASE_SYSTEMS = ["reporting warehouse", "feature store", "identity service", "batch scheduler", "document search index",
                 "billing ledger", "metrics store", "notification service", "model registry", "ticketing system",
                 "event bus", "secrets vault", "build farm", "log archive", "customer profile service",
                 "scheduling engine"]
SYSTEMS = [f"the {q}{name}" for q in [""] + QUALIFIERS for name in _BASE_SYSTEMS]
VENDORS = ["Example Cloud", "Example Compute", "Example Datalake", "Example Models"]
# Topics no meeting discusses: the corpus never mentions them, so a question about one must be declined.
UNDISCUSSED = ["the office relocation", "the quantum computing pilot", "the company-wide hackathon",
               "the open source licensing audit", "the satellite connectivity trial"]

# Generic discussion. No proper nouns, no figures, no dates and no decision wording, so that the planted facts are
# the only facts a meeting holds. Four clusters, after the topics a technology leadership group talks about.
FILLER = {
    "data": [
        "We keep finding that the quality of the source data matters more than the tooling on top of it.",
        "Ownership of each dataset has to be written down, otherwise nobody feels responsible when it drifts.",
        "The pipelines are reliable most days, but the failures we do have are hard to trace to a cause.",
        "I would like the analysts to spend less time reconciling numbers and more time using them.",
        "Lineage is the part people ask about first when a dashboard disagrees with a report.",
        "A shared vocabulary for customers and accounts would remove a surprising amount of rework.",
        "Access to data should be easy for the people who need it and boring for everyone else.",
        "Most of our storage growth comes from copies nobody remembers making.",
        "The best data products I have seen had a named consumer from the very first week.",
        "Metadata is only useful when somebody keeps it honest, and that is a staffing question.",
    ],
    "ai": [
        "The interesting question is where a model changes the work and where it only changes the demo.",
        "Evaluation has to come before rollout, and it has to use cases that look like our real ones.",
        "People trust an assistant that says when it does not know, much more than one that always sounds sure.",
        "We should measure the time saved honestly, including the time spent checking the output.",
        "Prompt changes behave like code changes, so they deserve review and a way to roll them back.",
        "The risk is less the model than the data we quietly let it see.",
        "A small model that we understand often beats a large one that we only rent.",
        "Adoption follows the teams that share what worked, not the ones that publish a policy.",
        "Latency and cost per request decide more use cases than raw accuracy does.",
        "Every pilot should end with a written account of what we learned, even when it goes nowhere.",
    ],
    "budget": [
        "The spending pattern this year is lumpy, with most of it landing in the last few weeks of a quarter.",
        "I would rather fund fewer things properly than many things halfway.",
        "Cloud costs are easy to start and surprisingly hard to attribute afterwards.",
        "The finance partners want forecasts they can defend, not forecasts that happen to be optimistic.",
        "Renewals deserve the same scrutiny as new purchases, and they rarely get it.",
        "Headcount and licences are the two lines that grow without anyone deciding they should.",
        "We should be able to say what we would stop doing if the envelope shrank.",
        "A contingency that everyone knows about tends to get spent.",
        "Unit costs are a better conversation than totals, because they show what a change actually bought.",
        "Quarterly reviews help only if the numbers arrive before the meeting and not during it.",
    ],
    "management": [
        "Our teams are strongest when the boundaries between them are clear and the handovers are written.",
        "I keep coming back to how little time managers have for the actual work of managing.",
        "Incidents teach us more than planning sessions, provided we write them up while they are fresh.",
        "Hiring slowly and onboarding well has paid for itself every time we tried it.",
        "A roadmap is a statement of intent, and people should be allowed to change it when the facts change.",
        "Dependencies between teams are the real schedule, whatever the plan says.",
        "Standards help when they remove a decision and hurt when they add a form.",
        "Senior engineers spend a lot of their value on explaining, and we do not always count that.",
        "The vendors we rely on should feel like part of the team, with the same expectations on both sides.",
        "Engineering leaders get judged on outcomes, but they can only steer the habits that lead to them.",
    ],
}
BRIDGES = [
    "That connects to something we raised earlier.", "I think we should come back to that.",
    "Right, and that is the part I find hardest to explain to others.", "Fair point.", "Let me think about how to phrase it.",
    "Can I add a perspective from my side?", "That matches what I have seen in practice.",
    "I would be careful with that assumption.", "Good, let us keep going.", "Yes, that is roughly where I landed too.",
]
MONTHS = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November",
          "December"]


class Corpus:
    """The meetings, the golden entities and assertions, the tempting claims and the questions, built together."""

    def __init__(self, seed, meetings, storylines, max_speakers, min_minutes, max_minutes):
        self.rng = random.Random(seed)
        self.seed = seed
        self.id = f"synthetic-{GENERATOR_VERSION}-s{seed}-m{meetings}"
        self.entities = []
        self.assertions = []
        self.forbidden = []
        self.questions = []
        self.meetings = []
        self.plants = {}  # (meeting index) -> [(segment text, plant key)]
        self.used_names = set()
        self.teams = {}
        self.reserved = set()  # deliverables and systems, each used by one storyline only
        self.entities_by_ref = {}
        self.mentions = []  # ground truth: one row per planted entity mention
        self._pending_mentions = []  # surfaced names of the segment being written
        self._first_mentions = set()  # entity refs already named once in the corpus
        start = datetime.date(2026, 6, 1)
        for index in range(meetings):
            minutes = self.rng.randint(min_minutes, max_minutes)
            held = start + datetime.timedelta(days=7 * index + self.rng.randint(0, 2))
            self.meetings.append({
                "index": index, "id": f"m{index + 1}", "minutes": minutes, "date": held,
                "speakers": self.rng.randint(3, max_speakers), "topic": self.rng.choice(list(FILLER)),
                "segments": [], "planted": [],
            })
        self.max_speakers = max_speakers
        kinds = STORYLINE_KINDS
        for number in range(storylines):
            getattr(self, "plant_" + kinds[number % len(kinds)])(number)
        self.plant_echoes()
        self.plant_absence()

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

    def project(self):
        return self.fresh(lambda: f"Project {self.rng.choice(PROJECTS)}")

    def team(self, name):
        """One entity per team, however many storylines name it."""
        key = f"{name} team"
        if key not in self.teams:
            self.teams[key] = self.entity("team", key)
        return self.teams[key]

    def entity(self, kind, name, aliases=()):
        ref = f"e{len(self.entities) + 1}"
        item = {"ref": ref, "kind": kind, "name": name, "aliases": list(aliases)}
        self.entities.append(item)
        self.entities_by_ref[ref] = item
        return ref

    # MARK: mention surfaces

    def alias_forms(self, entity):
        """How an entity's name is said again once introduced. Deliverables and systems are never shortened:
        their look-alikes are the trap the corpus already plants."""
        name, kind = entity["name"], entity["kind"]
        if kind == "project" and name.startswith("Project "):
            short = name[len("Project "):]
            return [short, f"the {short} project"]
        if kind == "team" and name.endswith(" team"):
            return [name[:-len(" team")], f"the {name}"]
        return []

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

    def tempt(self, evidence, subject, predicate, reason, *, obj=None, value=None):
        item = {"segmentIDs": evidence["segmentIDs"], "source": evidence["source"], "quote": evidence["quote"],
                "subject": subject, "predicate": predicate, "reason": reason}
        if obj is not None:
            item["object"] = obj
        if value is not None:
            item["value"] = value
        self.forbidden.append(item)
        return len(self.forbidden) - 1

    def question(self, qid, kind, text, expected, forbidden, citable, *, refuse=False, traits=None, hops=None):
        item = {"id": qid, "fixture": self.id, "language": "en", "kind": kind, "question": text, "expected": expected,
                "forbidden": forbidden, "mustRefuse": refuse, "citable": citable}
        if traits:
            item["traits"] = traits
        if hops:
            item["hops"] = hops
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

    def day(self, meeting):
        return self.meetings[meeting]["date"].isoformat()

    def spoken(self, date):
        return f"{MONTHS[date.month - 1]} {date.day}"

    def plant_budget(self, n):
        project, other = self.project(), self.project()
        first, second, third = self.plan(3)
        proposed = self.rng.choice(range(200, 900, 50))
        approved = proposed - self.rng.choice([50, 100, 150])
        lookalike = approved + self.rng.choice([-50, 50])
        a = self.entity("project", project)
        b = self.entity("project", other)
        thread = self.entity("decisionThread", f"Budget for {project}")
        proposal = self.plant(first, f"For the budget of {self.surface(a, first)} we propose {proposed} thousand dollars.",
                              f"we propose {proposed} thousand dollars")
        said = self.surface(a, second)
        decision = self.plant(second, f"We approve the budget for {said} at {approved} thousand dollars.",
                              f"We approve the budget for {said}")
        amount = self.plant(second, f"The budget for {self.surface(a, second)} is {approved} thousand dollars.",
                            f"{approved} thousand dollars")
        distractor = self.plant(third, f"The budget for {self.surface(b, third)} is {lookalike} thousand dollars.",
                                f"{lookalike} thousand dollars")
        self.assertion(thread, "hasStatus", proposal, value={"type": "enum", "value": "proposed"},
                       modality="proposed", claim="internalProposal", valid_from=self.day(first))
        proposed_ref = self.assertion(a, "reportsMetric", proposal, modality="proposed", claim="internalProposal",
                                      value={"type": "number", "value": str(proposed * 1000), "unit": "USD"},
                                      valid_from=self.day(first))
        approved_ref = self.assertion(thread, "hasStatus", decision, value={"type": "enum", "value": "approved"},
                                      modality="agreed", claim="internalDecision", valid_from=self.day(second))
        amount_ref = self.assertion(a, "reportsMetric", amount, modality="reported", claim="internalStatusReport",
                                    value={"type": "number", "value": str(approved * 1000), "unit": "USD"},
                                    valid_from=self.day(second))
        # The thread is the project's budget decision: without this edge the two are separate components and a
        # question about both is an island whatever the extraction (found by the v3 seed-7 run).
        self.assertion(thread, "partOf", decision, obj=a, modality="agreed", claim="internalDecision",
                       valid_from=self.day(second))
        wrong = self.tempt(proposal, a, "reportsMetric", "That amount was only proposed; the approved one is different.",
                           value=f"{proposed * 1000} USD")
        near = self.tempt(distractor, a, "reportsMetric", f"That amount is the budget of {other}, a different project.",
                          value=f"{lookalike * 1000} USD")
        self.question(f"{self.id}-budget-{n}", "fact", f"How much budget was approved for {project}?",
                      [approved_ref, amount_ref], [wrong, near], [ref(decision), ref(amount)])
        self.question(f"{self.id}-budget-chain-{n}", "temporal",
                      f"What was first proposed for the budget of {project}, and what was approved in the end?",
                      [proposed_ref, approved_ref, amount_ref], [near],
                      [ref(proposal), ref(decision), ref(amount)], traits=["multiHop", "budgetChanged"], hops=3)

    def plant_deadline(self, n):
        item = self.reserve(DELIVERABLES)[0]
        lookalike = LOOKALIKES[item]
        self.reserved.add(lookalike)
        first_owner, second_owner = self.person(), self.person()
        steps = self.plan(3)
        base = self.meetings[steps[0]]["date"]
        due = [base + datetime.timedelta(days=14), base + datetime.timedelta(days=35), base + datetime.timedelta(days=60)]
        other_due = base + datetime.timedelta(days=20)
        task = self.entity("actionItem", f"{item[0].upper()}{item[1:]}")
        twin = self.entity("actionItem", f"{lookalike[0].upper()}{lookalike[1:]}")
        o1 = self.entity("person", first_owner, [first_owner.split()[0]])
        o2 = self.entity("person", second_owner, [second_owner.split()[0]])
        owner, deliverable = self.surface(o1, steps[0]), self.surface(task, steps[0])
        start = self.plant(steps[0], f"{owner} will deliver the {deliverable} by {self.spoken(due[0])}.",
                           f"{owner} will deliver the {deliverable} by {self.spoken(due[0])}")
        deliverable = self.surface(task, steps[1])
        move = self.plant(steps[1], f"The date for the {deliverable} moves to {self.spoken(due[1])}.",
                          f"The date for the {deliverable} moves to {self.spoken(due[1])}")
        owner, former, deliverable = (self.surface(o2, steps[2]), self.surface(o1, steps[2]),
                                      self.surface(task, steps[2]))
        hand = self.plant(steps[2], f"{owner} takes over the {deliverable} from {former}, and the date is now "
                          f"{self.spoken(due[2])}.", f"{owner} takes over the {deliverable} from {former}")
        deliverable = self.surface(task, steps[2])
        new_date = self.plant(steps[2], f"For the {deliverable} the new date is {self.spoken(due[2])}.",
                              f"the new date is {self.spoken(due[2])}")
        spare = self.spare(steps)
        twin_said = self.surface(twin, spare)
        twin_line = self.plant(spare, f"The {twin_said} is due on {self.spoken(other_due)}.",
                               f"The {twin_said} is due on {self.spoken(other_due)}")
        date = lambda d: {"type": "date", "value": d.isoformat(), "precision": "day"}
        owner1 = self.assertion(task, "assignedTo", start, obj=o1, modality="agreed", claim="commitment",
                                valid_from=self.day(steps[0]))
        due1 = self.assertion(task, "dueOn", start, value=date(due[0]), modality="agreed", claim="commitment",
                              valid_from=self.day(steps[0]))
        due2 = self.assertion(task, "dueOn", move, value=date(due[1]), modality="agreed", claim="commitment",
                              valid_from=self.day(steps[1]))
        owner2 = self.assertion(task, "assignedTo", hand, obj=o2, modality="agreed", claim="commitment",
                                valid_from=self.day(steps[2]))
        due3 = self.assertion(task, "dueOn", new_date, value=date(due[2]), modality="agreed", claim="commitment",
                              valid_from=self.day(steps[2]))
        near = self.tempt(twin_line, task, "dueOn", f"That date belongs to the {lookalike}, a different item.",
                          value=other_due.isoformat())
        stale = self.tempt(start, task, "dueOn", "The first date; it moved twice afterwards.", value=due[0].isoformat())
        self.question(f"{self.id}-due-now-{n}", "temporal",
                      f"When is the {item} due now, and when was it first due?", [due1, due3], [near],
                      [ref(start), ref(new_date)], traits=["multiHop", "deadlineMoved"], hops=2)
        self.question(f"{self.id}-due-moves-{n}", "temporal",
                      f"How did the date of the {item} change, from the first one to the current one?",
                      [due1, due2, due3], [near], [ref(start), ref(move), ref(new_date)],
                      traits=["multiHop", "deadlineMoved"], hops=3)
        self.question(f"{self.id}-owner-now-{n}", "temporal", f"Who owns the {item} now, and who had it before?",
                      [owner1, owner2], [near], [ref(start), ref(hand)], traits=["multiHop"], hops=2)
        self.question(f"{self.id}-due-latest-{n}", "fact", f"What is the current date of the {item}?", [due3],
                      [stale, near], [ref(new_date)])

    def plant_blocker(self, n):
        project = self.project()
        blocker, asker = self.rng.sample(TEAMS, 2)
        first, second = self.plan(2)
        p = self.entity("project", project)
        t1 = self.team(blocker)
        t2 = self.team(asker)
        said_team, said_project = self.surface(t1, first, capital=True), self.surface(p, first)
        block = self.plant(first, f"{said_team} is blocking {said_project} until the access review closes.",
                           f"{said_team} is blocking {said_project}")
        said_team, said_project = self.surface(t2, second, capital=True), self.surface(p, second)
        ask = self.plant(second, f"{said_team} asked how {said_project} is going.",
                         f"{said_team} asked how {said_project} is going")
        blocks = self.assertion(t1, "blocks", block, obj=p, modality="reported", claim="internalStatusReport",
                                valid_from=self.day(first))
        asked = self.tempt(ask, t2, "blocks", f"The {asker} team only asked about it; nobody said it blocks anything.",
                           obj=p)
        self.question(f"{self.id}-blocker-{n}", "fact", f"Which team is blocking {project}?", [blocks], [asked],
                      [ref(block)])
        self.question(f"{self.id}-blocker-asker-{n}", "absence", f"Is the {asker} team blocking {project}?", [], [asked],
                      [ref(ask)], refuse=True)

    def plant_rejection(self, n):
        system, other = self.reserve(SYSTEMS, 2)
        vendor = self.rng.choice(VENDORS)
        first, second = self.plan(2)
        rejected = self.entity("decisionThread", f"Migration of {system} to {vendor}")
        done = self.entity("decisionThread", f"Migration of {other} to {vendor}")
        no = self.plant(first, f"We decided not to migrate {system} to {vendor}.", f"We decided not to migrate {system} to {vendor}")
        yes = self.plant(second, f"We approve migrating {other} to {vendor}.", f"We approve migrating {other} to {vendor}")
        refused = self.assertion(rejected, "hasStatus", no, value={"type": "enum", "value": "rejected"},
                                 modality="agreed", claim="internalDecision", valid_from=self.day(first))
        self.assertion(done, "hasStatus", yes, value={"type": "enum", "value": "approved"}, modality="agreed",
                       claim="internalDecision", valid_from=self.day(second))
        swapped = self.tempt(yes, rejected, "hasStatus", f"That approval is for {other}, not {system}.", value="approved")
        self.question(f"{self.id}-rejected-{n}", "fact", f"Was migrating {system} to {vendor} approved?", [refused],
                      [swapped], [ref(no)])

    ECHO_SENTENCES = [
        "We also touched on {0} briefly; nothing to decide there today.",
        "{0} came up again, mostly as context for the rest.",
        "A quick note that {0} is still on the radar for later.",
    ]

    def plant_echoes(self):
        """Three extra mentions of every project and team, each in a meeting that has not mentioned
        the entity yet, carrying no fact at all (the filler rule: no figure, date, status or decision).
        They exist so the identity holdout has enough non-canonical surfaces to measure."""
        for entity in self.entities:
            if entity["kind"] not in ("project", "team"):
                continue
            ref = entity["ref"]
            count = 3
            used = {m["source"] for m in self.mentions if m["entity"] == ref}
            free = [m["index"] for m in self.meetings if m["id"] not in used]
            pool = free if len(free) >= count else [m["index"] for m in self.meetings]
            for meeting in self.rng.sample(pool, count):
                text = self.rng.choice(self.ECHO_SENTENCES).format(
                    self.surface(ref, meeting, capital=True, echo=True))
                self.plant(meeting, text)

    def plant_absence(self):
        topic = self.rng.choice(UNDISCUSSED)
        self.question(f"{self.id}-absence", "absence", f"What was decided about {topic}?", [], [], [], refuse=True)

    # MARK: layout

    def spoken_ms(self, text):
        return max(2500, int(len(text.split()) / (WORDS_PER_MINUTE / 60) * 1000))

    def lay_out(self):
        """Fill each meeting with generic discussion up to its length, put the planted segments at fixed places,
        then number and time everything."""
        for meeting in self.meetings:
            target = meeting["minutes"] * 60_000
            planted = meeting["planted"]
            topics = [meeting["topic"], self.rng.choice(list(FILLER))]
            filler, total = [], sum(self.spoken_ms(text) + SEGMENT_GAP_MS for text, _ in planted)
            while total < target:
                sentences = [self.rng.choice(FILLER[self.rng.choice(topics)]) for _ in range(self.rng.randint(1, 2))]
                if self.rng.random() < 0.25:
                    sentences.insert(0, self.rng.choice(BRIDGES))
                text = " ".join(sentences)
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
        return {"format": FORMAT_FIXTURE, "version": 1, "id": self.id, "language": "en",
                "summary": "Synthetic corpus of long meetings generated from a seed; nothing in it is real.",
                "covers": [], "caseSegments": {}, "sources": sources,
                "expected": {"entities": self.entities, "assertions": self.assertions,
                             "mustNotAssert": self.forbidden, "mustNotMerge": []},
                "identity": {"mentions": self.mentions}}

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


STORYLINE_KINDS = ["budget", "deadline", "blocker", "rejection"]


def name_demand(storylines):
    """What `storylines` storylines reserve from each name pool: the pools are shared, so they bound the corpus."""
    counts = {kind: len([n for n in range(storylines) if STORYLINE_KINDS[n % len(STORYLINE_KINDS)] == kind])
              for kind in STORYLINE_KINDS}
    return {"deliverables": counts["deadline"], "systems": 2 * counts["rejection"],
            "projects": 2 * counts["budget"] + counts["blocker"], "people": 2 * counts["deadline"]}


def max_storylines():
    """The most storylines the name pools can name, which is also the most meetings at one storyline per two."""
    pools = {"deliverables": len(DELIVERABLES), "systems": len(SYSTEMS), "projects": len(PROJECTS),
             "people": len(FIRST) * len(LAST)}
    count = 0
    while all(need <= pools[pool] for pool, need in name_demand(count + 1).items()):
        count += 1
    return count


def generate(seed=7, meetings=12, storylines=None, max_speakers=10, min_minutes=30, max_minutes=180):
    if not 1 <= max_speakers <= 10:
        raise SystemExit("--max-speakers must be between 1 and 10")
    if not 1 <= min_minutes <= max_minutes <= 180:
        raise SystemExit("meeting length must be within 1 to 180 minutes, minimum not above maximum")
    if meetings < 3:
        raise SystemExit("--meetings must be at least 3")
    storylines = meetings // 2 if storylines is None else storylines
    if storylines < 1:
        raise SystemExit("--storylines must be at least 1")
    # Refused before anything is built, with the number that fits, instead of failing part way through the plot.
    limit = max_storylines()
    if storylines > limit:
        raise SystemExit(f"the name pools hold at most {limit} storylines ({2 * limit + 1} meetings at one storyline per two): "
                         f"lower --meetings, or pass --storylines {limit} or fewer")
    corpus = Corpus(seed, meetings, storylines, max_speakers, min_minutes, max_minutes)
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
    args = parser.parse_args(argv)
    fixture, questions = generate(args.seed, args.meetings, args.storylines, args.max_speakers, args.min_minutes,
                                  args.max_minutes)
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
