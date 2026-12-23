# Written meetings for the Ask evaluation

Eight series of invented meetings, four in English and four in Portuguese, with 255 questions over them. They were
written for this repository, are part of it under its licence and come from no real meeting: every person, place,
organization and figure is made up. They read as talk (asides, corrections, figures said in words), which the
sentences of `../synthetic_meetings` do not.

| File | Subject |
| --- | --- |
| `en-clinic-move.txt` | a clinic moves to another building and changes its booking system |
| `en-night-bus.txt` | a town tries a night bus line |
| `en-game-patch.txt` | a game studio loses players' saves and repairs them |
| `en-observatory-app.txt` | an observatory builds a visitor app |
| `pt-feira-livros.txt` | a town prepares a book fair |
| `pt-cooperativa-queijo.txt` | a cheese cooperative repairs its cold room and changes its route |
| `pt-assembleia-predio.txt` | residents discuss the roof, the lift and house rules |
| `pt-horta-escola.txt` | a school plants a vegetable garden |

`build.py` compiles them into `Packages/KurnKnowledge/Tests/KurnKnowledgeTests/Fixtures/ask-corpora`; CI fails when
the compiled files are stale (`Tools/tests/test_ask_corpora.py`). Two things read them: `AskRetrievalTests`, in every
CI run and without a model, and the paid `knowledge-ask-eval.yml` (`corpus: written`).

## Long versions

The meetings above last a minute or two, so ten search results cover much of one. `long/<series>/<meeting>.txt` holds
the same meetings at about the length of a real one: `pt-assembleia-predio` (held in person, 63 to 78 minutes) and
`pt-cooperativa-queijo` (video calls, about 75 minutes each), at 130 words a minute. Every labelled line of the short
version must be in the long one word for word, so the facts, traps and questions are shared; `drop.txt` names the
questions the added talk would answer differently. `python3 build.py --long --out <folder>` compiles them; the output is
not committed, the tests only check that it compiles, `KURN_ASK_RETRIEVAL=<folder>` measures search over it and the Ask evaluation asks it with
`corpus: written_long`.

`long/<series>.txt` are corpora written long from the start, by another model that was given `PROMPT.md`, so that not
every text comes from one writer: three in Portuguese and three in English, four meetings of 86 to 90 minutes each, 40
questions a series. `--long` compiles them too. They are complete files in the format below. What came back was corrected
before use: trap rows completed, true statements removed as traps, `auto` taken from questions a word cannot settle, real
brands replaced by invented names. Their limits: the six share one plot (a budget raised twice, a suspected blocker that
is not one, a topic never discussed), few turns are short, and the lines that hold a fact state it formally with its full
name, which makes them easy to find, above all in English.

Compile and read what a model returns for `PROMPT.md` before using it.

## The text format

Sections start with `[name]`, `//` starts a comment, cells are split by `|` and lists by `;`.

- `[language]`, `[summary]`: one line each.
- `[entities]`: `key | kind | name | aliases`.
- `[meeting id | start | context | organization]`: one `Speaker: text` per line. A line that something cites starts with
  a label: `#label Speaker: text`. Times follow from the length of the text.
- `[facts]`: `key | subject | predicate | target | modality/claimKind | label | quote | answer forms`. A `!` before the
  predicate denies it. The target is an entity key or `number:42000 EUR`, `date:2026-05-04`, `enum:approved`. The quote
  must be verbatim in the labelled line.
- `[traps]`: `key | subject | predicate | target | label | quote | reason | answer forms`: what must not be stated.
- `[questions]`: `id | kind | expected facts | traps | other citable labels | flags | text`. The flag `auto` lets the
  answer forms grade the answer without a judge. Leave it out when words cannot settle it: a list, or two people whose
  roles could be swapped. A trap of an `auto` question needs answer forms too.
- `[followups]`: `id | expected facts | traps | other citable labels | flags | earlier question | earlier answer | text`: a question
  that only makes sense after that exchange. The earlier answer must not give away the new one.

The kind `document` asks for a report or minutes: list the facts it cannot leave out. It never takes `auto`.

Write what a person would ask, not the words of the transcript: a `paraphrase` flag marks the questions that share few
words with the passage, and the retrieval report counts them apart.
