# Knowledge evaluation results

Measurements of the Knowledge Engine — Ask over knowledge, entity identity, derived layers and library
scale — recorded run by run, newest first within each section. It is the Knowledge counterpart of
[`pipeline-evaluation.md`](pipeline-evaluation.md), and it exists for the same reason: the workflows'
own output does not survive (a job summary belongs to a run page; artifacts expire), so a number is
only comparable with an older one if it is in git.

**How to read these numbers.** There is deliberately no pass/fail threshold; runs are compared with
each other. Every corpus is synthetic (golden fixtures under
`Packages/KurnKnowledge/Tests/KurnKnowledgeTests/Fixtures/`, or the generated long-meeting corpus of
`Tools/evaluation/synthetic_meetings`), so a result describes retrieval and identity on invented
meetings, not extraction accuracy on real speech. One seed on one model is noise-sized: an ordering
that holds across seeds and vendors is a finding, a single count is not. The harnesses and the way to
run them are described in `CLAUDE.md` ("Ask evaluation (K7.0)", "Identity evaluation (K0.4 / K7.6)")
and in the workflow files (`knowledge-ask-eval.yml`, `knowledge-identity-eval.yml`,
`live-provider-smoke.yml`, all `workflow_dispatch` under the `paid-evals` environment).

Add a run here when it changes a decision; a partial or failed dispatch is not worth a commit. Results
produced by a different generator version (`GENERATOR_VERSION` in the corpus ID) or a different judge
are not comparable and say so.

## Where it stands (2026-12-24)

Every row is explained in the entry it comes from. "Local" is `Tools/evaluation/ask_local`: the app's prompts and tools under
`AgentHarness`, lexical search only, `claude-sonnet-5-5` answering and `claude-opus-5-6` judging. One run each.

| Question | Measured | Result |
| --- | --- | --- |
| Does Knowledge make Ask right more often? | local, 255 short and 100 long questions | not established: 226 → 237 of 255 (p = 0.05), 94 → 99 of 100 (p = 0.06), over golden claims |
| Does it make the citations lead to the evidence? | same | yes: 207 → 228 (p = 0.003) and 79 → 94 (p < 0.001); over what the app extracts, 79 → 91 (p = 0.004) |
| Does it make answers cheaper? | same | no: about the same per answer, plus the extraction, once per meeting |
| What does the extraction find? | 32 long meetings, 288 golden claims | 274 (95%) with `claude-sonnet-5-5` at $0.32 a meeting, 241 (84%) with `claude-haiku-5-5` at $0.04 |
| Does search find the passage? | every CI run, no model | when worded alike, 0.982 of the time in the first ten; paraphrased, 0.298 |
| Do the automatic identity links make mistakes? | paid runs, two vendors, two seeds | 0 false positives in 600 negative pairs |
| Is Ask faster with Knowledge? | — | not measured: only that it calls fewer tools (2.5 → 1.7 and 3.1 → 2.0) |

**No paid Ask run has produced a score since 2026-12-13.** Both dispatches on `main` failed: 51011808668 (2026-12-22) never got a macOS
runner, and in 51313794211 (2026-12-23) the provider refused all 40 answers (`provider_api`) while the job itself ended green. So
nothing measured after that date used the app on a simulator, its embedding search, or a second vendor.

## 2026-12-24 — The local runs by kind of question, language and series

The same answers as the entries below, split. Each cell is right / right with a citation that leads to the evidence. The groups are
small: use them to choose what to look at next, not as findings.

**Short series, 255 questions.** "Before" and "now" are `knowledge_plus_sources` with the separate knowledge tools and with the facts
that arrive with the search.

| Kind | Questions | `sources` | Knowledge, before | Knowledge, now |
| --- | --- | --- | --- | --- |
| absence | 20 | 20 / 20 | 17 / 17 | 19 / 19 |
| attribution | 17 | 15 / 13 | 16 / 15 | 17 / 17 |
| conflict | 3 | 3 / 2 | 3 / 3 | 3 / 2 |
| contrast | 8 | 7 / 7 | 8 / 8 | 7 / 7 |
| document | 12 | 11 / 4 | 6 / 4 | 12 / 8 |
| fact | 60 | 58 / 57 | 54 / 50 | 57 / 56 |
| follow-up | 28 | 25 / 24 | 24 / 21 | 26 / 26 |
| list | 10 | 6 / 3 | 8 / 5 | 7 / 7 |
| relation | 11 | 7 / 7 | 9 / 9 | 8 / 7 |
| temporal | 86 | 74 / 70 | 64 / 58 | 81 / 79 |
| *paraphrased (any kind)* | 84 | 73 / 69 | 68 / 67 | 76 / 72 |
| *English* | 128 | 110 / 103 | 103 / 89 | 119 / 116 |
| *Portuguese* | 127 | 116 / 104 | 106 / 101 | 118 / 112 |

**Long series, 100 questions**, ten of each kind.

| Kind | `sources` | Golden claims | Extracted, Sonnet | Extracted, Haiku |
| --- | --- | --- | --- | --- |
| absence | 10 / 10 | 10 / 10 | 10 / 10 | 10 / 10 |
| attribution | 10 / 10 | 10 / 10 | 10 / 10 | 10 / 10 |
| conflict | 10 / 7 | 10 / 10 | 10 / 10 | 10 / 9 |
| contrast | 10 / 10 | 10 / 10 | 10 / 10 | 10 / 10 |
| document | 7 / 1 | 10 / 7 | 9 / 5 | 9 / 3 |
| fact | 10 / 10 | 10 / 10 | 10 / 10 | 10 / 10 |
| follow-up | 10 / 10 | 10 / 10 | 10 / 10 | 10 / 10 |
| list | 8 / 5 | 9 / 9 | 9 / 8 | 9 / 7 |
| relation | 9 / 7 | 10 / 9 | 10 / 10 | 10 / 10 |
| temporal | 10 / 9 | 10 / 9 | 10 / 8 | 10 / 8 |
| *paraphrased (44)* | 40 / 31 | 44 / 41 | 44 / 41 | 44 / 40 |
| *English (50)* | 47 / 41 | 49 / 46 | 48 / 45 | 48 / 44 |
| *Portuguese (50)* | 47 / 38 | 50 / 48 | 50 / 46 | 50 / 43 |

- **Documents are the weakest kind everywhere**, and by their citations: a requested document is usually right and often does not say
  where each statement comes from.
- **The two answers still wrong over an extraction are the same two** (`en-field-study` 30 and 35) with either extractor, and the first is
  wrong with golden claims and with `sources` too. They are not extraction misses alone.
- The 100 questions are balanced by kind and language, not by series: `pt-pronto-atendimento` has one and `en-appliance-recall` 32.

**Golden claims found by the extraction, by series** (the same passage; in brackets, also the same predicate):

| Series, four meetings each | Claims | Sonnet | Haiku, 64k |
| --- | --- | --- | --- |
| `en-appliance-recall` | 37 | 37 (35) | 35 (34) |
| `en-budget-close` | 37 | 37 (34) | 36 (31) |
| `en-field-study` | 37 | 36 (34) | 28 (27) |
| `pt-assembleia-predio-long` | 33 | 29 (27) | 24 (22) |
| `pt-cooperativa-queijo-long` | 33 | 29 (23) | 24 (19) |
| `pt-documentario` | 37 | 34 (34) | 34 (33) |
| `pt-pagamentos` | 37 | 37 (31) | 33 (28) |
| `pt-pronto-atendimento` | 37 | 35 (33) | 27 (24) |
| **all** | 288 | 274 (251) | 241 (218) |

**Extraction and thinking**, golden claims found of 288 and meetings lost of 32:

| Extractor | Thinking off | Low effort | Default effort |
| --- | --- | --- | --- |
| `claude-sonnet-5-5` | 221, none lost | | 274, none lost |
| `claude-haiku-5-5`, 16k output limit | 231, 2 lost | 157, 10 lost | 5, 31 lost |
| `claude-haiku-5-5`, 64k, streamed | | | 241, 3 lost |

The app sends no thinking setting, so the default column is what a person gets.

## 2026-12-24 — A smaller model for the extraction, once its reply is streamed (local run)

The entry below found `claude-haiku-5-5` unusable for extraction because its replies were cut at 16,384 tokens. The app now streams the
extraction on Anthropic with up to 65,536. Same 32 long meetings and 100 questions, one run each; `claude-sonnet-5-5` answers and
`claude-opus-5-6` judges in every row.

| Extraction by | Golden claims found, of 288 | Meetings lost | Replies cut | Repairs | Cost |
| --- | --- | --- | --- | --- | --- |
| `claude-haiku-5-5`, 16k | 5 | 31 | 63 of 87 | | |
| `claude-haiku-5-5`, 32k | 212 (74%) | 4 | 16 of 96 | 11 | $1.67 |
| `claude-haiku-5-5`, 64k | 241 (84%) | 3 | 0 of 81 | 17 | $1.23 |
| `claude-sonnet-5-5` | 274 (95%) | 0 | 0 of 67 | 2 | $10.30 |

| Answers | Correct | Correct and cited | Tool calls | Input tokens | Cost of the answers |
| --- | --- | --- | --- | --- | --- |
| `sources` | 94 | 79 | 3.1 | 29,733 | $4.33 |
| over Haiku's extraction | 98 | 87 | 2.1 | 25,976 | $4.05 |
| over Sonnet's extraction | 98 | 91 | 2.0 | 24,996 | $4.32 |

**What it says.** Extraction at an eighth of the price, $0.04 a meeting instead of $0.32, and no fewer right answers. Right with a leading
citation, Haiku's extraction is 0 v 4 against Sonnet's (p = 0.13) and 11 v 3 against `sources` (p = 0.06): neither is established by one
run. What is left to fix is the three lost meetings: a citation that did not match the transcript, or an invalid shape, twice in a row.

**Limits.** Sonnet's row was measured under the 16k limit, which it never reached. The longest reply had 45,565 tokens, thinking included,
and the slowest took 157 seconds of the 900 allowed.

## 2026-12-24 — The same questions over what the app really extracts (local run)

The 100 questions over the eight long series again, with `KnowledgeExtractionService` compiling the 32 meetings (`claude-sonnet-5-5`)
in place of the golden claims. The first and last rows are the entry below; one run each.

| | Correct | Correct and cited | Tool calls | Input tokens | Cost of the answers |
| --- | --- | --- | --- | --- | --- |
| `sources` | 94 | 79 | 3.1 | 29,733 | $4.33 |
| `extracted_plus_sources` | 98 | 91 | 2.0 | 24,996 | $4.32 |
| `knowledge_plus_sources` (golden claims) | 99 | 94 | 2.0 | 25,815 | $3.83 |

Against `sources`: right with a leading citation, 14 v 2 (p = 0.004); merely right, 5 v 1 (p = 0.22, not established). Against the
golden claims, 1 v 4 (p = 0.38): no difference shown.

**Knowledge is not cheaper overall.** Extracting cost about $10.30, some $0.32 a meeting, once; the 100 answers cost the same as without
it. What it buys here is citations that lead to the evidence and fewer tool calls, not a lower bill.

**What extraction finds.** 274 of the 288 golden claims (95%) have an extracted claim on the same passage, 251 (87%) one with the same
predicate. No meeting was lost; 2 of 67 requests were repairs. This is with the shape repair that drops a malformed fact instead of
refusing the pass, which is a separate change from this entry's code.

**Thinking matters to extraction.** The app sends no thinking setting, so the model thinks at the API's default effort. A first run of
this entry had thinking off by mistake: with the same shape repair it found 221 of 288, and it answered 98 and 89 of 100.

**A smaller model was not usable yet** (it is since the entry above). `claude-haiku-5-5` under the app's 16,384-token output limit, which thinking counts toward: at its
default effort 31 of the 32 meetings failed on cut replies (5 of 288 claims found); at low effort 10 failed (157 of 288).

## 2026-12-24 — Knowledge that arrives with the transcript search (local run)

A chat that can search transcripts no longer gets the separate knowledge tools: `search` ends its first page with the compiled facts about
what the query names. Same models and golden claims as the entry below, one run each; the two rows of the short series marked "before" are
that entry's.

| Short series, 255 questions | Correct | Correct and cited | Tool calls | Input tokens | Cost |
| --- | --- | --- | --- | --- | --- |
| `sources` | 226 (89%) | 207 | 2.5 | 17,299 | $5.10 |
| `knowledge_plus_sources`, before | 209 (82%) | 190 | 2.9 | 41,916 | $6.69 |
| `knowledge_plus_sources`, now | 237 (93%) | 228 | 1.7 | 18,270 | $4.98 |

| Eight long series (about an hour or more a meeting), 100 questions | Correct | Correct and cited | Tool calls | Input tokens | Cost |
| --- | --- | --- | --- | --- | --- |
| `sources` | 94 | 79 | 3.1 | 29,733 | $4.33 |
| `knowledge_plus_sources`, now | 99 | 94 | 2.0 | 25,815 | $3.83 |

What holds: against the old tools, 38 questions only the new form got right and 10 only the old one (p = 0.0001); against `sources`,
answers right *with a citation that leads to the evidence*, 33 v 12 (p = 0.003) on the short series and 15 v 0 (p < 0.001) on the long
ones. What is not established: being merely right more often than `sources` (19 v 8, p = 0.05; 5 v 0, p = 0.06).

The design was tuned on half of the short questions; the other half scored 117 v 111 of 127. Limits: golden claims, so what extraction
misses is not in these figures; on long meetings the judge reads the excerpts the claims rest on, so a false statement about the rest can
pass; costs are priced from tokens, and time per answer was not measured. The runs predate a fix that keeps a fact's "(above)" from
pointing at a passage cut from an overflowing page. Lists are the one kind where the old tools stayed ahead (8 v 7 of 10).

## 2026-12-23 — All 255 written questions, with and without Knowledge (local run)

`Tools/evaluation/ask_local` at the state of the entry below: the eight short series, `claude-sonnet-5-5` answering, `claude-opus-5-6`
judging, one run. Knowledge is the fixtures' golden claims, so this is its best case.

| | Answered | Correct | Correct and cited | Tool calls | Input tokens |
| --- | --- | --- | --- | --- | --- |
| `sources` | 97% | 89% (84–92) | 81% | 2.5 | 17,299 |
| `knowledge_plus_sources` | 100% | 82% (77–86) | 75% | 2.9 | 41,916 |

Question by question, 36 were correct only without Knowledge and 19 only with it (p = 0.03). With Knowledge the answer always holds what
was asked, but some 30 of its 46 failures add that the meetings do not explain or settle something they do. It is ahead on lists (8 v 6
of 10) and relations (9 v 7 of 11), behind on documents (6 v 11 of 12) and on what changed over time (64 v 74 of 86).

The 20 questions of the entry below scored 16 correct here against 18 there with the same code: that is the noise of one run, and the gain
reported there is not established on questions it was not tuned on.

## 2026-12-23 — Knowledge that sends the model to the transcript (local run, under AgentHarness)

`Tools/evaluation/ask_local` now runs `NativeHarness`, so these rows are not comparable with the ones below. Same 20 questions, models
and summaries; `knowledge_plus_sources` only, the one variant the change touches.

| | Answered | Correct | Correct and cited | Tool calls | Input tokens |
| --- | --- | --- | --- | --- | --- |
| before | 20/20 | 15/20 | 14/20 | 3.5 | 46,448 |
| after | 20/20 | 18/20 | 17/20 | 3.2 | 43,427 |

Answers saying the meetings do not tell something they do tell went from 5 to 2. Two causes: `get_evidence` showed only the words a claim
quotes ("fifty-seven thousand") and not the turn, where the reason was, and the policy told the model to report a missing fact "in those
words" instead of looking in the transcript. For scale, `sources` scored 18/20 before.

Tried and dropped: a general instruction not to say something is missing before reading the transcripts. In `sources`, the variant it was
meant for, two wordings each left 3 such answers of 20, against none without it. One run a side: read the direction, not the size.

## 2026-12-23 — Ask search results that name the meeting and each speaker (local run)

`Tools/evaluation/ask_local` (not `NativeHarness`, lexical search, golden knowledge: compare only the two rows of a variant), 20
questions of the written corpus, `claude-sonnet-5-5` answering, `claude-opus-5-6` judging, both runs over the same summaries.

| Variant | Search results | Correct | Correct and cited | Tool calls | Input tokens |
| --- | --- | --- | --- | --- | --- |
| `sources` | one speaker a passage, meeting ID only | 15/20 | 9/20 | 2.6 | 18,030 |
| `sources` | each turn's speaker, title and day | 15/20 | 14/20 | 2.6 | 18,679 |
| `knowledge_plus_sources` | one speaker a passage, meeting ID only | 15/20 | 12/20 | 3.5 | 44,125 |
| `knowledge_plus_sources` | each turn's speaker, title and day | 15/20 | 15/20 | 3.5 | 43,602 |

Answers naming a meeting by a shortened ID fell from 14 of 40 to 1. Correctness did not move: all but one of the answers marked
wrong in the second run state every expected fact and lose the mark for a false statement beside it, often that the sources do not
say something they do say. One run a side, 20 questions from three series.

**Judged again the same day, each false statement with the transcript line that contradicts it.** Same 80 answers, new judge
instructions, so compare these rows with each other and not with the table above.

| Variant | Search results | Answered | Correct | Correct and cited |
| --- | --- | --- | --- | --- |
| `sources` | before | 18/20 | 15/20 | 9/20 |
| `sources` | after | 19/20 | 16/20 | 15/20 |
| `knowledge_plus_sources` | before | 20/20 | 12/20 | 9/20 |
| `knowledge_plus_sources` | after | 20/20 | 14/20 | 14/20 |

What was asked is nearly always there; what costs the mark is a false statement beside it. In 7 of the 10 answers still wrong it is
the same one: the answer says the meetings do not tell something they do tell, after a search that did not show it.

## Search for Ask, without a model

The lexical half of the app's search only (BM25 over the app's passages; the embedding half needs a device), so these are a
floor for what the app finds. hit@10: at least one evidence passage among the first ten; MRR: how high it ranks. The written
corpora run in every CI (`AskRetrievalTests`); the others on request.

**2026-12-22, words that also match by their first five letters** (`HybridSearchRanking.terms`), before → after, same questions:

| Corpus | Questions | hit@10 | MRR |
| --- | --- | --- | --- |
| written, all eight series as one library, worded like the passage | 111 | 0.955 → 0.982 | 0.612 → 0.662 |
| written, all eight series as one library, paraphrased | 84 | 0.262 → 0.298 | 0.145 → 0.173 |
| — of which the first four series alone, worded alike | 67 | 0.970 → 1.000 | 0.620 → 0.695 |
| — of which the first four series alone, paraphrased | 61 | 0.426 → 0.443 | 0.198 → 0.240 |
| written, knowledge search, worded alike | 111 | 0.865 → 0.937 | 0.420 → 0.466 |
| written, knowledge search, paraphrased | 84 | 0.333 → 0.333 | 0.108 → 0.116 |
| QMSum test split (real meetings, `83d7768c`) | 244 | 0.844 → 0.869 | 0.584 → 0.587 |
| QMSum validation split | 237 | 0.835 → 0.848 | 0.514 → 0.554 |
| generated v6, 40 storylines | 60 | 1.000 → 1.000 | 0.741 → 0.728 |

- **Paraphrase is still mostly lost** to a search that matches words. The rest has to come from the embeddings, which this does not
  measure, or from the words the model chooses to search with (the search tools now tell it to; a paid run has to show the effect).
- Four of the series were written after the change was chosen, so the eight-series rows are not fitted to it.
- **"One library" is the measure to read.** A written series has so few passages (17 to 32 in the first four) that ten results hold a
  paraphrase's evidence 38% (EN) and 50% (PT) of the time by chance. A larger library is a harder one: do not compare the rows of four
  and of eight series.
- **Tried and dropped:** removing common words (paraphrased hit@10 in the separate series 0.55 → 0.23 in English and 0.63 → 0.37 in
  Portuguese), folding accents alone (no change), plural stripping and Snowball stemmers (no clear gain on both corpora), four letters
  instead of five (ahead on the written corpora, behind on QMSum).
- The generated corpus is too easy for search: its questions repeat the planted names.

## Ask over knowledge (K7.0, K7.3, K8.0)

**Runs before 2026-12-22 are not comparable with later ones.** The corpora are other ones, and the measurement had faults since
corrected: two of three absence questions demanded a refusal where "no, it was X" is right; the judge matched citations against segment
starts, while 70% of evidence sits in a search passage that starts earlier, so correct citations counted as ungrounded; generated deadlines
could lie before their meeting; and "correct" required the citation too.

Variants: `closed_book`, `full_transcript`, `sources` (transcripts and summaries through the source
tools), `knowledge` (the knowledge tools over a read built from the golden assertions) and
`knowledge_plus_sources`. "Correct" is a fully correct judged answer; "grounded" is the share of
answers whose citations resolve to the claim's own evidence.

### Golden fixtures (30 questions, 17 temporal)

| Date | Run | Answering / judge | Result |
| --- | --- | --- | --- |
| 2026-12-13 | A, 49052380598 (K7.3: context pack and brief) | `gpt-6.1-terra` / same | `knowledge`: 8.3 → 6.8 tool calls a question against 2026-11-29, recall 0.97 → 0.99, refusals honoured 0.80 → 0.85, grounded 0.67 → 0.73, input tokens ~17k → 23k a question (the brief rides in every prompt: fewer calls, more tokens per call, a net cost gain only where a call costs more than ~6k tokens of context). 4 Portuguese questions failed on the network and are excluded |
| 2026-12-13 | D, 49052389886 | `claude-sonnet-5-5` / `gpt-5.4` | `knowledge`: precision 0.95, recall 1.00, refusals honoured 1.00, grounded 0.70, 4.2 tool calls and 34.9k input tokens a question, $0.061 per correct answer (18 of 30 correct); `knowledge_plus_sources` 16 of 30. All 4 failures `temporal`. Claude declines the injection question in both variants, where `gpt-6.1-terra` answers it under `knowledge`; fewer calls but more read per call, 3× the cost per correct answer |
| 2026-11-29 | run 6, main at #489 | `gpt-6.1-terra` / same | `closed_book` precision 0.97, recall 0.07; `full_transcript` precision 0.97, recall 0.91, refusals 0.83, grounded 0.70; `knowledge` precision 1.00, recall 0.97, refusals 0.80, grounded 0.67. On the 17 temporal questions `full_transcript` recall 0.90, `knowledge` 0.95 (misses: `en-cost-report-due` 0.50 and `en-deadline-moved` 0.67, both a moved deadline). `knowledge` read 510k input tokens against 11k (8.3 calls a question) over fixtures a few segments long: the cost gap says nothing about a real library. About a third of the answers cite a segment that is not the claim's own, and the injection question was answered rather than declined |

### Generated corpus (12–16 long synthetic meetings)

- **2026-12-13, seeds 7 and 11, 19 questions** (runs B 49052383955 and C 49052386876, `gpt-6.1-terra` /
  `gpt-5.4`): `knowledge` 13 and 12 correct (precision 0.90/0.96, grounded 0.74/0.68, $0.020/$0.021
  per correct answer), `knowledge_plus_sources` 7 and 8 (precision 1.00, grounded 0.41/0.42,
  $0.039/$0.038), `sources` 3 and 3 (grounded 0.18/0.16, $0.050/$0.053; two network failures on seed 7).
  The ordering holds on both seeds: the knowledge tools answer about four times as many questions
  correctly as the source tools at well under half the cost per correct answer, and adding the source
  tools on top lowers the count (the model reads transcripts instead of trusting the claims). Weak
  spots on both: absence questions honour the refusal in 1–2 of 3 under every variant, every
  `knowledge` failure is classed `temporal` (4 and 2; no `island`, no `lostHop`), and the source
  variants cite grounded passages in under a fifth of answers. Six questions across runs A and B
  ended `failed=network` and are excluded; the runner now retries a transport failure once
  (`KnowledgeAskEvalRunner.retryingTransport`).
- **2026-12-08/09, 16 meetings, seed 7, 19 questions** (runs 48263672341 and 48319685130,
  `claude-sonnet-5-5` / `gpt-5.4`): the first judge counted a figure the answer called "only a
  proposal" and true history beyond the listed claims as `unsupported` (precision 0.37–0.51, 1 correct
  of 19 in every variant), so those numbers are not comparable with anything after #566. With the
  corrected judge: `sources` 1 correct (precision 1.00, grounded 0.06), `knowledge` 3 (precision 0.72,
  grounded 0.42, $0.25 per correct answer), `knowledge_plus_sources` 8 (precision 0.93, grounded
  0.47, $0.09); recall 1.00 in all three.
- **2026-12-06/07, 12 meetings, seed 7, 16 questions**, one run per generator version. Generator v3
  planted each budget thread apart from its project, so the four budget questions were `island`
  failures whatever the extraction; v4 links them (`partOf`) and a test keeps every question in one
  component. `knowledge`, v3 → v4: correct 6 → 5, recall 0.87 → 0.93, precision 0.68 → 0.71, tool calls
  4.6 → 4.6, cost $0.25 → $0.25; `knowledge_plus_sources` 6 → 6; `sources` 0 → 1 with 4.9 → 6.8 calls.
  `knowledge` failures: 4 `island` + 4 `temporal` → 5 `temporal` + 3 `lostHop`, none `island`. Only the
  disappearance of `island` is a measured effect. `temporal` is also the default label for any failed
  answer that surfaced every expected fact (the eval has no clock signal), so it counts a failure, not
  a confirmed date error.
- **2026-12-02/03** (golden fixtures and a 16-meeting corpus, one seed, two different models):
  the knowledge layer cost about 8× less per correct answer than `sources`, which answered 1/17 fully
  correct against 8/17. Weak spots then: temporal questions (2/8), absence questions (0/3), low
  grounded citations, and input tokens that did not fall.

### Search over short and long versions of the same meetings

2026-12-23, `AskRetrievalTests` over `ask_corpora/long`, lexical search only, each series on its own, share of questions
with evidence in the first ten results. The labelled lines and the questions are the same in both versions.

| Series | Questions | Short, all | Long, all | Short / long, worded alike | Short / long, paraphrased |
| --- | --- | --- | --- | --- | --- |
| `pt-assembleia-predio` (63–78 min) | 18 | 0.833 | 0.389 | 1.000 / 0.583 | 0.500 / 0.000 |
| `pt-cooperativa-queijo` (about 75 min) | 29 | 0.828 | 0.517 | 1.000 / 0.786 | 0.667 / 0.267 |

A first draft of the cooperative at 27 to 50 minutes a meeting gave the same hit rates as the one at 75. Two series by
one writer are not a general result.

The six corpora another model wrote long (`long/*.txt`, 86 to 90 minutes a meeting), same day and measure:

| Series | Questions | All | Worded alike | Paraphrased |
| --- | --- | --- | --- | --- |
| `en-appliance-recall` | 32 | 1.000 | 1.000 | 1.000 |
| `en-budget-close` | 31 | 1.000 | 1.000 | 1.000 |
| `en-field-study` | 31 | 0.871 | 0.750 | 0.947 |
| `pt-documentario` | 32 | 0.938 | 0.917 | 0.950 |
| `pt-pagamentos` | 32 | 0.625 | 1.000 | 0.368 |
| `pt-pronto-atendimento` | 32 | 0.750 | 1.000 | 0.579 |

Search does better here than on the two series above at a similar length, so length alone does not explain the fall. The
lines that hold a fact in these six state it formally, with the subject's full name; in the other two they are said in
passing. In four of the six a paraphrased question is found about as often as one worded alike, so there the flag does not
mark a hard question.

### Deterministic rerankers (G3) and corroboration (G5)

`search_knowledge`'s `focusEntityID` was measured on 2026-12-06 on the golden fixtures with no gain:
recall 0.97 → 0.96 and tool calls 4.6 → 4.5 (`knowledge`), 4.8 → 4.9 (`knowledge_plus_sources`),
within the noise of one run on one model. G1 (spelling similarity) had no `island` failure to fix in
any run on 2026-12-13, so the class it targets is empty on this eval; measuring it directly needs
misspelled names planted in the corpus.

## Entity identity (K0.4, K7.6)

The holdout (`KnowledgeIdentityHoldout`, generator v5 mention ground truth) scores the resolver per
merge rule over every cross-meeting same-kind pair. Target for an automatic rule: precision ≥ 0.98.

**Seven valid variant-runs on 2026-12-13, two vendors, two seeds: the exact-name and exact-alias rules made
0 false positives in 600 negative pairs**, 61 of 99 true pairs found by exact name and 75 by name or alias.
The misses are misspellings the model copies ("Projcet Ember Thistle") and surfaces with no listed alias:
review material (G1), not a reason to widen the rule. Automatic linking for the two rules is on by
default since that date, with a ≥ 2-token guard on the name and any matching alias, bounding the
generic single-word names the holdout did not measure.

| Run | Extractor | Variant | exactName (P / R) | exactOrAlias (P / R) | Notes |
| --- | --- | --- | --- | --- | --- |
| 49103784875, seed 7 | `claude-sonnet-5-5` | plain | 1.000 / 0.64 | 1.000 / 0.79 | 9/14 true pairs over 97 negative pairs; projects R 0.60, teams 0.67; no look-alike merged |
| 49103788055, seed 11 | `claude-sonnet-5-5` | plain | 1.000 / 0.82 | 1.000 / 0.91 | 9/11 true pairs over 78 negative pairs |
| 49103791299 | `claude-haiku-5-5` | plain | — | — | failed schema validation on 4 of 16 meetings: not an extraction model |
| 49140493950, seed 7 | `gpt-6.1-terra` | plain | 1.000 / 1.000 | — | 7 true pairs, 59 negative; 4 of 16 meetings `invalid_schema`, 284 facts discarded; of 330 observed entities 269 were unlabelled `topic`s minted from filler (now counted as `unknown_topics`) |
| 49158100625, seed 7 | `claude-sonnet-5-5` | plain / known | 1.000 / 0.43 (plain), 0.30 (known) | 1.000 / 0.63, 0.50 | fixed runner; teams reach R 1.00 under the alias rule |
| 49158104547, seed 11 | `claude-sonnet-5-5` | plain / known | 1.000 / 0.73, 0.75 | 1.000 / 0.82, 0.88 | `known` scored 0 `knownEntity` hits: the runner dropped every hint (it expected `kN`, the service had already written the UUID; fixed the same day) |
| 49174474527, seed 7 | `claude-sonnet-5-5` | known | `knownEntity` 1.000 / 0.47 (14/30) | `exactOrAlias` R 0.93 | 0 false positives in 134 negative pairs; projects R 0.43, teams 0.33 |
| 49174478633, seed 11 | `claude-sonnet-5-5` | known | `knownEntity` 1.000 / 0.61 (14/23) | `exactOrAlias` R 0.83 | 0 false positives in 124 negative pairs; projects R 0.50, teams 1.00 |

Reading: the `knownEntity` hint (G2) is reliable and conservative, so it stays a review suggestion
(K1.7: never a merge). Whether it becomes a third automatic step depends on its marginal recall over the
name rules, which the scorer's `knownOnly` / `exactOrAliasOrKnown` rows (added 2026-12-13) read on the
next `known` run. Every `score>=t` row equalled `exactName`, because a non-exact match tops out at 0.40
under the experimental weights. Caveats: small labelled samples (24–27 of 175–187 observed entities on the
first runs, because the model mints entities the ground truth does not name and rewrites names, so recall
is understated), distinctive two-word synthetic names, and one `known` run per seed. The Anthropic `known`
variant first failed on 2026-12-13 because of an empty API credit balance (HTTP 400), not the rate limit
first assumed; the 20/40/80/160/320 s 429 backoff, the 60 s pause between variants, case-named failures,
the framing-word strip and `debug_names` remain as defensive measures. Extraction on the `known` runs failed
2/16 and 1/16 meetings with `unknown_topics` 203 and 210 (before the topic sentence of #607).

## Extraction reliability

**Since 2026-12-24** a malformed fact is dropped alone and the Anthropic extraction streams up to 64k tokens. Over 32 long written meetings no
meeting was lost with `claude-sonnet-5-5` and 3 with `claude-haiku-5-5` (local runs, first entries of this file). `gpt-6.1-terra` has not been measured
again. What follows is the state before that, on the generated corpus.

On 30-minute to 3-hour synthetic meetings, extraction failed schema validation (`invalid_schema`) on
4/16 meetings under `gpt-6.1-terra`, 4/16 under `claude-haiku-5-5` and 1/16 under `claude-sonnet-5-5`, and
discarded up to 284 facts a run (decode report's dropped-fact counts). Repair strategy and its
measurement are open in the roadmap. One cause found by reading the shape check (2026-12-15, not yet measured on a
paid run): a JSON `null` on a typed value's optional `unit` or `precision` (`{"type":"enum","value":"open","unit":null}`)
was rejected as a schema break, which sends the whole pass to repair and, if it recurs, discards the meeting's pass.
`KnowledgeExtractionShape` now reads `null` as absent; a non-null stray value is still rejected.

## Fixture-level measurements of derived layers

- **Derived edges (K7.4), `KnowledgeInferenceFixtureTests`.** No fixture chains two `blocks` or
  `supersedes` claims, so no edge is derived and no cycle is reported. The only `same_as` candidate
  offered anywhere is the `mustNotMerge` pair itself (Alex / Alex Moreno, score 0.275, because "Alex" is a
  recorded alias of the second): a false positive of a review-only list, nothing merged. Commitments on
  `en-moved-deadline`: recall 1, precision 1/6 over the six owner × date pairings (the true one, Lee →
  2026-11-06), and precision 1 once narrowed by `deriveCurrentCommitments`. Multi-hop precision has no
  real-meeting evidence yet.
- **Communities (K7.5), `KnowledgeCommunityChurnTests`.** 2.4% of placed identities moved per added
  meeting on average, at most 3 communities regenerated, worst single step 0.58: there is no tight
  per-meeting churn bound, only the regeneration of what changed.
- **Pure-layer scale (K6.3), 2026-12-13, `KnowledgeScaleMeasurementTests` (`[knowledge-scale]` lines),
  a Linux x86_64 release build, not an iPhone.** Over a synthetic library of 600 meetings (1,800
  identities, about 1,800 claims): projector 77 ms, graph index 22 ms, communities 107 ms, timeline 83 ms,
  events 38 ms, `knowledge_brief` build 307 ms, `same_as` candidates 0.9 s (0.3 s at 100 meetings). A
  library of 1,000 meetings (3,000 identities) is refused by the projector's 2,048-entity bound, never
  truncated. Two quadratic costs were found and removed: the projector's merged-identity grouping
  (639 ms → 100 ms at 600 meetings, debug build) and the resolver's per-query name normalization
  (`same_as` 2.1 s → 0.9 s). The spec's §14 targets are goals, not measurements; the SwiftData fetch and
  proof cost at 100 and 1,000 meetings and a physical device remain unmeasured.
- **Whole-library reader (K8.4, `KnowledgeLibraryScaleTests`), debug build, iPhone 17 Pro simulator,
  256 meetings / 2,048 pages of 5–40 claims.** First `entities` listing ~1.65 s (~1.28 s JSON decoding,
  ~43 ms fetch); with the per-scope in-memory header cache, warm listings, queries and `search_library`
  ~0.2–0.5 s, `libraryStatus` ~0.13 s, `get_library_entity` ~0.18 s. The measured 256-meeting bound is the
  one `KnowledgeSourceSet.libraryMaximumMeetings` encodes.

## Live provider smoke

No measurement from `live-provider-smoke.yml` is recorded yet: the first one (time to first streamed
content, to first reply text, a 1,000-entry session, concurrency warnings) is open in the roadmap, and
belongs here once it exists.
