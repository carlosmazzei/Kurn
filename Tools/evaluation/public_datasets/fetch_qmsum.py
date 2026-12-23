#!/usr/bin/env python3
"""Fetches QMSum, the public meeting set with questions and the turns that answer them, for the Ask measurements.

QMSum (Zhong et al., NAACL 2021, https://github.com/Yale-LILY/QMSum, MIT licence) has real transcripts of product, academic
and committee meetings; every specific query names the turns its answer comes from. That is all a retrieval measurement
needs, so no model is called. Nothing is committed: the files are fetched at a pinned commit and checked against a digest.

    fetch_qmsum.py --out DIR                 # corpora and questions for the retrieval measurement
    fetch_qmsum.py --out DIR --turns FILE    # also the plain turns, for generate.py --filler
"""

import argparse
import hashlib
import json
import os
import re
import sys
import urllib.request

COMMIT = "83d7768c1f2b4dfeb091385d3dc7e239b8e5bb7e"
SOURCE = "https://raw.githubusercontent.com/Yale-LILY/QMSum/" + COMMIT + "/data/ALL/jsonl/{split}.jsonl"
DIGESTS = {
    "test": "6bcd428211260ad2efae3af76cbaf6a7f5ae4bb5e1e59c45a4b8e89539cb9208",
    "val": "fc7444e241bdbe6997c01720d07f1a58b7357284acb73f909766e5a4700db49f",
}
WORDS_PER_MINUTE = 150


def clean(text):
    """The turn without transcription marks ({vocalsound}, {disfmarker}), the space they leave and the one before punctuation."""
    text = re.sub(r"\{[^}]*\}", " ", text)
    return re.sub(r"\s+([,.?!;:])", r"\1", re.sub(r"\s+", " ", text)).strip()


def corpus(split, records):
    """One corpus of a split: each meeting a source, and per question the segments of each span that answers it."""
    sources, questions, turns = [], [], []
    for number, record in enumerate(records, 1):
        meeting, clock, segments, kept = f"m{number}", 0, [], {}
        for index, turn in enumerate(record["meeting_transcripts"]):
            text = clean(turn["content"])
            if not re.search(r"\w", text):
                continue
            length = max(500, round(len(text.split()) / WORDS_PER_MINUTE * 60_000))
            kept[index] = f"s{index + 1}"
            segments.append({"id": f"s{index + 1}", "speaker": turn["speaker"], "startMs": clock, "endMs": clock + length,
                             "text": text})
            clock += length + 200
            if len(text.split()) >= 4:
                turns.append(text)
        sources.append({"id": meeting, "segments": segments})
        for position, query in enumerate(record["specific_query_list"]):
            groups = []
            for first, last in query["relevant_text_span"]:
                group = [f"{meeting}/{kept[i]}" for i in range(int(first), int(last) + 1) if i in kept]
                if group:
                    groups.append(group)
            if groups:
                questions.append({"id": f"qmsum-{split}-{number}-{position}", "fixture": f"qmsum-{split}", "language": "en",
                                  "kind": "query", "question": query["query"].strip(), "evidence": groups,
                                  "meeting": meeting})
    return {"id": f"qmsum-{split}", "language": "en", "sources": sources}, questions, turns


def fetch(split):
    with urllib.request.urlopen(SOURCE.format(split=split), timeout=120) as response:
        data = response.read()
    if hashlib.sha256(data).hexdigest() != DIGESTS[split]:
        raise SystemExit(f"error: QMSum {split} does not match its pinned digest")
    return [json.loads(line) for line in data.decode("utf-8").splitlines() if line.strip()]


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--out", required=True)
    parser.add_argument("--split", choices=[*DIGESTS, "all"], default="all")
    parser.add_argument("--turns", help="also write every turn of four words or more, one per line")
    args = parser.parse_args(argv)
    questions, turns = [], []
    os.makedirs(os.path.join(args.out, "knowledge"), exist_ok=True)
    os.makedirs(os.path.join(args.out, "knowledge-questions"), exist_ok=True)
    for split in DIGESTS if args.split == "all" else [args.split]:
        fixture, asked, said = corpus(split, fetch(split))
        questions += asked
        turns += said
        with open(os.path.join(args.out, "knowledge", fixture["id"] + ".json"), "w", encoding="utf-8") as handle:
            json.dump(fixture, handle, ensure_ascii=False)
        print(f"{fixture['id']}: {len(fixture['sources'])} meetings, {len(asked)} questions")
    with open(os.path.join(args.out, "knowledge-questions", "questions.json"), "w", encoding="utf-8") as handle:
        json.dump({"questions": questions}, handle, ensure_ascii=False)
    if args.turns:
        with open(args.turns, "w", encoding="utf-8") as handle:
            handle.write("\n".join(turns) + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
