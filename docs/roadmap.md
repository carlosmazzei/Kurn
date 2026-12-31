# Roadmap

The single list of **work that is still open**. Everything that has shipped is
documented where it lives permanently — `CLAUDE.md` for architecture,
invariants and conventions, the `README.md` for what the app does, and the
measurement histories in `docs/pipeline-evaluation.md` and
`docs/knowledge-evaluation.md` — and is deliberately not repeated here. When an
item below ships, move what is worth keeping into those files and delete the
item; do not open a separate plan document for a new track, add a section here
instead. Last reconciled against the code on 2026-12-31 (`6965b641`).

The verdicts matter less than the reasoning attached to them. A "no" with a
recorded reason stops the same idea from being re-litigated every few months; a
"yes" with its coupling point named is most of the design work already done.

## The filter

Kurn is a local-first meeting recorder. That sentence is load-bearing, and these
five invariants are what it decomposes into. Every entry below is judged against
them, and where an entry creates tension the tension is stated rather than
smoothed over.

|        | Invariant                                             | What holds it up today                                                                                                  |
| ------ | ----------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------- |
| **I1** | Nothing leaves the device without an explicit request | Network only on opt-in cloud transcription or a cloud LLM provider; a fresh install works offline                       |
| **I2** | Meeting-derived content lives in the encrypted store  | `ModelStoreProtection` (`.completeUnlessOpen`) covers the SwiftData store; never a loose file, cache, or `UserDefaults` |
| **I3** | Accuracy is measured, not asserted                    | `Packages/KurnCore/Sources/KurnEvaluation/` (WER, DER, RTTM) plus the public-dataset matrix                                         |
| **I4** | The subject is meetings, not dictation                | The value is a 90-minute multi-speaker file, not a six-second insert                                                    |
| **I5** | Heavy dependencies are opt-in                         | `ModelDownloadConsent` gates every model fetch, with a working fallback when declined                                   |

Two further rules follow from I1 that are easy to violate by accident: a feature
that makes a paid cloud call *per transcription* cannot ship enabled (this is
why `correctionEnabled` defaults off), and a feature that
merely moves data off-device still needs consent even when no LLM is involved
(why `templatesSyncEnabled` defaults off).

## Engineering quality (Q-track) — security, robustness and simplicity

From the review of 2026-12-31 (code, CI runs and release history; no device or visual review). The base is sound, so the
track is about keeping promises already made and removing what is no longer needed, not about new mechanisms. One pull
request per item, waves in order.

**Wave 1 · Guarantees**

| Item | What is left |
| --- | --- |
| **Q1 · Release builds** | Read the first green `release-configuration-tests` run: that job had not compiled since at least 2026-11-22, so failures behind the compile error are unknown. Then the UI flakes the same lane shows (`BulkSelectionFlowUITests` "iOS sharing did not close" on 2026-12-27) |
| **Q2 · Release pipeline** | Five of the last six tag runs (v2.1.0–v2.4.1) did not finish, most of them on store screenshots. Let `submit` run without a new capture, reusing the images already in App Store Connect |
| **Q3 · Required checks (owner, repository settings)** | Add `kurncore-linux (KurnKnowledge, kurnknowledge)` and `kurncore-linux (KurnProviders, kurnproviders)` to the `main` ruleset. `coverage-gate` now fails when one of them does; naming them shows which |
| **Q4 · Physical checklist as a gate** | No tag or release records a result. Pick about eight items (call, lock, force quit, full disk, Bluetooth, Watch, background, first model load), record device, iOS version and date in a file, and make `submit` fail without an entry for the version being sent |
| **Q5 · Coverage ratchet** | `Tools/coverage_floor.json` has no entry for KurnKnowledge, KurnProviders or AgentHarness, so their coverage can fall unnoticed. Set each from the lower of two runs |

**Wave 2 · Security and privacy**

| Item | What is left |
| --- | --- |
| **Q6 · Backup choice** | `PRIVACY.md` now says device backups include meetings. Offer "Include meetings in device backups" in Privacy & Cloud, **on** by default (without sync, a lost phone would lose everything), and always leave out what is derived or a recovery copy (enhanced audio, store backups, trash). The exclusion flag is lost when a file is replaced, so it has to be applied again after every atomic swap. The store description's "Nothing leaves your iPhone unless you turn on a cloud provider" needs the same care in every store language |
| **Q7 · API keys on erase** | "Delete All Data" keeps the API keys without saying so, and Keychain items can outlive the app. Offer to remove them in the same dialog, and decide what a reinstall does with keys it finds |
| **Q8 · FluidAudio model integrity** | Whisper and sherpa files are checked against a pinned SHA-256; FluidAudio's, the default diarizer's included, are not checked by the app. First read what the library verifies, then pin a digest per file for the default models |
| **Q9 · Swift static analysis** | CodeQL does not cover Swift. Run it monthly or per release, off the pull-request path |

**Wave 3 · Remove and simplify**

| Item | What is left |
| --- | --- |
| **Q10 · sherpa-onnx** | The removal decided in [D4](#d4--retire-sherpa-onnx-and-decide-on-nemotron-3): engine, wrapper, download, consent flag, Storage row, matrix axis and both packages. A stored `.sherpaOnnx` choice must decode to the default, and its downloaded files must be deletable |
| **Q11 · Schemas V5–V7** | No tag shipped with them as the current schema (v1.11.0 is V4, v2.0.0 is V8): about 2,000 frozen lines. Confirm that no test device still holds one, then replace their stages with one V4 → V8 stage tested against a V4 store on disk |
| **Q12 · Split `CLAUDE.md`** | 446 KB in one file, read whole by every agent session. Keep rules and the map at the root and move each subsystem beside its code or under `docs/`, moved rather than rewritten |
| **Q13 · Comments** | 92 references to past work items ("H7 PR 14") say when, not why. Drop them when a file is touched |
| **Q14 · Central screens** | `MeetingDetailView` and `MeetingsListView` hold 30–40 state and environment properties each. Move decisions into tested types, one screen per pull request |
| **Q15 · Search at scale** | The list matches the query against every transcript on the main thread at each render. Measure with 500 long meetings first; change it only if typing stalls |

**Wave 4 · Experience**

| Item | What is left |
| --- | --- |
| **Q16 · Settings hub** | 14 destinations at the first level. Proposal: Health, Diagnostics and Usage under one Support row, Search and Tags together. Test it with the U0b walkthrough |
| **Q17 · Navigation** | Decide PR 7's Library return experiment and remove the losing variant (`usesLibraryReturnExperiment`) |
| **Q18 · Focus** | No new Knowledge capability until 5–8 people have done record → transcribe → summarize → ask (PR 1 below). Fixes and measurements continue |

## Native harness — remaining work

NH00–NH10 and the follow-ups from the 2026-11-14 review against the Swift agent-harness spec are
merged; what they built is described in `CLAUDE.md` ("Agent harness"
and the sections after it), and the contract is `docs/contracts/native-harness-v1.md` with its
machine-checked catalog (`docs/contracts/native-harness-v1.json`, `Tools/check_native_harness_contracts.py`).
Of the contract's 97 items, 57 are verified, 28 are excluded by the local profile (desktop tools, RPC,
gateways, extensions), 10 are partial, 2 are conditional and none is pending. Persistence in SwiftData,
user-supplied keys in the Keychain, provider failures thrown as typed errors and questions without
images are deliberate departures, not gaps.

| Area | Open item | Contract |
| --- | --- | --- |
| Capabilities | Set the `OPENAI_API_KEY`/`ANTHROPIC_API_KEY`/`GEMINI_API_KEY` secrets, dispatch `Live provider smoke` and record its first measurements (first content, first reply text, a 1,000-entry session, concurrency warnings); the workflow, the capability snapshot and alias qualification are done | C04 |
| Reasoning | The chat sends one level (low, medium, high) for every provider: per-model level sets (OpenAI `minimal`/`none`, Gemini 3 `thinkingLevel`), a level remembered per provider, and visible-reasoning qualification on real providers (Responses summaries can need organization verification) | — |
| Usage and cost | Provider-reported cost where a vendor reports one (cache-aware pricing and per-request usage are done) | C17 follow-up |
| Compaction | Branch summaries; checkpoint anchoring for plain (identity-less) history | C10, C13 |
| Run ownership | One owner retained per session across runs; model/provider changes at request boundaries; a `waitingForUser` phase in `AgentRunProgress` while a document replacement waits for confirmation | C24 |
| Interchange | The pi JSONL v3 subset (only with fixtures); exact integers past 2^53 in opaque fields (accepted limitation) | C25, C26 |
| Suspension | Reconcile background/foreground on a device (the release checklist's chat item) | A68 |
| Qualification | Real-transport chunking, Dynamic Type/VoiceOver over a running conversation, migration/stress, Thread Sanitizer on the session/store boundaries, on-device request latency, memory and cancellation latency before any constant is tuned, and the physical-device checklist | A06, A51 |

A18 stays partial by adaptation: Kurn exposes no end/continue hooks, and the loop consults the
queues itself. A23 and A24 stay conditional: they apply only if result-replacement or unanimous-termination
policies are ever exposed. The local profile is complete when this table is empty apart from
accepted limitations and the device checks are recorded.

## Knowledge Engine — what is left

The Knowledge Engine (named Knowledge in the interface) is built: the canonical bitemporal layer, the global pages,
reader, search, review, timeline, comparison, graph, communities, Ask tools, export, deletion and the
whole-library reader (K0–K6, K7.1–K7.6, K8.0–K8.5, and the Graphiti follow-ups G1–G5). What it does and why is in
`CLAUDE.md` ("Knowledge Engine decisions" and the K-sections after it); the measurements behind its decisions are in
`docs/knowledge-evaluation.md`. The source is an external *Kurn Knowledge Engine* specification (v1.3 with its §20
private-corporate extension), kept outside the repository on purpose, so its numeric targets (decision precision
≥ 90%, recall ≥ 80%, auto-merge precision ≥ 98%, 100% resolvable citations, zero cross-scope leaks, the p95 latencies)
are proposals to calibrate, not results. Fixtures, screenshots, issues, commits and docs stay synthetic.

The spec's three stop-for-review gates stay: a change that alters navigation globally, enables a new kind of cloud
processing or migrates data stops for review first.

| Open item | What is left | Carried by |
| --- | --- | --- |
| **Linking default and the `known` diagnosis (K7.6)** | One more `known` run with the `knownOnly` scorer row and the #607 prompt. It decides whether the model's `knownEntity` hint (precision 1.000, recall 0.47 / 0.61) becomes a third automatic step, and tells how much of the extraction failure is repair | `knowledge-identity-eval.yml`, owner decision |
| **Extraction reliability** | Local runs on 32 long written meetings (2026-12-24) lose none with `claude-sonnet-5-5` and 3 with `claude-haiku-5-5`, each on a quote the transcript does not hold or an invalid shape twice in a row. Open: keep the rest of a pass whose second reply has one badly cited fact, measure a second vendor again (`gpt-6.1-terra` lost 4 of 16 before the changes), and the hundreds of filler `topic`s | `KnowledgeExtractionService`, `ask_local --extractor` |
| **Ask quality (K8.0 follow-up)** | In the runs of 2026-12-24 absence questions are right in 19 of 20 and 10 of 10. The weakest kinds are a requested document, right but often without a citation (8 of 12 and 5 of 10 right and cited), and lists. Repeat with more runs and a second vendor before changing a prompt; time per answer has never been measured | `ask_local`, `knowledge-ask-eval.yml` |
| **Physical-device checklist** | Automatic links with undo, the whole-library reader at its real size, a kill during K2.8's purge, memory at library size, Knowledge export and generated notes, the Graph Explorer's performance targets, iPad and wider layouts (timeline groups, lanes), audio playback from evidence. `docs/release-physical-checklist.md` has the rows; the K-track needs them run | release gate |
| **Store-read cost (K6.3)** | The pure layers are measured (600 meetings); the SwiftData fetch and proof cost at 100 and 1,000 meetings, and a phone, are not. Do not raise a bound before they are | `KnowledgeScaleMeasurementTests` |
| **Per-scope blob (K8.3)** | Page rows serve libraries past 16 meetings; scopes of at most 16 still use the per-scope projection blob. The page rows have shipped, so deleting the blob (a read that prefers pages, then rebuilds) is allowed but not built | `KnowledgeWikiProjectionRows` |
| **Queue job rows for the library (K8.5)** | Library publication runs from Settings and on open; it is not a producer on `KnowledgeJobQueue` | `KnowledgeJobQueue` |
| **Entity-indexed reads (K8.2)** | The reader's home, timeline and graph still take every page of a scope, so only a library-scale reader gains from the entity read; `resolve_entity` is not paged per entity | `KnowledgeStore.browserRead` |
| **Direct measurement of G1 and G2** | Misspelled names have to be planted in the synthetic corpus to measure spelling similarity (no `island` failure occurred in any run); the Ask eval compiles golden assertions, so extraction, `knownEntities` and the allocator never run there. G3's reranker measured no gain on the golden set and needs the long corpus | `Tools/evaluation/synthetic_meetings` |
| **Spec fixtures (K3.2)** | The spec's §6 and §16.1 step 7 fixtures are not in the repository (the spec is not) and remain to add if the owner shares them | `KnowledgeLifecycleTests` |
| **Optional, unless the owner reinstates them** | K0.4 variant B (a plain Markdown wiki baseline), the K5.4 variants C–F, and K7.0's on-device run: superseded by the 2026-12-13 knowledge-vs-sources runs | — |
| **G6 · Later** | Incremental entity summaries (previous narrative plus new claims) for the library, only if every paragraph still cites; meeting series as Graphiti "sagas" (a recurring meeting with a watermarked incremental summary), with F4 | decided after F4 |

**Open questions (none blocks work).** Retention of corrected transcript revisions and its storage cost; whether Documents
keeps its own root destination; which remote provider, if any, a corporate policy authorizes (corporate-policy editing
stays gated); whether a `@ModelActor` writer on the shared container contends with the main context under a long
backfill; the maximum store growth acceptable on device.

**Risks.** A graph inferred over weak extraction amplifies its errors, so extraction quality comes before any further
derived layer. Inferred edges read as fact unless the UI and the agent keep stating the difference. Unstable communities
turn Knowledge into noise, so stability is measured (2.4% of identities moved per added meeting), not assumed.

**Not adopted** (from the Graphiti review, 2026-12-05): invalidation decided by an LLM that writes `invalid_at` on the
older fact (last statement wins, which the reducer rejects: conflicts are surfaced), English-only regular expressions for
future tense (the closed predicates already separate a due date from validity), incremental community assignment, a
cross-encoder reranker (needs a model or the network), an external graph database, free-form entity types and
LLM-decided node merges. A person's changed role or title is not tracked (G4): a new predicate bumps
`KnowledgePredicate.registryVersion`, which invalidates every compiled library, unless it first gets an additive rule that
keeps older rows readable, with a test freezing each version's rules.

### Weaknesses the evaluation shows, and treatments to try

Read from `docs/knowledge-evaluation.md` (2026-12-24). Everything is measured on synthetic meetings; the weaknesses below are where the purpose — answering correctly about the person's real
meetings — is not yet shown. Each treatment is a candidate, kept only if a run moves its number; none changes a
stop-for-review gate.

| Weakness (measured) | Treatments to try | Measured by |
| --- | --- | --- |
| **Extraction measured end to end with one vendor, once.** Over what the app extracts Ask is right in 98 of 100 against 99 over golden claims (2026-12-24, `ask_local`) | Repeat with a second vendor; the same over transcripts anonymized with `Tools/evaluation/anonymize` (kept local, only counts recorded) | `ask_local`, `knowledge-ask-eval.yml` |
| **Paraphrased questions miss the passage** (one library, lexical half: hit@10 0.982 worded alike, 0.298 paraphrased) | Measure what the dense half recovers on a device, since Linux CI has no embeddings; measure in a paid run what the `query` guidance of the search tools changes; then, if still short, let `search` take several phrasings and fuse them | `AskRetrievalTests`, the records of a run |
| **The judge has never been checked by a person** | Grade about 30 saved answers by hand and compare them with the key and the judge (`grading: judge` gives both on the same answers) | the records of one run |
| **Extraction drops whole passes** (3 of 32 long meetings with `claude-haiku-5-5`, none with `claude-sonnet-5-5`) | What still refuses a pass is mostly a quote the transcript does not hold (`invalid_evidence`): on a second failure, split the pass (as truncation already does) or drop the badly cited fact instead of failing the meeting; the same per-item acceptance for an entity; vendor structured output (JSON schema) where the provider supports it | failed meetings and golden claims found, `ask_local` |
| **Filler `topic`s** (200–270 unlabelled per run) | Drop `topic` entities no assertion uses before commit; require a `topic` to be the subject or object of a stated claim in the prompt contract; a cap per pass | `unknown_topics` in the identity eval |
| **Absence questions** (refusal honoured in 1–2 of 3 before 2026-12-22; right in 19 of 20 and 10 of 10 on the written corpora since) | Nothing until a run on another vendor shows the fault again; then make `get_coverage` mandatory before an absence answer in the knowledge-only run | `refusalHonoured` |
| **Citations of documents and lists** (right and cited: 8 of 12 documents and 7 of 10 lists on the short series, 5 and 8 of 10 on the long ones) | Ask for a citation beside each statement of a document; ask for citations as evidence IDs and render `[m:ss]` from them on the host; a check after the answer that flags a timestamp matching no evidence the run read | right and cited, by kind |
| **Temporal failures** (every `knowledge` failure; the class also absorbs "surfaced but misjudged") | Give the eval a clock signal first (record which dated claims the answer used) so `temporal` stops being the default label; then: state the reducer's current value and what it replaced in `get_context_pack`, so the model need not order claims itself | `failure_class`, temporal-question recall |
| **Prompt injection answered** (`gpt-6.1-terra` under `knowledge`) | A `knowledge_policy` line that quoted instructions are data and are reported, not followed; keep the injection fixture in every run and record per-model refusal; neutralization already strips structure, not intent | the injection question's verdict |
| **Identity recall** (0.62 name, 0.76 with aliases; misses are copied misspellings) | Plant misspellings and single-word names in the generator so G1's spelling feature and the ≥ 2-token guard are measured; then decide whether a spelling match at a measured precision may join the automatic rules | identity holdout per rule |
| **One run per model** | Three seeds × two vendors before any prompt change is kept, read through the intervals of `ask_report.py`; a corpus mode with ambiguous and generic names | — |
| **Scale on a device unmeasured** (SwiftData fetch/proof at 100 and 1,000 meetings; the 2,048-entity projector bound) | Run `KnowledgeScaleMeasurementTests`' store half and `KnowledgeLibraryScaleTests` on a phone; only then decide between raising the bound and routing large scopes to page rows (K8.3) | physical-device checklist |

### Move the Foundation-only Knowledge presentation types into `KurnKnowledge`

The pure logic of `Kurn/Application/Knowledge` (about 28 of its 71 files: graph geometry, timeline, compare and community
presentation, the browser read types) names only Foundation and a few app types. Once those app types are inverted or moved
down, these files can join `Packages/KurnKnowledge`, so they compile and test on Linux and count in the package's coverage.
The first extraction (the engine's logic, now `Packages/KurnKnowledge`) is done.

## Product capabilities

### Adopt

Ordered by payoff, not by effort. None of them creates tension with the five
invariants.

#### F2 · User-maintained meeting glossary

|                |                                                                                                   |
| -------------- | ------------------------------------------------------------------------------------------------- |
| **Couples to** | New `@Model` in the store · `WhisperCppTranscriber` · `OpenAIProvider` · `LLMTranscriptCorrector` |
| **Invariant**  | I2 for storage; I3 because the effect is measurable                                               |
| **Effort**     | Medium                                                                                            |

`MeetingVocabularyExtractor` derives terms from the transcript itself with
`minOccurrences = 2`, on the premise that the term appears spelled correctly
*somewhere* in the same recording. That premise fails for exactly the words
that matter most in a meeting: a participant's name, a product name, an
internal acronym — mis-heard consistently, in all fourteen occurrences, with
nothing correct to copy from.

The correction stage's topic critique (`TranscriptTopicAnalyzer`) now covers
the part of this that inference can: a critic pass names domain terms the ASR
garbled every time, grounded in the transcript. It cannot know a name that
nothing in the meeting implies, and it acts only after ASR — so a
user-maintained list remains the way to reach both, and to feed the decoder.

**Two application points, with uneven engine support.**

- *Before ASR, as a decoding hint.* whisper.cpp accepts `initial_prompt` in
  `whisper_full_params`; cloud Whisper accepts `prompt`; Apple Speech exposes
  contextual strings. FluidAudio Parakeet has no equivalent hook. This unevenness
  must surface in the UI rather than be promised uniformly across engines.
- *After ASR, as deterministic replacement* over `TranscriptSegment.text`, and as
  a term list handed to `LLMTranscriptCorrector` alongside the auto-extracted
  ones. This path works for every engine, which is what makes the feature
  coherent despite the gap above.

**The identity connection.** `Speaker` rows carry user-typed names. Those are
free glossary entries for the meeting they belong to — and because
`Speaker.voiceprintData` matches voices across runs and meetings, a name
learned once can seed the hint for later meetings with the same voice.

This is also the only entry whose effect the project can *prove*: run the
public-dataset matrix before and after and compare WER. Under I3, that is part
of shipping it, not an afterthought — and since KurnCore runs `swift test` on
Linux, the pure half of it is verifiable without waiting on simulator CI.

#### F4 · Calendar context at record time

|                |                                                                          |
| -------------- | ------------------------------------------------------------------------ |
| **Couples to** | `MeetingFormView` · `Speaker` · `SpeakerIdentityMatcher`                 |
| **Invariant**  | I2 — attendee names are meeting-derived content, so they go in the store |
| **Effort**     | Low-medium                                                               |

Offer the calendar event happening now as the meeting title, and its attendees
as pre-created `Speaker` rows. Read-only EventKit access with
`NSCalendarsUsageDescription`.

This is more than a convenience. Cross-meeting voice matching already suggests
a name typed in another meeting (`TranscriptionCoordinator+CrossMeetingSpeakerMatch`),
but a name only enters the system when a user types one *somewhere*. An
attendee list gives the app a *candidate set* of names for the voices in the
room, independent of whether a name was ever typed before — the half of
speaker identity the voiceprint work could not deliver on its own. It wants F2
in place to pay off fully, since attendee names are also glossary entries.

#### F5 · Action items to Reminders

|                |                                                                       |
| -------------- | --------------------------------------------------------------------- |
| **Couples to** | `SummarySection.items` · the `AutoTagConfirmView` review pattern      |
| **Invariant**  | Compatible — local write; any syncing is the user's Reminders setting |
| **Effort**     | Low-medium                                                            |

`Summary.sections` already produces `SummarySection.items`. Today they are text a
person retypes somewhere else. Writing them as `EKReminder`s, with the meeting in
the note and a deep link back, is a small amount of work on top of output that
already exists.

Non-negotiable: a review step before anything is written. LLM output must never
silently create reminders — which is precisely the pattern `AutoTagConfirmView`
already establishes for suggested tags. Reuse it rather than inventing a second
review flow.

### Evaluate

Good ideas carrying a condition, a disproportionate cost, or an unresolved
tension.

#### F7 · OAuth for cloud providers

Signing in with an account the user already pays for, instead of a separately
provisioned API key. It changes nothing about the privacy posture — cloud is
still cloud — but it changes *who can reach it*: today the barrier is creating a
developer account and entering a credit card.

The cost is real: OAuth with PKCE, token refresh, a local callback.
**Condition:** the on-device provider (`FoundationModelsProvider`) already
delivers "works with no key at all" wherever Apple Intelligence is available.
How often that is actually true across the install base is unmeasured (see
"On-device LLM" under follow-ups) — that number decides whether F7 is worth it.

#### F8 · Reading mode

Filler-word removal and paragraph reflow for readability. This **cannot be a
pipeline stage**: `TextNormalizer` is explicitly comparison-only, and the stored
transcript keeps its punctuation and casing by design.

So: a render-time transform over `Transcript.segments`, plus an option in
`MeetingExport` (an `ExportDocument` transform, so every format gets it). Cheap,
pure and testable — a natural KurnCore candidate.

#### F9 · On-device translation of transcripts

Apple's `Translation` framework runs entirely on-device with language packs
downloaded on demand. Kurn already transcribes many languages; reading an
English meeting in Portuguese is a real case and the fit with I1 is exact.
(Summary translation through the selected LLM provider already exists; this is
about the transcript, and about doing it with no provider at all.)

The pack download is a heavy dependency, so it goes through I5 — reuse the
`ModelDownloadConsent` pattern rather than fetching independently.

#### F10 · Spotlight indexing

The value is obvious: find a meeting from system search. The problem is specific
and disqualifying by default. The `CoreSpotlight` index lives outside the app's
store, and I2 exists precisely so that `.completeUnlessOpen` covers every piece
of transcript-derived text. Indexing excerpts would place meeting content in a
system index the app does not control and cannot encrypt.

Two defensible versions: index **title and date only**, with no transcript text;
or make excerpt indexing an explicit opt-in with the trade-off written in plain
language. **Do not index excerpts by default.**

## Diarization

### D4 · Retire sherpa-onnx, and decide on Nemotron 3

`.sherpaOnnx` shipped as an opt-in, segmentation-first diarizer whose only
justification was surviving the failure `FluidAudioDiarizer` is known for —
VBx collapsing a meeting into too few speakers. Read per file
(`docs/pipeline-evaluation.md`, "D4 per file"), it never does: on the one
recording where Pyannote collapses (VoxConverse `0000`, 81 s confused) it
confuses more (112 s), and it trails Pyannote on 7 of 8 files. The decision
left is removal: the engine, its download and consent flag
(`sherpaOnnxModelsConsented`), the Storage row and the matrix axis.

Nemotron 3 (`.fluidAudio` + `.nemotron3`), added since, is what does recover
that file (0 s confused; raw DER 1.39% against Pyannote's 10.61% over the four
VoxConverse files, same run). On AMI (2026-11-03) the picture splits: raw DER is
worse (28.26% against 18.08%) because it misses twice the speech, but it
confuses less than half as much, so the transcript a user reads is better
attributed (cpWER ~25% against ~33%), and it fixes Pyannote's worst meeting
(`EN2002a`). **Decision left:** whether that is worth its costs as the default —
it is ~2× slower, caps at eight speakers, and returns no voiceprints, so
choosing it gives up voice-based speaker identity (CLAUDE.md, "Speaker
identity"). A Settings choice, with Pyannote staying the default until the
voiceprint gap is closed, is the conservative reading.

### Speaker names from outside the app

Cross-meeting voice matching is in place, but it can only suggest a name the
user already typed somewhere. Candidate names from the calendar are F4.

## App Store presence

The listing itself is in the repository (`fastlane/metadata/`, the captions in
`scripts/screenshots/config.json`) and `Tools/validate_store_metadata.py`
enforces the search rules it is written against. What is left needs App Store
Connect or a decision the repository cannot make:

- **Custom product pages with keywords.** Since July 2025 a custom product page
  can be assigned keywords and is then shown in organic search for them, each
  keyword pointing to one page only. Candidates: students (lecture, class),
  interviews (journalists, hiring), and privacy-sensitive work (legal, health).
  Fastlane's `deliver` has no model for these, so they are created by hand or
  by a small Spaceship lane like `accessibility_labels.rb`.
- **In-App Events.** Indexed in search and shown as cards in results. A
  release with a user-visible feature, or the start of a school term, is the
  natural occasion.
- **Featuring nomination** (App Store Connect → Featuring Nominations) before
  each larger release: Liquid Glass, Apple Intelligence through
  `FoundationModelsProvider`, accessibility and privacy are the story Apple's
  editors look for.
- **Traditional Chinese (`zh-Hant`)** is the default store language of Hong
  Kong, Macau and Taiwan, which fall back to English today. It needs the app
  UI localized first — a store page in a language the app does not speak
  would mislead — and then a `zh-Hant` metadata directory.
- **Apple Search Ads** on the brand term and on the long-tail terms the
  listing already targets, once there is a rating count worth showing.

## UI simplification and accessibility (U-track) — what is left

Goal: fewer decisions per screen, with no regression in the HIG, WCAG 2.2 AA or the Accessibility Nutrition Labels.
Review the current build against present user tasks and product decisions. The [R10 design history](design/README.md#decisions-around-revision-10)
explains some earlier choices. The conventions in `CLAUDE.md` ("Visual system", "Navigation chrome", "Accessibility") cover
colour roles, one word and one glyph per concept (Knowledge, Ask, Summary), the meetings list and detail toolbars,
the Settings hub with Privacy & Cloud on top,
the Simple/Advanced transcription presets, the first-run empty state, the contrast and display-setting tokens, 44 pt
targets and the AX5 baseline audit. Its audit numbers are in `docs/design/README.md`. The external specification the
track follows targets iOS 27 and cites WWDC26 material that is **not verified here**: each phase that depends on one
starts by checking Apple's documentation, and the iOS 26 floor stays until a deployment-target change is decided
separately. A simulator cannot run VoiceOver, so no phase below is "done" on audits alone.

| Phase | What is left |
| --- | --- |
| **U0b · Consistency and usability** | The findings came from reading the code, not from using the app. Still to do: a cognitive walkthrough of the common tasks scored against Nielsen's ten heuristics (maintainer and Claude independently, then reconciled), a one-week dogfood on a device, and the task baseline (taps and screens per common task, never measured; "sort by duration" went from 2 taps to 3). The app has no analytics by design, so TestFlight feedback is the only outside signal; treat every change as a hypothesis small enough to revert. To confirm on a device: three presentation models in one bottom bar (Knowledge and Ask are sheets, Documents is pushed, Library is a sheet or a sidebar); sheets with no `presentationDetents` or no Cancel/Done of their own (filter bar, tag editor and merge, folder form and picker, Knowledge meeting selection, chat source sheet; `TranscriptionSettingsView` and `MeetingChatView` get their `NavigationStack` from the host); every delete says what is lost and, where the data model allows, offers undo; every empty state offers the next action; one prominent action per screen. |
| **Static policy** | New rules, each with a baseline that only shrinks: a duplicate `systemImage` literal for two catalog concepts (the glyph catalog beyond `AppRootDestination` is not one place yet), a bare `withAnimation` in `Views/` (5 today), a destructive role with no confirmation, a raw system status colour in `Views/` (none today), and a corner radius or spacing literal outside `Theme` once a screen is migrated |
| **U1 · Structure** | **U1.6, the words pass:** short sentences and `AppError` descriptions that say how to fix the problem. **U1.8:** Remeasure Settings → Knowledge after #653. Test whether people find scope, extraction, export and reset before changing the grouping. Keep consent and reset consequences visible. Record taps for the common tasks |
| **U2 · Contrast and display settings** | A screenshot matrix test for the six system states (Reduce Transparency, Increase Contrast, Differentiate Without Color, Button Shapes, Smart Invert, Reduce Motion) over the screens that scroll under a toolbar (list, transcript, chat), kept as `ui-review-previews`. Exit: the `.contrast` audit clean on every audited screen in both appearances (85 findings across all types on 2026-11-22; contrast on the Ask subtitle, summary at AX5 and the recorder remained) |
| **U2b · Visual system** | **V3:** `Theme.Spacing` and `Theme.Radius` exist but most literals are still in place, and there is no `Theme.Motion`. **V4:** `kurnCard` and `knowledgeCard` are still two names for one card. **Step 5, sensory feedback:** record start and stop and the highlight are done; copy and a confirmed delete are not. **Step 6, screenshot review** of the empty list, list, recorder, mini bar, every detail mode, Ask, Knowledge and Settings at default and AX3, dark and light, scored with the U0b severity scale (the CI artifact `ui-review-previews` is the input; no severity-3 or -4 visual finding is the exit). **Step 7, brand:** icon, launch screen and the store screenshot palette predate the review, and the store screenshots (`fastlane/`, `scripts/screenshots`) show the pre-review UI and must be recaptured before the next release |
| **U3 · Elastic layout to AX5** | The fixes landed (hit targets, scaled tab heights, Large Content Viewer on the recorder and mini bar, localized folder-icon labels), but the exit is not met: 14 `.font(.system(size:))`, 24 `lineLimit(1)` and 11 fixed `frame(height:)` remain in `Kurn/`, and the 2026-11-22 audit still listed `.dynamicType` and `.textClipped` findings. Re-measure at AX5, then fix what the audit names. Confirm on a device that no floating or bottom bar overlaps the last list row at AX5 (the baseline test had to tap the row's upper area) and check the 4 `.hitRegion` findings on the Audio tab's recording-row controls |
| **U4 · VoiceOver, Voice Control, motion** | None of it is done beyond the recorder's "saved" announcement and "Meeting actions". **Structure:** the generated-note disclosure reads "Based on N claims" and should carry the paragraph's first words and say the text is generated; `accessibilityCustomContent` for list metadata; rotors for transcript speakers and timestamps and for summary sections (0 today). **Focus and announcements:** `AccessibilityNotification.Announcement` for transcription finished, summary ready, copy done and validation errors, throttled (2 sites today), and `@AccessibilityFocusState` to land focus on an error or the first new result (0 today). **Controls:** the scrubber and any custom slider as an adjustable action or representation. **Voice Control:** `accessibilityInputLabels` on the record button, the toolbar controls and the chat menu (2 sites today), no two visible buttons named "More". **Motion:** route the 5 bare `withAnimation` and the `.animation(` sites through `kurnAnimation`; a fade-only variant of the mini bar's morph and the sheet-to-bar handoff. **Charts and media:** the graph and the level meter need a descriptor only if the visual carries information the list does not (it does not today). Verify each pattern against Apple's published guidance before adopting it. Exit: every common task completes with VoiceOver and Screen Curtain on a device |
| **U5 · Device certification** | `fastlane/accessibility.json` declares VoiceOver, Larger Text, Reduced Motion and Differentiate Without Color on iPhone, iPad and Watch, and Dark Interface, Sufficient Contrast, Voice Control, Captions and Audio Descriptions as not supported. Decide which labels U5 re-evaluates and for which families (a label stays declared only with evidence for that family; the Watch has no Voice Control), run the common-task list per family on physical devices (VoiceOver + Screen Curtain, Voice Control alone, AX5, Dark, Reduce Transparency, Increase Contrast, Reduce Motion; on the Watch the recorder remote with VoiceOver, the largest text and Differentiate Without Color), and record one matrix row per family × label. Move `AccessibilityBaselineUITests` into the required shards once its findings are fixed. Add `Tools/check_accessibility_evidence.py` to `static-policy`: every `true` in `accessibility.json` needs a matching family × label row in `docs/release-physical-checklist.md` with a passing result, a date and a link, recorded against the build being published (CI's `AccessibilityLabels.load` checks structure only). Publish the accessibility page with its EAA-relevant limits, and re-evaluate the labels at every release that changes navigation, authentication, playback or the design tokens |

**Other device checks:** the iPad `NavigationSplitView` has never been checked on a simulator or device (sidebar
balance, collapse and expand in Split View and Slide Over, VoiceOver order sidebar → detail); whether the recorder's
waveform should show a resting pattern when the input is silent; Watch VoiceOver (`KurnWatchUITests` does not run in CI).
The Ask sheet's live conversation UI only renders against a real provider, so the seeded audit sees its no-provider
state.

**Deferred by decision:** a custom date range in Filters (`MeetingDateFilter` is a string-backed enum persisted in smart
folders, so a range needs a model change), a Watch complication (needs a watchOS widget target) and renaming a recording
(`Recording` has no name field).

**"Recently deleted" is its own item, not a UI tweak.** Today's trash is not a restorable folder:
`RecordingOperationJournal` moves files aside only so a failed save can restore them, and purges them as soon as the save
commits, so there is nothing to restore later. Until that changes, every destructive action names what is lost in a
`kurnDialog`. A visible "Recently deleted" needs a retention window for the audio, photos and attachments, a snapshot of
the rows needed to restore a meeting (recordings, transcript, summaries, speakers, tags), restore in the library, space
shown in Storage, purge on expiry, and an exception path for "Delete all data", `LibraryEraser` and the Knowledge
deletion tombstone, which must still erase everything. It also keeps meeting content on the device longer, which the
privacy model must accept first. Do not promise it before that decision.

### UI review delivery sequence

Use the [UI/UX review plan](design/ui-ux-review-plan.md) for the task scripts, feedback examples and observation
sheet. The proposed PRs below order the U and [OF](#operation-feedback-and-diagnostics-of-track) work by user risk.
For each flow, capture the starting build and reproduce the current path, including capabilities added since R10.
Compare changes against that capture under the same conditions. Check shortcuts, saved preferences and recovery
paths that returning users rely on, even when the HTML omits them.
Record confirmed findings against the corresponding PR here. Navigation and layout changes remain hypotheses until
the walkthrough identifies a problem.

**Knowledge after #653 (`8cdfbb13`).** The app now exposes facts and evidence in the meeting tab and the library reader.
Use Summary in walkthroughs that ask for a meeting narrative. Include an upgrade walkthrough for someone who used
the retired article. V9 removes stored articles and their jobs. Verify that summaries and Knowledge evidence remain
available, and explain the removal in release notes if the update ships to users who had articles.

#### A · Measure the current experience

**PR 1 · Baseline (U0b, U2, OF3), in progress.** See the [December simulator results](design/README.md#december-21-ui-review).
Repeat the empty, seeded and long library checks on iPad and on a physical phone, including the last row with
the recording mini bar active. Check a fresh installation with microphone permission denied and then granted.
Record the build, device, locale, text size and initial state for each comparison. Run the existing flow tests,
`LibraryAccessibilityUITests`, `AccessibilityAuditUITests` and `AccessibilityBaselineUITests`. Record incomplete audit runs separately. Add a
scripted provider fixture for missing operation states and exercise the live Ask conversation separately on device.
Use fictional meetings and record observations manually. Keep the first-run screen focused on one Record action.
Onboarding tours, tooltips, gamification and in-app analytics stay out of scope.

Run the tasks in the plan with 5–8 new and returning participants, including people who use assistive
technology. Combine the findings with the U0b walkthrough and week of device use. Record unassisted completions,
first action, taps, screens, backtracks, active time and processing time per task. Rate each issue from 1 (cosmetic)
through 2 (recoverable friction), 3 (blocked with no obvious way forward) and 4 (loss, privacy risk or inaccessible
critical task). Pick one measured detour to shorten and capture its regression case before changing the UI.

#### B · Protect capture and recovery first (P0)

| Suggested PR | Change and implementation boundary | Evidence to merge |
| --- | --- | --- |
| **2 · First recording and save** | In `RecorderView` and `RecordingSessionPresenter`, test the existing permission explanation and Open Settings path on return. Keep setup, recording, paused, saving, saved and interrupted states consistent across the full recorder and mini bar. Prioritize timer, pause/resume and stop. Reflow mic, photo and highlight controls at large sizes while keeping the title editable. | Deny then grant access, minimize, interrupt and stop. Verify one playable recording per completed capture or an actionable recovery state. Check keyboard and AX5 reachability before relaxing the AX2 cap. |
| **3 · Remote recording** | After PR 2 defines the state labels, map confirmed phone state to `WatchRecorderView` and `RecordingLiveActivityWidget`. Distinguish pending commands from confirmed changes. Show uncertainty when the phone state is stale. | Lock the phone, disconnect and reconnect the Watch, repeat a command and terminate the recorder. Verify timer, saved audio and stale-state wording on hardware. |
| **4 · Discard and delete** | Audit recorder, attachment, meeting and bulk dialogs. Name the affected item or count, the loss and the destructive verb. Return focus to the initiating control on cancel or the next valid item after deletion. Expose Undo only for reversible operations such as automatic Knowledge links. | Extend attachment and bulk flow tests to cover cancel, failed save and successful removal. Check that the selected items alone are affected and that a failed mutation leaves recoverable audio. |
| **5 · Operation results** | Start with post-transcription and Knowledge fact extraction. Check the persistent post-transcription row and the extraction controls, progress and result in `MeetingKnowledgeView`. Use `operation.outcome.*` on surfaces that already expose those identifiers. | Cover success, no new facts, blocked extraction, partial batch results, cancellation, retry and reopening where supported. Confirm saved audio before showing a success message. After relaunch use the persisted state and failure code within the OF2.4 limits. |
| **6a / 6b · Downloads and bulk export** | Migrate one operation per PR to `OperationOutcome` and the operation registry following PR 5. Preserve download consent and the previous working preset on cancellation. For export, show prepared files, failed items and eligible retries separately from the share sheet's completion. | Test denied consent, offline operation, low storage and mixed batches on device. Retrying failed work must preserve completed items and avoid duplicate exports. |

PRs 4 and 5 can proceed independently after A. Fix confirmed accessibility blockers in the affected flow as soon as
they are reproducible. Keep changes to learned navigation in separate PRs so a failed experiment is easy to revert.

**PR 2 progress.** The simulator flow starts from an empty library, pauses and resumes in the mini bar, then
verifies the saved confirmation and playback of the only recording. Unit tests cover retry after granting
microphone access and opening Audio after a persisted capture needs recovery. Still to measure on hardware:
permission denial and return from Settings, keyboard and AX5 reachability, lock and interruption. Measure
finalization latency before deciding how to display progress while the synchronous stop completes.

**PR 4 progress.** Discard names the meeting, recording deletion uses the same number shown in Audio, and PDF
deletion names the document. Single and bulk meeting confirmations explain which content is erased. The app
sets accessibility focus on the source control when cancelling, and on a surviving row or action after an
in-place delete. The confirmation scrolls when its text and actions exceed the available height. If the delete
fails to save, the app rolls back the row changes and restores the staged files. If discarding an active
recording fails after capture stops, dismissing the error opens Audio for recovery. Local tests cover keeping
a recording, cancelling or confirming attachment and bulk deletion, preserving files after failed saves,
and reaching both confirmation buttons at AX5. Verify spoken focus and navigation after returning from
meeting detail with VoiceOver on a physical device.

**PR 5 progress.** The meeting's Knowledge tab shows published facts, an empty extraction result, a confirmed stop
or a problem with the applicable recovery action. The queue reports the final status and code of the submitted job.
The published count includes facts carried forward by a new extraction. A fact-by-fact comparison would be needed
to report what changed from the previous result. Backfill, reopening and on-device VoiceOver remain part of OF3.

**PR 6a progress.** Model downloads publish progress and a terminal result through `OperationOutcome`, and
record preparation, transfer, compilation and completion under one run ID when the downloader reports those
phases. Progress and Cancel are visible in Simple and Advanced transcription settings, Recording and the
Transcript tab. Declining consent starts no transfer. Cancelling a preset step or dismissing the screen during
its application restores the previous selections. A permission already granted and a model already installed
remain available. Simulator coverage exercises cancelling the second model of a preset after the first finishes.
Check airplane mode, insufficient space and VoiceOver on a physical device before marking 6a complete.

**PR 6b progress.** Bulk export reports file preparation separately from iOS sharing. The review lists the
files ready to share and the failed files. Retry keeps the ready files and writes only failed items from
the original selection and format. A combined export is one file, so it is retried as a unit. Cancelling
preparation removes the files made by that attempt. Closing iOS sharing returns to the review, and closing
the export keeps the library selection. The registry links preparation progress and its result to one run ID.
Local tests cover partial success, retry and cancellation. The simulator verifies that closing iOS sharing
keeps the prepared files available in the review.
Verify real low-storage conditions and large batches with VoiceOver on device.

#### C · Simplify frequent tasks and preserve customization (P1)

**PR 7 · Compare prototypes (U1, U2b).** Test the current bottom bar against a variant with predictable return
paths for Library, Knowledge, Ask and Documents. Compare first destination chosen and recovery of list context on phone
and iPad. Remeasure the shorter Knowledge settings screen before prototyping collapsed groups. Separately test access to
advanced transcription controls. Keep a variant
only if it addresses the observed friction and preserves access to advanced tasks. Record the decision for each
experiment. If a new HTML prototype helps explain the chosen behavior, [archive it](design/README.md#adding-a-revision).
Settle the shared spacing, radius, motion and card choices before migrating layouts.

**PR 7 progress.** The [Library return experiment](design/README.md#pr-7--library-return-experiment)
compares the current app with a native Debug variant. Both preserved the query and prior row in
the iPhone and iPad simulator runs. Knowledge scope was reachable without scrolling. Export and
deletion took one swipe, and the engine was visible after selecting Advanced. Carry the named
exit into the participant comparison and use those observations and the device accessibility
pass to decide PR 8.

| Suggested PR | Proposed change | Acceptance task |
| --- | --- | --- |
| **8 · Library and navigation** | Apply the approved destination behavior in `MeetingsListToolbar` and its presentation hosts. Distinguish an empty library from an empty search. Surface active filters, Clear Filters, sorting and Save as Smart Folder near the list. | Search, sort by duration, open a meeting and return to the same query, folder, selection and scroll position. Repeat with the iPad sidebar collapsed and expanded and the mini bar over a long list. |
| **9 · Meeting detail and sharing** | Keep the full meeting header. Move tab-specific actions near their content, give empty tabs a useful next action and make the scrubber adjustable. Verify speaker, timestamp and summary navigation. Show selected recordings, photos and PDFs before sharing where supported. | Jump from a transcript timestamp to audio, locate a summary section and share only the summary. Check the last control and audio-row hit regions at AX5. |
| **10 · Ask and Documents** | Keep source selection, composer and response status reachable with the keyboard open. Collapse technical steps behind readable labels. Distinguish preview, save and update on the artifact card. Explain provider requirements at the blocked action. | Identify authorized sources, open a citation, interrupt a reply, recover the draft and locate a saved document. Check that a saved conversation from before #653 reopens with the supported source selections and historical steps remain readable. |
| **11 · Knowledge reader** | Distinguish the meeting's facts from the library's selected sources. Lead with search and evidence, and test grouping timeline, comparison, communities and relations under Explore. On entity pages, label generated notes and the claims supporting them. Preserve readable facts during extraction. | From a meeting, open a claim and seek to its audio evidence. Run Update Knowledge and distinguish extracting, no new facts, blocked and failed states. Run `KnowledgeUpdateLayoutUITests` plus the library and timeline flows. |
| **12 · Settings and customization** | Remeasure `KnowledgeSettingsView` per U1.8 after the article section removal. Group the remaining extraction, scope and export controls where the review demonstrates friction. Keep consent and reset consequences visible. In Transcription, expose the active preset and Custom state, with engine and model under Advanced. | Find Knowledge scope and export without assistance. Change a transcription default, find the advanced engine, cancel a download and verify the previous working selection and cloud permissions. |

**PR 8 progress.** Filters and sort stay in the list options menu, whose icon fills and counts the rules
while a filter is on. A second row of buttons under the quick chips repeated that menu and was removed
after review. Clear all and Save as Smart Folder are in the Filters sheet, and the list confirms the save. While the search
field is active the system hides that menu, so sorting or filtering means leaving search. Search results
have a dedicated Clear Search action, and an empty library still offers the first recording.
Simulator tests on iPhone and iPad verified that returning from a meeting keeps the Inbox, query,
duration sort and prior row reachable. On iPad, Library reopens the collapsed sidebar during an
active search. At AX5, the simulator tests reached the list controls and opened the last row of a
long list while a recording was minimized. Verify VoiceOver on physical devices. The destination
choice remains part of the PR 7 participant comparison.

**PR 9 progress.** The detail keeps the full meeting header and scrolls it with the content at
accessibility text sizes. New Summary lives in the Summary tab,
Re-transcribe All in the meeting menu, and Add PDF and Import audio in Audio only. Empty Summary and Transcript lead to Audio.
Transcript timestamps load the recording and expose a route to its playback slider. Summary section
titles are accessibility headings. Sharing from the summary starts with that summary selected.
Available original recordings, photos and PDFs appear as explicit choices in the share sheet before
handoff to the system. Simulator tests exercised opening audio from a timestamp, adjusting playback
and reaching the last player control at AX5. When an AX5 confirmation needs more room, its message
scrolls while the actions stay visible. Verify summary heading navigation and player controls with
VoiceOver on device. The Add recording, Import audio and Add PDF rows respond across their whole
width; check by hand that both Files pickers open and that an import reports its errors.

**PR 10 progress.** Ask keeps Sources on its own row while typing and shows the response phase beside
Stop. Historical replies with only technical steps open through a Reply Activity disclosure. Artifact
cards offer Save or Update and let readers open the saved document. A
document search can be cleared from its empty state, and creation leads to provider setup when the
selected provider cannot create documents. iPhone and iPad simulator checks opened Sources while
typing, kept the draft, and reopened a legacy conversation with its selected source and steps. Both
also previewed and saved its artifact and opened the saved document.
The card itself now opens the preview and keeps only Save and a document menu (export, copy, undo).
A simulator walkthrough with a scripted model opened a cited timestamp at its
transcript passage, stopped a reply and found the draft and Retry after closing Ask. It found two errors, now
fixed: a stopped reply showed its question as two versions, and outside a meeting's Ask a timestamp chip closed
Ask and led nowhere (those chips are no longer shown). Still to check: draft recovery across a relaunch,
VoiceOver and a physical device.

**PR 11 progress.** The reader already opens with search and groups Timeline, Communities, Relations and
Review under Explore. A simulator walkthrough on iPhone found two errors on entity pages, now fixed: a claim
pointing at the page read as the entity acting on itself, and negated or disputed claims looked like plain
facts. A cited recording that cannot be opened now keeps the evidence on screen with the audio error. From
the meeting, a claim's timestamp played its recording, and a failed update kept the earlier facts readable.
An iPad simulator pass checked the reader, the generated notes label and the blocked and failed states. It
also showed that an update which extracts nothing retracts the earlier facts and then reads "No facts found"
above "No knowledge yet": decide whether that update should keep them, and word the screen as one message.
Still to check: VoiceOver and a physical device.

**PR 12 progress.** Simple mode names the profile being prepared above the profile cards and keeps the
download phase, percentage and Cancel visible there. The previously active profile stays selected
until all required models and settings are ready. Simulator tests used controlled downloads to verify
that cancelling either model restores the previous selections and shows the result in Simple.
A walkthrough found the Knowledge scope without scrolling and export one swipe down. A fresh install now
reads as the Basic preset, which is what it runs while the neural diarizer was never allowed, and the
library status row is left out while there is nothing to read. The iPad simulator pass showed Knowledge and
Transcription settings as expected, and the Library sidebar no longer offers a Done button with nothing to
close. Check with VoiceOver.

After PR 7, land each approved flow independently where possible. PR 11 uses the feedback behavior from PR 5,
and PR 12 relies on the cancellation tests in PR 6a. Apply U1.6 wording in all seven locales and U2–U4 checks
to each touched screen. Introduce the static checks above incrementally as the shared conventions settle.

#### D · Verify the release and finish refinements (P2)

**PR 13 · Efficiency and consistency.** Recheck saved filters, bulk selection and export preferences against the
measured paths. Remove redundant actions only when the remaining route is discoverable. Finish U2b component
consolidation, run the display settings matrix and refresh the store screenshots after the layouts settle.

**PR 13 display pass (2026-12-25).** The two Knowledge card styles are one. The display settings matrix (list,
transcript and Ask on an iPhone simulator) found transcript text running through the floating Ask bar under Increase
Contrast; the Ask bar, the composer and the recording mini bar are now opaque there. The mini bar was not captured,
Smart Invert did not show in captures and Reduce Motion needs a device. U2b still lacks the spacing and motion tokens
and the copy and delete feedback.

**PR 13 progress (2026-12-24).** Saved filters, bulk selection and both export paths were walked on an iPhone
simulator. Sharing one meeting hid the format below the fold, with the action bar over the list: it now opens at
full height with the same one-row format menu as the bulk export, at the top. Both exports remember the last format. The
"Smart folder saved" notice no longer touches the first day header, and saving a Smart Folder now applies its rules to
the list. Still open: U2b component consolidation, the display settings matrix and the store screenshots.

**PR 14 · Release evidence (U5, OF3).** Repeat the same tasks with 5–8 participants and report counts alongside
percentages. The proposed target is at least 80% unassisted completion per main task and one fewer tap or screen
on the detour chosen in A. Explain any extra step by its observed benefit. Verify that everyone completing the
capture and recovery scenarios can tell whether audio was saved and where to find it. Re-run the comparable
audits and [physical checklist](release-physical-checklist.md). Require a pass for each applicable P0 scenario
on its target devices and resolve all severity 3–4 findings in scope. Attach the before/after results and
per-family accessibility evidence to the release PR. Record remaining lower-severity issues here.

## Operation feedback and diagnostics (OF-track)

OF0 (outcome contract), OF1 (durable logs), OF2.1–OF2.6 and the Linux-testable part of OF3 shipped on 2026-12-13/14;
what stays true is in `CLAUDE.md` ("Operation log (OF1)", "Operation outcomes (OF0)", "Operation results per operation
(OF2)"). The rule for any new operation a person waits for is there too: it ends in an `OperationOutcome` and is
registered in `Tools/operation_registry.json`. Open items:

- **UI tests (OF3).** Cover durable Knowledge backfill through `operation.outcome.*`, including success, a partial
  result, failure with retry and resume after relaunch. Exercise single-meeting extraction through
  `knowledge.progress`, `knowledge.stop` and `knowledge.retry` with a controlled response. Retain coverage for
  the post-transcription result, failed transcription reasons and the compaction result dialog.
- **VoiceOver pass and physical checklist (OF2.7, OF3), need a device.** Announce each outcome once and label
  progress with step and fraction. Keep actionable results reachable with VoiceOver. Verify the backfill under
  backgrounding, relaunch, full disk and airplane mode, and check that exported logs explain each result.
- **Failure sentence after a relaunch (OF2.4).** Only the fixed failure code survives a restart (read back from the
  reliability store); the localized sentence and the recovery action stay in memory. Persisting them would need a
  field on `Recording`, so a SwiftData schema version.
- **Translation (OF2.5).** It keeps its one-line "Translating to…" row (one request, no stages to count) and no
  completion capsule.
- **Operations not on the contract (OF2.6).** Playback enhancement (progress, error and scope exist, no outcome
  banner), OCR page progress, auto-tag and semantic reindex. Move each onto `OperationOutcome` and
  the registry when it is next touched; do not rewrite one without a device to check it on.
- **"Elapsed when > 10 s"** in the shared status row, and "Open Health" plus the current meeting title during a
  backfill run (OF2.2).
- **Golden export file (OF1)** for the full `LogExport` layout (the operation-log part is pinned byte for byte).
- **Transcription coordinator run IDs.** Its events carry the recording's `subject` reference but keep their own run
  IDs; moving them onto `OperationScope` is open.

## Architecture boundaries (review of 2026-12-20)

The layer check now covers the layers below the UI (`lower-layer-dependency`, see `CLAUDE.md`, "Architecture"), with an
empty baseline. What the review found that a text check does not catch, in the order to take them:

- **Give `Infrastructure/` one role: utilities.** Measured 2026-12-20, it names Models/ types 876 times (the SwiftData
  schemas, the chat session store, `AppSettings`), Services/ types 65 times (recording recovery and trash) and held the
  UI tokens. Decided (owner, 2026-12-20): new layers rather than subfolders, one PR each, each with its checker
  direction, codecov component and coverage floor. Done: `DesignSystem/` (`Theme`, colour/icon accessibility names,
  `kurnAnimation`; only Views may name it) and `Persistence/` (the schemas, store boot/backup/salvage, the chat
  session store and its records, now up to V9; it names no Services/Providers type and Models/Providers never name it). Their floors are
  set (DesignSystem 81.9, Persistence 93.1, each the lower of the runs that measured it apart). `Settings/` is done too (`AppSettings`, `CredentialStore`, template sync; it sits above
  Services/Providers and below Application, so building `PipelineConfiguration` is a downward edge, and Models,
  Providers, Services and Persistence take values or closures instead of naming it; floor 91.8, measured twice). The
  meeting export (`MeetingExport`, `MeetingExportFormat`, `PDFExportRenderer`, `ExportLanguage`) is in
  `Services/Export/`; the temporary file it writes is the content-neutral `ExportTemporaryFile`, which stays in
  Infrastructure for the log, diagnostic and salvage exports, and salvage takes the meeting renderer as a closure.
  Recording recovery, trash, quarantine, the operation journal, `RecordingFileReferences`, `TranscriptionRecovery`
  and `CaptureReliability` are in `Services/Recovery/`; `RecordingProtection`'s legacy migration takes the quarantine
  as a closure. `LibraryEraser` is in Application/ (a use case; the best-effort removal both it and the backup manager use is
  `FileManager.removeIfPresent` in Infrastructure). `Infrastructure/` now names no Models/Services/Providers/Persistence/
  Settings type and the check says so: `ResourceScheduler` and `ModelDownloadConsent` are in Services/,
  `TranscriptionScheduler` in `Application/Background/`, `ModelSet` is split (enum in Models/, `isInstalled` in
  `Services/ModelDownload/`) and `DiagnosticsSubscriber` takes its consent check as a closure. `ViewModels/` is in feature subfolders (Chat, Knowledge, Recording, ModelDownload, Export, Meeting, Recovery); what was
  not screen state moved down (`ChatArtifactStore` to `Application/Agent/`, `DocumentExport` and `MeetingExportItem` to
  `Services/Export/`, `AIProviderKind.supportsAgentChat` to Providers/, which used it). The app-wide owners
  (`ChatConversationHost`, `RecordingSessionController`) stay: they own view models, which Application/ may not name.
  `extension-member-dependency` now also catches an extension member declared above and used below (as
  `supportsAgentChat` was), for member names declared once in the code base; its first finding moved the start-request
  notification names from AppIntents/ into the Live Activity contract file. `Services/` and `Views/` are in feature subfolders too (Services: Capture, Storage,
  RecordingControl, FluidAudio, ModelDownload, SherpaOnnx, Transcription, Generation, Search, Media, Security, Playback,
  Library, Notifications, beside the existing Pipeline, Enhancement, Embedding, Export, Recovery and Speech; Views: Chat, Knowledge,
  MeetingDetail, MeetingsList, Library, Recording, Security, Settings, Shared). `ResourceScheduler` and the Watch wire
  contract (`WatchSessionProtocol`, a file the watch target names by path) stay at the root of `Services/`.
- **The singletons that remain are parameters with `.shared` as the default** (`KeychainManager`,
  `ProviderCircuitBreaker`, `ModelContextWindowStore`, `ResourceScheduler`), and no app file passes the 600-line
  warning since the extractions of 2026-12-21. `RecordingLauncher` is no longer one: `AppComposition` builds one per
  store and starts it listening for Siri, Control Center and Watch requests; `RecordingCommandRouter` (a process-wide
  registry by design) only holds a weak reference to the current one.
- **`KurnProviders` holds the provider layer's pure logic** (`ContextBudget`, model-list decoding, `ModelPricing`,
  transcription and speech response decoding, the summary and buffered text request bodies, `Retry-After`), tested on
  Linux. Decided (owner, 2026-12-20): the vendor clients stay in the app, because they need URLSession delegate
  streaming, `os.Logger`, the Network framework and FoundationModels, none of which Linux Foundation has. The request
  builders take plain values (the token budget, whether JSON is required, and two booleans for what an
  OpenAI-compatible endpoint is) rather than `TextGenerationOptions` and `AIProvider`, which stay in the app; the
  multipart transcription upload and its fields and the speech-synthesis bodies moved too. What the clients still build
  is the agent request, which AgentHarness's wire formats already own.

## Follow-ups on shipped work

Gaps each shipped track recorded about itself. None blocks feature work; each is listed so it is not rediscovered.

### Decided, queued

Open items the owner decided are to be done, each with the step that carries it:

- **`secrets: inherit` in `swift.yml`'s `store-assets`** — pass the named secrets the reusable workflow reads instead,
  and drop the one documented exception in `Tools/check_workflow_security.py`.
- **Deferred findings from #478** — re-read its threads and either fix or close each with a reason.
- **`common-voice-pt` fixture environment** — fix the corpus fetch so the Portuguese pipeline evaluation can run
  unattended (still `enabled: false` and token-gated; #549 only fixed the public Hugging Face corpora on keyless runs).
- **On-device private-corpus measurement** — needs the owner's phone and recordings; nothing is built for it here and no
  real meeting content leaves the device.
- **Local anonymizer** (`Tools/evaluation/anonymize`, #520) — the owner runs it on real meetings, paraphrases and checks
  the result, and the local-only fixture runs through `KURN_ASK_EVAL_CORPUS`. Also retry "update" on the meeting that
  failed with `invalid_time_range` once the fix of #519 is installed.

### Cloud transcription models

- **OpenRouter** transcription (built in since 2026-12-24) has no measurement and the harness cannot run it: add it to
  `PipelineEvaluationMatrix.cloudProviderKeyVariables`, pass its key in `pipeline-eval.yml` and classify the secret in
  `Tools/check_workflow_security.py`. `openai/whisper-1` and one `gpt-4o-*` model are enough to show whether the route
  accepts the upload and returns word timings.
- **The evaluation workflow stays green when a corpus is missing.** On 2026-12-25 AMI's mirror answered 503 and a run
  scored LibriSpeech alone; fail it, or say so in the job summary. Pin the CAMOES revision too: its references changed.

### Topic-aware correction

- Measured on 2026-11-05 (`docs/pipeline-evaluation.md`), on Nemotron Unified: no measurable improvement over the
  corrector it replaced — English still +0.54pp worse than no correction, Portuguese −0.38pp. Nemotron reports no
  confidence, so every segment is sent. Next: for engines without confidence, send only segments the critic flagged, and
  re-run the same pair; optionally also reject corrections that delete more than a few words, since
  `CorrectionFaithfulness` only blocks additions.
- Measure the LLM's own run-to-run spread (two identical `correction: only` dispatches) before reading a sub-1pp
  difference between correctors.
- Aggregate substitution/insertion/deletion counts are not printed by the harness, only per item; print them so a
  regression's kind is measurable.
- `CorrectionFaithfulness` uses spelling closeness as its only proxy for "sounds like"; a homophone spelled very
  differently ("sequel" → "SQL") is accepted only through the grounded vocabulary. A per-language phonetic key would
  widen what it can verify.
- The critic sees a ≤ 8,000-character sample, not the whole meeting; a term that occurs only outside the sampled windows
  is found only by the batch that contains it.

### On-device LLM (`FoundationModelsProvider`)

- **Measure the on-device budgets.** `ContextBudget.onDevice` and `FoundationModelsProvider`'s output-token ceiling are
  conservative first-cut estimates against Apple's documented ~4096-token session window, commented as such in the code
  — not measured against real on-device runs the way the transcription pipeline is.
- **Exercise the untested paths.** `LLMTranscriptCorrector` can select the on-device provider through
  the generic factory path, but that has not been exercised or validated the way tagging, chat and summaries were.
- **Measure availability.** `SystemLanguageModel.default.availability` depends on Apple Intelligence hardware and the
  user's setting; how often a fresh install actually gets a usable on-device provider is unknown, and is what F7 should
  be decided against.

### KurnCore

- **`KurnCoreAccelerate`.** `SpeakerClusterRefiner`, `SpeakerIdentityMatcher` and `SpeechLevel` stayed in the app
  because they import `Accelerate`, which does not exist on Linux. If picked up, the plan is a second package target
  gated by `#if canImport(Accelerate)` in `Package.swift` so a Linux `swift test` never sees it — not a portable rewrite
  of the `vDSP` calls.
- **Pure presentation types still in `Views/`.** `MarkdownPresentation` (and any sibling) is excluded from coverage by
  living there; move it beside the type it presents, as `CLAUDE.md` asks of new code.

### Reliability

The H1–H10 hardening track is closed; its invariants and types are in `CLAUDE.md` ("Durability & recovery", "Capture
continuity"). What each track left open:

- **Release gate, recurring.** The physical-device matrix in `docs/release-physical-checklist.md` (Data Protection,
  interruptions, route changes, background expiry and capture continuity, low storage, thermal/memory, Watch, model
  compilation) — run per release, not a one-off task.
- **Model integrity.** Models installed before verification existed read `.unverified` until re-downloaded. Download
  resume data survives backgrounding but not a relaunch, and there is no automatic retry-with-backoff.
- **Operation state.** A full operation-state enum (queued / running / paused / deferred / retryScheduled /
  permanentFailure with reason codes and `nextAttemptAt`) was deferred — the bounded `automaticResumeAttempts` counter
  over `TranscriptionStatus` suffices until a concrete UI need appears (e.g. "retrying in 2 minutes").
- **Network.** A dedicated "waiting / rate-limited" UI; FluidAudio's mid-transfer network path changes are unobservable
  (the library exposes no session to preflight against); background cloud upload stays off while origin-lock cannot be
  guaranteed there.
- **Error UX.** Retry from the error dialog is wired only where a caller passes `onRetry`, and no `AppError` case maps to
  `recoverQuarantinedAudio` or `exportDiagnostics` yet; a short reference ID shared by an error dialog and the
  reliability-events list (needs widening `errorAlert`'s shared binding at ~19 call sites); optimistic-UI rollback;
  `persist()` and AI-title errors are not yet recording-scoped.
- **Untested by construction today.** End-to-end resume of a staged summary against a mocked `LLMProvider` (the
  `SummaryMapRunner` loop is tested in isolation); `TranscriptionService.transcribe` actually throwing
  `transcriptIntegrityFailed` (the gate is tested in isolation); the ActivityKit start/end race; Watch command timeouts,
  reconnect reconciliation and intent acceptance (no `WCSession` seam, `KurnWatchUITests` not in CI); Keychain migration
  on a locked device; `ModelStoreOpenFailureClassifier`'s `NSError` mappings against a real device failure.
- **Unmeasured constants.** `ResourceScheduler`'s weight table and the memory/thermal cooldowns are first-cut estimates,
  not measurements; so are `CaptureContinuityPolicy`'s restart delays (1, 3, 8, 20 s) and heartbeat intervals.
- **CI.** The fault-injection seams exist per component (`ClockProviding`, `FakeFileSystem`, `ModelDownloading`, …) but
  there is no single fault-matrix artifact.

### UI test stability and speed

The flow suites (`KurnUITests/Flows/`) are a required check, so a flake costs a re-run and a slow one costs every PR.
The mechanics already in place (identifiers instead of text, the seeded in-memory store, no sleeps, `tapUntilCovered`,
animations off, build once and test many, measured shards) are in `CLAUDE.md` ("Accessibility", "Verifying without a
local macOS/Xcode toolchain"). Open, in the order they pay off:

1. **Measure every new flow suite before trusting it.** Dispatch `reliability-hardening.yml` on the branch that adds
   it; 5/5 green attempts is the bar the existing suites met. A suite that later flakes is demoted with a
   `-skip-testing` line in `swift.yml` and fixed, never retried into green.
2. **Fewer launches per suite.** Each test relaunches the app (~10–15 s on a CI runner); checks that share a screen
   belong in one test, as `testMeetingDetailTabs` already does. Re-measure the shards when a suite is added:
   `MeetingKnowledgeUITests` alone was about 490 s of `main`.
3. **Replace the remaining text handles.** Menu-picker options, segmented segments ("Single file") and the selection
   title ("Selected: N") are still matched by their en string, because SwiftUI does not surface an identifier set on a
   picker option. A custom `Menu` of identified `Button`s, or an `accessibilityValue` on the title, would remove the last
   locale coupling.

Deliberately not used: `-retry-tests-on-failure`. It would turn a flaky test green on its second attempt and hide
exactly the signal the flake-rate lane exists to count.

### Test coverage

Every in-scope layer is above the 80% target and the floor ratchets (`Tools/coverage_floor.json`). Still below the
target at file level: `RecorderViewModel` (~74%) and the core of `TranscriptionCoordinator` (~76%). Changes to
`TranscriptionService` or `AudioRecorderService` seams should run the Thread Sanitizer lane
(`reliability-hardening.yml`) before merge.

## Deliberately out of scope

These are not bad features. They are bad fits, and the reasoning is recorded so
the question doesn't reopen without new information.

**R1 · CloudKit content sync.** Syncing transcripts across devices is the one
change here that contradicts the premise outright. CloudKit's private database
is encrypted in transit and at rest but is not end-to-end encrypted the way
`.completeUnlessOpen` is — those records can be served under legal process.
`CloudSettingsSync` is the correct precedent: iCloud key-value for non-secret
preferences, deliberately not the SwiftData container.

**R2 · A system-wide dictation keyboard.** Different product (I4). A meeting
recorder delivers value in a 90-minute file; a dictation keyboard delivers it in
a six-second insert. Building one would double the target count and the
cross-process IPC surface for something nobody installs this app to get.

**R3 · Chasing provider count.** The `AIProviderKind` shapes already reach
almost any vendor, because `openAICompatible` accepts a custom endpoint. Adding
seventeen named providers is a settings screen, not a capability.

**R4 · Bridging to CLI agents on a desktop.** Routing AI processing through a
coding agent running on the user's own machine is useless without that machine
powered on and serving HTTP. Anyone able to operate such a server is already
served by the custom OpenAI-compatible endpoint.

**R5 · Representing overlapping speech.** `SpeakerTurn` is flat and fusion
attributes an overlapped span to whoever held most of its duration. Modelling
concurrent speakers would mean a new turn shape, a fusion policy and UI/export
answers — and none of it would have content to show, because **no transcription
engine in this app produces separate text for simultaneous speech**. Revisit
only if an ASR approach producing independent hypotheses per overlapping
speaker becomes feasible; that question is upstream of anything here. It also
means a diarizer's overlap detection is never a reason to adopt it (see D4).

**R6 · Automatic diagnostic upload or a third-party analytics SDK,** and a
numeric reliability SLO before an instrumented baseline exists. Diagnostics
stay on device and leave only through an explicit share.

## Suggested sequence

1. **Engineering quality (Q-track), waves 1 and 2.** Before any new capability. Waves 3 and 4 follow, one pull request at
   a time, alongside the items below.
2. **Knowledge Engine, extraction first.** Reliability and measurement only until Q18 is answered. What is left
   (above) is a second vendor over the long meetings, the passes a smaller model still loses and the `known` run that
   decides the third linking step, then the device checklist.
3. **F2 · Meeting glossary.** Its WER effect is measurable, and the pure half is verifiable on Linux. It can run in
   parallel with the Knowledge work: they share no code.
4. **F4 · Calendar context.** Feeds F2 real names and supplies the candidate names cross-meeting voice matching lacks.
5. **F5 · Reminders.** Independent of the rest; slot it in as room appears.
6. **UI and operation feedback.** Follow the [UI review delivery sequence](#ui-review-delivery-sequence).
   Measure current tasks, protect capture and recovery, validate navigation and customization prototypes,
   then ship approved changes by flow and verify on hardware. Baseline work can start alongside earlier tracks.
7. **D4's decision.** The per-file measurement is recorded (`docs/pipeline-evaluation.md`, "D4 per file"); what is left
   is removing sherpa-onnx (Q10) and deciding Nemotron 3's place.
8. **Reassess F7–F10.** F7 after the on-device availability number exists.

The follow-ups above are picked up opportunistically, ahead of any feature that widens the surface they concern.
