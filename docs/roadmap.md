# Roadmap

The single list of **work that is still open**. Everything that has shipped is
documented where it lives permanently — `CLAUDE.md` and the guides it indexes (`docs/guide/`)
for architecture, invariants and conventions, the `README.md` for what the app does, and the
measurement histories in `docs/pipeline-evaluation.md` and
`docs/knowledge-evaluation.md` — and is deliberately not repeated here. When an
item below ships, move what is worth keeping into those files and delete the
item; do not open a separate plan document for a new track, add a section here
instead. Last reconciled against the code on 2027-01-02.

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

## Engineering quality (Q-track) — what is left

From the review of 2026-12-31. The code work is done; what is left waits for people, devices or an upgrade.

| Item | What is left | Waits for |
| --- | --- | --- |
| **Q11 · Schemas V5–V7** | No tag shipped with them as the current schema (v1.11.0 is V4, v2.0.0 is V8): about 2,000 frozen lines. Devices still run 1.11.0, and their upgrade goes through these stages. Once the last one is updated, and no test device holds a version in between, replace their stages with one V4 → V8 stage tested against a V4 store on disk | The owner says the last device is updated |
| **Q13 · Comments** | About 90 references to past work items ("H7 PR 14") say when, not why. Drop them when a file is touched | Opportunistic |
| **Q16 · Settings hub** | The hub went from 14 rows to 11 by reading the code, not from use. Check that people find tags (under Search & Tags) and audio recovery (under Support) | The Q18 sessions |
| **Q17 · Navigation** | Knowledge, Ask and Documents are all sheets with Done, decided without participants. Watch the way back, and read a long document on an iPad: the sheet is narrower than the pushed screen was | The Q18 sessions, an iPad |
| **Q18 · Focus** | No new Knowledge capability until 5–8 people have done record → transcribe → summarize → ask ("Sessions with people" below). Fixes and measurements continue | The owner runs the sessions |
| **Device checks** | Reinstalling the app forgets the saved API keys, and updating keeps them. The live preview models (Nemotron Unified and the two automatic ones) download and pass their digest check once: the evaluation workflow does not fetch them | A device |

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

**Open questions (none blocks work).** Retention of corrected transcript revisions and its storage cost; which remote provider, if any, a corporate policy authorizes (corporate-policy editing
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

The pure logic of `Kurn/Application/Knowledge` (about 28 of its 75 files: graph geometry, timeline, compare and community
presentation, the browser read types) names only Foundation and a few app types. Once those app types are inverted or moved
down, these files can join `Packages/KurnKnowledge`, so they compile and test on Linux and count in the package's coverage.
The first extraction (the engine's logic, now `Packages/KurnKnowledge`) is done.

## Product capabilities

### Adopt

Ordered by payoff, not by effort. None of them creates tension with the five
invariants.

#### F2 · Meeting glossary: decoding hints and shortcuts

|                |                                                                                  |
| -------------- | -------------------------------------------------------------------------------- |
| **Couples to** | `WhisperCppTranscriber` · `OpenAIProvider` · Apple Speech · the transcript view |
| **Invariant**  | I3, because the effect is measurable                                             |
| **Effort**     | Medium                                                                           |

The list and the replacement after transcription exist (`CLAUDE.md`, "Glossary"). They
fix only the misheard forms someone registered. Use them for a few weeks first, then
pick by what hurts:

- **Decoding hints, when one name comes out in many ways.** whisper.cpp accepts
  `initial_prompt` in `whisper_full_params`, cloud Whisper accepts `prompt`, Apple
  Speech exposes contextual strings, and Parakeet has no equivalent, which the screen
  must say. Run the public-dataset matrix before and after and compare WER: a hint can
  also make Whisper write terms nobody said. The terms would then reach the
  transcription provider, so the screen's disclosure changes too.
- **Shortcuts, when registering is the chore.** "Add to Glossary" on a word of the
  transcript, and the names typed for speakers offered as entries. `Speaker.voiceprintData`
  matches voices across meetings, so a name learned once can serve later ones.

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

Its limit: EventKit reads only the calendars of the iPhone's Calendar app. Meetings kept in an
organization's managed app (Outlook or Teams under Microsoft 365) are often not there, so it helps
people whose calendar is, and the screen must stay useful with no event to offer.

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

### D4 · Decide on Nemotron 3

Nemotron 3 (`.fluidAudio` + `.nemotron3`) recovers the one recording where Pyannote
collapses into too few speakers (VoxConverse `0000`; 0 s confused against 81 s; raw DER 1.39% against Pyannote's 10.61% over the four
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
| **U0b · Consistency and usability** | A cognitive walkthrough of the common tasks scored against Nielsen's ten heuristics (maintainer and Claude independently, then reconciled), a one-week dogfood on a device, and the task baseline (taps and screens per common task; "sort by duration" went from 2 taps to 3). The app has no analytics by design, so TestFlight feedback is the only outside signal; treat every change as a hypothesis small enough to revert |
| **Static policy** | The design tokens and components are enforced (`design-*` rules). Two rules are missing: a duplicate `systemImage` literal for two catalog concepts (the glyph catalog beyond `AppRootDestination` is not one place yet) and a destructive role with no confirmation |
| **U1 · Structure** | **U1.6, the words pass:** short sentences and `AppError` descriptions that say how to fix the problem, in all seven languages. **U1.8:** test whether people find Knowledge's scope, extraction, export and reset before changing their grouping |
| **U2 · Contrast and display settings** | A screenshot matrix for the system display settings over the screens that scroll under a toolbar, kept as `ui-review-previews`. The pass of 2026-12-25 covered the list, the transcript and Ask; the mini bar was not captured, Smart Invert does not show in captures and Reduce Motion needs a device. Exit: the `.contrast` audit clean on every audited screen in both appearances |
| **U2b · Visual system** | Haptics for copy and for a confirmed delete. A screenshot review of every main screen at default and AX3, dark and light, with no severity-3 or -4 finding. The icon and launch screen predate the review, and the store screenshots must be recaptured after the Settings and navigation changes |
| **U3 · Elastic layout to AX5** | The recorder takes every text size; its mini bar stops at AX2 by design. 10 `.font(.system(size:))`, 19 `lineLimit(1)` and 9 fixed `frame(height:)` remain in `Kurn/`. Re-measure at AX5, fix what the audit names, and check the 4 `.hitRegion` findings on the Audio tab's recording rows |
| **U4 · VoiceOver, Voice Control, motion** | **Structure:** the generated-note disclosure reads "Based on N claims" and should carry the paragraph's first words and say the text is generated; `accessibilityCustomContent` for list metadata and rotors for transcript speakers, timestamps and summary sections (none today). **Announcements and focus:** operation results, exports and Knowledge are announced; summary ready, copy done, validation errors and a recording the system interrupts are not, and focus does not land on an error or a first new result. **Voice Control:** `accessibilityInputLabels` on the record button, the toolbar controls and the chat menu (2 sites today), no two visible buttons named "More". **Motion:** a fade-only variant of the mini bar's morph and the sheet-to-bar handoff. Verify each pattern against Apple's published guidance before adopting it. Exit: every common task completes with VoiceOver and Screen Curtain on a device |
| **U5 · Device certification** | `fastlane/accessibility.json` declares VoiceOver, Larger Text, Reduced Motion and Differentiate Without Color on iPhone, iPad and Watch. Run the common-task list per family on physical devices and record one matrix row per family × label: a label stays declared only with evidence for that family. Move `AccessibilityBaselineUITests` into the required shards once its findings are fixed. Add `Tools/check_accessibility_evidence.py` to `static-policy`, so every `true` needs a dated passing row in `docs/release-physical-checklist.md`. Publish the accessibility page with its EAA-relevant limits, and re-evaluate the labels at every release that changes navigation, authentication, playback or the design tokens |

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

The changes of the December review are in the app, except remote recording. What is left is mostly evidence from people
and devices. Task scripts and the observation sheet are in the [UI/UX review plan](design/ui-ux-review-plan.md). A change
that alters navigation or layout stays a hypothesis until the sessions show the problem.

**Code still to write**

| Item | Change | Evidence to merge |
| --- | --- | --- |
| **3 · Remote recording** | Using the state labels of `RecorderCaptureStatus`, map confirmed phone state to `WatchRecorderView` and `RecordingLiveActivityWidget`. Distinguish pending commands from confirmed changes, and show uncertainty when the phone state is stale | On hardware: lock the phone, disconnect and reconnect the Watch, repeat a command and end the recorder; the timer, the saved audio and the stale wording are right |
| **11 · Knowledge update that finds nothing** | An update that extracts nothing retracts the earlier facts and then reads "No facts found" above "No knowledge yet". Decide whether it should keep them, and word the screen as one message | A meeting with facts, updated with a reply that holds none |

**Device checks, by flow**

| Flow | What a simulator could not show |
| --- | --- |
| **First recording** | A call during a capture; the real permission change, after which iOS may end the app and reopen it on the meetings list (then decide whether that launch offers the recording again); how long "Saving…" holds the screen after a long recording |
| **Discard and delete** | Spoken focus after cancelling and after an in-place delete, and on the way back from a meeting |
| **Model downloads, bulk export** | Airplane mode, a device short of space, large batches, and both with VoiceOver |
| **Library** | The list, search and sidebar with VoiceOver. Sorting and filtering mean leaving search first, because the system hides their menu there: watch whether that gets in the way |
| **Meeting detail** | Summary headings and the player controls with VoiceOver; both Files pickers open, and an import reports its errors |
| **Ask** | The live conversation against a real provider, the draft after a relaunch, and VoiceOver |
| **Knowledge and Settings** | VoiceOver, and audio played from a citation |

**Sessions with people (Q18).** First repeat the empty, seeded and long library checks on an iPad and a phone, with the
last row under the recording mini bar. Then run the plan's tasks with 5–8 new and returning participants, including people
who use assistive technology, on fictional meetings. Record unassisted completions, first action, taps, backtracks and time
per task. Rate each issue from 1 (cosmetic) through 2 (recoverable friction) and 3 (blocked with no obvious way forward) to
4 (loss, privacy risk or an inaccessible critical task), and pick one measured detour to shorten. Onboarding tours,
tooltips, gamification and in-app analytics stay out of scope.

**Release evidence.** Repeat the tasks after the changes. The proposed target is at least 80% unassisted completion per
main task and one tap or screen fewer on the chosen detour. Everyone who completes the capture and recovery scenarios can
tell whether the audio was saved and where it is. Run the [physical checklist](release-physical-checklist.md), resolve
every severity 3–4 finding in scope, and record the lower ones here.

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

1. **Sessions with people (Q18), and the device checks around them.** They decide whether Settings, navigation and the
   first recording work, and whether Knowledge grows again.
2. **Remote recording** (UI item 3), the last flow of the review still to be written.
3. **Knowledge Engine, extraction first.** Reliability and measurement only until Q18 is answered: a second vendor over
   the long meetings, the passes a smaller model still loses and the `known` run that decides the third linking step,
   then the device checklist.
4. **F2 · Glossary hints or shortcuts.** After a few weeks of use decide which one is needed.
5. **F4 · Calendar context**, then **F5 · Reminders.** Independent of the rest; slot them in as room appears.
6. **Accessibility (U3, U4), then U5's certification** before the next change to the declared labels.
7. **D4's decision.** The per-file measurement is recorded (`docs/pipeline-evaluation.md`, "D4 per file"); what is left
   is deciding Nemotron 3's place.
8. **Reassess F7–F10.** F7 after the on-device availability number exists.

The follow-ups above are picked up opportunistically, ahead of any feature that widens the surface they concern.
