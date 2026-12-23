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
