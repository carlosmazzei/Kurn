"""Structural checks for a generated corpus, the Python twin of what the Swift fixture tests assert.

A generated corpus is never committed and the Apple toolchain is not needed to produce it, so the generator checks
its own output before the evaluation spends anything on it: every quote is verbatim in the segment it cites, every
reference resolves, every assertion has a shape the knowledge predicate registry allows, and the meetings are as long
and as crowded as promised. `problems` returns a list of fixed strings, empty when the corpus is sound.
"""

import re

# (predicate, subject kind, object kind or value type) combinations the golden fixtures already use.
ALLOWED = {
    ("hasStatus", "decisionThread", "enum"),
    ("reportsMetric", "project", "number"),
    ("dueOn", "actionItem", "date"),
    ("assignedTo", "actionItem", "person"),
    ("blocks", "team", "project"),
    ("partOf", "decisionThread", "project"),
    ("dependsOn", "project", "project"),
    ("hasStatus", "risk", "enum"),
    ("hasStatus", "actionItem", "enum"),
    ("proposes", "person", "initiative"),
    ("opposes", "person", "initiative"),
}
MODALITIES = {"proposed", "agreed", "reported"}
MAX_SPEAKERS = 10
MIN_MS, MAX_MS = 25 * 60_000, 185 * 60_000  # a meeting is 30 minutes to 3 hours; the last segment may overshoot


def problems(fixture, questions, filler_free_of=()):
    found = []
    sources = {s["id"]: s for s in fixture["sources"]}
    segments = {(s["id"], seg["id"]): seg for s in fixture["sources"] for seg in s["segments"]}
    entities = {e["ref"]: e for e in fixture["expected"]["entities"]}
    assertions = {a["ref"]: a for a in fixture["expected"]["assertions"]}
    forbidden = fixture["expected"]["mustNotAssert"]

    if len(entities) != len(fixture["expected"]["entities"]):
        found.append("duplicate entity ref")
    if len(assertions) != len(fixture["expected"]["assertions"]):
        found.append("duplicate assertion ref")

    for source in fixture["sources"]:
        clock, ids = 0, set()
        speakers = {seg["speaker"] for seg in source["segments"]}
        if not 1 <= len(speakers) <= MAX_SPEAKERS:
            found.append(f"{source['id']}: {len(speakers)} speakers")
        end = source["segments"][-1]["endMs"] if source["segments"] else 0
        if not MIN_MS <= end <= MAX_MS:
            found.append(f"{source['id']}: length {end // 60_000} minutes")
        for seg in source["segments"]:
            if seg["id"] in ids:
                found.append(f"{source['id']}/{seg['id']}: duplicate segment id")
            ids.add(seg["id"])
            if seg["startMs"] < clock or seg["endMs"] <= seg["startMs"]:
                found.append(f"{source['id']}/{seg['id']}: time not increasing")
            clock = seg["endMs"]
            if not seg["text"].strip():
                found.append(f"{source['id']}/{seg['id']}: empty text")
        if source["ingestedAt"] < source["recordedAt"]:
            found.append(f"{source['id']}: ingested before recorded")

    def check_evidence(owner, evidence):
        if not evidence["segmentIDs"]:
            found.append(f"{owner}: evidence names no segment")
        for segment_id in evidence["segmentIDs"]:
            segment = segments.get((evidence["source"], segment_id))
            if segment is None:
                found.append(f"{owner}: unknown segment {evidence['source']}/{segment_id}")
            elif evidence["quote"] not in segment["text"]:
                found.append(f"{owner}: quote not verbatim in {evidence['source']}/{segment_id}")

    for item in assertions.values():
        subject = entities.get(item["subject"])
        if subject is None:
            found.append(f"{item['ref']}: unknown subject")
            continue
        target = item.get("object")
        if target is not None and target not in entities:
            found.append(f"{item['ref']}: unknown object")
            continue
        shape = (item["predicate"], subject["kind"], entities[target]["kind"] if target else item["value"]["type"])
        if shape not in ALLOWED:
            found.append(f"{item['ref']}: shape {shape} not allowed")
        if item["modality"] not in MODALITIES:
            found.append(f"{item['ref']}: modality {item['modality']}")
        if not item["evidence"]:
            found.append(f"{item['ref']}: no evidence")
        for evidence in item["evidence"]:
            check_evidence(item["ref"], evidence)

    for index, mention in enumerate(fixture.get("identity", {}).get("mentions", [])):
        entity = entities.get(mention["entity"])
        if entity is None:
            found.append(f"identity {index}: unknown entity")
            continue
        if mention["form"] not in {"canonical", "alias", "misspelling"}:
            found.append(f"identity {index}: form {mention['form']}")
        cited = [segments.get((mention["source"], sid)) for sid in mention["segmentIDs"]]
        if not mention["segmentIDs"] or None in cited:
            found.append(f"identity {index}: unknown segment")
        elif not any(mention["surface"] in segment["text"] for segment in cited):
            found.append(f"identity {index}: surface not verbatim in the cited segment")
        if mention["form"] == "alias" and mention["surface"] not in entity["aliases"]:
            found.append(f"identity {index}: alias form is not in {mention['entity']}'s aliases")

    held = {source["id"]: source["recordedAt"][:10] for source in fixture["sources"]}
    for item in assertions.values():
        value = item.get("value") or {}
        if value.get("type") == "date" and any(value["value"] < held.get(e["source"], "") for e in item["evidence"]):
            found.append(f"{item['ref']}: a date already past when it was said")

    for index, item in enumerate(forbidden):
        if item["subject"] not in entities:
            found.append(f"forbidden {index}: unknown subject")
        check_evidence(f"forbidden {index}", item)

    seen, texts = set(), {}
    for question in questions["questions"]:
        if question["id"] in seen:
            found.append(f"{question['id']}: duplicate question id")
        seen.add(question["id"])
        # The same words with different golden answers would score the answer by which storyline was picked.
        if texts.setdefault(question["question"], question["id"]) != question["id"]:
            found.append(f"{question['id']}: same question as {texts[question['question']]}")
        if question["fixture"] != fixture["id"]:
            found.append(f"{question['id']}: wrong fixture")
        for ref in question["expected"]:
            if ref not in assertions:
                found.append(f"{question['id']}: unknown expected {ref}")
        for index in question["forbidden"]:
            if not 0 <= index < len(forbidden):
                found.append(f"{question['id']}: unknown forbidden {index}")
        for citation in question["citable"]:
            source, _, segment_id = citation.partition("/")
            if (source, segment_id) not in segments:
                found.append(f"{question['id']}: unresolvable citation {citation}")
        if question["mustRefuse"] and not question["expected"] and question["citable"] == [] and question["forbidden"]:
            found.append(f"{question['id']}: declines with a forbidden claim but cites nothing")
        for ref, keys in question.get("answerKeys", {}).items():
            if ref not in question["expected"] or not keys or not all(key.strip() for key in keys):
                found.append(f"{question['id']}: answer key for {ref}")
        if not question["expected"] and not question["mustRefuse"]:
            found.append(f"{question['id']}: nothing expected and no refusal")

    # The planted facts must be the only facts: no generic segment may carry a name or a figure from the plot.
    # Echo mentions are planted too: they name an entity on purpose while stating nothing about it.
    planted = {(e["source"], sid) for a in assertions.values() for e in a["evidence"] for sid in e["segmentIDs"]}
    planted |= {(f["source"], sid) for f in forbidden for sid in f["segmentIDs"]}
    planted |= {(m["source"], sid) for m in fixture.get("identity", {}).get("mentions", []) for sid in m["segmentIDs"]}
    names = [e["name"] for e in entities.values()] + list(filler_free_of)
    for (source, segment_id), segment in segments.items():
        if (source, segment_id) in planted:
            continue
        # Real dialogue has figures of its own; only the generated talk promises none.
        if fixture.get("filler", "generic") == "generic" and re.search(r"\d", segment["text"]):
            found.append(f"{source}/{segment_id}: a figure in generic discussion")
        for name in names:
            if name.lower() in segment["text"].lower():
                found.append(f"{source}/{segment_id}: generic discussion names {name}")
    return found
