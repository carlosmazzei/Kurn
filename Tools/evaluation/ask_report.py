#!/usr/bin/env python3
"""Reads the records of one or more Ask evaluation runs (`ask-eval-records.jsonl`) and writes the comparison as Markdown.

    ask_report.py RUN.jsonl                    # variants of one run against each other
    ask_report.py before=OLD.jsonl after=NEW.jsonl   # the same variant across runs

Every share carries its 95% interval (Wilson), because a run of a few dozen questions cannot tell 70% from 80%. Two
columns are compared only on the questions both scored, and the exact sign test (McNemar) says how likely their
disagreement would be if they were equally good. No model is called.
"""

import argparse
import collections
import json
import math
import sys


def wilson(hits, total, z=1.96):
    if not total:
        return 0.0, 0.0, 0.0
    share = hits / total
    scale = 1 + z * z / total
    middle = (share + z * z / (2 * total)) / scale
    half = z * math.sqrt(share * (1 - share) / total + z * z / (4 * total * total)) / scale
    return share, max(0.0, middle - half), min(1.0, middle + half)


def sign_test(only_a, only_b):
    """The two-sided exact probability of a split at least this uneven between two equally good columns."""
    total = only_a + only_b
    if not total:
        return 1.0
    tail = sum(math.comb(total, k) for k in range(min(only_a, only_b) + 1)) / 2 ** total
    return min(1.0, 2 * tail)


def read(argument):
    label, _, path = argument.rpartition("=")
    rows = {}
    with open(path, encoding="utf-8") as handle:
        for line in handle:
            try:
                row = json.loads(line).get("result")
            except json.JSONDecodeError:
                continue  # the half line of a run that was cut off
            if row:
                rows[(row["variant"], row["question"])] = row
    return label, rows


def share(rows, passed):
    value, low, high = wilson(sum(1 for row in rows if passed(row)), len(rows))
    return f"{value:.0%} ({low:.0%}–{high:.0%})"


def average(rows, field):
    return sum(row[field] for row in rows) / len(rows)


def cost(rows):
    known = [row.get("costUSD") for row in rows]
    return "unknown" if any(value is None for value in known) else f"${sum(known):.2f}"


def render(columns):
    """`columns` maps a name to its rows by question."""
    right = lambda row: row["correct"]
    # Everything asked is there; "correct" also asks that no statement beside it is false.
    answered = lambda row: row["recall"] == 1 and not row["forbiddenStated"] and row["refusalHonoured"]
    cited = lambda row: row["correct"] and row["claimsCited"]
    lines = ["| | Questions | Answered | Correct | Correct and cited | Graded by key | Tool calls | Input tokens | Cost |",
             "| --- | --- | --- | --- | --- | --- | --- | --- | --- |"]
    for name, rows in columns.items():
        rows = list(rows.values())
        keyed = sum(1 for row in rows if row["gradedBy"] == "key")
        lines.append(f"| {name} | {len(rows)} | {share(rows, answered)} | {share(rows, right)} | {share(rows, cited)} | {keyed} | "
                     f"{average(rows, 'toolCalls'):.1f} | {average(rows, 'inputTokens'):,.0f} | {cost(rows)} |")
    for title, group in (("Kind", lambda row: [row["kind"]]), ("Language", lambda row: [row["language"]]),
                         ("Trait", lambda row: row["traits"])):
        names = sorted({value for rows in columns.values() for row in rows.values() for value in group(row)})
        if len(names) < 2:
            continue
        lines += ["", f"**Correct by {title.lower()}**", "", f"| {title} | " + " | ".join(columns) + " |",
                  "| --- |" + " --- |" * len(columns)]
        for value in names:
            cells = []
            for rows in columns.values():
                chosen = [row for row in rows.values() if value in group(row)]
                cells.append(f"{sum(map(right, chosen))}/{len(chosen)}" if chosen else "–")
            lines.append(f"| {value} | " + " | ".join(cells) + " |")
    written = {name: [row for row in rows.values() if row["kind"] == "document" and row.get("documents") is not None]
               for name, rows in columns.items()}
    if any(written.values()):
        lines += ["", "**Asked for a document and wrote one**", ""]
        lines += [f"- {name}: {sum(1 for row in rows if row['documents'])} of {len(rows)}" for name, rows in written.items() if rows]
    failures = {name: collections.Counter(row["failureClass"] for row in rows.values() if row.get("failureClass"))
                for name, rows in columns.items()}
    if any(failures.values()):
        lines += ["", "**Failure classes**", ""]
        lines += [f"- {name}: " + ", ".join(f"{kind} {count}" for kind, count in counted.most_common())
                  for name, counted in failures.items() if counted]
    names = list(columns)
    pairs = [(a, b) for i, a in enumerate(names) for b in names[i + 1:]]
    if pairs:
        lines += ["", "**Compared question by question**", "",
                  "| A | B | Both scored | Only A correct | Only B correct | p |", "| --- | --- | --- | --- | --- | --- |"]
        for a, b in pairs:
            common = columns[a].keys() & columns[b].keys()
            only_a = sum(1 for q in common if right(columns[a][q]) and not right(columns[b][q]))
            only_b = sum(1 for q in common if right(columns[b][q]) and not right(columns[a][q]))
            lines.append(f"| {a} | {b} | {len(common)} | {only_a} | {only_b} | {sign_test(only_a, only_b):.2f} |")
    return "\n".join(lines) + "\n"


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("runs", nargs="+", help="a records file, or label=file to compare several")
    args = parser.parse_args(argv)
    columns = collections.OrderedDict()
    for argument in args.runs:
        label, rows = read(argument)
        for (variant, question), row in sorted(rows.items()):
            name = f"{label}: {variant}" if label else variant
            if len(args.runs) > 1 and not label:
                parser.error("name each run: label=file")
            columns.setdefault(name, {})[question] = row
    if not columns:
        print("No scored question in the records.")
        return 0
    print(render(columns), end="")
    return 0


if __name__ == "__main__":
    sys.exit(main())
