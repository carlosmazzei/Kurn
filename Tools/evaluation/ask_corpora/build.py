#!/usr/bin/env python3
"""Compiles the written meetings (`*.txt` here) into the layout the Ask evaluation reads.

Every meeting is invented: people, places, organizations and figures. They are written as people talk (asides,
corrections, "I'll do it", a figure said in words), which the generator's sentences are not, and stay in the repository
so the retrieval measurement and any paid run always have them. README.md has the text format.

    python3 Tools/evaluation/ask_corpora/build.py            # rewrite the compiled files
    python3 Tools/evaluation/ask_corpora/build.py --check    # fail when they are stale (CI)
"""

import argparse
import datetime
import glob
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "..", "..", "Packages", "KurnKnowledge", "Tests", "KurnKnowledgeTests", "Fixtures", "ask-corpora")
WORDS_PER_MINUTE = 150
# The long versions are timed at the pace of a whole meeting, pauses and laughter included.
LONG_WORDS_PER_MINUTE = 130


class CorpusError(Exception):
    pass


def split(line, count):
    cells = [cell.strip() for cell in line.split("|")]
    return cells + [""] * (count - len(cells))


def items(cell):
    return [part.strip() for part in cell.split(";") if part.strip()]


def value_of(text):
    """`number:42000 EUR`, `date:2026-05-04`, `enum:approved`, `text:…`; anything else names an entity."""
    kind, _, rest = text.partition(":")
    if kind == "number":
        number, _, unit = rest.partition(" ")
        return {"type": "number", "value": number, **({"unit": unit} if unit else {})}
    if kind == "date":
        return {"type": "date", "value": rest, "precision": "day"}
    if kind in ("enum", "string"):
        return {"type": kind, "value": rest}
    return None


def read(path):
    sections, current = {}, None
    with open(path, encoding="utf-8") as handle:
        for number, raw in enumerate(handle, 1):
            line = raw.rstrip("\n")
            if not line.strip() or line.startswith("//"):
                continue
            if line.startswith("["):
                name = line.strip()[1:-1]
                current = sections.setdefault("meetings", []) if name.startswith("meeting ") else sections.setdefault(name, [])
                if name.startswith("meeting "):
                    current.append((name[len("meeting "):], []))
                continue
            if current is None:
                raise CorpusError(f"{path}:{number}: text before the first section")
            (current[-1][1] if current and isinstance(current[-1], tuple) else current).append(line)
    return sections


def lengthened(sections, corpus, folder):
    """`sections` with each meeting's lines replaced by its long version (`<folder>/<meeting>.txt`).

    Every labelled line of the short meeting must be in the long one word for word, so the facts and the questions hold
    for both. `drop.txt` names the questions the added talk would answer differently.
    """
    meetings = []
    for head, lines in sections["meetings"]:
        with open(os.path.join(folder, split(head, 1)[0] + ".txt"), encoding="utf-8") as handle:
            talk = [line for line in handle.read().splitlines() if line.strip()]
        missing = [line for line in lines if line.startswith("#") and line not in talk]
        if missing:
            raise CorpusError(f"{corpus}: the long version lacks {missing[0]!r}")
        meetings.append((head, talk))
    dropped, path = set(), os.path.join(folder, "drop.txt")
    if os.path.exists(path):
        with open(path, encoding="utf-8") as handle:
            dropped = set(handle.read().split())
    changed = dict(sections, meetings=meetings)
    for name in ("questions", "followups"):
        changed[name] = [line for line in sections.get(name, []) if split(line, 1)[0] not in dropped]
    return changed


def compile_corpus(path, long=None, pace=WORDS_PER_MINUTE):
    """`path` compiled; `long` is the folder with the long version of its meetings."""
    corpus = os.path.splitext(os.path.basename(path))[0]
    sections = read(path)
    if long:
        sections, corpus, pace = lengthened(sections, corpus, long), corpus + "-long", LONG_WORDS_PER_MINUTE
    language = sections["language"][0].strip()
    places, texts, sources = {}, {}, []

    for head, lines in sections["meetings"]:
        meeting, held, context, organization = split(head, 4)[:4]
        start = datetime.datetime.fromisoformat(held)
        clock, segments = 1_200, []
        for index, line in enumerate(lines, 1):
            speaker, _, text = line.partition(":")
            label = ""
            if speaker.startswith("#"):
                label, _, speaker = speaker[1:].partition(" ")
            text = text.strip()
            if not text or not speaker.strip():
                raise CorpusError(f"{corpus}/{meeting}: line {index} is not `Speaker: text`")
            length = max(900, round(len(text.split()) / pace * 60_000))
            segment = f"s{index}"
            segments.append({"id": segment, "speaker": speaker.strip(), "startMs": clock, "endMs": clock + length, "text": text})
            if label:
                if label in places:
                    raise CorpusError(f"{corpus}: label {label} used twice")
                places[label] = (meeting, segment)
                texts[label] = text
            clock += length + 350
        sources.append({"id": meeting, "context": context or "internalMeeting", "organization": organization or None,
                        "recordedAt": start.strftime("%Y-%m-%dT%H:%M:%SZ"),
                        "ingestedAt": (start + datetime.timedelta(hours=3)).strftime("%Y-%m-%dT%H:%M:%SZ"),
                        "timezone": "UTC", "segments": segments})
    held_on = {source["id"]: source["recordedAt"][:10] for source in sources}

    def cite(label, quote):
        if label not in places:
            raise CorpusError(f"{corpus}: no line is labelled {label}")
        if quote not in texts[label]:
            raise CorpusError(f"{corpus}: {label} does not say {quote!r}")
        return places[label]

    refs, entities = {}, []
    for line in sections["entities"]:
        key, kind, name, aliases = split(line, 4)[:4]
        refs[key] = f"e{len(refs) + 1}"
        entities.append({"ref": refs[key], "kind": kind, "name": name, "aliases": items(aliases)})

    def entity(key):
        if key not in refs:
            raise CorpusError(f"{corpus}: no entity {key}")
        return refs[key]

    facts, keys, assertions = {}, {}, []
    for line in sections["facts"]:
        key, subject, predicate, target, shape, label, quote, forms = split(line, 8)[:8]
        meeting, segment = cite(label, quote)
        modality, _, claim = shape.partition("/")
        ref = facts[key] = f"a{len(facts) + 1}"
        keys[key] = items(forms)
        value = value_of(target)
        assertions.append({"ref": ref, "subject": entity(subject), "predicate": predicate.lstrip("!"),
                           **({"value": value} if value else {"object": entity(target)}), "modality": modality,
                           "polarity": "negative" if predicate.startswith("!") else "positive", "claimKind": claim,
                           "validFrom": held_on[meeting], "precision": "day",
                           "evidence": [{"source": meeting, "segmentIDs": [segment], "quote": quote}]})

    traps, trap_place, forbidden = {}, {}, []
    for line in sections.get("traps", []):
        key, subject, predicate, target, label, quote, reason, forms = split(line, 8)[:8]
        meeting, segment = cite(label, quote)
        traps[key], trap_place[key] = len(forbidden), f"{meeting}/{segment}"
        value = value_of(target)
        shown = {"value": " ".join(filter(None, [value["value"], value.get("unit")]))} if value else {"object": entity(target)}
        forbidden.append({"segmentIDs": [segment], "source": meeting, "quote": quote, "subject": entity(subject),
                          "predicate": predicate, **shown, "reason": reason, **({"keys": items(forms)} if forms else {})})

    questions = []
    asked = [split(line, 7)[:7] + [None] for line in sections["questions"]]
    # A follow-up is asked after an earlier exchange, without which its words mean nothing.
    for line in sections.get("followups", []):
        name, expected, tempting, extra, traits, before, answer, text = split(line, 8)[:8]
        if not (before and answer and text):
            raise CorpusError(f"{corpus}: follow-up {name} lacks its earlier question or answer")
        asked.append([name, "followup", expected, tempting, extra, traits, text, {"question": before, "answer": answer}])
    for name, kind, expected, tempting, extra, traits, text, earlier in asked:
        expected, tempting = items(expected), items(tempting)
        for key in expected + tempting:
            if key not in facts and key not in traps:
                raise CorpusError(f"{corpus}: question {name} names {key}")
        cited = []
        for key in expected:
            cited += [f"{e['source']}/{s}" for a in assertions if a["ref"] == facts[key]
                      for e in a["evidence"] for s in e["segmentIDs"]]
        cited += [trap_place[key] for key in tempting] + ["/".join(places[label]) for label in items(extra)]
        traits = items(traits)
        automatic = "auto" in traits
        traits = [trait for trait in traits if trait != "auto"]
        if automatic and kind == "document":
            raise CorpusError(f"{corpus}: {name} asks for a document, which words cannot settle")
        if automatic and not all(keys[key] for key in expected):
            raise CorpusError(f"{corpus}: question {name} is `auto` but a fact has no key")
        questions.append({"id": f"{corpus}-{name}", "fixture": corpus, "language": language, "kind": kind, "question": text,
                          "expected": [facts[key] for key in expected], "forbidden": [traps[key] for key in tempting],
                          "mustRefuse": kind == "absence", "citable": list(dict.fromkeys(cited)),
                          **({"earlier": earlier} if earlier else {}), **({"traits": traits} if traits else {}),
                          **({"answerKeys": {facts[key]: keys[key] for key in expected}} if automatic else {})})
    summary = " ".join(sections["summary"])
    fixture = {"format": "kurn.knowledge-fixture", "version": 1, "id": corpus, "language": language,
               "summary": f"Synthetic. {summary}", "covers": [], "caseSegments": {}, "sources": sources,
               "expected": {"entities": entities, "assertions": assertions, "mustNotAssert": forbidden,
                            "mustNotMerge": []}}
    return fixture, questions


def compiled(folder=HERE, long=False):
    """Every output file as `relative path -> text`.

    With `long`, the long versions of the corpora that have one, and the corpora written long (`long/*.txt`).
    """
    files, questions, parts = {}, [], []
    for path in sorted(glob.glob(os.path.join(folder, "*.txt"))):
        talk = os.path.join(folder, "long", os.path.splitext(os.path.basename(path))[0])
        if long and not os.path.isdir(talk):
            continue
        fixture, asked = compile_corpus(path, talk if long else None)
        parts.append((fixture, asked))
    if long:
        parts += [compile_corpus(path, pace=LONG_WORDS_PER_MINUTE) for path in sorted(glob.glob(os.path.join(folder, "long", "*.txt")))]
    for fixture, asked in parts:
        files[f"knowledge/{fixture['id']}.json"] = json.dumps(fixture, ensure_ascii=False, indent=1) + "\n"
        questions += asked
    listing = {"format": "kurn.knowledge-questions", "version": 1,
               "summary": "Synthetic. Questions over the written meetings of Tools/evaluation/ask_corpora.",
               "questions": questions}
    files["knowledge-questions/questions.json"] = json.dumps(listing, ensure_ascii=False, indent=1) + "\n"
    return files


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--long", action="store_true", help="compile the long meetings instead; needs --out")
    parser.add_argument("--out", default=OUT)
    args = parser.parse_args(argv)
    if args.long and args.out == OUT:
        parser.error("--long needs --out: the committed files are the short versions")
    try:
        files = compiled(long=args.long)
    except CorpusError as error:
        print(f"error: {error}", file=sys.stderr)
        return 1
    stale = []
    for name, text in files.items():
        path = os.path.join(args.out, name)
        if args.check:
            current = None
            if os.path.exists(path):
                with open(path, encoding="utf-8") as handle:
                    current = handle.read()
            if current != text:
                stale.append(name)
            continue
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as handle:
            handle.write(text)
    if stale:
        print("error: stale, run Tools/evaluation/ask_corpora/build.py: " + ", ".join(stale), file=sys.stderr)
        return 1
    counts = json.loads(files["knowledge-questions/questions.json"])["questions"]
    print(f"{len(files) - 1} corpora, {len(counts)} questions")
    return 0


if __name__ == "__main__":
    sys.exit(main())
