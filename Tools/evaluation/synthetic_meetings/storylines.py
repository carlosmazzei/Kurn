"""The plots of the synthetic corpus: what is planted in the meetings and what is asked about it.

Each `plant_*` writes a few sentences into meetings chosen in time order, the golden assertions they support, a tempting
claim that must not be stated and the questions. A question may cite any passage of its own storyline (`citable`), the
look-alike included: naming the other item to tell them apart is a good answer, not a wrong citation. What an answer has
to cite is the evidence of each claim it states, which the scorer checks claim by claim.

`answerKeys` let the evaluation accept an answer without a judge. They are written only where finding the words settles
the matter: one amount, date or name, or two names in different roles. A question about order, change or approval has
none, nor has a list (an item too many is wrong) or who stood on which side (the names swapped read the same).
"""

import datetime

STORYLINE_KINDS = ["budget", "deadline", "blocker", "rejection", "workload", "dependency", "risk", "reopened", "conflict",
                   "stance"]
WORKLOAD_ITEMS = 3
NOISE_PEOPLE = 8


def name_demand(storylines, kinds=None):
    """What `storylines` storylines reserve from each name pool: the pools are shared, so they bound the corpus."""
    kinds = kinds or STORYLINE_KINDS
    count = {kind: len([n for n in range(storylines) if kinds[n % len(kinds)] == kind]) for kind in STORYLINE_KINDS}
    return {"deliverables": count["deadline"] + (WORKLOAD_ITEMS + 1) * count["workload"] + count["reopened"],
            "systems": 2 * count["rejection"],
            "projects": 2 * count["budget"] + count["blocker"] + 2 * count["dependency"] + count["conflict"],
            "people": 2 * count["deadline"] + 2 * count["workload"] + 2 * count["stance"] + NOISE_PEOPLE,
            "risks": count["risk"], "initiatives": count["stance"]}


class Storylines:
    """Mixed into `Corpus`, which supplies the names, `say`, `ask`, `assertion` and `tempt`."""

    def date_value(self, date):
        return {"type": "date", "value": date.isoformat(), "precision": "day"}

    def status(self, value):
        return {"type": "enum", "value": value}

    def plant_budget(self, n):
        a, b = self.entity("project", self.project()), self.entity("project", self.project())
        name = self.name(a)
        first, second, third = self.plan(3)
        proposed = self.rng.choice(range(200, 900, 50))
        approved = proposed - self.rng.choice([50, 100, 150])
        near_amount = approved + self.rng.choice([-50, 50])
        thread = self.entity("decisionThread", self.words.BUDGET_THREAD.format(name))
        proposal = self.say(first, "budget.proposal", a=self.surface(a, first), amount=proposed)
        decision = self.say(second, "budget.decision", a=self.surface(a, second), amount=approved)
        amount = self.say(second, "budget.amount", a=self.surface(a, second), amount=approved)
        distractor = self.say(third, "budget.amount", a=self.surface(b, third), amount=near_amount)
        money = lambda thousands: {"type": "number", "value": str(thousands * 1000), "unit": self.words.CURRENCY}
        self.assertion(thread, "hasStatus", proposal, value=self.status("proposed"), modality="proposed",
                       claim="internalProposal", valid_from=self.day(first))
        proposed_ref = self.assertion(a, "reportsMetric", proposal, value=money(proposed), modality="proposed",
                                      claim="internalProposal", valid_from=self.day(first))
        approved_ref = self.assertion(thread, "hasStatus", decision, value=self.status("approved"), modality="agreed",
                                      claim="internalDecision", valid_from=self.day(second))
        amount_ref = self.assertion(a, "reportsMetric", amount, value=money(approved), modality="reported",
                                    claim="internalStatusReport", valid_from=self.day(second))
        self.assertion(b, "reportsMetric", distractor, value=money(near_amount), modality="reported",
                       claim="internalStatusReport", valid_from=self.day(third))
        # The thread is the project's budget decision: without this edge the two are separate components and a
        # question about both is an island whatever the extraction (found by the v3 seed-7 run).
        self.assertion(thread, "partOf", decision, obj=a, modality="agreed", claim="internalDecision",
                       valid_from=self.day(second))
        unit = self.words.CURRENCY
        wrong = self.tempt(proposal, a, "reportsMetric", "That amount was only proposed; the approved one is different.",
                           value=f"{proposed * 1000} {unit}", keys=self.words.amount_keys(proposed))
        near = self.tempt(distractor, a, "reportsMetric", f"That amount is the budget of {self.name(b)}, a different project.",
                          value=f"{near_amount * 1000} {unit}", keys=self.words.amount_keys(near_amount))
        story = [proposal, decision, amount, distractor]
        keys = self.words.amount_keys(approved)
        self.ask("budget", n, "fact", [approved_ref, amount_ref], [wrong, near], story,
                 keys={approved_ref: keys, amount_ref: keys}, a=a)
        self.ask("budget-chain", n, "temporal", [proposed_ref, approved_ref, amount_ref], [near], story,
                 traits=["multiHop", "budgetChanged"], hops=3, a=a)
        self.ask("unstated-owner", n, "absence", [], [], story, refuse=True, traits=["unstatedAttribute"], a=a)

    def plant_deadline(self, n):
        item, twin_item = self.deliverable()
        task, twin = self.entity("actionItem", item), self.entity("actionItem", twin_item)
        o1, o2 = self.human(), self.human()
        steps = self.plan(3)
        held = [self.meetings[step]["date"] for step in steps]
        # Every date is still ahead when it is said and later than the one it replaces, as a postponed deadline is.
        due = [held[0] + datetime.timedelta(days=14)]
        for index in (1, 2):
            due.append(max(held[index], due[-1]) + datetime.timedelta(days=self.rng.randint(8, 24)))
        spare = self.spare(steps)
        other_due = self.meetings[spare]["date"] + datetime.timedelta(days=20)
        while other_due in due:
            other_due += datetime.timedelta(days=1)
        spoken = self.words.spoken_date
        start = self.say(steps[0], "deadline.start", who=self.surface(o1, steps[0]), item=self.said(task, steps[0]),
                         date=spoken(due[0]))
        move = self.say(steps[1], "deadline.move", item=self.said(task, steps[1]), date=spoken(due[1]))
        hand = self.say(steps[2], "deadline.hand", who=self.surface(o2, steps[2]), former=self.surface(o1, steps[2]),
                        item=self.said(task, steps[2]), date=spoken(due[2]))
        new_date = self.say(steps[2], "deadline.new", item=self.said(task, steps[2]), date=spoken(due[2]))
        twin_line = self.say(spare, "deadline.twin", item=self.said(twin, spare), date=spoken(other_due))
        commit = dict(modality="agreed", claim="commitment")
        owner1 = self.assertion(task, "assignedTo", start, obj=o1, valid_from=self.day(steps[0]), **commit)
        due1 = self.assertion(task, "dueOn", start, value=self.date_value(due[0]), valid_from=self.day(steps[0]), **commit)
        due2 = self.assertion(task, "dueOn", move, value=self.date_value(due[1]), valid_from=self.day(steps[1]), **commit)
        owner2 = self.assertion(task, "assignedTo", hand, obj=o2, valid_from=self.day(steps[2]), **commit)
        due3 = self.assertion(task, "dueOn", new_date, value=self.date_value(due[2]), valid_from=self.day(steps[2]), **commit)
        self.assertion(twin, "dueOn", twin_line, value=self.date_value(other_due), valid_from=self.day(spare), **commit)
        date_keys = self.words.date_keys
        near = self.tempt(twin_line, task, "dueOn", f"That date belongs to {self.name(twin)}, a different item.",
                          value=other_due.isoformat(), keys=date_keys(other_due))
        stale = self.tempt(start, task, "dueOn", "The first date; it moved twice afterwards.", value=due[0].isoformat(),
                           keys=date_keys(due[0]) + date_keys(due[1]))
        story = [start, move, hand, new_date, twin_line]
        self.ask("due-now", n, "temporal", [due1, due3], [near], story, traits=["multiHop", "deadlineMoved"], hops=2, item=task)
        self.ask("due-moves", n, "temporal", [due1, due2, due3], [near], story, traits=["multiHop", "deadlineMoved"], hops=3,
                 item=task)
        self.ask("owner-now", n, "temporal", [owner1, owner2], [near], story, traits=["multiHop"], hops=2, item=task)
        self.ask("due-latest", n, "fact", [due3], [stale, near], story, keys={due3: date_keys(due[2])}, item=task)

    def plant_blocker(self, n):
        p = self.entity("project", self.project())
        blocker, asker = self.rng.sample(self.words.TEAMS, 2)
        first, second = self.plan(2)
        t1, t2 = self.team(blocker), self.team(asker)
        block = self.say(first, "blocker.blocks", team=self.surface(t1, first, capital=True), a=self.surface(p, first))
        question = self.say(second, "blocker.asks", team=self.surface(t2, second, capital=True), a=self.surface(p, second))
        blocks = self.assertion(t1, "blocks", block, obj=p, modality="reported", claim="internalStatusReport",
                                valid_from=self.day(first))
        asked = self.tempt(question, t2, "blocks", f"The {asker} team only asked about it; nobody said it blocks anything.",
                           obj=p, keys=[asker])
        story = [block, question]
        self.ask("blocker", n, "fact", [blocks], [asked], story, keys={blocks: [blocker]}, a=p)
        # The meetings do answer this: the other team blocks it. Declining would be the wrong answer, so it is not one of
        # the questions to refuse (v5 scored it as one, which failed every correct "no").
        self.ask("blocker-asker", n, "contrast", [blocks], [asked], story, a=p, asker=asker)
        self.ask("unstated-budget", n, "absence", [], [], story, refuse=True, traits=["unstatedAttribute"], a=p)

    def plant_rejection(self, n):
        system, other = self.reserve(self.words.SYSTEMS, 2)
        vendor = self.rng.choice(self.words.VENDORS)
        first, second = self.plan(2)
        rejected = self.entity("decisionThread", self.words.MIGRATION_THREAD.format(system, vendor))
        done = self.entity("decisionThread", self.words.MIGRATION_THREAD.format(other, vendor))
        no = self.say(first, "rejection.no", system=system, vendor=vendor)
        yes = self.say(second, "rejection.yes", system=other, vendor=vendor)
        refused = self.assertion(rejected, "hasStatus", no, value=self.status("rejected"), modality="agreed",
                                 claim="internalDecision", valid_from=self.day(first))
        self.assertion(done, "hasStatus", yes, value=self.status("approved"), modality="agreed", claim="internalDecision",
                       valid_from=self.day(second))
        swapped = self.tempt(yes, rejected, "hasStatus", f"That approval is for {other}, not {system}.", value="approved")
        self.ask("rejected", n, "fact", [refused], [swapped], [no, yes], system=system, vendor=vendor)

    def plant_workload(self, n):
        """One person's items, each said in a meeting of its own: a list no single passage holds."""
        who, colleague = self.human(), self.human()
        refs, story = [], []
        for step in self.plan(WORKLOAD_ITEMS):
            item, _ = self.deliverable()
            task = self.entity("actionItem", item)
            said = self.say(step, "workload.item", who=self.surface(who, step), item=self.said(task, step))
            ref = self.assertion(task, "assignedTo", said, obj=who, modality="agreed", claim="commitment",
                                 valid_from=self.day(step))
            refs.append(ref)
            story.append(said)
        item, _ = self.deliverable()
        reviewed = self.entity("actionItem", item)
        spare = self.spare()
        offer = self.say(spare, "workload.other", who=self.surface(who, spare), item=self.said(reviewed, spare))
        near = self.tempt(offer, reviewed, "assignedTo", "They only offered to review it and will not own it.", obj=who,
                          keys=[self.name(reviewed)])
        self.assertion(reviewed, "assignedTo", self.say(spare, "workload.item", who=self.surface(colleague, spare),
                                                         item=self.said(reviewed, spare)),
                       obj=colleague, modality="agreed", claim="commitment", valid_from=self.day(spare))
        self.ask("workload", n, "list", refs, [near], story + [offer], traits=["aggregation"], hops=WORKLOAD_ITEMS, who=self.name(who))

    def plant_dependency(self, n):
        a, b = self.entity("project", self.project()), self.entity("project", self.project())
        blocker = self.rng.choice(self.words.TEAMS)
        first, second = self.plan(2)
        team = self.team(blocker)
        needs = self.say(first, "dependency.needs", a=self.surface(a, first, capital=True), b=self.surface(b, first))
        held = self.say(second, "dependency.blocks", team=self.surface(team, second, capital=True), b=self.surface(b, second))
        depends = self.assertion(a, "dependsOn", needs, obj=b, modality="reported", claim="internalStatusReport",
                                 valid_from=self.day(first))
        blocks = self.assertion(team, "blocks", held, obj=b, modality="reported", claim="internalStatusReport",
                                valid_from=self.day(second))
        self.ask("dependency", n, "relation", [depends, blocks], [], [needs, held], traits=["multiHop"], hops=2,
                 keys={depends: [self.name(b).split(" ", 1)[1]], blocks: [blocker]}, a=a)

    def plant_risk(self, n):
        risk = self.reserve(self.words.RISKS)[0]
        ref = self.entity("risk", risk)
        first, second = self.plan(2)
        raised = self.say(first, "risk.raised", risk=self.surface(ref, first))
        eased = self.say(second, "risk.mitigated", risk=self.surface(ref, second))
        self.assertion(ref, "hasStatus", raised, value=self.status("identified"), modality="reported",
                       claim="internalStatusReport", valid_from=self.day(first))
        now = self.assertion(ref, "hasStatus", eased, value=self.status("mitigated"), modality="reported",
                             claim="internalStatusReport", valid_from=self.day(second))
        self.ask("risk", n, "temporal", [now], [], [raised, eased], traits=["statusChanged"], risk=risk)

    def plant_reopened(self, n):
        item, _ = self.deliverable()
        task = self.entity("actionItem", item)
        first, second = self.plan(2)
        done = self.say(first, "reopened.done", item=self.said(task, first))
        again = self.say(second, "reopened.again", item=self.said(task, second))
        self.assertion(task, "hasStatus", done, value=self.status("completed"), modality="reported",
                       claim="internalStatusReport", valid_from=self.day(first))
        now = self.assertion(task, "hasStatus", again, value=self.status("reopened"), modality="agreed",
                             claim="internalDecision", valid_from=self.day(second))
        stale = self.tempt(done, task, "hasStatus", "It was finished, but it was reopened later.", value="completed")
        self.ask("reopened", n, "temporal", [now], [stale], [done, again], traits=["reopened"], item=task)

    def plant_conflict(self, n):
        """Two teams put the same project at different figures in one meeting: the answer has to give both."""
        p = self.entity("project", self.project())
        one, two = self.rng.sample(self.words.TEAMS, 2)
        meeting = self.plan(1)[0]
        high = self.rng.choice(range(55, 95, 5))
        low = high - self.rng.choice([15, 20, 25])
        refs, story = [], []
        for team, amount, key in ((one, high, "conflict.first"), (two, low, "conflict.second")):
            said = self.say(meeting, key, team=self.surface(self.team(team), meeting, capital=True),
                            a=self.surface(p, meeting), amount=amount)
            refs.append(self.assertion(p, "reportsMetric", said, modality="reported", claim="internalStatusReport",
                                       value={"type": "number", "value": str(amount), "unit": "percent"},
                                       valid_from=self.day(meeting)))
            story.append(said)
        self.ask("conflict", n, "conflict", refs, [], story, traits=["disagreement"], a=p)

    def plant_stance(self, n):
        name = self.reserve(self.words.INITIATIVES)[0]
        item = self.entity("initiative", name)
        pro, con = self.human(), self.human()
        first, second = self.plan(2)
        yes = self.say(first, "stance.proposes", who=self.surface(pro, first), item=self.said(item, first))
        no = self.say(second, "stance.opposes", who=self.surface(con, second), item=self.said(item, second))
        shape = dict(obj=item, modality="reported", claim="internalStatusReport")
        proposes = self.assertion(pro, "proposes", yes, valid_from=self.day(first), **shape)
        opposes = self.assertion(con, "opposes", no, valid_from=self.day(second), **shape)
        self.ask("stance", n, "attribution", [proposes, opposes], [], [yes, no], traits=["whoSaid"], hops=2, item=item)

    def plant_noise(self, per_meeting):
        """Owners, dates and statuses nobody asks about, spread over every meeting. Without them the golden set holds only
        what the questions need, and any read of the knowledge layer is already the answer."""
        items = list(self.words.NOISE_ITEMS)
        self.rng.shuffle(items)
        people = [self.human() for _ in range(NOISE_PEOPLE)] if per_meeting else []
        for number in range(min(per_meeting * len(self.meetings), len(items))):
            meeting = number % len(self.meetings)
            task = self.entity("actionItem", items[number])
            kind = ("owner", "due", "done")[self.rng.randrange(3)]
            who, fields, value = self.rng.choice(people), {"item": self.said(task, meeting)}, {}
            if kind == "owner":
                fields["who"] = self.surface(who, meeting)
                value = {"obj": who}
            elif kind == "due":
                date = self.meetings[meeting]["date"] + datetime.timedelta(days=self.rng.randint(5, 40))
                fields["date"] = self.words.spoken_date(date)
                value = {"value": self.date_value(date)}
            else:
                value = {"value": self.status("completed")}
            said = self.say(meeting, f"noise.{kind}", **fields)
            self.assertion(task, {"owner": "assignedTo", "due": "dueOn", "done": "hasStatus"}[kind], said,
                           modality="agreed" if kind != "done" else "reported",
                           claim="commitment" if kind != "done" else "internalStatusReport",
                           valid_from=self.day(meeting), **value)

    def plant_absence(self, count):
        for number, topic in enumerate(self.rng.sample(self.words.UNDISCUSSED, min(count, len(self.words.UNDISCUSSED)))):
            self.ask("absence", number, "absence", [], [], [], refuse=True, topic=topic)
