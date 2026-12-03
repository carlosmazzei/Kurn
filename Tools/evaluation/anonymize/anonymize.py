"""Local-only helper to turn a real meeting into synthetic evaluation material, without the meeting leaving the machine.

Nothing here reads the network, and nothing it writes belongs in the repository: the fixtures that are committed stay
synthetic (CLAUDE.md, "Public material is synthetic"). The person who owns the transcript runs it, reads the result and
decides. Mechanical replacement is only the first step, so `audit` measures how much of the original is still
recognisable and fails until it is not; it never replaces the reader.

    anonymize.py pseudonymize --in meeting.md --out step1.md --map ~/private/map.json [--seed 1] [--terms t.txt] [--keep k.txt]
    anonymize.py audit --original meeting.md --candidate rewritten.md [--max-share 0.1] [--max-run 8] [--show]
    anonymize.py scaffold --in rewritten.md --out fixture.json --id my-fixture --language pt --recorded-at 2026-11-06T12:00:00Z
    anonymize.py check-fixture --fixture fixture.json --questions questions.json --original meeting.md

The input is the app's Markdown export: lines like `**[1:02] Speaker 1:** text`. Everything else (title, date, duration)
is dropped, since it identifies the meeting.
"""

import argparse
import json
import os
import random
import re
import sys
from pathlib import Path

LINE = re.compile(r"^(?:⭐\s*)?\*\*\[((?:\d+:)?\d+:\d{2})\]\s*([^:*]+?):\*\*\s*(.*)$")
NUM = r"\d+(?:[.,]\d+)*"
WORD = r"[^\W\d_]+(?:['’\-][^\W\d_]+)*"
TOKEN = re.compile(f"({NUM})|({WORD})")

NUMBER_WORDS = set("""zero dois duas três tres quatro cinco seis sete oito nove dez onze doze treze quatorze catorze quinze
dezesseis dezessete dezoito dezenove vinte trinta quarenta cinquenta sessenta setenta oitenta noventa cem cento duzentos
trezentos quatrocentos quinhentos seiscentos setecentos oitocentos novecentos mil milhão milhões bilhão bilhões
two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen
twenty thirty forty fifty sixty seventy eighty ninety hundred thousand million billion""".split())
# Part of a number only between two number words: "dois e meio", "twenty one" ("um"/"one" alone are articles or pronouns).
BRIDGES = set("um uma e vírgula ponto one and point".split())
MONTHS = {
    "pt": "janeiro fevereiro março abril maio junho julho agosto setembro outubro novembro dezembro".split(),
    "en": "january february march april may june july august september october november december".split(),
}
SYLLABLES = ["va", "len", "mor", "ta", "ri", "no", "ku", "sel", "dor", "mi", "pa", "lex", "zu", "bra", "fi", "gan", "tor", "ne"]
SENTENCE_END = ".!?…"
OPENERS = "\"“«('‘"


def repository_root(path):
    for parent in [path, *path.parents]:
        if (parent / ".git").exists():
            return parent
    return None


def parse(text):
    """The (seconds, speaker, text) segments of an export; anything else is metadata and dropped."""
    segments = []
    for line in text.splitlines():
        match = LINE.match(line.strip())
        if not match:
            continue
        parts = [int(part) for part in match.group(1).split(":")]
        seconds = parts[-1] + 60 * parts[-2] + (3600 * parts[0] if len(parts) == 3 else 0)
        segments.append((seconds, match.group(2).strip(), match.group(3).strip()))
    return segments


def clock(seconds):
    hours, rest = divmod(seconds, 3600)
    return f"{hours}:{rest // 60:02d}:{rest % 60:02d}" if hours else f"{rest // 60}:{rest % 60:02d}"


def entity_words(text, terms=(), keep=(), strict=True):
    """Lower-cased words that look like names: acronyms, CamelCase, capitalised mid-sentence and, when strict, a word
    of four letters or more that only ever opens a sentence (a name said first thing is never seen mid-sentence).
    Strict over-anonymises short transcripts, where common words are rarely seen in lower case; `keep` is the fix."""
    found, lowercase, initials = set(), set(), set()
    for match in re.finditer(WORD, text):
        word = match.group(0)
        before = text[:match.start()].rstrip()
        initial = before == "" or before[-1] in SENTENCE_END or before[-1] in OPENERS
        acronym = len(word) >= 2 and word.isupper()
        camel = any(c.isupper() for c in word[1:]) and not word.isupper()
        if acronym or camel or (word[0].isupper() and not initial):
            found.add(word.casefold())
        elif word[0].isupper():
            initials.add(word.casefold())
        elif word.islower():
            lowercase.add(word)
    if strict:
        found |= {w for w in initials if len(w) >= 4 and w not in lowercase}
    found |= {t.casefold() for t in terms if t.strip()}
    return found - {k.casefold() for k in keep}


def numbers_in(text):
    return {m.group(0) for m in re.finditer(NUM, text) if len(re.sub(r"\D", "", m.group(0))) >= 2}


class Pseudonyms:
    def __init__(self, rng, taken):
        self.rng, self.taken, self.names, self.digits = rng, {t.casefold() for t in taken}, {}, {}
        self.numbers = {}

    def name(self, original, acronym):
        key = original.casefold()
        if key not in self.names:
            while True:
                if acronym:
                    value = "".join(self.rng.choice("ABCDEFGHJKLMNPQRSTUVWXYZ") for _ in range(3))
                else:
                    value = "".join(self.rng.choice(SYLLABLES) for _ in range(self.rng.choice((2, 3)))).capitalize()
                if value.casefold() not in self.taken and value.casefold() not in {v.casefold() for v in self.names.values()}:
                    break
            self.names[key] = value
        return self.names[key]

    def number(self, text):
        """The same shape (digit count, separators) with other digits; never the original."""
        if text in self.numbers:
            return self.numbers[text]
        digits = sum(c.isdigit() for c in text)
        for _ in range(50):
            out, first = [], True
            for char in text:
                if char.isdigit():
                    out.append(str(self.rng.randint(1 if first and digits > 1 else 0, 9)))
                    first = False
                else:
                    out.append(char)
            if "".join(out) != text or digits == 0:
                self.numbers[text] = "".join(out)
                return self.numbers[text]
        self.numbers[text] = text[::-1]
        return self.numbers[text]

    def word_number(self, magnitude):
        low = 10 ** max(magnitude - 1, 0)
        return str(self.rng.randint(low, 10 * low - 1))


TENS = set("vinte trinta quarenta cinquenta sessenta setenta oitenta noventa twenty thirty forty fifty sixty seventy eighty ninety".split())
ONES = {"um", "uma", "one"}


def ends_in_one(tokens, first, last):
    """"vinte e um" / "twenty one": the final one is part of the quantity, unlike a pronoun after a number."""
    if tokens[last][3].casefold() not in ONES:
        return False
    before = last - 1
    # Only the Portuguese "e": an English "and" before "one" usually opens a new clause ("twenty and one declined").
    if before > first and tokens[before][3].casefold() == "e":
        before -= 1
    return before >= first and tokens[before][3].casefold() in TENS


def match_case(original, replacement):
    return replacement.upper() if original.isupper() and len(original) > 1 else replacement


def pseudonymize_text(text, seed=1, terms=(), keep=(), strict=True):
    rng = random.Random(seed)
    entities = entity_words(text, terms, keep, strict)
    pseudo = Pseudonyms(rng, {m.group(0) for m in re.finditer(WORD, text)})
    month_map, dates = {}, {}
    for names in MONTHS.values():
        order = list(range(12))
        while any(i == j for i, j in zip(order, range(12))):
            rng.shuffle(order)
        month_map.update({names[i]: names[order[i]] for i in range(12)})
    tokens = [(m.start(), m.end(), m.group(1) is not None, m.group(0)) for m in TOKEN.finditer(text)]
    out, cursor, index = [], 0, 0
    while index < len(tokens):
        start, end, is_number, word = tokens[index]
        key = word.casefold()
        percent = key == "cento" and index > 0 and tokens[index - 1][3].casefold() == "por"
        if not is_number and key in NUMBER_WORDS and not percent:
            last = index
            while last + 1 < len(tokens):
                nxt = tokens[last + 1]
                gap = text[tokens[last][1]:nxt[0]]
                if nxt[2] or "\n" in gap or gap.strip() or nxt[3].casefold() not in NUMBER_WORDS | BRIDGES:
                    break
                last += 1
            while last > index and tokens[last][3].casefold() in BRIDGES and not ends_in_one(tokens, index, last):
                last -= 1
            magnitude = 4 if any(tokens[k][3].casefold() in ("mil", "thousand") for k in range(index, last + 1)) else 2
            out += [text[cursor:start], pseudo.word_number(magnitude)]
            cursor, index = tokens[last][1], last + 1
            continue
        if is_number:
            following = [t[3].casefold() for t in tokens[index + 1:index + 3]]
            if (following[:1] and following[0] in month_map) or (
                    len(following) == 2 and following[0] in ("de", "of") and following[1] in month_map):
                # a day of the month stays a possible day; the same day or year is replaced the same way each time
                replacement = dates.get(("day", word.lstrip("0")))
                if replacement is None:
                    used = {v for (kind, _), v in dates.items() if kind == "day"}
                    free = [d for d in range(1, 29) if str(d) not in used] or list(range(1, 29))
                    replacement = dates[("day", word.lstrip("0"))] = str(rng.choice(free))
            elif re.fullmatch(r"(19|20)\d\d", word):
                replacement = dates.get(("year", word))
                if replacement is None:
                    used = {v for (kind, _), v in dates.items() if kind == "year"}
                    free = [y for y in range(2018, 2031) if str(y) != word and str(y) not in used] or [
                        y for y in range(2018, 2031) if str(y) != word]
                    replacement = dates[("year", word)] = str(rng.choice(free))
            else:
                replacement = pseudo.number(word)
        elif key in month_map:
            replacement = match_case(word, month_map[key].capitalize() if word[0].isupper() else month_map[key])
        elif key in entities:
            replacement = match_case(word, pseudo.name(word, len(word) >= 2 and word.isupper()))
        else:
            index += 1
            continue
        out += [text[cursor:start], replacement]
        cursor, index = end, index + 1
    out.append(text[cursor:])
    return "".join(out), pseudo.names


def render(segments):
    speakers = {}
    lines = []
    for seconds, speaker, text in segments:
        label = speakers.setdefault(speaker, f"Speaker {len(speakers) + 1}")
        lines.append(f"**[{clock(seconds)}] {label}:** {text}")
    return "# Transcript\n\n" + "\n\n".join(lines) + "\n"


def normalized(text):
    return re.findall(r"[^\W_]+", text.casefold())


def audit(original, candidate, terms=(), keep=(), gram=5, strict=True):
    """Counts of what the candidate still shares with the original; never the shared text itself."""
    distinctive_words = entity_words(original, terms, keep, strict)
    distinctive_numbers = numbers_in(original)
    cand_words = {m.group(0).casefold() for m in re.finditer(WORD, candidate)}
    cand_numbers = numbers_in(candidate)
    leaked_words = sorted(distinctive_words & cand_words)
    leaked_numbers = sorted(distinctive_numbers & cand_numbers)
    base, cand = normalized(original), normalized(candidate)
    grams = {}
    for i in range(len(base) - gram + 1):
        grams.setdefault(tuple(base[i:i + gram]), []).append(i)
    shared = longest = 0
    total = max(len(cand) - gram + 1, 1)
    for i in range(len(cand) - gram + 1):
        positions = grams.get(tuple(cand[i:i + gram]))
        if not positions:
            continue
        shared += 1
        for j in positions:
            run = gram
            while i + run < len(cand) and j + run < len(base) and cand[i + run] == base[j + run]:
                run += 1
            longest = max(longest, run)
    return {"leaked_words": leaked_words, "leaked_numbers": leaked_numbers, "share": shared / total, "longest_run": longest}


def verdict(result, max_share, max_run):
    reasons = []
    if result["leaked_words"]:
        reasons.append(f"{len(result['leaked_words'])} distinctive words of the original remain")
    if result["leaked_numbers"]:
        reasons.append(f"{len(result['leaked_numbers'])} figures of the original remain")
    if result["share"] > max_share:
        reasons.append(f"{result['share']:.0%} of the wording is shared with the original (limit {max_share:.0%}): rewrite it")
    if result["longest_run"] > max_run:
        reasons.append(f"a run of {result['longest_run']} identical words (limit {max_run}): rewrite it")
    return reasons


def strings(value):
    if isinstance(value, str):
        yield value
    elif isinstance(value, dict):
        for item in value.values():
            yield from strings(item)
    elif isinstance(value, list):
        for item in value:
            yield from strings(item)


def fixture_problems(fixture, questions):
    found = []
    segments = {(s["id"], seg["id"]): seg for s in fixture["sources"] for seg in s["segments"]}
    positions = {(s["id"], seg["id"]): index for s in fixture["sources"] for index, seg in enumerate(s["segments"])}
    entities = {e["ref"] for e in fixture["expected"]["entities"]}
    assertions = {a["ref"]: a for a in fixture["expected"]["assertions"]}
    forbidden = fixture["expected"]["mustNotAssert"]
    # The evaluation builds dictionaries keyed by these and stops on a repeat, so a copied entry must be caught here.
    for label, ids in (("source id", [s["id"] for s in fixture["sources"]]),
                       ("entity ref", [e["ref"] for e in fixture["expected"]["entities"]]),
                       ("assertion ref", [a["ref"] for a in fixture["expected"]["assertions"]])):
        if len(ids) != len(set(ids)):
            found.append(f"duplicate {label}")
    if len(segments) != sum(len(s["segments"]) for s in fixture["sources"]):
        found.append("duplicate segment id")

    def evidence(owner, item, consecutive=True):
        if not item["segmentIDs"]:
            found.append(f"{owner}: evidence cites no segment")
        texts = []
        places = [positions.get((item["source"], segment_id)) for segment_id in item["segmentIDs"]]
        # The app only accepts evidence over consecutive segments in transcript order: a skipped "not" would change the meaning.
        known = bool(places) and all(place is not None for place in places)
        if consecutive and known and places != list(range(places[0], places[0] + len(places))):
            found.append(f"{owner}: cited segments are not consecutive and in order")
        for segment_id in item["segmentIDs"]:
            segment = segments.get((item["source"], segment_id))
            if segment is None:
                found.append(f"{owner}: unknown segment {item['source']}/{segment_id}")
            else:
                texts.append(segment["text"])
        # A quote may sit in one cited segment or run across consecutive ones in order, never across a skipped segment.
        runs = list(texts)
        if known:
            start = 0
            for index in range(1, len(places) + 1):
                if index == len(places) or places[index] != places[index - 1] + 1:
                    runs.append(" ".join(texts[start:index]))
                    start = index
        if texts and not any(item["quote"] in text for text in runs):
            found.append(f"{owner}: quote not verbatim in {item['source']}/{','.join(item['segmentIDs'])}")

    for ref, item in assertions.items():
        for key in ("subject", "object"):
            if item.get(key) is not None and item[key] not in entities:
                found.append(f"{ref}: unknown {key}")
        for entry in item["evidence"]:
            evidence(ref, entry)
    for index, item in enumerate(forbidden):
        # A refusal's segments are read one by one by the judge (a tempting span plus context), not as one quote.
        evidence(f"forbidden {index}", item, consecutive=False)
    for question in questions["questions"]:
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
    return found


def scaffold(segments, fixture_id, language, recorded_at):
    items = []
    for index, (seconds, speaker, text) in enumerate(segments):
        following = segments[index + 1][0] if index + 1 < len(segments) else seconds + 4
        items.append({"id": f"s{index + 1}", "speaker": speaker, "startMs": seconds * 1000,
                      "endMs": max(following, seconds + 1) * 1000, "text": text})
    return {"format": "kurn.knowledge-fixture", "version": 1, "id": fixture_id, "language": language,
            "summary": "Synthetic. Describe what the meeting plants, never who or where it came from.",
            "covers": [], "caseSegments": {},
            "sources": [{"id": "m1", "context": "internalMeeting", "organization": None, "recordedAt": recorded_at,
                         "ingestedAt": recorded_at, "timezone": "UTC", "segments": items}],
            "expected": {"entities": [], "assertions": [], "mustNotAssert": [], "mustNotMerge": []}}


def read_list(path):
    return [line.strip() for line in Path(path).read_text(encoding="utf-8").splitlines() if line.strip()] if path else []


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)
    p1 = sub.add_parser("pseudonymize")
    p1.add_argument("--in", dest="source", required=True)
    p1.add_argument("--out", required=True)
    p1.add_argument("--map", required=True, help="where the private mapping goes; refused inside a git repository")
    p1.add_argument("--seed", type=int, default=1)
    p1.add_argument("--terms")
    p1.add_argument("--keep")
    p1.add_argument("--loose", action="store_true", help="do not treat a word that only opens sentences as a name")
    p2 = sub.add_parser("audit")
    p3 = sub.add_parser("check-fixture")
    for p in (p2, p3):
        p.add_argument("--original", required=True)
        p.add_argument("--terms")
        p.add_argument("--keep")
        p.add_argument("--loose", action="store_true")
        p.add_argument("--max-share", type=float, default=0.10)
        p.add_argument("--max-run", type=int, default=8)
        p.add_argument("--show", action="store_true", help="print the leaked words and figures (locally)")
    p2.add_argument("--candidate", required=True)
    p3.add_argument("--fixture", required=True)
    p3.add_argument("--questions", required=True)
    p4 = sub.add_parser("scaffold")
    p4.add_argument("--in", dest="source", required=True)
    p4.add_argument("--out", required=True)
    p4.add_argument("--id", required=True)
    p4.add_argument("--language", required=True)
    p4.add_argument("--recorded-at", required=True)
    args = parser.parse_args(argv)

    if args.command == "pseudonymize":
        map_path = Path(args.map).expanduser().resolve()
        if repository_root(map_path.parent):
            print("refusing to write the mapping inside a git repository: it would reverse the anonymization", file=sys.stderr)
            return 2
        if map_path.is_dir():
            print("--map must name a file, not a directory", file=sys.stderr)
            return 2
        if map_path.exists() and not os.access(map_path, os.W_OK):
            print("refusing to replace a write-protected mapping: it is the key to another meeting; choose another --map",
                  file=sys.stderr)
            return 2
        segments = parse(Path(args.source).read_text(encoding="utf-8"))
        # One mapping for the whole meeting, so a name is the same everywhere.
        joined, names = pseudonymize_text("\n".join(t for _, _, t in segments), args.seed, read_list(args.terms), read_list(args.keep), not args.loose)
        pieces = joined.split("\n")
        converted = [(s, sp, pieces[i]) for i, (s, sp, _) in enumerate(segments)]
        Path(args.out).write_text(render(converted), encoding="utf-8")
        # Created private from the start: a later chmod leaves a window in which another user could open it.
        # Written private to a temporary file beside it and then swapped in, so a reader never sees a wider mode and an
        # existing map is never truncated half-way.
        temporary = map_path.with_name(f".{map_path.name}.{os.getpid()}.tmp")
        temporary.unlink(missing_ok=True)
        try:
            descriptor = os.open(temporary, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
            with os.fdopen(descriptor, "w", encoding="utf-8") as handle:
                handle.write(json.dumps(names, ensure_ascii=False, indent=2))
            os.replace(temporary, map_path)
        finally:
            temporary.unlink(missing_ok=True)  # never leave a second copy of the key behind
        print(f"{len(segments)} segments, {len(names)} names replaced. Mapping written outside the repository; "
              f"it is the key to the original, keep it private. Now read the result and rewrite it, then run audit.")
        return 0
    if args.command == "scaffold":
        segments = parse(Path(args.source).read_text(encoding="utf-8"))
        Path(args.out).write_text(json.dumps(scaffold(segments, args.id, args.language, args.recorded_at),
                                             ensure_ascii=False, indent=2), encoding="utf-8")
        print(f"{len(segments)} segments written; fill `expected`, `caseSegments` and the questions by hand.")
        return 0

    original_segments = parse(Path(args.original).read_text(encoding="utf-8"))
    if not original_segments:
        print("FAIL: the original has no segments in the export format (`**[m:ss] Speaker N:** text`), so nothing can be compared",
              file=sys.stderr)
        return 1
    original = "\n".join(text for _, _, text in original_segments)
    if args.command == "audit":
        candidate_segments = parse(Path(args.candidate).read_text(encoding="utf-8"))
        if not candidate_segments:
            print("FAIL: the candidate has no segments in the export format (`**[m:ss] Speaker N:** text`); keep the "
                  "timestamp and speaker headers when rewriting", file=sys.stderr)
            return 1
        candidate = "\n".join(text for _, _, text in candidate_segments)
        failures = []
    else:
        fixture = json.loads(Path(args.fixture).read_text(encoding="utf-8"))
        questions = json.loads(Path(args.questions).read_text(encoding="utf-8"))
        failures = fixture_problems(fixture, questions)
        candidate = "\n".join(strings([fixture, questions]))
    result = audit(original, candidate, read_list(args.terms), read_list(args.keep), strict=not args.loose)
    failures += verdict(result, args.max_share, args.max_run)
    print(f"shared wording {result['share']:.1%}, longest identical run {result['longest_run']} words, "
          f"{len(result['leaked_words'])} distinctive words and {len(result['leaked_numbers'])} figures remain")
    if args.show:
        print("words:", ", ".join(result["leaked_words"]), "\nfigures:", ", ".join(result["leaked_numbers"]))
    for reason in failures:
        print("FAIL:", reason)
    if not failures:
        print("passed the mechanical checks; a person still has to read it before it goes anywhere")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
