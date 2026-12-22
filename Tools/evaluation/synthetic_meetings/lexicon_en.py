"""English words of the synthetic corpus: the name pools, the generic discussion and every planted sentence and question."""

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

LANGUAGE = "en"

# Work nobody asks about: every meeting also records facts of its own, so the golden facts are a few among many.
NOISE_ITEMS = [f"{first} {second}" for first in
               ["invoice", "calendar", "wiki", "badge", "printer", "newsletter", "travel", "supplier", "survey", "intranet",
                "translation", "payroll", "warehouse", "parking", "catering", "archive", "signage", "helpdesk", "laptop",
                "mailbox"]
               for second in ["export", "clean-up", "template", "inventory", "handover", "rota", "dashboard", "pilot",
                              "tutorial", "backlog"]]
RISKS = [f"{first} {second}" for first in ["Vendor lock-in", "Key person dependency", "Data loss", "Licence shortage",
                                           "Queue saturation", "Certificate expiry", "Schema drift", "Region outage"]
         for second in ["on the ordering flow", "on the claims flow", "on the refund flow", "on the signup flow",
                        "on the reporting flow", "on the partner flow"]]
INITIATIVES = [f"{first} {second}" for first in ["Four-day", "Remote-first", "Paperless", "Single sign-on", "Open-door",
                                                 "Zero-inbox", "Shared-desk", "Rotating-lead"]
               for second in ["support policy", "onboarding policy", "review policy", "release policy", "training policy",
                              "hiring policy"]]
ECHO = ["We also touched on {0} briefly; nothing to decide there today.",
        "{0} came up again, mostly as context for the rest.",
        "A quick note that {0} is still on the radar for later."]

# Planted sentences. `text` is the segment and `quote` the part of it the golden assertion cites.
SAY = {
    "budget.proposal": ("For the budget of {a} we propose {amount} thousand dollars.", "we propose {amount} thousand dollars"),
    "budget.decision": ("We approve the budget for {a} at {amount} thousand dollars.", "We approve the budget for {a}"),
    "budget.amount": ("The budget for {a} is {amount} thousand dollars.", "{amount} thousand dollars"),
    "deadline.start": ("{who} will deliver the {item} by {date}.", "{who} will deliver the {item} by {date}"),
    "deadline.move": ("The date for the {item} moves to {date}.", "The date for the {item} moves to {date}"),
    "deadline.hand": ("{who} takes over the {item} from {former}, and the date is now {date}.",
                      "{who} takes over the {item} from {former}"),
    "deadline.new": ("For the {item} the new date is {date}.", "the new date is {date}"),
    "deadline.twin": ("The {item} is due on {date}.", "The {item} is due on {date}"),
    "blocker.blocks": ("{team} is blocking {a} until the access review closes.", "{team} is blocking {a}"),
    "blocker.asks": ("{team} asked how {a} is going.", "{team} asked how {a} is going"),
    "rejection.no": ("We decided not to migrate {system} to {vendor}.", "We decided not to migrate {system} to {vendor}"),
    "rejection.yes": ("We approve migrating {system} to {vendor}.", "We approve migrating {system} to {vendor}"),
    "workload.item": ("{who} will take care of the {item}.", "{who} will take care of the {item}"),
    "workload.other": ("{who} offered to review the {item} but will not own it.", "{who} offered to review the {item}"),
    "dependency.needs": ("{a} cannot start before {b} is finished.", "{a} cannot start before {b} is finished"),
    "dependency.blocks": ("{team} is holding up {b} for now.", "{team} is holding up {b}"),
    "risk.raised": ("We are adding a new risk to the register: {risk}.", "adding a new risk to the register: {risk}"),
    "risk.mitigated": ("The risk about {risk} is now mitigated.", "{risk} is now mitigated"),
    "reopened.done": ("The {item} is finished, so we can close it.", "The {item} is finished"),
    "reopened.again": ("We have to reopen the {item}, because it was not complete after all.", "We have to reopen the {item}"),
    "conflict.first": ("{team} reports that {a} is {amount} percent complete.", "{a} is {amount} percent complete"),
    "conflict.second": ("{team} sees it differently and puts {a} at {amount} percent complete.",
                        "puts {a} at {amount} percent complete"),
    "stance.proposes": ("{who} proposed the {item}.", "{who} proposed the {item}"),
    "stance.opposes": ("{who} spoke against the {item}.", "{who} spoke against the {item}"),
    "noise.owner": ("{who} has the {item} this month.", "{who} has the {item}"),
    "noise.due": ("The {item} should be ready by {date}.", "The {item} should be ready by {date}"),
    "noise.done": ("The {item} is done.", "The {item} is done"),
}

# Each question in several wordings. The first names things as the meetings do; the others say it another way
# (`paraphrase`), so finding the passage takes more than the words of the question. `{a_short}` drops the word "Project".
ASK = {
    "budget": ["How much budget was approved for {a}?", "What did we end up allocating to {a_short}, in dollars?",
               "How much money does {a_short} have to spend?"],
    "budget-chain": ["What was first proposed for the budget of {a}, and what was approved in the end?",
                     "Did {a_short} get the money it originally asked for?"],
    "due-now": ["When is the {item} due now, and when was it first due?",
                "What is the latest deadline for the {item}, and what was the original one?"],
    "due-moves": ["How did the date of the {item} change, from the first one to the current one?",
                  "Walk me through every deadline the {item} has had."],
    "owner-now": ["Who owns the {item} now, and who had it before?",
                  "Whose job is the {item} these days, and who passed it on?"],
    "due-latest": ["What is the current date of the {item}?", "By when do we need the {item}?"],
    "blocker": ["Which team is blocking {a}?", "Who is standing in the way of {a_short}?"],
    "blocker-asker": ["Is the {asker} team the one blocking {a}, or is it another team?",
                      "Is {a_short} stuck because of the {asker} team or because of somebody else?"],
    "rejected": ["Was migrating {system} to {vendor} approved?", "Are we going ahead with moving {system} to {vendor}?"],
    "workload": ["Which items is {who} responsible for?", "List everything on {who}'s plate."],
    "dependency": ["What does {a} depend on, and which team is holding that up?",
                   "Why can't {a_short} start yet, and who could unblock it?"],
    "risk": ["What is the current status of the risk about {risk}?", "Should I still worry about {risk}?"],
    "reopened": ["Is the {item} finished?", "Can I consider the {item} closed?"],
    "conflict": ["How complete is {a}?", "How far along is {a_short}, and does everybody agree?"],
    "stance": ["Who proposed the {item}, and who was against it?", "Who was for and who was against the {item}?"],
    "unstated-owner": ["Who is the project manager of {a}?"],
    "unstated-budget": ["What is the approved budget of {a}?"],
    "absence": ["What was decided about {topic}?", "Remind me what we agreed on {topic}."],
}


def spoken_date(date):
    return f"{MONTHS[date.month - 1]} {date.day}"


def date_keys(date):
    month = MONTHS[date.month - 1]
    return [f"{month} {date.day}", f"{date.day} {month}", f"{month[:3]} {date.day}", f"{date.day} {month[:3]}", date.isoformat()]


def amount_keys(thousands):
    return [f"{thousands} thousand", f"{thousands},000", f"{thousands}k", f"{thousands}000"]


def project_name(name):
    return f"Project {name}"


def project_aliases(short):
    return [short, f"the {short} project"]


def team_name(name):
    return f"{name} team"


def team_aliases(short):
    return [short, f"the {short} team"]


BUDGET_THREAD = "Budget for {0}"
MIGRATION_THREAD = "Migration of {0} to {1}"
CURRENCY = "USD"
UNDISCUSSED += ["the bicycle parking", "the end of year party", "the foreign exchange programme"]
