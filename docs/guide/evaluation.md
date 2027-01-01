# Evaluation

Part of the developer guide indexed in [`CLAUDE.md`](../../CLAUDE.md). How accuracy is measured: live providers, Ask, entity identity, WER and DER.

## Live provider qualification

`.github/workflows/live-provider-smoke.yml` (`workflow_dispatch` only, since it spends API credit, and gated by the `paid-evals` environment) runs
`LiveProviderSmokeTests` with `KURN_LIVE_SMOKE=1` and the `OPENAI_API_KEY`/`ANTHROPIC_API_KEY`/`GEMINI_API_KEY`
secrets: one agent run per vendor whose key is set, through the app's own clients and `NativeHarness`, with a
tool whose answer carries an offset the model cannot guess, so a pass proves the tool round trip. Models come
from the workflow's inputs or the providers' defaults. It prints `[live-smoke]` lines (time to the first
streamed block of any kind, to the first visible reply text and to the end, tool calls, stop reason, tokens) and
runs `ChatSessionScaleTests`, which opens a conversation of a thousand saved entries (`[session-scale]`: write,
projection and open times, the open read through a context that has never seen it; that suite also runs in
every CI). The same job counts the build's Swift concurrency warnings (the app and the
packages build in the Swift 6 language mode, where a visible data race is an error). No line carries a
prompt, an answer, a key or tool arguments, and no threshold is invented for the times: they are compared
between runs, like the pipeline evaluation.

## Ask evaluation (K7.0)

`.github/workflows/knowledge-ask-eval.yml` (`workflow_dispatch` only, since it spends API credit, gated by the `paid-evals` environment; secrets
`OPENAI_API_KEY`/`ANTHROPIC_API_KEY`/`GEMINI_API_KEY`) runs `KnowledgeAskEvalTests` with `KURN_ASK_EVAL=1`: every question of
`Fixtures/knowledge-questions` (synthetic) under each variant, through the app's own client for the provider the
`provider` input names (OpenAI when blank; Anthropic and Google use `LiveProviderSmokeTests.targets`) and `NativeHarness`.
The judge follows the answering provider unless `judge_provider` names another, so two vendors can be compared under one judge. A blank model is the app default of an OpenAI-compatible provider only: Anthropic and Google need an explicit one, refused before any paid call. Variants: `closed_book` (no sources), `full_transcript` (the fixture's transcripts in the system prompt, no tools) and three that run the app's own harness: `HarnessChatService.prepare` builds the run (its source, document and knowledge tools, system prompt, planned limits, prompt caching, context window and price table) over a `KnowledgeAskEvalLibrary`, an in-memory SwiftData library holding the fixture's meetings with the app's own passages for the lexical half of the search, and the scope alone chooses what the run may read: `sources` (transcripts and summaries through the source tools, what Ask does without the knowledge layer), `knowledge` (only the knowledge tools, over a read built from the fixture's golden assertions under `HarnessChatService.knowledgePolicy`) and `knowledge_plus_sources` (the chat's default parts). The summaries the source variants read are written once per fixture by the app's `SummaryService` with the answering model; their cost is a preparation line (`[ask-eval] preparation`), not a question's, and the summary service reports no tokens for it. Summary lines add average tool calls, input and output tokens per question, how many answers were fully correct, the run's estimated cost (only when every run priced one, never zero for unknown) and the cost per correct answer. The golden read is perfect extraction, so `knowledge` is an upper bound on the query layer against summaries a model wrote; the end-to-end comparison needs the extraction measured too (K0.4). An answer whose words settle it is graded without a call (`KnowledgeAnswerKey` over the question's `answerKeys`: every expected form present, no tempting one; refusals, lists and two-sided questions never carry keys); the rest go to a second, tool-less call that judges the answer against the
expected assertions and the tempting `mustNotAssert` ones, and each line says which (`graded_by=key|judge`; the input `grading: judge` sends everything to the judge, to check the keys). The judge names each false statement of an answer with the transcript line that contradicts it, and code counts only those whose line is in the transcript it read (`KnowledgeAskEvalRunner.verdict(from:transcript:)`); saying the meetings do not tell something they tell is one. `KnowledgeAnswerScorer` scores the verdict. Citations are read from the answer by code
(`KnowledgeAnswerCitations`: a meeting named by title, ID or day plus a time inside the segment or inside the search passage that holds it), never by the judge, so being right (`correct`) and being right with citations that lead to the evidence (`correct_cited`) are two results. An unreadable verdict is a failure, never an
empty answer, and `[ask-eval]` summaries report what was attempted plus a `common` group over the questions every
variant scored; an unknown variant or a non-positive `limit` is refused before any paid call. `[ask-eval]` lines carry the question ID, kind, scores, tool
calls and tokens, never a prompt, an answer or a key (the `debug_answers` input adds, for the first N questions of each variant, the answer, the claims it was graded against and the judge's verdict as `[ask-eval-debug]` lines, each under that prefix so an answer cannot pass for a result line; the text asked is synthetic), and there is no pass/fail threshold: runs are compared with each
other. Each failed `knowledge` answer is classified with KurnKnowledge's `KnowledgeAskFailureClassifier`: the `[ask-eval]` line ends with `failure_class=<extraction|island|lostHop|temporal>` and a `failure_classes`/`failure_class … remedy=` summary ranks the classes with the K7 step each points to. What it knows is what the eval can see: the golden read compiles every expected assertion, so `extraction` cannot occur here; `island` is whether the expected claims' entities join through the fixture's claims; `retrieved` is the expected fact IDs that appear in the text the tools returned (each tool is wrapped to record it); `clockMismatch` has no signal, so a surfaced-but-misjudged answer reads `temporal`. Variants without tools are not classified, and the counts of one run on one model are not a ranking. Only claim failures count: an answer whose facts are right but whose citations are missing, or that only misses a refusal, is not a failed answer here. An answer that surfaced every expected fact is never an `island` (the graph's shape is not proof the run missed them). `list_open_actions` prints the claim IDs behind the assignees and due dates it shows, so a fact surfaced there counts as retrieved. Inputs are `limit` (default 20, taking one question of each kind and language in turn, so a small run is balanced; type 500 for the whole set, since an empty field falls back to the default), `variants`, the two providers and the two model names. The offline
tests in that suite (fixture to read, prompts, verdict parsing, report lines) run in every CI; the K5.4 variants A and B
(hybrid transcript search, a plain Markdown wiki) and C–F are not built.

**Three corpora, one layout.** `corpus: written` (default) is `Tools/evaluation/ask_corpora`: eight series of invented meetings, four English
and four Portuguese, 255 questions (84 paraphrased, 28 follow-ups, 12 requests for a document), written as talk and compiled by `build.py` into `Fixtures/ask-corpora` (committed; a stale compile
fails `Tools/tests/test_ask_corpora.py`); a follow-up is asked after the exchange it carries
(`earlier`), and a `document` question is graded on the document the run wrote as well as its reply (`documents=` counts them); neither is
part of the search measure; two of the series also have a long version, over an hour a meeting, with the same labelled lines and questions, and six more
corpora were written long by another model (`ask_corpora/long`, compiled on demand with `build.py --long`; the CI tests check
that they compile, and `corpus: written_long` asks their 301 questions); `golden` is the hard-case fixtures; `generated` is below. All use `kurn.knowledge-fixture`.

**Search is measured without a model, in every CI run.** `AskRetrievalTests` (KurnKnowledge, Linux) asks the lexical half of the
app's own search — `TranscriptChunker` passages and the Knowledge search index — every written question and prints `[ask-retrieval]` hit@10,
all@10 and MRR by kind and wording, each series apart and all as one library (read that one: a series is so short that ten results hit by chance),
with floors set from what was observed (a drop is a search regression, not a model's mood).
`KURN_ASK_RETRIEVAL=<folder>[,<folder>]` adds others: a generated corpus, or real meetings with real questions from QMSum, fetched and
never committed (`Tools/evaluation/public_datasets/fetch_qmsum.py`, pinned commit and digests, MIT). Change search against this first; a
paid run is for what only a model can show.

**A run is paid for once.** `KnowledgeAskEvalRecords` writes every answer, verdict, summary and extraction to the `ask-eval-records`
artifact, each under a digest of what it depends on (variant, provider, model, the fixture's bytes, the question; for a verdict the whole
judge prompt). `replay_run` reuses them, so a run that was cut off resumes and a grading change is measured on the same answers;
`replay_only` forbids any call and runs in `evals-open` with no key. A record does not know the app code that produced it: replay answers
only while the prompt, tools and search are unchanged. `Tools/evaluation/ask_report.py` turns records into tables by variant, kind,
language and trait with 95% Wilson intervals (`Answered`: everything asked is there; `Correct`: and nothing beside it is false), and compares variants or runs question by question (exact McNemar).

**A check without a simulator or a key.** `Tools/evaluation/ask_local` runs the `sources` and `knowledge_plus_sources` variants on
Linux: AgentHarness runs the app's own tools and prompts (`sync.py` copies them from the checkout) and `LineModel`, an `AgentModel` over a
line protocol, asks a generator for each turn. The generator is the `claude` command line, so a run counts against the plan it is signed in
to; another vendor is one Python class. A change to a prompt or a tool is measured there before the paid run. Its figures are compared
only with each other (its README says what differs from the app).

**`knowledge_extracted`** (by name only: one paid extraction per meeting) answers over what `KnowledgeExtractionService` compiled from the
same meetings (`KnowledgeAskEvalExtraction`: recording order, earlier entities offered, linked by `KnowledgeAutomaticLinking`) instead of
the golden claims; `ask_local` has it beside the transcripts as `extracted_plus_sources`. `KnowledgeExtractionScorer` prints extraction recall by predicate, and a claim the extraction missed is what makes the
`extraction` failure class possible. `KnowledgeAskEvalRun` holds the inputs and the loop.

**Real meetings never enter the repository.** `Tools/evaluation/anonymize/anonymize.py` (stdlib Python, tested in
`static-policy` through `Tools/tests/test_anonymize.py` with invented text) is a local-only helper for the owner of a real
transcript: `pseudonymize` replaces names, figures and dates and writes the real-to-invented map outside any git repository
(it refuses otherwise), `audit` measures how much wording of the original survives a rewrite (counts only, words with
`--show`) and fails until it is under the limits, `scaffold` starts a `kurn.knowledge-fixture` from the rewritten text and
`check-fixture` checks it. Replacement is only a first step; the person paraphrases and decides. Neither the original, an
intermediate, the map nor a fixture derived from a real meeting is committed or pasted into a PR, issue or log.

**A corpus of long meetings (K7.0).** The golden fixtures are a few segments long, so a transcript fits in the prompt and the
token saving the knowledge layer is for cannot show. `Tools/evaluation/synthetic_meetings/generate.py` (stdlib Python, tested on
Linux in `static-policy` through `Tools/tests/test_synthetic_meetings.py`) writes a `kurn.knowledge-fixture` and its questions
from a seed: `--meetings` of 30 minutes to 3 hours, up to 10 speakers, generic discussion on data, AI, budget and technology
management, with ten kinds of planted story (`storylines.py`: budget, deadline, blocker, rejection, workload, dependency, risk, reopened action,
conflicting statements, who supported what), noise facts, topics nobody discussed and a look-alike for each that must not be confused with it.
`--storylines` sets how many questions there are (40 over 16 meetings give 74), `--language pt` writes it in Portuguese and `--filler` surrounds the
facts with real talk (QMSum turns, so that corpus stays uncommitted). Everything is invented and the output is never committed; `validate.py` refuses a corpus whose quote is not
verbatim, whose reference does not resolve, whose shape the predicate registry would refuse or whose generic discussion names a
planted entity or carries a figure. The workflow's `corpus_meetings` and `corpus_seed` inputs generate it and point
`KURN_ASK_EVAL_CORPUS` at it; only the paid run reads that variable, so the offline tests keep the committed fixtures. A
transcript past 350,000 characters is no prompt: `full_transcript` is skipped for it (`skipped=transcript_too_long`), nothing is
sent and the variant is left out of the `common` group (`common_group_excludes=`). Past 40,000 (`maximumJudgeCharacters`; a series of hour-long meetings is some 300,000) the judge reads the segments every
claim of that question rests on (`KnowledgeAskEvalFixture.judgeTranscript`: its golden evidence, tempting spans and citable
passages) instead of the corpus. The knowledge tools read at most 16 meetings at once (`ChatKnowledgeGate`), so
a corpus of more is refused before any paid call (`refused=knowledge_scope_over_16_meetings`, also recorded as a test issue so the run
fails rather than reads as finished) when `knowledge` or `knowledge_plus_sources` is asked for; `sources` has no such bound. A cited meeting and time that
matches no segment is `meeting/unseen`, which is neither resolvable nor allowed. Deliverables, systems and projects are reserved per corpus (qualified
variants keep the pools large enough for 327 meetings at the default of one storyline per two; a larger corpus is refused before anything is built, with the limit, and no name is part of another of its kind) and
`validate.py` refuses two questions with the same words, so a score never depends on which storyline a question was matched to.
The corpus ID and every question ID carry `GENERATOR_VERSION`, so results from two generator versions are never compared by accident. Under `knowledge` its read
is still perfect extraction; `knowledge_extracted` measures the extraction too.

## Identity evaluation (K0.4 / K7.6)

The Ask evaluation compiles knowledge from the golden assertions, so real extraction never runs and no duplicate entity ever
appears — it cannot measure the resolver. The identity holdout closes closes that: the v6 generator writes every entity's first mention
as its canonical name and later ones as canonical, an alias or a misspelling (55/30/15 on storyline sentences, 40/35/25 on the
four fact-free `echo` mentions each project and team gets in other meetings), and records every written surface in the fixture's
`identity.mentions` ground truth. `.github/workflows/knowledge-identity-eval.yml` (`workflow_dispatch` only, `paid-evals`
environment, the same provider keys) runs `KnowledgeIdentityEvalTests` with `KURN_IDENTITY_EVAL=1`: for each fixture that carries
`identity` (`en-identity-mentions` in the golden set, or a generated corpus via `corpus_meetings`/`corpus_seed` through
`KURN_ASK_EVAL_CORPUS`), `KnowledgeIdentityEvalRunner` runs the app's real `KnowledgeExtractionService` over each meeting in
recording order — `plain` (nothing offered) and `known` (each pass offered the entities earlier meetings produced, selected by
`KnowledgeKnownEntities.select` exactly as the coordinator does) — under the provider and model inputs. A 429 rides out a fixed
backoff of 20/40/80/160/320 s (the transport's `Retry-After` handling already ran inside its own attempts and the status is all
`AppError.apiError` surfaces), another transport failure gets one retry, anything else fails the meeting and excludes it from the
counts; between variants of a fixture the runner pauses 60 s so a `plain` pass cannot leave `known` already rate-limited. Each
extracted entity becomes a
`KnowledgeIdentityHoldout.Observed` (the fixture segment IDs its assertions cite, its `kN` known-entity resolved) and is labelled
against the ground truth by exact normalized equality — plus a documented framing-word strip (`stripped(_:kind:)`: a leading
"the", and the kind's own word at either end — "project" for projects, "team" for teams) as a second-chance equality, because
models add and drop those words freely. When the gated rules match nothing — echo mentions let the model mint an entity
that cites no segment — a third rule tries the same equality (plus the strip) of the observed name or aliases against every
truth entity's canonical name and aliases, gated to the same kind, and labels only when it singles out exactly one (planted
names are unique by construction, so a collision is `ambiguous` and filler stays `unknown`). Labelling never uses the
resolver's scoring, so a weak resolver cannot flatter its own
measurement. The extraction stats line counts unlabelled `topic` entities apart as `unknown_topics` — the model mints them
from generic filler and the truth never names them, so they are filler, not misses. `KURN_IDENTITY_EVAL_DEBUG=1` (workflow input `debug_names`) prints each unlabelled observed name as an
`[identity-eval-debug]` line — the corpus is synthetic, so nothing real can appear, and the summary step filters them out. `KnowledgeIdentityHoldout.report` then scores the resolver (`KnowledgeEntityResolver` under
`.experimental`) over every cross-meeting same-kind pair: precision and recall per merge rule (`exactName`, `exactOrAlias`,
`knownEntity`, the union `exactOrAliasOrKnown`, the marginal `knownOnly` — predicted by the hint and not by the name rule —
`score>=` each threshold) overall and per kind, the coverage counts (observed, labelled, ambiguous, unknown,
mentions covered), and the lowest score threshold reaching 0.98 precision. The job prints `[identity-eval]` lines (counts,
thresholds, tokens), never a prompt, an extraction or a key, and there is no pass/fail threshold: runs are compared with each
other. The scripted offline test in that suite runs in every CI. The holdout met its target on 2026-12-13 (seven variant-runs,
two vendors, two seeds: 0 false positives in 600 negative pairs for `exactName` and `exactOrAlias`, recall 0.62 / 0.76), which is
why those two rules link automatically by default (K7.6); the `knownEntity` hint measured precision 1.000 and recall 0.47 / 0.61
and remains a review suggestion until `knownOnly` shows what it adds; people stay manual regardless.

## Measuring accuracy (WER / DER)

`Packages/KurnCore/Sources/KurnEvaluation/` implements the two standard metrics, so an
accuracy claim can be *measured* instead of inferred from the literature —
which is what every claim about this pipeline had been until it existed.
The four Foundation-only files (`WordErrorRate`, `DiarizationErrorRate`, `RTTM`, `TextNormalizer`) live in
their own module, `KurnEvaluation` (`Packages/KurnCore/Sources/KurnEvaluation`, a second library product of the
KurnCore package), so `swift test` runs `EvaluationMetricsTests` on Linux with no macOS runner and `KurnTests`
consumes them through an ordinary package product dependency. The module is a Foundation-only leaf that only
test targets import (`Tools/check_static_policy.py`: `evaluation-in-shipped-code`, `evaluation-independence`),
because `TextNormalizer` must never touch a stored transcript. The harnesses that drive the app's own pipeline
(`PipelineEvaluationMatrix`, `PublicEvaluationDataset`) stay in `KurnTests/Support/Evaluation/`.

- `WordErrorRate` — Levenshtein over normalized tokens, reporting
  substitutions / insertions / deletions separately, because they mean different
  things here: dropped speech (VAD gating, a quality filter, a chunk boundary)
  is deletions, hallucination is insertions, mishearing is substitutions.
  Two-row DP carrying the counts forward — a full backtrace matrix for an
  hour-long meeting is ~320 MB.
- `TextNormalizer` — for comparison only, never applied to a stored or displayed
  transcript, which should keep its punctuation and case. Language-neutral
  (NFKC, case fold, punctuation strip); unsegmented scripts fall back to
  characters, which makes their rate a CER. Rates are comparable between runs on
  the same material, not against published figures.
- `DiarizationErrorRate` — NIST DER: missed + false alarm + confusion over
  reference speech, scored under the label mapping that maximises agreement
  (a diarizer's own labels are arbitrary — exhaustive search up to 7 labels,
  the Hungarian algorithm above that; the earlier greedy fallback over-reported
  DER by up to ~8pp against `pyannote.metrics` on synthetic 8–12-speaker
  timelines, which matters once VoxConverse's up-to-21-speaker files are in
  play) with a ±0.25 s collar around reference boundaries. Confusion is
  reported apart from missed time because this app's known failure — the
  clustering step collapsing to one speaker — is *all* confusion and *no*
  missed time.
- `RTTM` — reads and writes the annotation format the corpora and external
  scorers use.
- **Since 2026-09-26, `Tools/evaluation/rescore.py` re-scores every dispatch's
  raw output a second way**, with the reference tools themselves — Whisper's
  own normalizer + `jiwer` for a "WER standard" figure (the one loosely
  comparable to a published number), `meeteval` for cpWER (speaker-attributed
  WER, the one number that reflects what a user actually reads when
  diarization and transcription both have errors), and `pyannote.metrics` for
  DER at both a ±0.25 s collar and none. It exists as a cross-check on the
  harness above, not a replacement for it — on 1071 real cells its DER matched
  `pyannote.metrics` to 0.0000pp.

The corpus cannot live in the repository: meeting recordings are the most
private thing the app touches. `EvaluationDataset` reads `KURN_EVAL_DATA`
instead, and `EvaluationHarnessTests` is skipped entirely when it is unset —
which is how CI runs, so **a green run proves the metrics are correct and says
nothing about accuracy on real speech**. With a directory set, it scores
`<name>.reference.txt`/`.hypothesis.txt` pairs, `.rttm` pairs, and — the one
that catches regressions, because it re-derives the result every run — the
heuristic diarizer run over `<name>.m4a` against `<name>.reference.rttm`.

`Tools/evaluation/` has the recipe for producing that material — getting the
`.m4a` off the device (the app does not declare `UIFileSharingEnabled`, so Files
and Finder cannot see recordings, and that should stay true), annotating turns in
Audacity, and `prepare.py` to convert the app's Markdown export and the label
track into the two file formats the harness reads.

Deliberately no pass/fail threshold: a budget invented here would have no
provenance, and the first failure would just raise it.

## Pipeline evaluation matrix on public datasets

The private-corpus harness above answers "is this accurate on *my* meetings",
but never runs unattended — there is no corpus for CI to score against. It also
scores one hypothesis at a time, so it cannot say whether audio cleanup or a
given diarizer actually helps versus just asserting it does.
`PublicDatasetEvaluationHarnessTests` (`KurnTests/`) is the other half: it runs
the app's real pipeline — `TranscriptionService`, not a stand-in — once per
configuration in `PipelineEvaluationMatrix` (preprocessing on/off x VAD x
diarization x transcription engine, 24 on-device combinations, expanded on
request over whisper.cpp variants and the FluidAudio ASR/diarization model
axes, plus optional cloud Whisper/OpenAI/Groq entries when their API key
secret is present) over
public benchmark audio in English and Portuguese, scoring WER/DER against each.
Public audio carries none of the private corpus's restrictions, so this suite
is meant to run in CI on demand
(`.github/workflows/pipeline-eval.yml`, `workflow_dispatch`) — the practice is
to dispatch it after any change to a pipeline stage (preprocessing, VAD,
diarization, an engine, `TranscriptFusion`, …) to see whether the change moved
WER/DER, not just whether it still compiles.

Skipped like the private harness — via `KURN_PUBLIC_EVAL_DATA`, read by
`PublicEvaluationDataset` — but the corpus itself is fetched on demand rather
than committed (still too large for git, just not private), from
`Tools/evaluation/public_datasets/` (`manifest.json` + `fetch_all.py`; see its
README for what each corpus needs, including the `HF_TOKEN`/`OPENAI_API_KEY`/
`GROQ_API_KEY` secrets some entries are gated behind). Output is `[pipeline-eval]`
lines: per-item WER/DER, then aggregate tables per (language, configuration) and
per (corpus, configuration) — the ones to compare between runs — plus an
optional CSV via `KURN_PUBLIC_EVAL_REPORT`. Same no-threshold philosophy as the
private harness.

**The corpus mix is weighted toward meeting audio on purpose.** Rates are
micro-averaged by reference length, so the corpus with the most speech decides
the language number: AMI (four people around a table, `ami_rttm`, the only
corpus scored on **both** WER and DER) is sized to dominate English, while
LibriSpeech is kept small as a regression canary rather than a description of
real use. AMI's lexical reference comes from AMI's own manual annotation zip —
`fetch_ami.py` reads only `words/*.words.xml`, where each `<w>` carries its own
`starttime`, so a time-ordered transcript needs no speaker mapping; it is
best-effort and degrades to DER-only rather than risk a silently wrong
reference. A second grain exists because a language total otherwise blends read
speech with meeting speech. `huggingface_diarization` is the generic fetcher for
the `diarizers-community` layout (`timestamps_start`/`timestamps_end`/`speakers`
→ RTTM), which makes a DER corpus a manifest entry rather than a new script.
Cost scales as audio-seconds × configurations — prefer per-corpus dispatches
over one sweep.

**The CSV is appended row by row as each cell is scored**, and the aggregate is
printed before the failure assertion rather than after it. Both exist because
the report used to be built in memory and written once, after the loop *and*
after `#require(failures.isEmpty)`, so a run that hit the 360-minute ceiling, got
cancelled, or tripped over one broken cell produced nothing at all. A truncated
report is now a usable result and a resume point: `resume: true` (workflow) /
`KURN_PUBLIC_EVAL_RESUME=1` keeps the rows already in the file and runs only the
missing cells. Opt-in, because a row records nothing about the code that
produced it — reusing one is sound only while the pipeline is unchanged, which
per-stage versions in the CSV would make checkable instead of promised.

Two axes are provably redundant and worth knowing before adding cells:
`TranscriptFusion` is word-preserving (`splitCoarseSpan` returns the original
span unless the partition consumes every word), so **the diarizer cannot change
WER** — confirmed by Parakeet scoring identically across all four VAD × diarizer
combinations. whisper.cpp does vary there, which cannot be the diarizer and is
therefore its own decode non-determinism: roughly a 2-point noise floor that any
WER comparison has to clear. DER is *not* symmetric, since it is scored on the
fused segments whose boundaries come from the ASR spans.

**Results are recorded in `docs/pipeline-evaluation.md`**, newest run first,
and summarized in the README's "Accuracy And Evaluation" section. That file
exists because neither place the workflow writes to survives: the job summary
belongs to a run page and the artifact is deleted after 90 days, so without it
a measurement cannot be compared against one taken two months earlier — which
is the only thing these numbers are good for. `Tools/evaluation/report_to_markdown.py`
renders `report.csv` into exactly the Markdown that file expects (re-deriving
the micro-average from the raw counts rather than scraping the already-rounded
aggregate lines, and splitting the configuration label into one column per
stage so the table survives the label format changing again), and the workflow
runs it so the job summary hands a maintainer something paste-ready. Recording
a run is deliberately a human step: a partial or noisy dispatch is not worth a
commit.
