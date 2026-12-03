# Local transcript anonymizer

A helper for turning a **real** meeting into **synthetic** evaluation material
(an Ask-eval fixture and its questions) on the owner's own machine.

Nothing here touches the network, and nothing it produces belongs in the
repository. The committed fixtures stay synthetic (`CLAUDE.md`, "Public
material is synthetic"). Never commit the original, an intermediate step, the
mapping, or a fixture derived from a real meeting, and never paste them into an
issue, a pull request or a log.

Python 3 standard library only.

## Input

The app's Markdown export, one line per segment:

```
**[1:02] Speaker 1:** text of the segment
```

Title, date and duration are dropped: they identify the meeting.

## Workflow

1. **Pseudonymize** (mechanical first pass). Names, acronyms and capitalised
   terms become invented ones; figures keep their shape but change value; number
   words become digits; dates move (days stay 1–28, years stay 2018–2030,
   months are deranged consistently). The mapping from real to invented names
   (figures and dates are replaced consistently but not recorded) is written to `--map`, created with mode 600. The tool **refuses to write the map inside a
   git repository**; keep it somewhere private.

   ```
   python3 Tools/evaluation/anonymize/anonymize.py pseudonymize \
     --in ~/private/meeting.md --out ~/private/step1.md --map ~/private/map.json
   ```

   Options: `--seed N` (deterministic), `--terms FILE` (extra words to treat as
   sensitive, one per line), `--keep FILE` (words that are *not* names despite
   looking like it), `--loose` (turn off strict detection, where an unseen
   capitalised sentence-initial word of four or more letters counts as a name).

2. **Rewrite by hand** (or with a local model; keep the `**[m:ss] Speaker N:**` headers, which `audit` needs). Replacement is not
   anonymization: sentence structure, rare phrasing and the order of ideas still
   identify a meeting. Paraphrase every segment until the text is yours, keeping
   the facts the questions need.

3. **Audit** how much of the original is still recognisable. It prints counts
   only (leaked names and figures, the share of shared 5-grams, the longest
   identical run) and exits non-zero until the candidate is under the limits.
   Words are shown only with `--show`.

   ```
   python3 Tools/evaluation/anonymize/anonymize.py audit \
     --original ~/private/meeting.md --candidate ~/private/rewritten.md \
     [--max-share 0.10] [--max-run 8] [--show]
   ```

4. **Scaffold** a fixture (`kurn.knowledge-fixture` v1) from the rewritten
   transcript: sources and segments with stable IDs, ready for you to fill in
   the expected entities and assertions, `mustNotAssert` and `mustNotMerge`.

   ```
   python3 Tools/evaluation/anonymize/anonymize.py scaffold \
     --in ~/private/rewritten.md --out ~/private/fixture.json \
     --id my-fixture --language pt --recorded-at 2026-11-06T12:00:00Z
   ```

5. **Check the fixture** against the original: structural problems (references
   that do not resolve, quotes not verbatim in their segments, questions citing
   unknown assertions) and leaks from the original.

   ```
   python3 Tools/evaluation/anonymize/anonymize.py check-fixture \
     --fixture ~/private/fixture.json --questions ~/private/questions.json \
     --original ~/private/meeting.md
   ```

6. For a local run, put the fixture at `DIR/knowledge/<id>.json` and the questions at
   `DIR/knowledge-questions/questions.json` (the layout `synthetic_meetings/generate.py`
   writes) and point `KURN_ASK_EVAL_CORPUS` at `DIR`. The paid workflow never sees it.
   **A local run still sends the fixture's text to the providers you give keys for**
   (the answering model and the judge). Do that only for text you have rewritten and
   audited, and only to providers you are allowed to send it to.

## What the audit does not do

It measures shared wording. It cannot know that a topic, a sequence of events or
a role is recognisable to a colleague. You read the result and decide; if in
doubt, change it more or do not use it.
