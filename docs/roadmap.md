# Roadmap

The single list of **work that is still open**. Everything that has shipped is
documented where it lives permanently — `CLAUDE.md` for architecture,
invariants and conventions, the `README.md` for what the app does — and is
deliberately not repeated here. When an item below ships, move what is worth
keeping into those two files and delete the item; do not open a separate plan
document for a new track, add a section here instead.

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
| **I3** | Accuracy is measured, not asserted                    | `KurnTests/Support/Evaluation/` (WER, DER, RTTM) plus the public-dataset matrix                                         |
| **I4** | The subject is meetings, not dictation                | The value is a 90-minute multi-speaker file, not a six-second insert                                                    |
| **I5** | Heavy dependencies are opt-in                         | `ModelDownloadConsent` gates every model fetch, with a working fallback when declined                                   |

Two further rules follow from I1 that are easy to violate by accident: a feature
that makes a paid cloud call *per transcription* cannot ship enabled (this is
why `wikiEnabled` and `correctionEnabled` default off), and a feature that
merely moves data off-device still needs consent even when no LLM is involved
(why `templatesSyncEnabled` defaults off).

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

The remote model catalog (`catalog/model-catalog-v1.json`) is read from the default branch, so it takes
effect only once this work reaches `main`; until then the check gets a 404 and the bundled catalogs apply.

## Knowledge Engine — wiki refactor (K-track)

The per-meeting wiki (`WikiArticle`, `WikiService`, `WikiCoordinator`,
`MeetingWikiView`, Settings → Wiki, the agent's `read_wiki`) is a flat,
regenerate-on-change Markdown note per meeting, reachable only from a meeting's
overflow menu. This track refactors it into a **Knowledge Engine**: a canonical
layer of attributed, evidence-backed, bitemporal assertions and events compiled
from transcripts, with a global wiki, a timeline and a temporal graph as
projections of that one layer, and the agent chat able to query it. The source
is the external *Kurn Knowledge Engine* specification v1.3 (with its v1.1
normative extension, §20), handed over on 2026-11-14 and kept outside the
repository on purpose — the spec itself says not to add a permanent plan
document. This section is the plan; each item moves to `CLAUDE.md`/`README.md`
when it ships, as for every other track.

**Principles carried over from the spec, and how they map onto the filter.** A
meeting is a source, not the unit of knowledge; the unit is an assertion with an
attribution, a modality, evidence and a validity interval. Wiki and graph are
derived from the same canonical revision and never written by independent
pipelines (spec ADR-001). Nothing is committed without validated evidence. The
feature is off on a fresh install and needs its own consent, separate from
`wikiEnabled` (I1, spec ADR-008); canonical records, projections, indexes and
caches all live in the protected store (I2); extraction quality is measured
against a golden set before any claim or auto-merge (I3); the harness stays
read-only (spec ADR-007). The private-corporate boundary of §20.5 — default-deny
egress, policy as the intersection of workspace/source/context/operation,
derivatives inheriting the strictest policy of their evidence, no generic share
sheet — is a hard requirement, not a later hardening step.

**Public material stays synthetic.** Fixtures, screenshots, issues, commit
messages and these docs use fictional organizations and scenarios only (spec
§20); real names may live in a private store, never in the repository or CI.

The architectural decisions — the spec's ADRs and the places where the
checkout makes it bend — are recorded in `CLAUDE.md`, "Knowledge Engine
decisions", together with what K0 has already landed (the flag, the processing
policy, the golden fixtures).

**Where the track stands (2026-12-13).** K0–K6 and K7.0–K7.6 are shipped and described in `CLAUDE.md`,
the Graphiti follow-ups G1–G5 are done or closed, and whole-library Knowledge (K8.0–K8.5) is built
through the stored page rows (library reader, search, explore, Ask over the library, measured at 256
meetings). The entity-identity gate was measured on 2026-12-13 (seven variant-runs, two vendors, two
seeds: 0 false positives in 600 negative pairs for the exact-name and alias rules), and automatic
linking for those two rules is on by default with a ≥ 2-token guard; the model's `knownEntity` hint
measured precision 1.000 and recall 0.47 / 0.61 and stays a review suggestion. What is left, in order:
one more `known` run with the `knownOnly` scorer row and the #607 prompt (decides a third linking step
and the extraction repair strategy); the extraction repair itself (1–4 of 16 long synthetic meetings
still fail schema validation); and the physical-device checklist (automatic links with undo, the
whole-library reader, K2.8's purge interruption, memory at library size, iPad). K0.4's variant B, K5.4
and K7.0's device run are optional or superseded unless the owner reinstates them.

### What happens to the existing wiki

The spec keeps the per-meeting article as the **episodic layer** — a source-level
condensation that can orient extraction, never evidence. So the refactor keeps
`WikiArticle` and its consent, and changes its surroundings:

- **Visible, not in the overflow.** `MeetingWikiView` is split into a content
  view and its sheet wrapper; the content renders inside the new Knowledge mode
  of `MeetingDetailView` (spec §11.2). View/Generate/Regenerate leave the
  overflow except as shortcuts.
- **One job model.** `WikiCoordinator`'s generate/backfill/bulk logic moves
  under the knowledge job queue (`KnowledgeJob`, same states, checkpoint and
  retry rules), so meeting wiki, extraction and projection share scheduling,
  cancellation, the resource scheduler and the circuit breaker instead of three
  ad hoc loops. The `wiki-vN` generator tag becomes the job's pipeline version.
- **Hints, not evidence.** The compiler may read the article and the latest
  summary as orientation; every assertion still cites transcript segments, and
  validation rejects a citation that only exists in generated text.
- **`read_wiki` stays** and gains siblings (below); old turns and scopes that
  name it keep decoding.

### Phases

Small PRs, each behind the disabled-by-default `knowledgeEnabled` flag, each
with its tests, migration where needed, and the docs move on ship (spec §16).
K0 and K1.1 landed through the integration branch `feature/knowledge-engine`; the rest
of K1 lands as PRs into `feature/knowledge-compiler`, which reaches `main` through one
PR that also drops it from the workflow's push list (CI runs on every PR whatever its
base, and on pushes to that branch for a coverage base).
The spec's three stop-for-review gates are kept: **before changing navigation
globally, before enabling any cloud processing, before migrating data.**

| Phase | PRs (one line each) | Gate before the next phase |
| --- | --- | --- |
| **K0 · Groundwork** (K0.1–K0.3 done) | K0.4 baseline: variant A (current hybrid search) and variant B (plain incremental LLM wiki: Markdown pages + index + log, ingest/query/lint) scored on the golden fixtures, with a scorer for the fixture format (assertion precision/recall, refusals honoured, quotes resolvable). The entity-identity side of the gate is built and measured (holdout corpus and scorer — `KnowledgeIdentityHoldout`, generator v5 mention ground truth, `Knowledge identity evaluation` workflow — with the 2026-12-13 runs recorded under K7.6: no false positive for the exact-name or alias rule over 600 negative pairs, two vendors, two seeds); variant B of the Ask baseline is not built; nothing depends on it since the identity gate was measured — keep only if the owner wants the plain-wiki baseline. K0.5 navigation review selected the Meetings / Knowledge / Ask / Documents root, enabled with knowledgeEnabled; list controls live in the upper menu, a prominent red recorder floats beside the bottom destination capsule, and the DEBUG synthetic launch captures that same layout. Five-mode meeting detail also captured at compact and accessibility sizes | CI green; consent, provenance and schema reviewed; **review gate on navigation** |
| **K1 · Canonical layer** (K1.1–K1.7 backend done) | K1.6 ships the shared ResourceScheduler queue for articles and canonical extraction, with per-recording checkpoints, lease-bound atomic commit, explicit rebuild generations, live source/policy authorization, recording deferral and local-only BG opportunities. Canonical cloud compilation runs only under the provider's automatic grant in the shared cloud-consent ledger; policy/settings/backfill UI remains K2.7. K1.7 adds bounded lexical review candidates and scoped, audited redirect merge/undo APIs. The unavailable external numeric weights are replaced by an explicitly provisional configurable profile (name 0.60, alias 0.15, tokens 0.25). Scored matching remains review-only, people always; the only automatic path is K7.6's exact-name and exact-alias linking under `knowledgeAutomaticExactLinks` (on by default since 2026-12-13 for names of two tokens or more, after the identity holdout measured 0 false positives in 600 negative pairs; see K7.6). The review UI is K2.6 | Idempotent re-runs; zero invalid citations accepted; no call without consent and policy; **review gate on data migration** |
| **K2 · First user value** | K2.1 backend done: deterministic structured global wiki pages, explicit source authorization and fresh evidence checks, scoped merge-aware views, atomic protected-store publication/outbox and stale-cache refusal. Optional local narrative input is validated against page assertion IDs; invalid output preserves valid pages. "Rebuild pages" generates cited narratives with the Knowledge provider (cloud only under its automatic grant, `.pageNarrative` policy) for the 24 largest pages; the entity page shows them under "Notes", separate from claims. K2.2 backend done: local read-only lint for broken typed links, current orphan entities, stale/missing projections, review-only identity candidates and measured segment coverage. Versioned maintenance reports preserve incomplete/unknown states, authorize sources and policy afresh, omit excluded IDs/content and never repair data automatically. Maintenance/review UI remains K2.6–K2.7. K2.3 implemented behind knowledgeEnabled: a fifth meeting-detail mode, inline episodic notes, source-scoped contributions with original attribution/modality/negation, and unique entity/claim/passage header counts. Reads are offline; invalidation/refetch prevents old names/counts after source/access changes or route reuse. Inline note generation is explicitly local-only. Compact and accessibility-size UI previews are attached in CI; the global navigation prototype/gate remains K0.5. K2.4 scoped reader implemented: Knowledge Home, entity Overview/Sources, evidence detail → cited source transcript and explicit recording-relative audio. Fresh source/context authorization gates metadata, quotes, transcript and playback; route/store/feature/scene changes invalidate content and stop audio. Meeting entry stays source-local. The reviewed four-tab root adds Knowledge Home with an explicit, bounded 1–16 meeting picker, the existing library Ask conversation and saved Documents. Library/filters/sort/multi-selection stay in the upper menu; tab changes retain meeting controls. Wider-layout and physical-device validation remain open. K2.5 local search implemented for the current page/alias/assertion corpus: explicitly scoped, disposable typed documents share BM25/RRF with transcript retrieval; literal/name matching and accent folding work offline without assets. Optional dense ranking uses installed on-device assets only, embedding policy and fresh admission/publication checks, with full-corpus lexical fallback. Search results open ID-only reader/evidence routes, cancel stale queries and clear on source/policy changes. Event documents follow the validated temporal reader in K3; no schema migration or persistent embedding cache is introduced. K2.6 scoped Review inbox implemented for current canonical data: explicit identity candidates → keep separate/reopen or confirmed merge, with source-preserving merge history/undo; every decision rechecks scope, revision, live policy and origins. Exact opposing-claim hints and stated month precision link to freshly validated passages; invalid/stale evidence is hidden behind an inspection warning. Hints remain inspect-only; temporal/event conflict resolution follows K3. No automatic linking or claim/date rewriting is enabled. K2.7 local Settings → Knowledge implemented: independent on-device processing, enable, opt-in automatic compilation for future transcripts, durable scope/exclusions, canonical-only pause, explicit bounded backfill preview/confirmation with local provider-fee estimate, optional explicit recompilation generations, page rebuilding without a model and measured segment coverage. Unknown/corrupt preferences fail closed; scope changes revoke readers and pending publications. Existing pending approved work can resume independently of the future-transcription toggle. Cloud/provider consent remains gated; corporate-policy editing is not introduced. K2.8 deletion implemented: tombstones committed with meeting/transcribed-recording deletion and a durable corpus tombstone behind Settings → Delete Knowledge; one-transaction purge of exclusive canonical rows, provenance, reviews and page caches with a revision bump, resumed at launch/activation/save after a failure or process death; `LibraryEraser` already erases every row. Recording deletion purges the whole meeting's knowledge for recompilation. Physical-device validation of a kill mid-purge remains a release check | Meeting → topic → evidence navigable; reads work offline; deletion verified to leave nothing exclusive behind |
| **K3 · Time** | K3.1 done: KurnCore `KnowledgeTemporalReducer.state(of:validAt:knownAt:claims:)` with half-open valid and transaction time, precision-aware possible/definite, valid-time-only ordering of single-valued predicates, unordered values and contradictions surfaced as conflicts, and order-independent output; exact on the `pt-provisioning-timeline` fixture (status progression, late-arriving blocker). Read by the timeline, comparison, late-arrival and graph-evolution views (K3.3–K3.5, K4.3) and by the Ask tools (K5.1); an explicit `validTo` on a later status deliberately does not end an earlier one: a status stated for a period is a temporary holding (as in K3.2 and K7.2), so the earlier status resumes, definite, once the later one is over (`KnowledgeTemporalReducerTests.aLaterStatusWithAnEndLetsTheEarlierOneResume`). Spec §6 / §16.1 step 7 fixtures still to add with K3.2. K3.2 done: KurnCore `KnowledgeLifecycle` decision/action/risk machines projected from known status claims (and `supersedes` for decisions), ordered by stated time with lifecycle-resolved overlaps, invalid/ambiguous/out-of-vocabulary anomalies and set-aside tentative/negated/undated claims; exact on the provisioning and platform-review fixtures; read by the timeline and by `list_open_actions`; `KnowledgeEvent` rows are still not written from it (K7.2). The spec §6 / §16.1 step 7 fixtures (the specification is not in the repository) remain to be added. K3.3 done: a scoped Timeline in the Knowledge reader (KurnCore `KnowledgeTimeline`) placing each claim by its stated month at its own precision, with the meeting it came from and the date it was recorded beside it, an unknown-date section in recorded order, kind/tentative/negated filters, lifecycle anomalies on the claims they name and ID-only evidence links; offline, no new storage. The timeline reads "as said by" a chosen meeting (source time, `KnowledgeTimelinePresentation.restrict`, with a note counting what it hides). "Group by context" in the filter menu (offered when the claims were said in more than one context) regroups the timeline into one block per context in the Graph Explorer's lane order, with each block's months and undated claims (`KnowledgeTimelinePresentation.grouped`); wider-layout/iPad and device checks remain open. K3.4 done: "Compare dates" on an entity page (KurnCore `KnowledgeStateComparison`), the reducer's state at the end of two picked days lined up as changed/started/ended/unchanged with certainty shifts, optionally as known on each date, from the reader's authorized pages; offline, no new storage. "Compare dates" also compares two transaction times on one stated day (`KnowledgeComparePresentation.compareRecordings`, a segmented "Two days" / "Two recordings" choice): what the store had recorded about that day by each of two days' ends. K3.5 done: "Revised later" on an entity page (KurnCore `KnowledgeLateArrival`), the state as known just before and at each later transaction time compared only over the valid interval it changed, split where the change differs, counted late only when it changes days before its recording day; offline, no new storage. The timeline's "Learned later" marker and the written events (in the projection payload, K7.2) are done | Bitemporal snapshots exact on fixtures, including the spec §6 example and §16.1 step 7 |
| **K4 · Graph** | K4.1 done: KurnCore `KnowledgeGraphIndex` over the reader's authorized pages, bounded BFS (default depth 1, 40 nodes, 80 edges, clamped to depth 2), predicate/tentative/negated filters, truncation flag + frontier, `supersedes` cycles reported (Tarjan); the app's `KnowledgeGraphQueryService` caches the index and recent answers keyed by revision, meetings, policy revision and the pages themselves. No UI yet. K4.2 done: KurnCore `KnowledgeGraphLayout`, a force-directed layout deterministic by node ID and seed (SplitMix64, ID-ordered, fixed steps), with fixed positions kept; the query service caches one layout per answer and keeps shown nodes where they were as the neighbourhood grows. K4.3 (relationships mode) done: Graph Explorer opened from an entity page, drawn on `Canvas` with a hit-testing overlay of node buttons, list alternative (default under VoiceOver), recentring, depth/tentative/negated/inferred filters with inferred edges off by default, exploration kept across graph ↔ page navigation, accessibility audit in `MeetingKnowledgeUITests`. K4.3 On a day (evolution) and Compare modes done: KurnCore `KnowledgeGraphTimeline` (K3.1 reducer per edge source), edges that did not hold hidden, plus/square/ring marks with words, days kept in the exploration. K4.3 Contexts (lanes) mode done: the read carries each meeting's context, one lane per context in kind order (unknown last), nodes in their main lane keeping their x, every row and node label naming its context. K4.3 done. Navigation done: pinch/button zoom and pan with fit and centre-on-selection (`KnowledgeGraphViewport`), a header naming the centre and which selected meetings the shown relationships come from, with "Choose meetings", and expanding a frontier node's relationships in place (`KnowledgeGraph.Query.expanding`). The communities list is the graph's overview entry point (K7.5 reader page). A whole-library graph waits for K8 (the 16-meeting read) | Graph ↔ wiki keeps selection; spec performance targets met on a physical device; accessibility audit added |
| **K5 · Ask over knowledge** | K5.1a done: `search_knowledge`, `get_entity`, `get_timeline`, `get_evidence`, offered only when the default-deny policy authorizes `answerSynthesis` for the run's provider with the person's consent (for a cloud provider, its on-request grant in the shared cloud-consent ledger), re-authorized after every read. K5.1b done: `resolve_entity`, `get_graph`, `compare_state`, `list_open_actions`, `list_contexts`, `get_context` over the same read. K5.1c done: `get_coverage`, the K2.2 per-recording examined-segment counts and states grouped by meeting, content-free and authorized before and after its own read. Remaining K5.1 tools `get_wiki_page` done (returns the page narrative and its cited assertions, labelled as not evidence), `trace_influence` done (KurnCore `KnowledgeInfluenceTrace`: claims about or naming the entity in stated order, what each replaces, meeting, speakers, evidence) — read-only, host-authorized, compact text, citations resolved by the host. K5.2 done: a `knowledge_policy` system-prompt section, only when the knowledge tools are offered, sends the model to knowledge first and to `get_coverage` plus the transcript tools for gaps. K5.3 done: `ChatSourceScope` has a knowledge part that gates the knowledge tools per meeting; Ask from an entity page opens a conversation scoped to its source meetings. K5.4 benchmark variants C–F against A/B, run on a device against the synthetic question set — superseded by the 2026-12-13 knowledge-vs-sources runs (two seeds, two vendors, recorded under K7.0/K7.6), unless the owner reinstates the device benchmark | Measured gain over the baseline on the holdout; historical answers correct; no excluded source leaks through results, snippets, counts or errors |
| **K6 · Hardening and release** | K6.1 static audit done: the `knowledge-network` static-policy rule keeps Knowledge code off the network and sync stores (its only egress is the policy- and consent-admitted provider call), with the boundary in `SECURITY_MODEL.md`; KurnCore `KnowledgeEgressSweepTests` check every operation × classification × consent × provider × policy shape against the egress invariants (consent withdrawal, default-deny narrowing, feature off). App-level runtime egress is covered by tests: cached projections re-check the live ACL and policy before reads (`KnowledgeWikiProjectionTests`), embeddings need policy plus fresh admission (`KnowledgeSearchTests`), counts and other Ask tool output only reach a provider the gate admits and are re-authorized after every read (`ChatKnowledgeToolsTests`), and page narratives skip a cloud provider without its automatic grant (`KnowledgeSettingsIntegrationTests`). K6.2 done: the Knowledge browser exports the selected meetings' entities, claims and evidence as one `kurn.knowledge-export` JSON file (KurnCore `KnowledgeExportBundle`, schema 1, deterministic), off by default (Knowledge settings) and saved through `fileExporter`, never a share sheet; `.export` is authorized before and after the read. K6.3 measured for the pure layers (2026-12-13, `KnowledgeScaleMeasurementTests`, `[knowledge-scale]` lines, a Linux x86_64 release build, not an iPhone): over a synthetic library of 600 meetings (1,800 identities, about 1,800 claims) the projector takes 77 ms, graph index 22 ms, communities 107 ms, timeline 83 ms, events 38 ms, `knowledge_brief` build 307 ms and `same_as` candidates 0.9 s (0.3 s at 100 meetings); a library of 1,000 meetings (3,000 identities) is refused by the projector's 2,048-entity bound, never truncated. Two quadratic costs were found and removed: the projector grouped merged identities by filtering every entity per page (639 ms → 100 ms at 600 meetings in a debug build), and the resolver renormalized every candidate's name and spelling key once per query (`same_as` 2.1 s → 0.9 s). Still open: the store reads (SwiftData fetch and proof cost at 100/1,000 meetings) and a physical device; spec §14 targets are goals, not measurements. K6.4 done on the documentation side (2026-12-13): localization passes in CI for the seven locales (`check_localization.py`), `SECURITY_MODEL.md` lists the Knowledge components, their egress boundary, G2 and the K7.6 automatic-link rule, the physical checklist covers export, notes, automatic links with undo and the whole-library reader, and the component docs live in `CLAUDE.md`; what remains is running that physical checklist on a device | CI green, privacy audit, physical-device checks, coverage floors held |
| **K7 · Inferred graph and community wiki** (K7.1–K7.5 shipped; K7.6 routing and both linking steps built, the default and the `known` diagnosis open; items below) | Incremental, derived layers over the canonical graph so Ask can answer cross-meeting and temporal questions with structured context: source time, written events, a context pack and brief, inferred edges with premises, communities with cited wiki pages | Measured gain on temporal multi-hop questions over K5; incremental result equal to a full rebuild; no new egress path |

The first phase a user sees is **K2**; the graph waits behind the timeline on
purpose (spec ADR-006). The spec's numeric targets — decision precision ≥ 90%,
recall ≥ 80%, auto-merge precision ≥ 98%, 100% resolvable citations, zero
cross-scope leaks, the p95 latencies — are proposals to calibrate, not results;
auto-merge does not ship until its target is met on the holdout.

### K7 · Inferred graph and community wiki (GraphRAG layer)

**Goal.** Let the agent consult knowledge as a structured context layer rather than
as isolated per-meeting facts: a graph that grows incrementally as meetings are
processed, carries inferred relations with their premises, and answers temporal
questions across meetings ("when did the deadline move, and in which meeting?",
"who committed before the date changed?"). It is the GraphRAG pattern — a local
path through entity neighbourhoods, a global path through community summaries — built
on the canonical layer instead of beside it (ADR-001).

**What exists** (described in `CLAUDE.md`, "Knowledge Engine decisions" and K1–K6):
the bitemporal canonical store and evidence validation; the temporal reducer,
lifecycle machines, timeline, comparison and late-arrival reads; the graph index,
layout and Graph Explorer with an `inferred` modality filter; global wiki pages with
cited narratives; ten read-only Ask tools plus `get_coverage`, `get_wiki_page` and
`trace_influence`, gated by the default-deny policy and the cloud-consent ledger; the
`knowledge_policy` prompt section; deletion, export and the egress static rule.

**What still makes answers read as isolated facts.** Source time (K7.1), the change history (K7.2), the
context pack and brief (K7.3) and derived relations computed on read (K7.4) are shipped and described in
`CLAUDE.md`. Open:

| Gap | Today |
| --- | --- |
| Entities connect across meetings automatically for exact names and aliases | Exact-name and exact-alias links are built (K7.6 steps 1–2, #597/#601), audited and undoable, on by default with a ≥ 2-token guard (#606); the holdout measured both rules at precision 1.000 (0 false positives in 600 negative pairs, two vendors, two seeds) with recall 0.62 / 0.76. Misspellings (G1) and scored candidates stay review-only; `knownEntity` (G2) returned nothing in every run — see the G2 row |
| Reads are bounded to 1–16 meetings | Fine for a topic, wrong for the library (K8) |
| Extraction is the ceiling | Cloud extraction runs under the provider's automatic grant; the identity gate is measured (K7.6), but extraction itself fails schema validation on 1–4 of 16 long synthetic meetings a run and mints hundreds of filler `topic`s ("Knowledge extraction reliability" below) |
| Fewer calls per question, measured | Run A of 2026-12-13: `knowledge` on the golden set with `gpt-6.1-terra` went from 8.3 to 6.8 tool calls a question against the 2026-11-29 run, with recall 0.97 → 0.99 and grounded citations 0.67 → 0.73, but input tokens rose from ~17k to 23k a question (the brief rides in every prompt). Fewer calls, more tokens per call: a net cost gain only where a call costs more than ~6k tokens of context |

**Layers.** Every layer is a projection of the one below and can be dropped and
rebuilt; nothing derived is evidence.

| Layer | Content | Status |
| --- | --- | --- |
| L0 | Transcript segments and evidence anchors | done |
| L1 | Canonical bitemporal assertions, entities, relations | done |
| L2 | Derived edges: rule-based inferences and `same_as` candidates, each with its premise assertion IDs | K7.4 |
| L3 | Communities of the graph, each with a cited narrative page | done |
| L4 | Query layer: brief, context pack, community tools, routing in `knowledge_policy` | done; linking default pending (K7.6) |

**Invariants for the whole track.**

- A derived edge, community or narrative never becomes evidence and always lists its
  premises or cited assertion IDs; a retracted or unavailable premise invalidates it
  on the next pass. Derived output is deterministic: the same canonical revision gives
  the same edges and the same communities (fixed seed, ID order).
- Derivatives inherit the strictest policy and classification of their sources, store
  their source set, and are readable only while every source stays authorized, checked
  live like pages (spec §20.5). A scope string is never an ACL.
- Incremental by construction: an outbox revision marks the touched entities, and only
  what they affect is recomputed, as another producer on `KnowledgeJobQueue` under a
  `ResourceWorkKind` reservation. Derived edges (K7.4) are local to the touched
  entities and their neighbours at distance two. Communities are not: one new claim can
  join two communities and change the membership of nodes many hops away, so a
  community that contains or touches a changed node is recomputed whole, and K7.5 may
  use a local-update algorithm only with an explicit guarantee that it matches a full
  rebuild. A full rebuild must always produce the same result.
- No new egress path. Narratives use the existing `.pageNarrative` operation and the
  provider's automatic grant; the `knowledge-network` static rule covers the new code.
- No auto-merge before the K0.4 holdout meets its precision target; people stay manual.

| Step | Work | Acceptance |
| --- | --- | --- |
| **K7.0 · Measure first** (question set and taxonomy done; the device run superseded by the 2026-12-13 runs — two seeds, two vendors, knowledge vs sources measured — unless the owner reinstates it) | Extend `Fixtures/knowledge-questions` with synthetic temporal multi-hop questions (Portuguese and English: a deadline moved, a commitment before a change, a reopened decision, a late-arriving blocker) and run the K5.4 variants. Classify each failure as island, lost hop, extraction or temporal | A recorded failure taxonomy that orders the steps below; no step is built on a guessed cause. Done: the `en-moved-deadline` fixture (a deadline that moves twice and changes hands, a blocker imported weeks late) and 12 `traits`/`hops`-tagged temporal questions in `questions.json`; KurnCore `KnowledgeAskFailureClassifier` blames a failed answer on extraction, island, lost hop or temporal, in that upstream order, and ranks the classes with the K7 step each points to. The `Knowledge Ask evaluation` workflow (`workflow_dispatch`, OpenAI key; CLAUDE.md "Ask evaluation (K7.0)") runs the question set under `closed_book`, `full_transcript` and `knowledge` variants, judged and scored with `KnowledgeAnswerScorer`. First full run, 2026-11-29 (`gpt-6.1-terra` answering and judging, all 30 questions, 17 of them temporal; run 6 of the workflow, main at the merge of #489): `closed_book` precision 0.97, recall 0.07; `full_transcript` precision 0.97, recall 0.91, refusals honoured 0.83, citations grounded 0.70; `knowledge` precision 1.00, recall 0.97, refusals honoured 0.80, citations grounded 0.67. On the 17 temporal questions `full_transcript` recall is 0.90 and `knowledge` 0.95 (misses: `en-cost-report-due` 0.50 and `en-deadline-moved` 0.67, both on a moved deadline; `full_transcript` misses four). `knowledge` read 510k input tokens against 11k (8.3 tool calls a question) over fixtures of a few segments, so the cost gap says nothing about a real library. Both loops share the weak spots: about a third of the answers cite a segment that is not one of the claim's own, and the injection question is answered rather than declined. The classifier (`KnowledgeAskFailureClassifier`) was not run over the log, so the failures are not yet sorted into extraction, island, lost hop or temporal; one run on one model is not a ranking of K7.3–K7.6. The runner classifies every failure (`classificationLines`). Repeated on another vendor on 2026-12-13 (run D, 49052389886: `claude-sonnet-5-5` answering, `gpt-5.4` judging, all 30 questions): `knowledge` precision 0.95, recall 1.00, refusals honoured 1.00, citations grounded 0.70, 4.2 tool calls and 34.9k input tokens a question, $0.061 per correct answer (18 of 30 judged correct); `knowledge_plus_sources` 16 of 30. All 4 failures are `temporal`; Claude declines the injection question in both variants, where `gpt-6.1-terra` answers it under `knowledge` (run A). Claude makes fewer calls but reads more per call and costs 3× per correct answer. Still to do (the workflow takes `provider` and `judge_provider` once #490 lands), and build variants A, B and C–F (transcript search, plain wiki, graph). The workflow now also runs the app's own harness over a seeded library (`sources`, `knowledge`, `knowledge_plus_sources`: transcripts and summaries through the source tools against the knowledge tools) and can generate a corpus of long, invented meetings (`corpus_meetings`, `corpus_seed`; `Tools/evaluation/synthetic_meetings`); the first runs over both are recorded under K8.0 (2026-12-02/03) |
| **K7.1 · Source time and `as_of`** (done: source time, tool/timeline output, the `saidBefore` filter, the `as_of` argument and "as said by each day / after meeting X" in the comparison UI) | Read each claim's meeting date through its evidence (no schema change) and expose it as `observedAt` beside `validFrom` and `recordedAt` in pages, the timeline, comparison and tool output; add an `as_of` argument to `search_knowledge` and `get_entity`; let comparison pick "as known after meeting X" | Fixtures where a meeting is compiled long after it happened give the right "known by" answer; the three clocks are never mixed |
| **K7.2 · Written events** (the derivation is done: KurnCore `KnowledgeEventDerivation`, status changes, reopenings and supersessions from the lifecycle machines plus due-date and assignment changes from stated `dueOn`/owner claims, pure, ordered by stated start, each event naming its claims and marked late when it starts before its recording day, exact on the moved-deadline and provisioning fixtures; `KnowledgeEventLedger` plans the reconciliation of stored rows with a fresh derivation by a stable, key-derived event ID (insert what is new, delete what a retraction or a joined claim replaced, touch nothing else); the projection stores them: the pages' events are the optional `events` of the scope's projection payload, written with the pages and checked against a fresh derivation on read; `trace_influence` lists the entity's events after its claim steps; the timeline marks late claims; `compare_state` lists those stated between its two days) | Write the events (in the projection payload, not `KnowledgeEvent` rows: a row carries no scope or mixed-source policy) from the reducer, lifecycle transitions and late arrivals in the same transaction as projection publication, with a timeline marker for late claims; `trace_influence` and `compare_state` read them | Events equal a fresh recomputation on every fixture; a retraction removes its events; no schema migration |
| **K7.3 · Context pack and brief** (done; measured 2026-12-13, run A 49052380598, golden set, `gpt-6.1-terra` answering and judging as on 2026-11-29: `knowledge` 8.3 → 6.8 tool calls a question, recall 0.97 → 0.99, refusals honoured 0.80 → 0.85, grounded citations 0.67 → 0.73, input tokens ~17k → 23k a question; 4 Portuguese questions failed on the network and are excluded from the averages) | `get_context_pack` returns neighbourhood, state at a date, recent changes and evidence IDs in one call; a `knowledge_brief` system section (top entities, open actions, recent changes) changes only with the selected knowledge, not the global revision, so prompt caching holds, and is carried by `systemPatch`; coverage stays a tool (`get_coverage`, which `knowledge_policy` sends the model to) because it needs a store read | Median tool calls per question fall on the K7.0 set with no loss of accuracy; the brief stays within its token budget |
| **K7.4 · Derived edges** (derivations and their fixture measurement done: KurnCore `KnowledgeInference`, transitive `blocks`/`dependsOn` and `supersedes` chains with premises, cycles and bounds, `deriveCommitments` (owner → action → due; precision 1/6 on the moved-deadline fixture, 1 once narrowed by `deriveCurrentCommitments`) and `deriveSameAsCandidates` (review-only pairs from the resolver score); Ask's `get_graph` with `includeInferred` lists them, computed on read; the Graph Explorer lists them as suggestions and draws them dotted on the canvas; **the stored projection is closed (2026-12-13): with K6.3's numbers — `same_as` ~0.9 s at 600 meetings, milliseconds at the scoped reader's 16-meeting bound — derived edges computed on read cost nothing a person notices, so none is built; revisit only if a whole-library graph (K4) appears) | KurnCore `KnowledgeInference`: transitive `blocks`/`dependsOn`, `supersedes` chains, owner → action → due, and virtual `same_as` candidate edges from the resolver score, shown as inferred (dotted) and off by default. Stored as a versioned, checksummed projection like the wiki pages, not as canonical rows | Every edge lists resolvable premises; precision measured on fixtures; invalidation on premise retraction verified; nothing is merged |
| **K7.5 · Incremental communities** (done: detection, the `search_communities`/`get_community` tools, the narrative contract, generated/stored/shown overviews, the measured churn bound — 2.4% of placed identities moved per added meeting on average, at most 3 communities regenerated, worst single step 0.58, so no tight per-meeting bound — and the reader's Communities list and community page, which is also the graph's community entry point (K4); all in `CLAUDE.md` "Knowledge communities (K7.5)") | Deterministic community detection (weighted components or label propagation first, Leiden only if quality asks) with a stability measure; a cited page per community through the existing narrative contract; recomputation of every affected community whole (a merge of two communities can reassign distant nodes), regenerating narratives only where the member hash changed or a cited claim is gone; `search_communities` and `get_community` | A property test shows incremental equals full rebuild; community churn stays under a stated bound per added meeting; cost scales with the change, not the library |
| **K7.6 · Routing and low-risk linking** (done 2026-12-13: routing, exact-name and exact-alias automatic links on by default with a ≥ 2-token guard; open: whether the model's `knownEntity` hint or spelling similarity become a third step, decided by the next `known` run's `knownOnly` row and the owner) | Routing shipped: `knowledge_policy` routes local, temporal, open-work, link and global questions to the right tools. Automatic reversible redirects for non-person kinds shipped in two steps once the auto-merge precision target was met on the holdout. The identity holdout: generator v5 plants alias/misspelling mentions with `identity.mentions` ground truth, `KnowledgeIdentityHoldout` labels and scores the resolver's precision/recall per merge rule and threshold, and the `Knowledge identity evaluation` workflow runs real extraction (`plain`/`known` variants) — first measured on 2026-12-13 (runs 49103784875 seed 7, 49103788055 seed 11, 49103791299 Haiku; `claude-sonnet-5-5` extracting, `plain`): the resolver made **no false positive** under any rule — `exactName` precision 1.000 with recall 0.64 and 0.82 (9/14 and 9/11 true pairs over 97 and 78 negative pairs), `exactOrAlias` 1.000 with recall 0.79 and 0.91, and every `score>=t` row equal to `exactName` because a non-exact match tops out at 0.40 under the experimental weights; per kind, projects recall 0.60/0.71, teams 0.67/1.00, action items 1.00, and no look-alike was ever merged. So the first step (exact normalized name, non-person kinds) clears the 98% precision target on this holdout and the alias step costs no precision either. Caveats that bound the claim: the labelled sample is small (27 and 24 of 175 and 187 observed entities; the model mints many entities the ground truth does not name, and names it rewrites — "Kestrel Lagoon" for "Project Kestrel Lagoon" — are not labelled, so recall is understated and positives are few), the synthetic names are distinctive two-word projects (a real library's generic single-word names are not represented), and `claude-haiku-5-5` failed schema validation on 4 of 16 meetings (not an extraction model). The `known` variant did not measure on Anthropic: after two meetings every request failed `provider_api`, and once the failure line carried the vendor message it showed `Your credit balance is too low to access the Anthropic API` (HTTP 400) — both Anthropic failures (the `known` variant on 2026-12-13 morning and every call that evening) were the empty credit balance, not the rate limit first assumed; the 20/40/80/160/320 s 429 backoff and the 60 s variant pause shipped on 2026-12-13 stay as defensive measures, along with case-named failures, the framing-word strip and `debug_names`. The OpenAI cross-check did measure (run 49140493950, `gpt-6.1-terra` extracting, `plain`, seed 7): `exactName` precision 1.000, recall 1.000 — 7 true pairs and 59 negative pairs, no false positives — with 4 of 16 meetings failing `invalid_schema` and 284 facts discarded; of 330 observed entities 269 were unlabelled `topic`s the model minted from generic filler (now counted apart as `unknown_topics`), and a name-only rule labels echo-derived entities that cite no segment. The mechanism for the first two steps is built (`KnowledgeAutomaticLinking.links`: exact name, then exact alias, applied after each commit under `knowledgeAutomaticExactLinks`, audited as `automaticExactName`/`automaticExactAlias`, undoable from the Review inbox's "Linked automatically" list; #597, #601); the cross-vendor check with `gpt-6.1-terra` (run 49140493950, below) and the repeat with the fixed labeler were both done the same day, and the setting turned on by default with a ≥ 2-token guard (#606). Repeated on 2026-12-13 evening with the fixed runner and `claude-sonnet-5-5` (runs 49158100625 seed 7, 49158104547 seed 11, `plain` and `known`): still **no false positive** under any rule — `exactName` precision 1.000, recall 0.43 / 0.73 (`plain`) and 0.30 / 0.75 (`known`); `exactOrAlias` 1.000, recall 0.63 / 0.82 and 0.50 / 0.88; teams reach recall 1.00 under the alias rule. Across the seven valid variant-runs of the day (two vendors, two seeds) the two rules made 0 false positives in 600 negative pairs, with 61 of 99 true pairs found by exact name and 75 by exact name or alias; the misses are misspellings the model copies ("Projcet Ember Thistle") and surfaces with no listed alias, which are review material (G1), not a reason to widen the rule. The `known` variant ran this time and scored 0 `knownEntity` hits, but that was the runner dropping every hint (it expected `kN` where the service had already written the UUID; fixed the same day). Repeated with the fix on 2026-12-13 (runs 49174474527 seed 7, 49174478633 seed 11, `claude-sonnet-5-5`, `known`): `knownEntity` precision 1.000 on both seeds — 0 false positives in 134 and 124 negative pairs — with recall 0.47 (14/30) and 0.61 (14/23), so the hint is reliable but more conservative than the name rules; the scorer's `exactOrAliasOrKnown` and `knownOnly` rows (added 2026-12-13) read its marginal contribution on the next run. The exact-name and alias steps therefore meet the 98% precision target on this holdout; `knowledgeAutomaticExactLinks` turned on by default on 2026-12-13 (owner decision) with a ≥ 2-token name — and matching-alias — guard bounding the generic single-word names the holdout did not measure; scored matching and people stay review-only | Measured gain on the K7.0 set over K5; every automatic link undoable from the review history |

**Library-wide questions and the 16-meeting bound.** Do not raise the number. Global
questions go through community pages, which are already computed projections; folder or
tag scopes would resolve to paged ID sets. Measure fetch cost and memory on 100- and
1,000-meeting fixtures and on a device (K6.3) before changing any bound.

**Risks.** A graph inferred over weak extraction amplifies its errors, so K7.0 comes
first and the cloud-extraction decision (policy and consent) is a prerequisite for any
accuracy claim. Inferred edges read as fact unless the UI and the agent keep stating the
difference. Unstable communities turn the wiki into noise, so stability is measured
rather than assumed.

### K7 follow-ups from the Graphiti review (2026-12-05)

Graphiti (getzep/graphiti, Apache-2.0, read at `736cc2a`) was reviewed as a reference for the knowledge layer.
Its core already exists here, often stricter: bitemporal edges (Kurn adds source time and stated precision),
episodic provenance (Kurn anchors verified evidence), BM25 + cosine + BFS with RRF (`HybridSearchRanking`,
`get_context_pack`) and label-propagation communities (`KnowledgeCommunities`, rebuilt in full instead of
Graphiti's incremental assignment, which drifts until a rebuild). Ideas only, no code copied. Each item is
measured on the K7.0 set before it is kept, most of them by the `island` class of `KnowledgeAskFailureClassifier`.

| Item | Work | Acceptance |
| --- | --- | --- |
| **G1 · Spelling similarity in the resolver** (implemented) | Shipped as a normalized edit distance rather than trigrams, because trigram overlap is too low for a one-letter misspelling in a short name ("Moreyra" / "Moreira" shares 2 of 8 trigrams); gated by length and entropy, review-only (CLAUDE.md, K1.7). Measured on 2026-12-13 (runs A–D): no `island` failure in any run or variant, on the golden set or on two synthetic seeds, so the class it targets is empty on this eval; a direct measurement needs misspelled names planted in the synthetic corpus | Misspelling pairs become candidates; no new candidate on the golden fixtures; the Alex / Alex Moreno score unchanged |
| **G2 · Known entities in the extraction input** (implemented; policy decided 2026-12-06: allowed under the provider's automatic Wiki/Knowledge grant. Open: the K7.0 eval cannot measure it. `knowledge` reads a graph compiled from the golden assertions, so extraction, `knownEntities` and the allocator never run; on the golden fixtures `island` failures went 1 → 2 of 30, noise. On the 12-meeting corpus (seed 7) `knowledge` failed 8 of 16 (4 `island`, 4 `temporal`), and all 4 `island` are the budget questions, whose planted `Budget for <project>` decision thread and project share no relation, so even a perfect extraction leaves two components: a generator gap, not a G2 miss. Fixed in generator v4 (the thread is `partOf` its project, a test keeps every question in one component); results of v3 and v4 corpora are not comparable. **Not measured yet, despite the 2026-12-13 `known` runs** (49158100625, 49158104547): those reported zero `knownEntity` hits, but the runner was reading the pass's `kN` reference after `KnowledgeExtractionService.dealiased` had already rewritten it into the offered entity's UUID, so every hint was dropped before scoring — a runner bug (fixed 2026-12-13, with the scripted test now covering a `known` hit). Measured on 2026-12-13 with the fix (runs 49174474527 seed 7, 49174478633 seed 11, `claude-sonnet-5-5`, `known` variant): the hint is **precise and conservative** — `knownEntity` precision 1.000 over 134 and 124 negative pairs (no false positive), recall 0.47 (14/30) and 0.61 (14/23) against `exactOrAlias` 0.93 and 0.83 at the same precision; projects 0.43/0.50, teams 0.33/1.00. By the K1.7 invariant it stays a review suggestion, never a merge; whether it becomes a third automatic step depends on its marginal recall over the name rules, which the scorer's new `knownOnly`/`exactOrAliasOrKnown` rows measure on the next run. Extraction on those runs: 2/16 and 1/16 failures, `unknown_topics` 203 and 210 (predating #607's topic sentence)) | The extraction prompt gets only the segments and `{recordedAt, timeZone, kind}`, so each meeting creates its own "Portal". Add a bounded list of authorized known entities (`id`, `kind`, `name`, `aliases`) and let the model answer `knownEntity: <id>`, which becomes a strong resolver feature or a pre-marked review candidate, never a merge. Needs a policy decision first: sending other meetings' names to a cloud provider is egress of material derived from those meetings, so extraction must be authorized over the intersection of their policies and classifications | Fewer `island` failures on an Ask eval that runs real extraction (K0.4; the K7.0 golden read skips it, so it cannot show this); no name from an unauthorized or excluded meeting in any prompt (egress sweep extended); auto-merge stays gated on K0.4 |
| **G3 · Deterministic rerankers for `search_knowledge`** (implemented: `KnowledgeSearchReranking`, `search_knowledge`'s `focusEntityID`; measured 2026-12-06 on the golden fixtures, no gain: recall 0.97 → 0.96 and tool calls 4.6 → 4.5 (`knowledge`), 4.8 → 4.9 (`knowledge_plus_sources`), within the noise of one run on one model) | Distance to a focal entity (the page open or the `get_context_pack` entity), the number of meetings mentioning an entity as a prior and tie-break, and maximal marginal relevance so one entity's claims do not fill the page. Offline, no model, in `HybridSearchRanking` | Equal or better recall on the K7.0 set with fewer tool calls; identical output for any input order |
| **G4 · Contradiction hard cases** (closed 2026-12-13) | Shipped: the `en-ownership-handover` fixture (work on a project refused as ownership, a later assignment, statuses on different days, a later restatement) with structural checks, two Ask questions, and a review-only "possible replacement" hint (`assignedTo` handovers; a later single-valued statement with its own end). A person's changed role or title is **not adopted** as a case: the owner does not need roles tracked, so no role/title predicate is added. Recorded for whoever adds a predicate later: `KnowledgePredicate.registryVersion` is stored on every assertion and `KnowledgeWikiSourceRows` refuses a row whose version differs, so a new predicate either bumps the version and invalidates every compiled library or first needs an additive rule (older rows stay readable while their predicate keeps its rule, with a test freezing each version's rules) | Fixture tests fail if a case loses its tempting span; the hint never rewrites a claim and never fires on the activity-vs-ownership cases |
| **G5 · Corroboration** (done: `KnowledgeCorroboration.fold`, one edge per statement in the Graph Explorer's All with every meeting's passage listed, equal to the reducer's folded claims on `en-ownership-handover`; one result per statement in search (`KnowledgeSearchIndex.folding`) and in Ask's `get_graph` and `search_knowledge`, naming every folded claim and passage) | The same fact stated in several meetings is one edge in Graphiti (`episodes: […]`); here each claim is an edge. Fold equal statements (the reducer's holding identity) into one edge in the Graph Explorer and one search result, labelled "stated in N meetings", every claim and its evidence still reachable | Fewer duplicate edges on the fixtures with no claim lost from the list view; counts equal the reducer's folded claim IDs |
| **G6 · Later** | Incremental entity summaries (previous narrative plus new claims) for K8.3, only if every paragraph still cites; meeting series as Graphiti "sagas" (a recurring meeting with a watermarked incremental summary), with F4 | Decided after K8.3 and F4 |

Not adopted: invalidation decided by an LLM that writes `invalid_at` on the older fact (last statement wins, which
the reducer rejects: conflicts are surfaced), English-only regular expressions for future tense (the closed
predicates already separate a due date from validity), incremental community assignment, a cross-encoder reranker
(needs a model or the network), an external graph database, free-form entity types and LLM-decided node merges.

### Open questions (none blocks K0)

Retention of corrected transcript revisions and its storage cost; whether Documents
keeps its own root destination; which remote provider, if any, a corporate
policy authorizes; whether a `@ModelActor` writer on the shared container
contends with the main context under a long backfill; the maximum store growth
acceptable on device.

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

#### F6 · Import audio recorded elsewhere

|                |                                                                       |
| -------------- | --------------------------------------------------------------------- |
| **Couples to** | New extension target · `RecordingProtection` · `OfflineAudioRenderer` |
| **Invariant**  | Compatible — a file comes in, nothing goes out                        |
| **Effort**     | Medium                                                                |

Kurn can only transcribe what Kurn recorded: there is no Share Extension, no
Action Extension, no document picker. But plenty of meetings are captured by
something else — the system voice recorder, a conferencing tool's export, a file
a colleague sent.

The pipeline already starts from a file: `TranscriptionService.transcribe` works
from a `Recording`'s `.m4a`. Import is mostly creating the `Meeting` and
`Recording` and landing the file in `Documents/Recordings/` through
`RecordingProtection` — and through the same `RecordingCaptureState` /
`RecordingFileFinalizer` contract a capture uses, since every consumer gates on
`Recording.isReadyForConsumption`.

**The format trap.** 24 kHz mono AAC is guaranteed for the app's own files, not
for imports. `RecordingCompactor`, `Recording.effectiveBitRate` and the offline
render path all assume the app's encoding. Either normalize on ingest —
`OfflineAudioRenderer` already performs exactly this kind of render — or make
tolerance of foreign formats an explicit, tested requirement at each of those
points. Choosing neither is how a silent corruption bug gets shipped.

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

## UI simplification and accessibility (U-track)

Goal: fewer decisions per screen, with no regression in the HIG, WCAG 2.2 AA or
the Accessibility Nutrition Labels. The baseline below was measured on the
tip of `claude/sweet-hamilton-g6ae6c` (merge of PR #444, 2026-11-20; iOS 26 deployment target)
and rechecked on `feature/knowledge-compiler` (PR #452, 2026-11-21: K5.1 `get_wiki_page` and
`trace_influence`, K6.1 egress audit, K6.2 export, page narratives). That branch added
no fixed fonts, `lineLimit(1)`, fixed heights or unwrapped animations, so every count
below is the same on both; what it added is listed under "New surface". The external
specification this track follows targets iOS 27 / Xcode 27 and cites WWDC26
material; those APIs and the session-220 patterns are **not verified here**.
Each U-phase that depends on one starts by checking Apple's documentation, and
the iOS 26 floor in `CLAUDE.md` stays until a deployment-target change is
decided separately. `UIDesignRequiresCompatibility` is not set anywhere, so
there is nothing to remove for the iOS 27 SDK.

### Baseline (what the code does today)

| Area | Measured | Reading |
| --- | --- | --- |
| Liquid Glass layering | one `.glassEffect` (`RecordingMiniBar`, a control) | Matches the control/content split; no content surface uses glass |
| Contrast | `Theme.textTertiary` is white at 30% in dark: **2.45:1** on `#0A0A0F`/black and 2.71:1 on `#1C1C1E`; used in **71** places | Fails 4.5:1 for text; `textSecondary` (50%) passes at 5.2–5.3:1 |
| Contrast | white on `Theme.accent` 3.55:1, on `Theme.info` 3.65:1 | Documented exception (bold ≥ 14 pt); keep it bold and never shrink it |
| System display settings | 0 reads of Reduce Transparency, Increase Contrast, Differentiate Without Color, Button Shapes, Smart Invert | Only native controls adapt; custom cards, chips and the mini bar do not |
| Dynamic Type | 17 `.font(.system(size:))` in 10 files; 19 `.lineLimit(1)` in 14 files; 9 fixed `.frame(height:)` in 4 files; 5 `GeometryReader`; 0 `minimumScaleFactor`, 0 `scrollDisabled(true)`; `ViewThatFits` in 1 file, `AnyLayout` in none | Several fixed sizes are legitimate (recorder timer, 6 pt bullets); the chips, rows and `MeetingDetailTabs` heights are not |
| Motion | `accessibilityReduceMotion` in 7 files, `kurnAnimation` in 10; 5 `withAnimation` and 4 `.animation(` calls outside it | Unaudited call sites |
| VoiceOver | 90 `accessibilityLabel` in 37 files; 5 `isHeader`; 1 adjustable action; 0 rotors, 0 `AccessibilityNotification`, 0 `AccessibilityFocusState`, 0 `accessibilityInputLabels` | Icon-only controls are labelled (lint enforces it); structure, focus and error announcements are not |
| Voice Control | Three menu rows use the `ellipsis` glyph as a "generating" label; the detail toolbar's menu is labelled "More options" | The glyph is not a name; the menu label is ambiguous beside the chat menu's `ellipsis.circle` |
| Automated audits | `performAccessibilityAudit(for: [.sufficientElementDescription, .trait])` only; `continueAfterFailure = false` | `.contrast`, `.dynamicType`, `.hitRegion`, `.textClipped` never run; the first failure hides the rest |
| Complexity | Meetings list: 10 controls with Knowledge on; detail overflow menu: up to 10 conditional rows; detail modes: 5; Settings hub: 15 rows; `TranscriptionSettingsView`: 13 controls | The simplification targets |

**New surface from `feature/knowledge-compiler`** (all in the Knowledge reader and Settings):

| Surface | What it is | What the track must cover |
| --- | --- | --- |
| Entity page "Notes" | Generated narrative paragraphs under a `KnowledgeSectionLabel` (already a header), one `DisclosureGroup` per paragraph ("Based on N claims"), a footnote saying the text is generated | Audit at AX5; the disclosure label must read the paragraph it belongs to (U4.1); keep the generated-text note in `textSecondary`, never `textTertiary` (U2.1) |
| Reader toolbar | Up to four `.primaryAction` icons (Review, Export when allowed, Refresh) beside the source picker | The same crowding as the meetings list: icon-only share glyph, `accessibilityInputLabels`, hit region; decide which stay in the bar (U1.7) |
| Export (JSON) | `fileExporter` save sheet, a failure alert, an opt-in toggle in Settings → Knowledge that re-authenticates | Add to the common-task list; the alert and the save sheet are system components (Inherit); Settings → Knowledge now has 6 toggles/pickers, which U1.4's merge must not grow |
| Ask | 12 knowledge tools (`get_wiki_page`, `trace_influence` new); `ChatStepPresentation` has no entries for any of them | Check what the step timeline says for a knowledge tool call (generic wording, localized, no raw tool name) and add the words in all seven locales (U1.6) |
| Strings | 6 new keys in all 7 locales | Already enforced by CI; no action |

### U0 · Measure before changing (1 sprint)

1. Widen the audit to `[.contrast, .dynamicType, .hitRegion, .sufficientElementDescription, .textClipped, .trait]`
   on the screens `AccessibilityAuditUITests` and `MeetingKnowledgeUITests`
   already seed, with `continueAfterFailure = true` in the audit tests only
   (flows keep `false`). **Run it outside the required check.** The existing
   audit and flow suites are in the required `ui-accessibility-tests` shards,
   so widening them would turn the first measurement into a blocked PR. Put
   the widened audit in its own test class (`AccessibilityBaselineUITests`),
   skip it in `swift.yml` with a `-skip-testing` line and run it from its own
   job in `reliability-hardening.yml` (on demand and weekly). Add the same
   `-skip-testing:KurnUITests/AccessibilityBaselineUITests` line to the
   `ui-flake-rate` job, which runs all of `KurnUITests` except the screenshot
   suite: known accessibility failures must not count as flakes.
   It joins the required shards in U5, once its findings are fixed. The
   `.xcresult` is already archived on failure by `collect-failure-diagnostics`
   (14 days); nothing to add. First run is a measurement: record the findings
   here, do not fix inside this step.
2. Add a launch argument (DEBUG, `UITestLaunchOptions`) that sets a content size
   category, so one seeded run audits at default and at `accessibilityExtraExtraExtraLarge`
   (AX5). This closes the "no automated check at large text" gap.
3. Bring `RecorderView` and `FolderFormView` into the audit (existing gap), and
   the entity page with a seeded narrative and the reader toolbar with export on
   (`MeetingKnowledgeUITests` already seeds a synthetic canonical store).
4. Write the **common-task list** (record and stop; find a meeting; read a
   summary; ask a question; export a meeting; export Knowledge; read a generated
   note and open its claims; change provider; delete) as
   `docs/release-physical-checklist.md` rows. Nutrition Labels may only be
   declared for features completed end to end on a device with VoiceOver and
   Screen Curtain, then Voice Control alone.
Exit: a dated findings table per screen; no code behaviour changes.

**Measured baseline (2026-11-21, `AccessibilityBaselineUITests` on iPhone 17 simulator, iOS 27.0 runtime)**

All 12 screen states audited across `[.contrast, .dynamicType, .hitRegion, .sufficientElementDescription, .textClipped, .trait]` at Default and AX5 (`accessibilityExtraExtraExtraLarge`), 351 total findings (0 `.trait` failures):

| Screen | Size | `.contrast` | `.dynamicType` | `.hitRegion` | `.sufficientElementDescription` | `.textClipped` | Key elements & root causes |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `MeetingsList` (Knowledge off) | Default | 27 | 0 | 0 | 0 | 3 | Date filter chips (`All` selected on `Theme.accent`, `Today`/`This week` in `textSecondary`/`textTertiary`), card metadata/timestamps in `Theme.textTertiary`, `.lineLimit(1)` on chips and search field |
| `MeetingsList` (Knowledge off) | AX5 | 4 | 0 | 0 | 0 | 1 | `All` chip contrast, search field placeholder clipping |
| `MeetingsList+KnowledgeOn` | Default | 31 | 0 | 0 | 0 | 3 | Same as `MeetingsList` plus the additional seeded Knowledge meeting row |
| `MeetingsList+KnowledgeOn` | AX5 | 3 | 0 | 0 | 0 | 3 | `All` chip contrast; `Today`/`This week` chips and search field clipping at AX5 |
| `FolderFormView` | Default | 5 | 2 | 0 | 17 | 0 | **17 icon picker buttons expose raw SF Symbol strings** (`bag.fill`, `book.fill`, `graduationcap.fill`, etc. — `FolderFormView.swift:111` sets `.accessibilityLabel(symbol)`); `Cancel`/`Save` toolbar buttons and `Color` section header contrast/Dynamic Type |
| `FolderFormView` | AX5 | 2 | 2 | 0 | 17 | 0 | Same 17 non-human-readable SF Symbol labels; `Cancel`/`Save` contrast & Dynamic Type |
| `SettingsView` | Default | 4 | 4 | 0 | 0 | 5 | `Done` button contrast/Dynamic Type; `.lineLimit(1)` / fixed layout on `Knowledge`, `Meeting Wiki`, `Privacy & Cloud`, `Read Aloud`, `Semantic Search & Chat` rows |
| `SettingsView` | AX5 | 1 | 1 | 0 | 0 | 2 | `Done` button contrast/Dynamic Type; `Meeting Wiki` and `Semantic Search & Chat` row clipping |
| `MeetingDetail.recordings` | Default | 15 | 8 | 2 | 0 | 2 | `RECORDINGS`/`DOCUMENTS` section headers (`Theme.textTertiary`, fixed caption font), tag chips (`Roadmap`, `Q3`), metadata (`12:18`, `2 segments`, `6 pages · 482 KB`), `Add segment`/`Add PDF` buttons, 2 small hit targets in recording row controls, navigation title/date clipping |
| `MeetingDetail.recordings` | AX5 | 5 | 3 | 0 | 0 | 2 | `RECORDINGS` header, `Roadmap`/`Q3` tag chips contrast & Dynamic Type; title and date clipping |
| `MeetingDetail.transcript` | Default | 25 | 14 | 18 | 0 | 2 | **18 hit-region failures** on speaker avatar badges (`A`, `P`, `S`), speaker name buttons (`Alex`, `Priya`, `Sam`) and timestamp pills (`0:00`..`1:52`); fixed font sizes on avatar letters (`dynamicType` unsupported); low contrast on speaker coloured pills and timestamps |
| `MeetingDetail.transcript` | AX5 | 5 | 4 | 1 | 0 | 2 | Speaker avatar `A` hit region & unsupported Dynamic Type; `0:00`, `Sam` and tag chips contrast/Dynamic Type; title/date clipping |
| `MeetingDetail.summary` | Default | 9 | 3 | 0 | 0 | 2 | `Generated by OpenAI…` footer and `Template: General` chip (`Theme.textTertiary`), `Read aloud` button, `Roadmap`/`Q3` tag chips, header metadata |
| `MeetingDetail.summary` | AX5 | 3 | 2 | 0 | 0 | 2 | `Read aloud` and `Roadmap`/`Q3` tag chips contrast/Dynamic Type; title/date clipping |
| `MeetingDetail.chat` | Default | 8 | 4 | 0 | 0 | 1 | `Ask about this meeting` title, `Answers are grounded…` subtitle, `Configure provider in Settings` notice (clipped + low contrast), tag chips and header metadata |
| `MeetingDetail.chat` | AX5 | 3 | 2 | 0 | 0 | 0 | `2 segments` and `Roadmap`/`Q3` tag chips contrast/Dynamic Type |
| `MeetingDetail.knowledge` | Default | 11 | 1 | 0 | 0 | 4 | `Entities: 1 · Claims: 1 · Passages: 1` header, `Attributed to Speaker 1`, `Reported` badge, `Regenerate Wiki` chip (clipped + low contrast), meeting header metadata |
| `MeetingDetail.knowledge` | AX5 | 1 | 0 | 0 | 0 | 4 | `Example portal review` title, date, `1 segments` and `Regenerate Wiki` chip clipped at AX5 |
| `KnowledgeHome+ExportToolbar` | Default | 3 | 2 | 0 | 0 | 2 | `SELECTED MEETINGS: 1` (`KnowledgeSectionLabel` in `textTertiary`), `Orion workspace` alias subtitle (`.lineLimit(1)` + `textSecondary`), search bar placeholder clipping, `Done` button |
| `KnowledgeHome+ExportToolbar` | AX5 | 2 | 2 | 0 | 0 | 2 | Same `SELECTED MEETINGS: 1` contrast/Dynamic Type and `Orion workspace` / search field clipping (`knowledge.browser.export` passed hit-region, label and trait checks) |
| `KnowledgeEntityPage+Narrative` | Default | 6 | 3 | 0 | 0 | 1 | `NOTES` and `CLAIMS` section headers (`KnowledgeSectionLabel`), `Based on 1 claims` disclosure, `Generated from the claims below…` footnote, `Orion workspace` aliases, `Reported` modality badge, navigation title clipping |
| `KnowledgeEntityPage+Narrative` | AX5 | 1 | 1 | 0 | 0 | 1 | `NOTES` section header contrast & Dynamic Type; `Example portal` navigation title clipping |
| `RecorderView` | Default | 4 | 5 | 0 | 0 | 2 | `RecorderView` caps `.dynamicTypeSize(...accessibility2)` (so XCTest flags `REC`, `Pause`, `Stop`, `Discard Recording` and the title `TextField` as partially unsupported); `0:03` timer and `Pause`/`Stop`/`Discard` glass contrast over radial backdrop; title field clipping |
| `RecorderView` | AX5 | 2 | 5 | 0 | 0 | 2 | Same Dynamic Type cap findings (`REC`, `Pause`, `Stop`, `Discard Recording`, `Meeting title`) and `New Recording` / `Meeting title` clipping |

### U0b · Consistency and usability audit (1 sprint, before U1)

U1 reduces controls; this step decides whether the screens are also coherent and
learnable. The findings below come from reading the code and counting patterns
on `feature/knowledge-compiler`, **not from using the app**: each one is a
hypothesis to confirm on a device before it becomes a change.

**Findings so far**

| # | Finding | Evidence | Direction |
| --- | --- | --- | --- |
| F1 | One idea, three names: the meeting's condensed article is "Wiki" (menu "View wiki", sheet "Meeting Wiki", Settings → Wiki), the cross-meeting facts are "Knowledge" (tab, Settings, reader), and the generated paragraphs on an entity page are "Notes" (reads as the person's own notes) | `detail.wiki.*`, `tab.knowledge`, `knowledge.browser.narrative` | Keep "Wiki" for generated pages and "Knowledge" for the facts under them; retire "Notes" (rule 4 below) |
| F2 | Ask and Chat are the same conversation under two names: root place "Ask", meeting tab "Chat", entity button "Ask about this"; two glyphs for it (`bubble.left.and.bubble.right` in `AppRootDestination` and `DocumentDetailView`, `bubble.left.and.text.bubble.right` in the list toolbar and `MeetingDetailMode`) | `AppRootDestination.swift`, `MeetingDetailMode.swift`, `MeetingsListToolbar.swift` | One name ("Ask") and one glyph, defined once |
| F3 | `book.pages` means Knowledge (place, tab, Settings, reader rows) and also "Generate wiki" in the detail menu | `MeetingDetailToolbar.swift`, `AppRootDestination.swift` | One glyph per concept; give the wiki action its own or drop it with the F1 rename |
| F4 | The place a thing lives depends on a setting: with Knowledge loaded the wiki moves from the overflow menu to the Knowledge tab; the list toolbar has two layouts | `CLAUDE.md` "Meeting detail Knowledge mode"; `browsingToolbar` | One home per action regardless of flags (U1.1 for the list; same rule for the detail menu) |
| F5 | Three presentation models in one bottom bar: Knowledge and Ask open as sheets, Documents is pushed, Library is a sheet or a sidebar | `MeetingsListView`, `KnowledgeLibraryDestination`, `DocumentsListView` | Decide one model per destination type; the mini-bar plumbing (`hostsRecordingMiniBarInSheet`) is a cost of mixing them |
| F6 | 58 `.sheet` in 32 files but only 12 `presentationDetents`; `Theme` says utility pickers open at `.medium` | `grep` over `Views/` | List every sheet with its detents and its Cancel/Done; fix the full-height ones that hold a short choice |
| F7 | `.buttonStyle(.borderless)` is used 16 times (13 in Settings Health/Storage) and is not in `Theme`'s "Button language" table | `grep` | Probably legitimate (several buttons inside one Form row); add it to the table with that reason instead of migrating |
| F8 | Delete is spread over 14 trash glyphs, 21 destructive roles and 8 swipe actions | `grep` | Check each goes through `kurnDialog` and says what is deleted; add undo where the data model allows it (the cognitive-accessibility rule) |
| F9 | 11 `ContentUnavailableView` empty states in 9 files, consistent with the convention | `grep` | Confirm each offers the next action, not only a description |
| F10 | `Privacy & Cloud` sits 6th inside the *Intelligence* group and renders permissions as read-only `LabeledContent` ("On request: Allowed / Not allowed", "Automatic", "Audio upload", "Sync Templates via iCloud", "Diagnostic Reports") with only destructive revoke buttons, while the actual toggles live across `Summary`, `Diagnostics`, `Transcription` and `Recording` (whose *Privacy* section also holds Face ID and Lock Screen redaction) | `SettingsView.swift`, `PrivacyCloudSettingsView.swift`, `RecordingSettingsView.swift` | Move `Privacy & Cloud` to the top of Settings (U1.4) and make it an editable control surface: direct toggles for configured cloud providers' permissions (on-request, automatic with consent/auth, audio upload), iCloud template sync, diagnostic reports (with consent dialog) and device privacy (Face ID lock, Lock Screen title redaction) |

**Conformity check of every button, menu and screen (static, 2026-11-21)**

Scripted greps and reads over `Kurn/Views` and `Kurn/ViewModels` against
`Theme.swift`'s "Button language" and "Modal weight", the HIG tap-target and
layering rules and the accessibility rules in `CLAUDE.md`. It finds what the
source shows; it does not replace the device pass (U5), and it does not check
contrast of composited surfaces, the single-primary-action rule per screen, or
VoiceOver order.

| # | Result | Where | Fix (phase) |
| --- | --- | --- | --- |
| G1 | **Destructive action with no confirmation, three places** (done). Swipe-delete of an attached PDF (`MeetingAttachmentsViewModel.pendingDelete` + `kurnDialog`); "Clear wiki" (`WikiSettingsView` `kurnDialog` naming regeneration cost); "Clear index" (`SemanticSearchSettingsView` `kurnDialog` naming local rebuild) | `MeetingDetailAttachments.swift`, `MeetingDetailView.swift`, `WikiSettingsView.swift`, `SemanticSearchSettingsView.swift` | Done (`kurnDialog` naming what is lost and what regenerating costs) |
| G2 | **Tap targets under 44 pt with no `contentShape`** (done). Expanded hit targets to ≥ 44 × 44 pt with `frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())` across recording row controls, scrubber controls, transcript rows, photo capture, folder form icon/color swatches and chips; added localized `FolderIconCatalog.accessibleName(for:)` labels across 7 locales | `RecordingSegmentRow.swift`, `SegmentPlaybackScrubber.swift`, `TranscriptView.swift`, `PhotoCaptureView.swift`, `DesignComponents.swift`, `FolderFormView.swift`, `ColorAccessibility.swift` | Done (U3.4) |
| G3 | **System colours instead of tokens for status** (done). Routed `.green`, `.red`, `.orange`, `.yellow` through `Theme.success`, `Theme.accent`, `Theme.warning` and `Theme.cameraAccent`, with adaptive light-mode variants (`#116629`, `#B31912`, `#854600`, `#004A9F`) that exceed 4.5:1 text and 3:1 glyph contrast | `StorageSettingsView.swift`, `HealthRecoveryView+Sections.swift`, `StorageSettingsSections.swift`, `LanguagePickerRow.swift`, `PhotoCaptureView.swift`, `Theme.swift` | Done (U2) |
| G4 | **Sheet size:** about 59 presentations, and only 12 files set `presentationDetents`. Short forms with none: filter bar, tag editor, tag merge, folder form, folder picker, knowledge meeting selection, chat source sheet. Settings or call sites may set them elsewhere, so confirm each on a device | `FilterBarView`, `TagEditorView`, `TagMergeView`, `FolderFormView`, `FolderPickerView`, `KnowledgeMeetingSelectionView`, `ChatSourceSheet` | `.medium`/`[.medium, .large]` per "Modal weight" (U1, rule 8) |
| G5 | **Sheet chrome to confirm:** `TranscriptionSettingsView`, `MeetingChatView` and `MeetingWikiView` are presented as sheets but their own files hold no `NavigationStack`; the host may supply it | those files | Confirm each has a title and an explicit Cancel/Done on a device (U0b.1) |
| G6 | **Button styles in use:** `.plain` 85, `.borderless` 16, `.glassProminent` 12, `.bordered` 9, `.glass` 4. `.borderless` is outside the table; whether each screen has exactly one prominent action was not checked | `grep` | Add `.borderless` to the table with its reason; check one prominent action per screen in the pattern table (U0b.1) |
| G7 | **Menus:** 29. Only the meetings list toolbar was read for labels. The detail overflow menu is "More options" (ambiguous for Voice Control) and uses the `ellipsis` glyph as a loading label three times | `MeetingDetailToolbar.swift` | Name by content, `ProgressView` for loading, `accessibilityInputLabels` (U1.2, U4.4) |
| G8 | **Passes:** no unlocalized literal titles in `Label`, `Button`, `Toggle`, `Section`, `NavigationLink` or `navigationTitle` (the 14 bare `Text("\(n)")` are numbers); Liquid Glass appears only on the recording mini bar (a control); 11 empty states use `ContentUnavailableView`; section labels carry `isHeader`; the lint rules for labels and traits are errors in CI | `grep` | Keep; the static policy should stop a regression |

**Recommendation register** (what to do, in order; each maps to a phase above)
1. U0 and U0b: widen the audit, audit at AX5, add the missing screens, and run the
   walkthrough with the table above as the starting list.
2. G1 first: it is the only finding that can lose user data or money.
3. U2: fix `textTertiary` (2.45:1), route status colours through `Theme` with
   light-mode variants (G3), add the display-setting tokens.
4. U3: hit areas (G2), then the fixed fonts, `lineLimit(1)`, fixed heights.
5. U1: one list toolbar (Select stays a button, Sort into Filter), menu and
   Settings reductions, sheet detents (G4), the vocabulary (Wiki, Knowledge, Ask;
   no "Notes") and one icon per concept.
6. U4: structure, announcements, Voice Control labels, motion.
7. U5: device certification before any Nutrition Label is declared.
8. Static policy: reject a duplicate catalog glyph, a bare `withAnimation` in
   `Views/`, a destructive role with no confirmation, and a raw system status
   colour in `Views/` (each as its own rule, with a baseline that only shrinks).

**Work**
1. **Pattern table per screen** (meetings list, meeting detail and its five modes,
   recorder, Ask, Documents, Knowledge reader, Settings screens): primary
   action, secondary action, destructive action, presentation (push / sheet /
   dialog), dismissal, empty state, error state, Inherit / Adapt / Own. Any cell
   that differs from `Theme.swift`'s "Button language" and "Modal weight" is a
   finding.
2. **Glossary and icon catalog.** One table of user-facing terms (Meeting,
   Recording, Transcript, Summary, Wiki/Notes, Knowledge, Ask, Document,
   Library) with the chosen word in seven languages, and one place that defines
   each concept's glyph (extend `AppRootDestination`'s pattern) so the tab,
   toolbar and destination cannot drift. A static-policy check rejects the same
   `systemImage` literal for two catalog concepts.
3. **Task baseline.** For each common task, count taps and screens as built, then
   set a target. Estimates from the code, to be measured: start recording 1 tap
   from the list; sort by duration 2 taps today and 3 after U1.1 folds Sort into
   the Filter sheet (a cost U1.1 must accept or avoid, for example by keeping the
   sort choice as the first row of that sheet); ask a question 1 tap to open;
   read a meeting's wiki 2 taps with Knowledge off and 1 with it on (F4);
   export a meeting at least 4.
4. **Expert review instead of user sessions.** There are no participants, so the
   evidence is a structured review: a cognitive walkthrough of each common task
   (at each step: will the person know what to do, see the control, link it to
   their goal, and see progress), scored against Nielsen's ten heuristics and the
   HIG principles with a 0–4 severity scale, by two reviewers (the maintainer and
   Claude, independently, then reconciled). Then a one-week dogfood: the
   maintainer does the seven tasks daily on a device, with screen recording
   for the first run, and logs hesitations. The app has no analytics by design
   (local-first), so nothing is measured remotely; TestFlight feedback is the only
   outside signal. A review finds likely problems, it does not prove the
   fixes help: treat every U1 change as a hypothesis and keep it small enough to
   revert.
Exit: findings table confirmed or dropped on a device, a signed-off glossary and
icon catalog, a task baseline, and U1's order set by the review's severity scores.

### Design proposal (best practices, no user data)

Built from widely documented patterns in apps known for being simple (Apple
Voice Memos, Notes and Files; Things; Bear; and meeting tools such as Otter and
Granola, which lead with the outcome rather than the recording). This is
reasoning from how those apps are generally understood, not a measurement of
them or of Kurn's users; none of it is verified against their current versions.
Each rule names the Kurn evidence it answers.

1. **One obvious thing per screen.** The meetings list is for finding and
   starting; the one prominent control is Record (already true). The detail
   screen exists to read the outcome. *Answers F4, F5.*
2. **Outcome first.** Meeting detail always opens on Recordings
   (`@State tab = .recordings`). Open on Summary when one exists, else on
   Transcript, else on Recordings with its progress. People return to a meeting
   to read what was decided, not to replay audio. Keep the last chosen tab per
   meeting. *Answers the mode-count problem without removing a mode.*
3. **A small app until the person opts in.** With Knowledge off (the default)
   the app is Meetings, Ask and Documents: three places and Record. Knowledge
   appears as a fourth place only when switched on, and never changes where
   anything else lives (U1.1). Settings shows Knowledge as one row with its
   toggle, not its controls, until it is on. *Answers F4.*
4. **Plain words, one per idea; "Wiki" stays.** "Notes" reads as something the
   person wrote, and the generated article is not that, so it is not used.
   "Wiki" is the product's own term (an LLM-maintained wiki: generated,
   cross-linked pages over what was said) and stays. The rule is one meaning
   per word, to be confirmed in the expert review and in all seven languages:
   **Wiki** for every generated page (a meeting's page and an entity's page);
   **Knowledge** for the place that holds the evidence-backed facts those pages
   are built from, and for those facts; **Ask** for every conversation (the Chat
   tab becomes Ask). The entity page's generated paragraphs, today headed
   "Notes" (`knowledge.browser.narrative`), are headed **Wiki** and keep
   their "generated from the claims below" note. First use explains it in one
   line ("A wiki the AI writes from this meeting") instead of assuming the
   reader knows the term. Avoid internal terms (compile, canonical,
   projection, harness) in any visible string. *Answers F1, F2.*
5. **Show state, do not ask about it.** Each list row says what is happening to
   the meeting (recording, transcribing, summarizing, done, needs attention) in
   words and a symbol, and tells what the person can do next. Progress and
   failure copy follow "what happened, what it means, what to do"; errors that
   have a fix already offer it (`ErrorRecovery`). *Builds on U1.6.*
6. **Confirm what is lost now; undo only once something is retained.** Today's
   trash is not a "Recently deleted" folder: `RecordingOperationJournal` moves
   files aside only so a failed save can restore them, and purges them as soon
   as the save commits. So there is nothing to restore later. Until that
   changes, every destructive action names what is lost (and what regenerating
   costs) in a `kurnDialog` (G1). A visible "Recently deleted" is a separate
   design, not a UI tweak: a retention window for the audio, photos and
   attachments, a snapshot of the rows needed to restore a meeting (recordings,
   transcript, summaries, speakers, tags), restore in the library, space shown
   in Storage, purge on expiry, and an exception path for "Delete all data",
   `LibraryEraser` and the Knowledge deletion tombstone, which must still erase
   everything. It also keeps meeting content on the device longer, which the
   privacy model must accept first. Track it as its own roadmap item before
   promising it. *Answers F8.*
7. **Defaults that work, advanced behind a door.** Presets for Transcription
   (U1.5) and, in the same spirit, one-line summaries under each Settings row
   ("Apple Speech, on this device") so the hub reads as the current setup, not
   as a list of topics. *Answers the Settings count.*
8. **Predictable modality.** Sheets for short tasks that return to where the
   person was (pick, edit, confirm), pushes for going deeper (a meeting, a
   document, an entity), a full-height sheet only for a long task (Ask). Every
   sheet has an explicit Cancel/Done and the right detent. Knowledge reader and
   Documents are "deeper" and should push; Ask is a task and stays a sheet.
   *Answers F5, F6.*
9. **Consistent glyph, label and place for an action everywhere** (the catalog in
   U0b.2): Share is always `square.and.arrow.up`, an overflow menu is always
   named for its content, destructive actions are always red and last.
10. **Respect the system.** No custom chrome, native `Form`, `ContentUnavailableView`,
   toolbars and sheets, so Dynamic Type, Voice Control and the Liquid Glass
   settings keep working with no extra code (the Inherit tier).

What this deliberately does not propose: onboarding tours, tooltips, gamification
or in-app analytics. The first run should need none of them if rules 3 and 5
hold; if the review disagrees, add one empty-state call to action rather than a
tour.

### Design review implementation (prototype revision 10, 2026-11-21 → `feature/ui-design-review`)

The "Kurn Revisão de Interface" prototype (revision 10,
`docs/design/kurn-interface-review-r10.html`; deviations in `docs/design/README.md`) was implemented on
`feature/ui-design-review` in seven commits (theme roles, meetings list,
meeting detail ×2, Wiki, Settings, recorder/Watch, documents and sheets); the
decisions are recorded in `CLAUDE.md` → "Visual system". What it settles or
changes in this track:

- **Vocabulary decision (overrides U0b rule 4 and F1):** the user chose the
  prototype's rule — **Wiki** is the only visible word for the knowledge
  surfaces (destination, tab, reader, Settings); "Knowledge" and "Notes" no
  longer appear in any UI string. Code identifiers, type names, accessibility
  identifiers and localization keys keep `knowledge`. **Ask** replaced the
  Chat tab (U1.3 resolved: Chat is a sheet from a floating bar; Wiki is the
  fourth segment only when on).
- **Colours (U2b V1, V2, V5 done):** roles `ink` / `link` / `record` /
  `destructive` / `indicator` / `favorite` in `Theme`; red only for Record and
  destructive; `AccentColor` is the link blue; dark mode is system black;
  `Theme.Spacing` and `Theme.Radius` exist (V3 partially — literals are migrated
  screen by screen, not yet enforced by static policy).
- **U1.1 (toolbar):** kept the ⋯ list menu (Filters, Select, Sort) + Settings on
  top and Library · Wiki · Ask · Documents + Record below, with Knowledge-on and
  -off identical; the date chips left the list (period lives in Filters; the
  list groups by day) and the quick chips are All / Favorites / No summary.
  Sorting by duration costs 3 taps (accepted, see U0b task baseline).
- **U1.2 done:** "Meeting actions" menu in three sections, `ProgressView`
  loading labels, Tags/Move/Delete added, `accessibilityInputLabels`.
- **U1.4 consolidation:** Wiki settings merged (Knowledge + meeting page), hub
  rows show their current value; Search/Usage/Health/Diagnostics stay separate
  rows (prototype choice; 14 rows).
- **U1.5 done** as "Simple / Advanced" with four measured presets
  (`TranscriptionPreset`, numbers from `docs/pipeline-evaluation.md`) applied
  through the existing consent dialogs.
- **U1.7 done:** the Wiki reader's bar is one "Wiki actions" menu; Review is a
  row under Explore.
- **U2b step 4 (first-run empty state) done** with the privacy-true sentence;
  step 5 (sensory feedback) and 6–7 (screenshot review, brand) remain.
- **New capabilities shipped with the review** (user-approved): summary
  comparison (`SummaryDiff`), bulk Move/Tags in selection mode, Watch
  "Record on iPhone" (`WatchCommand.start`, queued while the phone is in the
  background), bulk/period filters (last 7/30 days).
- **Kept by user decision (not in the prototype):** the recorder's Discard
  button and title field.
- **Deferred:** a custom date range in Filters; a Watch complication (needs a
  watchOS widget target); "Rename recording" (no name field on `Recording`);
  the K0.5 "each control open in the bar" review is superseded by the above.
- **Measurement after the review (2026-11-22, `AccessibilityBaselineUITests`,
  iPhone 17 Pro simulator, 24 screen-states incl. the new Ask sheet):** 85
  findings against 351 in the 2026-11-21 baseline, 0 `.sufficientElementDescription`
  and 0 `.trait`. Largest moves: meetings list `.contrast` 27 → 1 (Default),
  transcript 25/14/18/2 → 7/5/0/1 (all 18 speaker hit-region findings gone),
  Audio 15/8/2/2 → 2/2/4/1 (4 new `.hitRegion` findings on the recording
  row's trailing controls — to check), `FolderFormView` symbol-name labels
  17 → 0, Settings clipping 5 → 0. Remaining: Ask sheet 1/4/0/2 (subtitle
  contrast, two clipped labels), recorder 2/4/0/0 (its deliberate Dynamic Type
  cap), summary AX5 2/3/0/3. Also found: at AX5 a centre tap on a meeting row
  can be swallowed (the test now taps the row's upper area) — confirm on a
  device whether a floating/bottom bar overlaps the last visible row and give
  the list a matching bottom inset if so. The table above (U0) is the
  pre-review baseline and is kept for history.

### U1 · Simplify the structure (2 sprints) — mostly done on `feature/ui-design-review`

**Status (2026-11-22):** 1 (toolbar, resolved as described in "Design review
implementation"), 2, 3 (Chat is the Ask sheet; Wiki is the fourth segment only
when on), 4 (hub + Wiki merge; Search/Usage/Health/Diagnostics stay separate by
prototype choice), 5 (Simple/Advanced presets), 7 (one "Wiki actions" menu) are
done. **Pending:** 6 (the words-pass over error messages and the Ask step
timeline wording for the wiki tools — the vocabulary itself is done) and 8
(Wiki settings still exceed one screen of controls at default size; group
extraction/controls/export under collapsed sections). The exit measurement
(taps per common task) has not been taken.

Each item is a product decision first; the control/content layering and the
existing identifiers (`nav.settings`, `meetingCard`, `settings.link.*`) must
survive. Items that revisit a `CLAUDE.md` decision are marked **review**.

1. **Meetings list toolbar: one layout with Knowledge on or off (review).**
   Today `browsingToolbar` switches between two layouts (top: Select, Sort,
   Settings or Library, Filter, Sort, Select, Settings; bottom: Library,
   Filter, Ask, Documents or the four places). Replace both with one:
   - **Top:** Library, Filter (Sort moves into its sheet), Select, then a fixed
     spacer and Settings. Select stays a button; a long press is not
     discoverable and is harder with VoiceOver and Voice Control.
   - **Bottom:** Ask, Documents, and Knowledge only while it is on, then the
     flexible spacer and Record. The "Meetings" place exists only to mark the
     current screen among four, so it appears with Knowledge, never alone.
   The top bar is then identical in both states and has four controls instead
   of five, so the Knowledge-on bar is no longer the crowded one. This reverses
   part of the K0.5 "each control open in the bar" choice, so it needs that
   review and the U0b walkthrough (task: "sort by duration"). Identifiers
   (`meetings.library`, `meetings.filters`, `nav.settings`,
   `root.destination.*`) stay, so flows change their path, not their handles.
   **Icon size and spacing stay the system's.** No frame, font or
   `imageScale` on the toolbar icons and no custom spacing: the glass group
   sizes them, they scale with Dynamic Type and keep the 44 × 44 pt hit area.
   The bar gets lighter by having fewer items, not by shrinking them.
2. **Meeting detail overflow menu.** Group the up to 10 rows into three
   `Section`s: *Create* (title, wiki, tags), *Manage* (edit, add PDF, share) and
   *Reprocess* (re-transcribe); replace the `ellipsis` "generating" glyph with a
   `ProgressView` label; rename the menu to name its content ("Meeting actions")
   and give it an `accessibilityInputLabels`.
3. **Detail modes.** Keep Recordings / Transcript / Summary / Chat; decide
   whether Knowledge (off by default) stays a fifth segment or moves into the
   Summary tab's footer. Measure with the segmented control at AX3, where five
   segments cannot fit one row.
4. **Settings hub reorganization and editable Privacy & Cloud (`U1.4`, done).**
   - `Privacy & Cloud` (`settings.link.privacyCloud`) and `AI Providers` (`settings.link.providers`) sit at the top of `SettingsView`, followed by `Capture` (`Recording`, `Transcription`), `Intelligence` (`Summary`, `Knowledge`, `Meeting Wiki`, `Read Aloud`), `Library` (`Tags`, `Semantic Search`) and `System` (`Storage`, `Health & Recovery`, `Diagnostics`, `Usage Insights`, `About`).
   - `PrivacyCloudSettingsView` renders interactive `Toggle`s instead of read-only `LabeledContent` for every configured cloud provider (`On request`, `Automatic`, `Audio upload`), device privacy (`Require Authentication`, `Hide Meeting Title on Lock Screen`, moved from `RecordingSettingsView`), and non-provider sharing (`Sync Templates via iCloud`, `Diagnostic Reports`), gated by `SensitiveActionAuthorizer` and confirmation dialogs (`kurnDialog`).
   - **Consolidation:** Wiki is merged into Knowledge (one Wiki screen); Search, Usage, Health and Diagnostics stay separate by the prototype's choice, so the hub has 14 rows. One-line current-setup summaries on the hub rows (rule 7) are done for providers, transcription, Wiki and storage.
5. **Transcription settings: presets plus Advanced.** Offer *Recommended*,
   *Most accurate* and *Fully offline* above the 13 controls, which move under a
   collapsed Advanced `DisclosureGroup`. A preset writes the same `AppSettings`
   properties; no new persisted engine IDs.
6. **One words-pass.** Short sentences, error messages that say how to fix the
   problem (`AppError` descriptions first), one name per concept (wiki /
   Knowledge / documents), and the Ask step timeline's wording for the knowledge tools. Use the `design:ux-copy` skill; all seven locales,
   enforced by the existing localization check.
7. **Knowledge reader toolbar.** Source picker, Review, Export (when allowed)
   and Refresh sit in one `.primaryAction` group. Keep Review and the source
   picker visible; move Refresh and Export into one titled menu ("Knowledge
   actions", never "More") or give each a distinct `accessibilityInputLabels`
   set. Export keeps `fileExporter` and its re-authentication; no generic share
   sheet (the private-corporate boundary in `CLAUDE.md`).
8. **Knowledge settings.** After the K-track merge (Wiki into Knowledge) the
   screen must not exceed one screen of controls at default size: group
   extraction, controls and export under collapsed sections, and keep the
   safe-reset and consent copy visible.
Exit: the common-task list needs equal or fewer taps than before, measured by
the UI flows; nothing removed that the flows or the roadmap rely on.

### U2 · Contrast and display settings (1 sprint)

1. **Fix `Theme.textTertiary` and status tokens** (done). Raised `Theme.textTertiary`
   to ≥ 4.5:1 in both dark (`white @ 0.68`, `0.82` in high contrast) and light
   (`#56565C`, `#3A3A3E` in high contrast) appearances; split
   `Theme.decorationTertiary` for non-text decoration (disabled chevrons, dashed
   borders); gave `Theme.accent`, `Theme.success`, `Theme.info` and
   `Theme.warning` adaptive light-mode variants that reach ≥ 4.5:1 contrast.
2. **Central environment tokens** (done). Added `Theme` / `DesignComponents`
   modifiers reading `accessibilityReduceTransparency` (opaque `Theme.surface` on
   `RecordingMiniBar` and `.kurnComposerSurface`), `colorSchemeContrast == .increased`
   (stronger strokes on `kurnCard`, `StatusBadge`, `FilterChip`, `KnowledgeChipLabel`,
   `RecordingMiniBar` and `.kurnComposerSurface`, plus high-contrast `Theme.fill`,
   `Theme.separator`, `Theme.textSecondary` and `Theme.textTertiary`),
   `accessibilityDifferentiateWithoutColor` (status SF Symbols in `StatusBadge`
   instead of a colour-only dot) and `accessibilityShowButtonShapes` (capsule
   outlines on `FilterChip` and `KnowledgeChipLabel`).
3. **`.accessibilityIgnoresInvertColors(true)`** (done) on meeting photos, the
   photo viewer, camera thumbnail and speaker avatars.
4. A screenshot matrix test for the six system states × the screens that scroll
   under a toolbar (list, transcript, chat), kept as `ui-review-previews`.
   The 30-frame matrix of the specification is the manual release version of it.
Exit: `.contrast` audit clean on every audited screen in both appearances.

### U2b · Visual system and first impression (2 sprints) — steps 1–4 done

**Status (2026-11-22):** steps 1 (colour roles), 2 (`Theme.Spacing`/`Theme.Radius`
exist; the static-policy rule for new literals is **not** added yet and most
literals are still in place), 3 (one surface language: grouped lists on
`Theme.background`, paper for reading; `knowledgeCard`/`kurnCard` still both
exist as names) and 4 (first-run empty state) are done. **Pending:** 5 (sensory
feedback on record start/stop, copy, confirmed delete), 6 (screenshot review
with the U0b severity scale — the per-phase captures under `/tmp/p*-shots`
were reviewed informally, not scored), 7 (brand: icon, launch screen and store
screenshot palette still predate the review).

Goal: an app that reads as one product, explains itself in the first minute and
looks professional without custom chrome. **Evidence limits:** the findings are
token-level and come from the source; no app screenshot is checked in, so
hierarchy, alignment and density have not been judged visually. The CI artifact
`ui-review-previews` (seeded screens, retained 14 days) is the input for the
screenshot review in step 6.

| # | Finding | Evidence | Direction |
| --- | --- | --- | --- |
| V1 | **One red does four jobs:** brand, record, destructive action and "selected/active" (current place in the bottom bar, active filter, many tints). Red reads as danger, so a calm selection looks like a warning | `Theme.accent` (#FF3B30, system red) in 128 places across 58 files; `destinationButton` tints the current place with it | Separate roles: red only for record, destructive and errors; a distinct interactive tint for selection and links |
| V2 | **Three competing accents:** the asset catalog's `AccentColor` is an indigo (about #4C6EF5), `Theme.info` is #0A84FF and `Theme.accent` is red; the global tint and the hand-applied tints disagree | `AccentColor.colorset`, `Theme.swift` | One interactive accent defined once (asset and token the same), `info` removed or aliased |
| V3 | **No spacing, radius or motion tokens:** stack spacings of 2, 3, 4, 5, 6, 8, 10, 12, 14, 16, 20 pt; corner radii of 4, 8, 10, 12, 14, 16, 18, 24, 26 pt (`kurnCard` defaults to 18, `knowledgeCard` to 16); animation durations from 0.06 s to 1.25 s | `grep` over `Views/` | `Theme.Spacing` (4, 8, 12, 16, 20, 24), `Theme.Radius` (small, card, sheet), `Theme.Motion` (quick, standard); migrate by screen |
| V4 | **Several surface treatments:** cards on `Theme.surface` (9), chips and wells on `Theme.fill` (25), `kurnCard` (9) and `knowledgeCard` | `grep` | Three levels only (background, card, inset) and one card modifier |
| V5 | **A custom dark palette beside system materials:** `#0A0A0F` background and white-alpha text tokens in dark, system grouped backgrounds in light; the recorder forces `.dark` | `Theme.swift`, `RecorderView.swift:121` | Decide whether the blue-tinted near-black is a brand choice; if not, move dark mode to the system backgrounds so Liquid Glass and Increase Contrast behave as designed |
| V6 | **No first-run experience:** no onboarding or first-use code; the first value (a recording turning into a summary) sits behind a microphone prompt, a model-download consent and a provider choice | `grep` for onboarding/first-run finds only screenshot seeds and the review prompt | One guided empty state, no tour (step 4) |
| V7 | **Little tactile feedback:** three feedback sites (recorder highlight, mini-bar state, photo shutter) | `grep` | Feedback on record start/stop, copy, delete confirmed, success (step 5) |

**Work**
1. **Decide the colour roles first** (V1, V2, V5): a one-page palette with
   interactive accent, brand mark, record/destructive red, status green and amber
   (with the light-mode contrast fixes from G3), neutral surfaces. Prototype the
   bottom bar and the filter button with the calm accent and compare screenshots
   before migrating the 128 call sites.
2. **Add `Theme.Spacing`, `Theme.Radius`, `Theme.Motion`** and migrate by screen
   as U3 touches each one (no big-bang rewrite); a static-policy rule rejects a
   new literal corner radius or spacing outside the token file once a screen is
   migrated (baseline that only shrinks).
3. **Collapse the surfaces** to background, card and inset with one card
   modifier shared by `kurnCard` and `knowledgeCard`.
4. **First-run empty state.** On the empty meetings list: what the app does in
   one sentence that is true under the default settings and does not hide the
   cloud options ("Record a meeting. By default everything stays on this
   device; if you choose a cloud provider, only what that feature needs is sent
   to it."; summaries use the configured provider, so the copy cannot promise
   on-device processing unconditionally), one prominent Record button, and a
   one-line note on what happens next. The wording is checked against
   `PrivacyCloudSettingsView` so the two never disagree. Ask for the microphone only when Record is tapped, with a sentence
   before the system prompt saying why. Offer the diarization model download
   once, after the first recording, in the banner that already exists, with its
   size. No tour, no tooltips, no sign-in.
5. **Feedback and loading.** Use `sensoryFeedback` for record start and stop
   (done: on the recorder's state and on a highlight), copy and a confirmed delete (open); keep the 47 progress indicators but make long
   waits say what is happening and what the person can do meanwhile (the
   pipeline phases already exist).
6. **Screenshot review** with the CI `ui-review-previews` (or fresh device
   captures) of: empty list, list with meetings, recorder, mini bar, meeting
   detail (each tab), Ask, Knowledge, Settings, at default and AX3, dark and
   light. Per screen: one clear focal point; at most two type weights in a
   row; aligned left edges; consistent margins (20 pt); no control that looks
   tappable but is not or the opposite; no text under 11 pt equivalent; status
   shown with words, not only colour. Score with the U0b severity scale.
7. **Brand consistency.** Icon, accent, launch screen, store screenshots and
   in-app colours from the same palette (step 1); the `scripts/screenshots`
   frames already render per-language captions, so update their palette last.
Exit: a palette and token file, the first-run empty state, and a reviewed set of
screenshots with no severity-3 or -4 visual finding.

### U3 · Elastic layout to AX5 (2 sprints)

Work through the baseline counts, not the whole list of anti-patterns:
1. **Replace non-exempt fixed sizes** (done) with `Theme` fonts or `@ScaledMetric`
   (`PhotoCaptureView`, `DesignComponents`, `TemplateEditorView`, `FolderFormView`,
   `MeetingDetailTabs`, `TranscriptView`), and localize all 18 `FolderIconCatalog`
   SF Symbol accessibility labels (`ColorAccessibility.swift`) so `FolderFormView`
   never exposes raw symbol identifiers to VoiceOver.
2. **Remove `.lineLimit(1)` clipping on content** (done) across list rows, chips,
   `ChatSessionListView`, `DocumentsListView`, `MeetingsListComponents`,
   `FilterChip` and `KnowledgeChipLabel`.
3. **Make `MeetingDetailTabs` heights (`44`/`54` pt) `minHeight` scaled with
   `@ScaledMetric`** (done), and add Large Content Viewer
   (`accessibilityShowsLargeContentViewer`) to icon-only transport controls in
   `RecorderView` and `RecordingMiniBar`.
4. **Hit targets** (done): every interactive icon-only control and chip reaches
   ≥ 44×44 pt (`RecordingSegmentRow`, `SegmentPlaybackScrubber`, `TranscriptView`,
   `FolderFormView`, `PhotoCaptureView`, `FilterChip`, `KnowledgeChipLabel`,
   `RecordingMiniBar`) via `frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())`.
5. `GeometryReader` stays for the scrubber, graph canvas and chat sizing; none
   decides a text layout.
Exit: `.dynamicType`, `.textClipped` and `.hitRegion` audits clean at AX5.

### U4 · VoiceOver, Voice Control and motion (2 sprints)

1. **Structure.** Generated notes: the disclosure for each paragraph reads
   "Based on N claims" for that paragraph, so give it the paragraph's first words
   as context (`accessibilityLabel` plus `accessibilityHint`), and announce that the
   text is generated before it is read. `isHeader` on every section title (`KnowledgeSectionLabel`,
   settings headers, summary section titles); `.accessibilityElement(children: .combine)`
   on meeting rows and knowledge cards; `accessibilityCustomContent` for list
   metadata (duration, language, status) so the label stays short; rotors for
   transcript speakers/timestamps and for summary sections.
2. **Focus and announcements.** Post `AccessibilityNotification.Announcement`
   (done only for "recording saved") for transcription finished, summary ready, copy done and validation errors;
   use `@AccessibilityFocusState` to land focus on the error or the first new
   result. Throttle progress announcements (not per-percent).
3. **Controls.** The scrubber and any custom slider use `accessibilityRepresentation`
   or `accessibilityAdjustableAction`; the graph canvas keeps its 44 pt overlay
   buttons and gains a list-first default under VoiceOver (already done).
   Verify the session-220 patterns against Apple's published guidance before
   adopting any of them.
4. **Voice Control.** `accessibilityInputLabels` (done only on "Meeting actions") on the record button, the
   toolbar controls, "Meeting actions" and the chat menu; no two visible
   buttons share the label "More".
5. **Motion.** Route the 5 `withAnimation` and 4 `.animation(` call sites
   through `kurnAnimation`; the minimized recorder's morph and the sheet-to-bar
   handoff get a fade-only variant; add a static check to
   `Tools/check_static_policy.py` that rejects a bare `withAnimation` in `Views/`.
6. **Charts and media.** The graph and the audio level meter expose a
   `accessibilityChartDescriptor`-style summary only if the visual carries
   information the list view does not (it does not today: record why).
   Read-aloud already offers audio; transcripts are the captions alternative.
Exit: all common tasks complete with VoiceOver and Screen Curtain on a device.

### U5 · Device certification and governance (1 sprint)

1. **Decide the scope first.** `fastlane/accessibility.json` declares per device
   family (IPHONE, IPAD, APPLE_WATCH; Voice Control does not exist for the
   Watch) and today declares VoiceOver, Larger Text, Reduced Motion and
   Differentiate Without Color as supported on all three, and Dark Interface,
   Sufficient Contrast, Voice Control, Captions and Audio Descriptions as not.
   U5 lists which labels it re-evaluates (at least every one declared `true`,
   because the baseline above does not yet support them, plus Sufficient Contrast
   and Dark Interface after U2, and Voice Control after U4) and for which
   families. A label stays declared for a family only with evidence for that
   family.
2. Run the common-task list per family in scope: on a physical iPhone and iPad
   with VoiceOver + Screen Curtain, Voice Control only, AX5, Dark, Reduce
   Transparency, Increase Contrast, Reduce Motion, and Liquid Glass at both ends
   of its slider if the OS has one; on the Apple Watch the recorder remote with
   VoiceOver, the largest text size, Reduce Motion (the recording indicator and
   any transition stay still) and Differentiate Without Color (Recording and
   Paused are read as words, not colour), because the manifest also declares those
   two for the Watch; any label the Watch pass cannot evidence is set to `false`
   (`KurnWatchUITests` does not run in CI).
   One matrix row per family × label: build, device, result, evidence link.
3. Move the widened audit (`AccessibilityBaselineUITests`) into the required
   `ui-accessibility-tests` shards once its findings are fixed. The failure
   artifact is already uploaded.
4. **Who checks the evidence, and where.** CI's `AccessibilityLabels.load`
   (run in `lint-and-validate`) is structural only: keys per family, booleans,
   an HTTPS URL. `Tools/validate_store_metadata.py` does not read evidence
   either. Add `Tools/check_accessibility_evidence.py` to `static-policy`:
   every `true` in `accessibility.json` needs a matching family × label row
   in `docs/release-physical-checklist.md` with a **passing** result, a date
   and a link, recorded against the build being published (the tagged
   `MARKETING_VERSION` and build number); a failed, blocked or older-build row
   fails the check. Before
   the protected, manual `accessibility-labels.yml` publishes, the release owner
   signs the matrix; the script makes that sign-off checkable, it does not
   replace it.
5. Publish the accessibility page and add EAA-relevant limits to it.
6. Every release re-evaluates the labels when navigation, authentication,
   playback or the design tokens change.

### Order and risks

U0 → U0b → U2 and U1 in parallel (U1 touches structure, U2 tokens) → U2b (visual system and first run; decide colours before U3 migrates screens) → U3 → U4 → U5.
Risks: U1.1 and U1.4 change what users have learned, so they ship behind the
U0b walkthrough, not with the accessibility fixes; U2.1 changes 71 call sites,
so migrate by screen with the screenshot matrix; the simulator cannot run
VoiceOver, so no U-phase is "done" on audits alone.

## Operation feedback and diagnostics (OF-track)

Opened 2026-12-13 from an audit of every operation that runs longer than a
second. The question each one must answer for the person: *is it running, how far
along, did it work, and if not, why and what do I do?* Nothing here changes what
is sent or stored; it changes what is shown and what is kept for debugging.

### Audit: what the code does today

**Feedback.** There is no shared pattern for "finished". The app has no toast,
no haptic (`sensoryFeedback`/`UINotificationFeedbackGenerator` appear nowhere) and
only three VoiceOver announcements (`MeetingsListView`, `RecorderView`,
`RecordingSessionPresenter`). Each screen invented its own state:

| Operation | Progress shown | Outcome shown | Gap |
| --- | --- | --- | --- |
| Meeting page (wiki), one meeting (`MeetingKnowledgeView.statusRow`) | Indeterminate spinner "writing…" | Row vanishes on success; failure row only for explicit runs | Job checkpoint already holds staged notes but no step/count reaches the UI; no "done" and no "already up to date". `generate` returns `.skipped` for up to date, no transcript, cloud review required, deferred and not-enabled alike |
| Wiki bulk (Settings → Wiki, `runBulkGeneration`) | Real "N of M" bar | None: `bulkOperation = nil` on exit | Stops at the first failure with no message; no count generated/skipped/failed; leaving the screen loses the run's result |
| Knowledge backfill / rebuild pages (`KnowledgeSettingsView` progress section) | Indeterminate spinner + "completed/deferred/failed" counts | Generic "failed" text | No total, no current meeting, no per-meeting reason; deferred is never explained |
| Post-transcription (title, indexing, wiki; `RecordingSegmentRow.statusLine`) | Mini spinner + phase name | Disappears | A failed enrichment is invisible unless Health is opened |
| Transcription (`TranscriptionPhase`) | Best: bands, chunk X of Y | `Transcription failed` word only | Failure reason, "completed with warnings" and resume attempts are not on the row |
| Summary / translation | Streaming draft, thinking row | Result replaces draft | Translation and staged (map/reduce) runs show no stage count; truncation/overflow fallback to staged path is silent |
| Knowledge update (`knowledge.update.*`) | Phase bar (`KnowledgeCompilationPhase`) | Failure row | Good model; reuse it |
| Model downloads (`ModelDownloadController`) | Byte progress in Settings | Alert on failure | No success confirmation, no log at all in the controller |
| Storage compaction, enhancement (`EnhancementProgressView`) | Real bar | Silent end | Enhancement has no log and no failure reason |
| Attachment import / OCR | Spinner | Row appears | OCR page progress and "no readable text" are not said |
| Semantic index rebuild, auto-tag, bulk export, read aloud | Spinner | Silent / alert | Same: end state not announced |
| Chat run | Rich timeline, status line, usage | Good | Reference implementation for wording |

**Diagnostics.** `LogExport` reads `OSLogStore(scope: .currentProcessIdentifier)`:
the file holds only the current launch, so a crash, a background run
(`BGProcessingTask`) or yesterday's failed wiki is gone when someone reports it.
Related gaps:

- Default level is `.notice`; `.info`/`.debug` lines (e.g. "wiki map stage
  completed") are dropped before the OS sees them unless the person raised the
  level beforehand.
- 84 call sites log with `privacy: .private`; in an exported file those render as
  `<private>`, so meeting IDs and error detail are unreadable by the reader of the
  export. Correlation between lines is lost.
- `ReliabilityEvent`s are the only durable record (500 events, content-free) and
  are not in the exported log. Only about ten operations record them
  (`wiki_generation`, `knowledge_*`, `transcription`, `harness_store`, …).
  None for summary, translation, auto-tagging, model download
  (`ModelDownloadController` has no log line at all), enhancement, semantic
  indexing, or the Knowledge backfill's per-meeting outcomes.
- The wiki's `runID` appears in reliability events but not in its `AppLog`
  lines, so the two cannot be joined.
- Failure causes are often the `.localizedDescription` at `.private` only (see
  `WikiCoordinator.generate`), with no `publicLogCode` on the same line for the
  non-`AppError` path.

### OF0 · One outcome contract (1 sprint)

*Status (2026-12-13): in, verified only by CI for the app target. `OperationOutcome` and the closed
`OperationSkipReason` are in KurnCore (`running`, `succeeded`, `upToDate`, `partial(Tally)`, `skipped(code)`,
`failed(code)`, `cancelled`) with `OperationOutcomePresentation` (tone, headline key, bar, haptic, whether the result
stays) and tests on Linux. `WikiCoordinator.GenerationOutcome.skipped` is split into `upToDate`, `notEligible(reason)`,
`deferred(code)` and `failed(code)`, and the coordinator publishes `outcomes[meetingID]` (step while running, then the
result). The words are `OperationFeedbackText` (localized, per-operation headline with a generic fallback) and the one
view is `OperationFeedbackBanner` (haptic, VoiceOver announcement, 4 s transient capsule, retry on a result that
stays), used by the Wiki tab. `Tools/operation_registry.json` plus `check_operation_registry.py` (in `static-policy`)
fail when a listed coordinator stops publishing an outcome or recording its `OperationScope`.
Open: "elapsed when > 10 s" in the status row; the bulk/backfill result (OF2.2) and the other operations are not on the
contract yet — add each to the registry as it moves.*

1. **`OperationOutcome` (KurnCore, pure, Linux-tested).** `state`
   (`running(step, fraction?, completed/total?)`, `succeeded(summary)`,
   `partial(done, skipped, failed, reasons)`, `failed(code)`, `cancelled`,
   `upToDate`), the `OperationID` of the run, and reasons as a closed code
   vocabulary run through `KnowledgeFailureReason`-style tables so no stop is a
   bare "failed". Split `WikiCoordinator.GenerationOutcome.skipped` into
   `upToDate`, `notEligible(reason)` and `deferred(reason)`.
2. **One presentation set (`Views/OperationFeedback*.swift`).** A status row
   (spinner or bar, step name, "N of M", elapsed when > 10 s), a transient
   completion capsule (glass, ~4 s, stays for `partial`/`failed` with a "Details"
   action to the reason and to Health), a success haptic and a VoiceOver
   announcement through one modifier so call sites cannot forget one. Reduce
   Motion and AX5 handled once. Wording reuses the Ask run line ("Thought for
   12 s · 6 actions") as the model: what ran, how long, what it produced.
3. **Rule, enforced.** An operation that can take longer than one second ends in a
   visible outcome. `Tools/check_static_policy.py` gains a check that a
   coordinator listed in a registry (`Tools/operation_registry.json`) both publishes
   an `OperationOutcome` and records its reliability event; a new operation
   without both fails CI, like the localization check.

### OF1 · Logs that can debug a report (1 sprint, ships before OF2 so OF2 is observable)

*Status (2026-12-13): items 1–6 are in; the Swift code of the app target is verified only by CI, not run on a device.
Done: durable per-launch file log, salted references, reliability events mirrored into it, export with the
operation log and reliability events, erase with "Delete all data", an environment header in the export (app, system,
log level, low power mode, free disk; no provider or content), "Log everything for 1 hour" in Settings → Diagnostics
(`VerboseLogWindow`), and `OperationScope` (KurnCore): `begin/step/succeed/fail/cancel/skip` write one `OperationID`
and the measured time to every sink of `ReliabilityLog` (unified log, reliability store, operation log), with an optional
opaque `subject` reference on `ReliabilityEvent`. Used by wiki generation, Knowledge compilation and backfill, summary,
summary translation, auto-tagging, the semantic index and playback enhancement. Every `.private` that hid an ID or a
title is now a reference or a count; the remaining `.private` sites are `detail=` error text, the existing convention.
Fault tests: an unwritable location, a vanished launch file, rotation, one-line records.
Open: model downloads and the transcription coordinator keep their own events and run IDs (they already record
started/ended); moving them onto `OperationScope` and a golden export file are left to OF0/OF2.*

1. **Durable, rotating file log** (`Infrastructure/OperationLog`): one protected
   (`.completeUnlessOpen`) JSONL file per launch under Application Support, the
   last 7 launches or 2 MiB, written for `notice` and above plus a bounded ring of
   `info` lines flushed only on a failure. Same content rules as
   `ReliabilityEvent` (fixed codes, durations, counts, short IDs; no titles,
   text, URLs, keys). Includes background-task launches and records an
   "unclean previous exit" marker so a crash is visible.
2. **Opaque IDs instead of `.private`.** A per-install, salted short reference
   (`meetingRef`, 8 hex) logged at `.public` so a line can be followed across
   entries and export without revealing the meeting. Migrate the 84 `.private`
   sites by rule: IDs → refs, error detail → `publicLogCode` at `.public` plus
   text at `.private` (existing convention).
3. **One run ID everywhere.** `OperationLog.begin(kind)` returns the
   `OperationID`; `step`, `end` write the os log line, the file-log line and the
   `ReliabilityEvent` together, so the three never drift. Existing `runID`s in
   `WikiCoordinator`, `TranscriptionCoordinator`, `KnowledgeCompilationCoordinator`
   are replaced by it.
4. **Export that is complete.** `LogExport.temporaryFile` concatenates the file
   log, the reliability events, the harness trace, the pipeline report summary for
   recent transcripts (already closed vocabulary) and a header (app/OS/device
   class, log level, provider kinds configured, feature flags, free disk). Share
   stays explicit.
5. **Level.** Keep `.notice` as the default, but make "Verbose for 1 hour" a
   one-tap toggle in Diagnostics that reverts itself, so a person can reproduce a
   problem with full detail without leaving it on.
6. Tests: fault-injection for a full disk and an unwritable directory (the log
   must never fail the operation), rotation, redaction (a fixture with a title,
   transcript and URL must not appear), and a golden export.

### OF2 · Fix operation by operation (2–3 sprints, in this order)

*Status (2026-12-13), CI-verified only: item 1 has its steps ("Reading the transcript", "Condensing N of M", "Writing the
page"), the "Page ready" / "Already up to date" capsule and the reason row, through `OperationFeedbackBanner`. Item 2 is
in for the Wiki bulk runs (`WikiCoordinator.lastBulkRun`, `WikiBulkResultSection`: counts, "Stopped after N of M — reason",
the first failures with their reasons, "Retry the ones not done", kept until dismissed) and for the Knowledge backfill
(item-by-item `OperationBatchReport` under the counts); "Open Health" and the current meeting title during a run are
not. Items 3–7 are open.*

1. **Meeting page (wiki)**: step text from the job checkpoint ("Reading
   transcript", "Condensing part 2 of 4", "Writing page"), completion capsule
   "Page ready · 3 min ago" or "Already up to date", reason row for every
   non-success. Log `submitted`, `deferred`, `completed` with duration and stage
   count at notice.
2. **Wiki bulk and Knowledge backfill/rebuild pages**: a result sheet that outlives
   the Settings screen (kept until dismissed): generated / up to date / deferred /
   failed counts, the first failures with reasons, "Retry failed" and "Open
   Health". Stop-on-first-failure says so ("Stopped after 4 of 12: provider
   rejected the key") instead of ending silently. Backfill shows N of M and the
   current meeting by title (title is shown on screen, never logged).
3. **Post-transcription enrichment**: a per-recording result line (Title ✓ Indexed
   ✓ Page ✗ tap for reason) that stays until seen, instead of a spinner that
   disappears; failures also reach the capsule once. *Shipped:* `PostTranscriptionReport`
   (KurnCore), `TranscriptionCoordinator.postTranscriptionReports` and
   `PostTranscriptionResultLine` on the recording row (kept until tapped). The run is under
   `OperationScope` and in `Tools/operation_registry.json`, and a failure is announced once
   (VoiceOver and haptic, `claimPostTranscriptionAnnouncement`) when the line first shows.
   *Open:* the UI test.
4. **Transcription**: failure row carries the reason code in words and the
   suggested action (reuse `AppError.recoveryAction`); "completed with warnings"
   surfaces on the row as well as the transcript banner; resume attempts
   ("attempt 2 of 3") are shown while pending. *Shipped:* KurnCore's `RecordingStatusLine`
   decides the row (`RecordingSegmentRow.transcriptionResultLine`): a failure shows the
   in-memory error's reason and its recovery step, a resume names its attempt and a done
   transcript with pipeline warnings says so. After a relaunch the row
   keeps the fixed failure code (read back from the reliability store through
   `OperationFailureIndex`, no schema change; the sentence and the recovery action stay in
   memory only). *Open:* the UI test.
5. **Summary and translation**: stage count for staged runs ("Condensing part 3
   of 8"), a visible note when the single pass fell back to staged because of a
   context overflow, translation progress, and reliability events for both.
   *Shipped:* the Summary tab says "Condensing part n of m…" under the bar, and a note
   when a rejected single request moved to staged notes (`onFellBackToStaged`,
   `SummaryViewModel.summaryFellBackToStaged`); both runs were already under
   `OperationScope` (OF1). *Open:* translation keeps its one-line "Translating to…" row
   (a single request has no stages to count) and shows no completion capsule yet.
6. **Model downloads, storage compaction, enhancement, attachment import/OCR,
   semantic reindex, auto-tag, bulk export**: success confirmation with size/count,
   failure with reason and recovery action, and a log/reliability record for each
   (`ModelDownloadController`, `PlaybackEnhancementViewModel`, `AutoTaggingService`
   have none today). *Shipped (compaction):* KurnCore's `RecordingCompactionResult`
   (complete, stopped early, stopped with nothing done, nothing to do) drives the Storage
   dialog (`RecordingCompactionPresentation`), so a stop or failure part-way no longer reads
   as "Recordings compacted", and the run is under `OperationScope`. *Shipped (attachments):*
   KurnCore's `AttachmentImportSummary` turns an import batch into one outcome; a PDF kept with
   no readable text or cut text is counted apart from a clean one, with its reason, in a banner
   under the attachment list. *Open:* model downloads (`ModelDownloadController` has its own
   consent/progress flow), enhancement (already has progress, an error and an `OperationScope`),
   bulk export.
7. **Accessibility pass**: every outcome announced once, status rows labelled
   with step and fraction, capsule reachable and not time-limited for VoiceOver.

### OF3 · Verification

*Status:* the KurnCore mapping test exists (`OperationOutcomeContractTests`: compaction, attachment
import and the post-transcription report each map to one outcome, no `skipped`/`failed` without a
code, nothing that stays on screen without a haptic). Still open: the seeded-launch UI tests
(`operation.outcome.*`), the physical checklist, and the OF2.7 VoiceOver pass on a device.

- Unit tests per outcome mapping (KurnCore, Linux): every coordinator result maps
  to exactly one `OperationOutcome`; no `skipped` without a reason.
- UI tests on the seeded launch with a scripted provider: wiki success, up to
  date, failure with retry, bulk partial; the capsule's identifiers
  (`operation.outcome.*`) are audited by the existing accessibility audit.
- Seven-language strings for every step and reason; `Tools/check_localization.py`
  already enforces them.
- Coverage: new logic stays outside `Views/` so the patch gate measures it.
- Physical checklist: kill during a wiki run, background-task run, full disk and
  airplane mode; confirm the exported log explains each.

### Order and risks

OF1 → OF0 → OF2 (1, 2, 3 first: they are what people hit most) → OF3 alongside.
Risks: the file log is itself a privacy surface, so it ships only with the
redaction tests and the same protection class as the store, and "Delete all
data" erases it (`LibraryEraser`); too many capsules become noise, so success
capsules are shown only for operations the person started and for background
results seen on next foreground, never per automatic step.

## Follow-ups on shipped work

Gaps each shipped track recorded about itself. None blocks feature work; each
is listed so it is not rediscovered.

### Local anonymizer and real-meeting fixtures (2026-12-03)

`Tools/evaluation/anonymize` (#520) lets the owner derive synthetic Ask-eval material from a real meeting on their own
machine; nothing derived from a real meeting is ever committed. Open: the owner runs it on real meetings, paraphrases
and checks the result, and the local-only fixture runs through `KURN_ASK_EVAL_CORPUS`. Also open: a zero-duration
segment no longer fails knowledge compilation with `invalid_time_range` (#519), so the owner should retry "update" on
the meeting that failed once that fix is installed.

### Knowledge extraction reliability (2026-12-13)

On 30 min–3 h synthetic meetings, extraction failed schema validation on 4/16 meetings under
`gpt-6.1-terra`, 4/16 under `claude-haiku-5-5` and 1/16 under `claude-sonnet-5-5`, and discarded up
to 284 facts a run (`KnowledgeExtractionError` `invalid_schema`, decodeReport's dropped-fact counts).
Measure the failure modes with `KnowledgeExtraction.normalizedReply`'s diagnostics and harden the
repair pass before trusting library-scale compilation.

### Decided, queued (2026-11-30)

Open items the owner decided are to be done, each with the step that carries it:

- **`secrets: inherit` in `swift.yml`'s `store-assets`** — pass the named secrets the reusable
  workflow reads instead, and drop the one documented exception in `Tools/check_workflow_security.py`.
- **Deferred findings from #478** — re-read its threads and either fix or close each with a reason.
- **`common-voice-pt` fixture environment** — fix the corpus fetch so the Portuguese pipeline
  evaluation can run unattended (still `enabled: false` and token-gated; #549 only fixed the public
  Hugging Face corpora on keyless runs).
- **Whole-library Knowledge** — planned in "Whole-library Knowledge (K8)" below.
- **On-device private-corpus measurement** — needs the owner's phone and recordings; nothing is
  built for it here and no real meeting content leaves the device.

### Whole-library Knowledge (K8)

Goal (owner, 2026-12-01): the context layer exists to answer questions the source tools cannot, and to do it
cheaper and faster through the harness. The library is larger than the 16 meetings the reader, tools, search index
and projection accept (`meetingIDs.count <= 16` in `KnowledgeBrowserRead`, `KnowledgeWikiSourceRows`,
`KnowledgeEntityResolutionRows`, `KnowledgeSearchIndex`, `ChatKnowledgeTools.meetingLimit`). Two rules decide the
design: nothing already extracted is ever reprocessed (a change to a meeting updates only what it touches), and
no limit is raised by truncating silently.

**What already scales.** Compilation is per meeting and idempotent on the meeting's source fingerprint
(`KnowledgeCompilationIdentity`), backfill skips current sources, assertions are read per meeting
(`sourceMeetingID`), community detection is a pure full pass whose cost is in narratives, and narratives are
regenerated only for a new member hash or a lost citation (`KnowledgeCommunityNarrative.plan`). What does not
scale is the unit of read and publication: one snapshot over an explicit set of at most 16 meeting IDs, rebuilt
whole.

**Steps, each its own change with its measurement.**

- **K8.0 · Measure the cap.** Measured (2026-12-02/03, `knowledge-ask-eval`, golden fixtures and a 16-meeting
  synthetic corpus). At scale the knowledge layer cost about 8× less per correct answer than `sources`, and `sources`
  answered 1/17 fully correct against 8/17. Weak spots: temporal questions (2/8), absence questions (0/3), low
  `cites_grounded`, and input tokens that are not lower. One seed, and the two runs used different models, so it is
  directional only. Next: repeat with more seeds and `gpt-6.1-terra`, investigate the temporal and absence failures
  and the citations, and find out why input tokens do not fall (two `sources` runs also hit network failures).
  A corpus past 16 meetings waits for K8.2.
  Measured again on 2026-12-06/07 (12 meetings, seed 7, 16 questions, default OpenAI model, one run per generator
  version). Generator v3 planted each budget thread apart from its project, so the four budget questions were
  `island` failures whatever the extraction; v4 links them (`partOf`) and a test keeps every question in one
  component. `knowledge`, v3 → v4: correct 6 → 5, recall 0.87 → 0.93, precision 0.68 → 0.71, tool calls 4.6 → 4.6,
  cost $0.25 → $0.25; `knowledge_plus_sources` correct 6 → 6, recall 0.93 → 0.89; `sources` correct 0 → 1 with 4.9 →
  6.8 tool calls. Failures of `knowledge`: 4 `island` + 4 `temporal` → 5 `temporal` + 3 `lostHop`, none `island`. Three of the
  four budget questions still fail, now as `lostHop` (the graph joins the facts, the run did not read them all; the
  log records the number of calls but not which tools, so the missed hop is not visible). Counts of 16 on one
  model and one run are noise-sized: only the disappearance of `island` is a measured effect. `temporal` is the label
  with most failures (owner and due date now, absence), but the eval has no clock signal, so it is also the default for any
  failed answer that surfaced every expected fact: it counts a failure, not a confirmed date error, and K7.1/K7.2 are not
  shown to be its cause. Next: repeat with more seeds. The `[ask-eval]` line now
  ends its tool section with `tools=<names in the order the calls finished>` (offered tools' names only, anything else `unknown`; a call that failed or that the harness finished without running, because a limit was reached or the run ended, carries a `!`; no arguments or results), so a `lostHop` can be traced to the call that was missing.
  Baseline on 2026-12-08/09 (16 meetings, seed 7, 19 questions, `claude-sonnet-5-5` answering, OpenAI `gpt-5.4` judging,
  one run each; runs 48263672341 and 48319685130). The first judge counted a figure the answer called "only a proposal"
  and true history beyond the listed claims as `unsupported` (precision 0.37–0.51, 1 correct of 19 in every variant), so
  its numbers are not comparable with anything after #566. With the corrected judge: `sources` 1 correct (18 scored,
  precision 1.00, cites_grounded 0.06), `knowledge` 3 correct (precision 0.72, cites_grounded 0.42, $0.25 per correct
  answer), `knowledge_plus_sources` 8 correct (precision 0.93, cites_grounded 0.47, $0.09 per correct answer); recall is
  1.00 in all three. Open: absence questions honour the refusal in only 1 of 3 in every variant, citations are
  grounded in under half of the answers, the judge still gave `unsupported=3` on one answer read in the debug output
  (`debug_answers`), and two questions failed in the run. One seed and one model: directional only.
  Repeated on 2026-12-13 with `gpt-6.1-terra` answering and `gpt-5.4` judging, on seed 7 (run B, 49052383955) and seed 11
  (run C, 49052386876), 19 questions each: `knowledge` 13 and 12 correct (precision 0.90/0.96, grounded 0.74/0.68, $0.020/$0.021 per
  correct answer), `knowledge_plus_sources` 7 and 8 (precision 1.00, grounded 0.41/0.42, $0.039/$0.038), `sources` 3 and 3
  (grounded 0.18/0.16, $0.050/$0.053; two network failures on seed 7). The ordering holds across both seeds: the knowledge
  tools answer about four times as many questions correctly as the source tools at well under half the cost per correct answer,
  and adding the source tools on top lowers the count (the model reads transcripts instead of trusting the claims). Weak spots
  are the same on both seeds: absence questions honour the refusal in 1–2 of 3 under every variant, every `knowledge` failure is
  classed `temporal` (4 and 2; no `island`, no `lostHop`), and the source variants cite grounded passages in under a fifth of
  answers. Not comparable with the 2026-12-08/09 counts, which another model answered. Six questions across runs A and B ended as
  `failed=network` (all Portuguese golden questions in A, two `sources` questions in B) and are excluded from the averages; the
  runner now retries a transport failure once before counting it (`KnowledgeAskEvalRunner.retryingTransport`), so a run's denominators stay whole.
- **K8.1 · A library source set instead of an ID list** (type done, #514: KurnCore `KnowledgeSourceSet` with the shared
  16-meeting cap and a root digest; reads still take explicit ID sets until K8.2). Authorization takes a `KnowledgeSourceSet`: the explicit
  IDs of today (1–16) or a library rule derived from `KnowledgeControls` (all or selected, exclusions win) plus
  the classification ceiling and context policies, evaluated against the store at read time. The count is bounded
  (a fixed ceiling, refused explicitly above it), and the set carries a root digest over per-meeting source tokens so
  one changed meeting changes the root and still names which meeting changed. Scope strings stay non-ACLs.
- **K8.2 · Entity-indexed reads.** Started: `KnowledgeWikiSourceRows.snapshot` memoizes job provenance and origin proofs
  per snapshot, and `prove` decodes each job's entities once (#518). Also done (CI pending): KurnCore
  `KnowledgeSearchEntityCache`, an in-memory search index rebuilt per entity from a digest of its page (a new revision
  re-stamps unchanged entities and rebuilds only changed ones); Ask's `search_knowledge` shares one per run, so repeated
  searches in a run reuse unchanged entities (the read itself still loads every page; the reader's own search still builds a fresh index). `KnowledgeStore.wikiEntitySnapshot` reads only the claims of one entity and its merge group
  under the full read's authorization and per-claim proofs (CI pending; nothing uses it yet). Ask's `get_entity` now reads only the asked entity
  (`KnowledgeBrowserRead.onlyEntity`, `ChatKnowledgeSource.readEntity`; a failing narrowed read falls back to the full read).
  `compare_state` and `trace_influence` take the entity read too, proven equal to the full read on the golden fixtures
  (`ChatKnowledgeEntityReadTests`); `get_timeline`, `list_open_actions` and `get_context_pack` cannot (anomalies, other
  entities' action pages and neighbour-to-neighbour claims need the other pages) and `get_graph` needs depth-2 claims.
  `prove` memoizes a meeting's fully paged job IDs per read (`ProofCache.jobIDsByMeeting`).
  Remaining: the reader screens (home, timeline, graph need every page of a scope, so only a library-scale reader past
  K8.5 gains from it) and a paged per-entity `resolve_entity`. Original scope: tools and the reader stop loading every page: `search_knowledge` and
  `resolve_entity` run over a per-entity index, and `get_entity`, the graph, timeline and compare read only the
  requested entity's claims (both directions, merged identities as one), paged, from authorized sources. The
  search corpus is rebuilt by entity from a content digest of that entity's claim set, so a revision rebuilds only the
  entities whose digest moved. It stays in memory (disposable); a persisted index needs a schema change and waits
  for a measured cost.
- **K8.3 · Dirty-set projection.** *Built (#575, #577, #596); the design below is kept as the record.* What a library hit before: a published
  projection is one `KnowledgeJob` (`kind .projection`, key = scope + the exact meeting set) whose `checkpointData` holds
  the whole snapshot, every page, the derived events and the community narratives, under `byteLimit` (8 MiB) and the
  projector's bounds (2,048 entities, 4,096 facts, 16,384 evidence items). `read` and `publish` compare the entire
  canonical snapshot with the stored one, so any compilation anywhere makes the cache miss. Rebuilding fewer pages inside
  that blob would not help: a library past those bounds could not be published at all. So the unit of storage has to
  change, not only the unit of work.
  - **Storage: one row per entity page.** `KnowledgeJob` rows of a new kind are not enough (they carry no per-page key), so
    the design adds a `KnowledgePageProjection` row (a SwiftData schema change: a new `KurnSchemaV8`, V7 frozen, a
    lightweight stage, as K1.2 did): `scopeKey` (scope + policy revision key), `entityID` (the merge root), `claimDigest`
    (FNV-1a over the page's claim set as KurnCore's `KnowledgeSearchEntityCache.digest` does: entity and sections, never
    the global revision or the narrative), `schemaVersion`, the checksummed page bytes and `updatedAt`. A small
    `KnowledgePageIndex` job per scope holds the entity IDs and digests (no pages), the source tokens it was built under and
    the canonical revision it covers. Nothing becomes a second source of truth: every row is rebuildable from the canonical
    store and is dropped when its digest no longer matches.
  - **Dirty set.** A commit, merge, undo or deletion already saves a `KnowledgeRevision` in the same transaction. It also
    writes the entities it touched into that row's outbox payload (JSON in the existing row, no migration): subjects and
    objects of the assertions it adds or retracts, the merge group of each (both the redirect root and every identity
    merged into it, `KnowledgeEntityOriginRows.mergeGroup`), and, for a deletion, every entity the tombstone removed or
    unlinked. A revision with no recorded set (written before this change, or one that cannot name its entities) means
    "everything": the full rebuild, as today. Unknown is never read as empty.
  - **Publication.** For the pending revisions of a scope, read only the dirty entities through the K8.2 entity read
    (`KnowledgeWikiSourceRows.entitySnapshot`), project those pages, and in one transaction upsert the pages whose digest
    moved, delete the pages of entities that no longer have a visible claim, rewrite the index and acknowledge exactly the
    revisions it covered. A stale worker still cannot acknowledge newer work: the transaction rechecks the live source
    tokens, the policy revision and the canonical revision, as `publish` does now. Failure leaves the previous pages
    and the outbox untouched.
  - **Read.** A page is valid when its digest equals the digest of the claims the entity read returns now, not when the
    global revision matches; a reader that asks for an entity pays one entity read plus one digest, and one that asks
    for the scope reads the index and only the pages it shows. Without a stored page the read falls back to the entity
    read and the projector, so a missing or corrupted row costs time, never an answer.
  - **Narratives.** Page narratives stay attached to a page and regenerate only for pages whose digest moved (a lost
    citation still discards one, `KnowledgeWikiProjector` validation as today). Communities are detected on read from the
    pages the read holds (cheap and pure); only a changed member hash regenerates its overview
    (`KnowledgeCommunityNarrative.plan`). Detection above 4,096 linked identities is refused today; a library past that
    needs its own decision, and this design does not change it.
  - **Bounds.** Per page: the existing per-page claim and evidence caps with an explicit "more" line when an entity
    exceeds them (an open risk below). Per scope: the index lists entity IDs and digests only, so its size is
    proportional to the number of entities, capped at a stated limit and refused beyond it, never truncated.
  - **Migration and rollback.** The old per-scope blob stays readable; a read prefers pages, falls back to the blob,
    then to a rebuild. Nothing deletes the blob until a release after the page rows have shipped, and
    "Delete Knowledge" (K2.8) and `LibraryEraser` are extended to delete the new rows in the same change that adds them.
  - **Tests it needs.** Fault-injection around the upsert transaction (the `beforeSave` seam) so a failed save keeps the
    previous pages and the outbox; a merge and an undo whose group crosses the dirty set; a deletion purging the pages
    of a removed entity; "incremental equals full rebuild" as a property over a generated corpus (the published pages
    after any sequence of commits equal a fresh full projection); a stale worker rejected; and an index past its
    limit refused.
  - **Decided (owner, 2026-12-11).** (1) A new `KurnSchemaV8` with the page rows as their own entity (V7, shipped as
    1.6.0, is frozen first). (2) The index is capped at the projector's 2,048 entities and refuses more, never
    truncates; K8.4's measurements decide any raise. (3) The first release keeps the per-scope blob for scopes of at
    most 16 meetings and uses page rows only above that, so the new path cannot affect today's libraries. Order of
    work: V8 schema and the frozen V7 with its migration test; the pure KurnCore digest and dirty-set types; the
    store's page upsert and index; the dirty set in the outbox; the read path and fallback; deletion and erase.
  - **Built so far.** `KurnSchemaV8` with the `KnowledgePageProjection` row (nothing reads or writes it yet; every purge
    and "Delete all data" remove it) and, in KurnCore, `KnowledgePageDigest` (the page digest the search cache already
    used, now one public definition), `KnowledgeDirtySet` (named entities or everything; unknown, unreadable and
    over-limit read as everything, never empty; closing over merge groups) and `KnowledgePageIndex` (per-scope digests
    only, refused past 2,048 entities, and the plan that upserts, deletes or keeps pages). The store's page upsert
    (`KnowledgePageRows`, `KnowledgeStore.publishWikiPages`/`storedWikiPage`) writes the pages of a dirty set in one
    transaction, after rechecking the expected sources and policy, and a failed save keeps the previous pages. There is no
    separate index job: the index is derived from the scope's page rows (their `claimDigest`), so nothing that enumerates
    `.projection` jobs sees a second kind. The scope key joins the scope, the meeting set and the policy revision, and a
    publication drops rows of the same sources under an older policy. It reads only the meetings `sources` accepts
    (16 today), so nothing calls it yet. The dirty set is recorded in the outbox: `KnowledgeRevision.dirtyEntitiesData` (an optional
    `KnowledgeDirtySet` JSON, added inside the unreleased V8 so no new stage) is written in the same transaction as a
    compilation commit (subjects and objects of the assertions it adds or retracts) and as a merge or its undo (both
    identities), each closed over merge groups; a missing, unreadable or unbounded set reads as everything, and a deletion
    bump stays unset (it is not pending). `KnowledgeWikiOutboxRows.pendingDirtySet` unions the pending revisions. `KnowledgeStore.publishPendingWikiPages` publishes exactly the pages
    those revisions dirtied and acknowledges the revisions the sources cover in the same transaction (a failed save keeps them pending);
    `currentWikiPage` returns the stored page only when its digest equals the freshly projected one, else the projected page
    (an unknown entity is refused as `scopeDenied`). The K8.5 reader and Settings call them; deleting the per-scope blob is not built. *Per-page bound done:* a stored page keeps its first `KnowledgeWikiPage.storedEntryLimit` (400) claims in section order and says how many it left out (`omittedClaims`, in the digest of a bounded copy only, so every complete page keeps its digest); it is halved further only while its bytes pass `pageByteLimit`, and refused (`projectionLimit`) only when not even one claim fits, so one huge entity no longer stops the publication of every other page (`KnowledgePageRows.storedForm`). A narrative citing a left-out claim is dropped. The stored row's digest is the bounded form's, and `currentWikiPage` compares it with the stored form of the fresh page. The library list counts every claim (`claimCount`), the page view, `get_library_entity` and the Markdown say how many are not shown, and "Explore relations" reads the rest from the meetings (its scope comes from the claims a bounded page still shows).
- **K8.4 · Tools and brief for a library.** `knowledge_brief` reads the index (busiest entities, open actions,
  latest changes) instead of a snapshot; list tools page; every answer says how many meetings the scope covers and
  how many of them are compiled (`get_coverage`), so "absent" is never read as "never said" at library scale.
  Started: every knowledge tool's footer reads `revision: R; meetings: N; with knowledge: M` (`KnowledgeBrowserRead.meetingsWithKnowledge`,
  the selected meetings holding a visible claim; omitted for an entity read, which cannot say). *Library tier done:* a run whose selected meetings pass the 16 the scoped tools read (up to 256, the newest by date, `ChatKnowledgeGate.newest`) takes the same `answerSynthesis` decision, consent and live controls (`ChatKnowledgeGate.libraryMeetings`) and offers two tools over the stored entity pages (`ChatKnowledgeLibraryTools`: `search_library`, the busiest first or by name, paged; `get_library_entity`, claims with their first passage) and a `knowledge_brief` read from the stored rows (`ChatKnowledgeLibraryBrief`, no claim loaded), under `HarnessChatService.knowledgeLibraryPolicy`. Relationships, timeline, comparison, communities, `get_evidence` and `get_coverage` stay scoped to 16 meetings; open actions and latest changes are not in the library brief; no stored page means no answer (pages are published from Settings, Wiki, Whole library, never by a chat tool). The entity listing decodes every stored page of the scope — measured at the bound (debug build, iPhone 17 Pro simulator, `KnowledgeLibraryScaleTests`, 256 meetings / 2,048 pages of 5–40 claims): the first `entities` listing is ~1.65 s of which ~1.28 s is JSON decoding and ~43 ms the fetch; the per-scope in-memory header cache (keyed by scope, row count, newest `updatedAt`) brings warm listings, queries and `search_library` to ~0.2–0.5 s, `libraryStatus` ~0.13 s and `get_library_entity` ~0.18 s.
- **K8.5 · Reader and Settings.** *Store layer done:* `KnowledgeSourceSet.libraryMaximumMeetings` (256) lifts the cap
  for the page-row path only (publish, read, listing); `KnowledgeStore.libraryEntities` pages the stored entities
  (name, kind, claim count, read from the page rows without touching a claim), `libraryProjectionToken` reads the sources
  and policy a publication rechecks, and the whole-snapshot readers, search, prompts and tools keep 16. A full
  rebuild of a library past the projector's bounds is still refused, so pages are published from named dirty sets.
  *Reader done:* the source picker offers "Read the whole library" (`KnowledgeWholeLibraryView`, `KnowledgeLibraryViewModel`,
  `KnowledgeLibraryCoordinator`). It takes the newest allowed meetings up to 256, publishes the pending pages on open,
  lists the stored entities 50 at a time and opens one page on its own (`currentWikiPage`, rebuilt from its claims when the row
  is stale). A library page shows its claims, notes and sources as text and offers no timeline, graph, comparison or evidence
  link, because those routes read a chosen set of up to 16 meetings. A feature turned off, a scope change or a late read drops
  the result. Settings → Wiki has a "Whole library" section (`KnowledgeLibraryStatusSection`, `KnowledgePageRows.status`): pages stored for the
  newest meetings, updates waiting in the outbox (and whether the next one rebuilds every page) and an "Update library pages" button that
  publishes them, counts only, no model. *Search done:* the library list is `.searchable`; `KnowledgePageRows.entities(query:)` keeps the pages KurnCore's `KnowledgeLibraryNameMatch` selects (every query token a prefix of a name or alias token after `normalizedName`, order-free), `total` is the matched count, and a search never republishes (`KnowledgeLibraryViewModel.reload(query:)`). *Explore done:* a library page's "Explore relations" opens the scoped reader on the page's own meetings (`KnowledgeLibraryExplore.scope`: the newest 16 by latest claim time, the rest counted in the scope chip), so graph, timeline, compare and evidence work from a library page without a new read path. *Not built:* the queue's job rows.
  Original scope: Knowledge Home gains a "Whole library" scope next to the explicit picker, loading
  entity pages lazily; Settings shows library coverage and queued work. No new default: whole-library reading stays
  an explicit choice, and an unreadable or oversized scope fails closed.

**Not changed.** Corporate policy, consent and the live re-check before every read and request; deletion
tombstones; transcript revisions as the only evidence anchors; the cap of what one *prompt* may carry stays with
`ContextBudget` and the tool page limits.

**Open risks.** Merge redirects crossing the dirty set (a redirect target outside it must still invalidate its group);
projection cost of entities with thousands of claims (needs a per-page bound with an explicit "more" line); and the
authorization cost of proving origins per fact at library size (`KnowledgeEntityOriginRows.prove` is per
fact today and needs a per-meeting memo before K8.2).

### Cloud transcription models

- **ElevenLabs `scribe_v3`** is in the picker (2026-12-12) but has no row in `docs/pipeline-evaluation.md`:
  dispatch the matrix with `whisperAPI:elevenLabs@scribe_v3` (both diarization choices, AMI + the Portuguese
  corpora) and, if it beats `scribe_v2` as the vendor claims (27% fewer errors), move the "Best quality" preset
  and `defaultTranscriptionModel` to it. Until then nothing defaults to it (I3).

### Topic-aware correction

- Measured on 2026-11-05 (`docs/pipeline-evaluation.md`), on Nemotron Unified:
  no measurable improvement over the corrector it replaced — English still
  +0.54pp worse than no correction (old +0.63pp), Portuguese −0.38pp (old
  −0.68pp). Nemotron reports no confidence, so every segment is sent. Next:
  for engines without confidence, send only segments the critic flagged, and
  re-run the same pair; optionally also reject corrections that delete more
  than a few words, since `CorrectionFaithfulness` only blocks additions.
- Measure the LLM's own run-to-run spread (two identical `correction: only`
  dispatches) before reading a sub-1pp difference between correctors.
- Aggregate substitution/insertion/deletion counts are not printed by the
  harness, only per item; print them so a regression's kind is measurable.
- `CorrectionFaithfulness` uses spelling closeness as its only proxy for
  "sounds like"; a homophone spelled very differently ("sequel" → "SQL") is
  accepted only through the grounded vocabulary. A per-language phonetic key
  would widen what it can verify.
- The critic sees a ≤ 8,000-character sample, not the whole meeting; a term
  that occurs only outside the sampled windows is found only by the batch
  that contains it.

### On-device LLM (`FoundationModelsProvider`)

- **Measure the on-device budgets.** `ContextBudget.onDevice` and
  `FoundationModelsProvider`'s output-token ceiling are conservative first-cut estimates against Apple's
  documented ~4096-token session window, commented as such in the code — not
  measured against real on-device runs the way the transcription pipeline is.
- **Exercise the untested paths.** `LLMTranscriptCorrector` and `WikiService`
  can select the on-device provider through the
  generic factory path, but that has not been exercised or validated the way
  tagging, chat and summaries were.
- **Measure availability.** `SystemLanguageModel.default.availability` depends
  on Apple Intelligence hardware and the user's setting; how often a fresh
  install actually gets a usable on-device provider is unknown, and is what F7
  should be decided against.

### KurnCore

- **`KurnCoreAccelerate`.** `SpeakerClusterRefiner`, `SpeakerIdentityMatcher`
  and `SpeechLevel` stayed in the app because they import `Accelerate`, which
  does not exist on Linux. If picked up, the plan is a second package target
  gated by `#if canImport(Accelerate)` in `Package.swift` so a Linux
  `swift test` never sees it — not a portable rewrite of the `vDSP` calls.
- **Pure presentation types still in `Views/`.** `MarkdownPresentation` (and
  any sibling) is excluded from coverage by living there; move it beside the
  type it presents, as `CLAUDE.md` asks of new code.

### Reliability

The H1–H10 hardening track is closed; its invariants and types are in
`CLAUDE.md` ("Durability & recovery"). What each track left open:

- **Release gate, recurring.** The physical-device matrix in
  `docs/release-physical-checklist.md` (Data Protection, interruptions, route
  changes, background expiry, low storage, thermal/memory, Watch, model
  compilation) — run per release, not a one-off task.
- **Model integrity.** Models installed before verification existed read
  `.unverified` until re-downloaded. Download resume data survives
  backgrounding but not a relaunch, and there is no automatic
  retry-with-backoff.
- **Operation state.** A full operation-state enum (queued / running / paused /
  deferred / retryScheduled / permanentFailure with reason codes and
  `nextAttemptAt`) was deferred — the bounded `automaticResumeAttempts` counter
  over `TranscriptionStatus` suffices until a concrete UI need appears (e.g.
  "retrying in 2 minutes").
- **Network.** A dedicated "waiting / rate-limited" UI; FluidAudio's
  mid-transfer network path changes are unobservable (the library exposes no
  session to preflight against); background cloud upload stays off while
  origin-lock cannot be guaranteed there.
- **Error UX.** Retry from the error dialog is wired only where a caller
  passes `onRetry`, and no case maps to `recoverQuarantinedAudio` or
  `exportDiagnostics` yet; a short reference ID shared by an error
  dialog and the reliability-events list (needs widening `errorAlert`'s shared
  binding at ~19 call sites); optimistic-UI rollback; `persist()` and AI-title
  errors are not yet recording-scoped.
- **Untested by construction today.** End-to-end resume of a staged
  summary/wiki against a mocked `LLMProvider` (the `SummaryMapRunner` loop is
  tested in isolation); `TranscriptionService.transcribe` actually throwing
  `transcriptIntegrityFailed` (the gate is tested in isolation); the
  ActivityKit start/end race; Watch command timeouts, reconnect reconciliation
  and intent acceptance (no `WCSession` seam, `KurnWatchUITests` not in CI);
  Keychain migration on a locked device; `ModelStoreOpenFailureClassifier`'s
  `NSError` mappings against a real device failure.
- **Unmeasured constants.** `ResourceScheduler`'s weight table and the
  memory/thermal cooldowns are first-cut estimates, not measurements.
- **CI.** The fault-injection seams exist per component (`ClockProviding`,
  `FakeFileSystem`, `ModelDownloading`, …) but there is no single fault-matrix
  artifact (build-once/test-many is done — see "UI test stability and speed").

### Design and accessibility

The larger UI track is "UI simplification and accessibility (U-track)" above; the
items here that it does not cover:

- **iPad split view needs a hands-on pass.** `ContentView`'s
  `NavigationSplitView` on regular width is structurally complete but has never
  been checked on an iPad simulator/device: sidebar balance, collapse/expand in
  Split View and Slide Over, VoiceOver order sidebar → detail.
- **Audit coverage.** `RecorderView` and `FolderFormView` are audited by
  `AccessibilityBaselineUITests` (measurement, not a gate) at Default and AX5;
  the required `AccessibilityAuditUITests` still covers only the list, the
  detail modes + Ask sheet and Settings. Watch VoiceOver is verified manually
  because `KurnWatchUITests` does not run in CI; the Ask sheet's live
  conversation UI only renders against a real provider, so the seeded audit
  sees its no-provider state.
- **After the design review** (`feature/ui-design-review`): confirm on a device
  that no floating/bottom bar overlaps the last list row at AX5 (the baseline
  test had to tap the row's upper area); check the 4 new `.hitRegion` findings
  on the Audio tab's recording-row controls; decide whether the recorder's
  waveform should show a resting pattern when the input is silent (the
  simulator shows a flat line); store screenshots (`fastlane/`,
  `scripts/screenshots`) still show the pre-review UI and must be recaptured
  before the next release.

### UI test stability and speed

The flow suites (`KurnUITests/Flows/`) are a required check, so a flake costs a
re-run and a slow one costs every PR. Already in place: identifiers instead of
text, the seeded in-memory store per launch, per-launch name suffixes, no
sleeps, `tapUntilCovered`/`tap(_:until:)` for taps that start a transition,
UIKit animations off and the language pinned to English
(`UITestLaunchOptions`, `FlowUITestCase`), test timeouts in CI, and the
measured `ui-flake-rate` lane. Open, in the order they pay off:

1. **Measure every new flow suite before trusting it.** Dispatch
   `reliability-hardening.yml` on the branch that adds it; 5/5 green attempts
   is the bar the existing suites met. A suite that later flakes is demoted with
   a `-skip-testing` line in `swift.yml` and fixed, never retried into green.
2. **Build once, test many** (done). `build-for-testing` compiles the app and
   test bundles once and uploads the products and `.xctestrun`; `unit-tests`
   and both `ui-tests` shards run `test-without-building`. A UI shard used to
   spend about 15 minutes compiling beside its booted simulator.
3. **Fewer launches per suite.** Each test relaunches the app (~10–15 s on a
   CI runner); checks that share a screen belong in one test, as
   `testMeetingDetailTabs` already does for the audit. Separate tests only
   where a failure would otherwise hide the next check.
4. **Rebalance the shards from measured times** (done). `main` ran about
   1,020 s of tests against 620 s in `flows`; `AttachmentDeleteFlowUITests`
   and `BulkSelectionFlowUITests` (about 200 s together) moved to `flows`.
   Re-measure when a suite is added: `MeetingKnowledgeUITests` alone is
   about 490 s of `main`.
5. **Replace the remaining text handles.** Menu-picker options, segmented
   segments ("Single file") and the selection title ("Selected: N") are still
   matched by their en string, because SwiftUI does not surface an identifier
   set on a picker option. A custom `Menu` of identified `Button`s, or an
   `accessibilityValue` on the title, would remove the last locale coupling.

Deliberately not used: `-retry-tests-on-failure`. It would turn a flaky test
green on its second attempt and hide exactly the signal the flake-rate lane
exists to count.

### Test coverage

Every in-scope layer is above the 80% target and the floor ratchets
(`Tools/coverage_floor.json`). Still below the target at file level:
`RecorderViewModel` (~74%) and the core of `TranscriptionCoordinator` (~76%).
Changes to `TranscriptionService` or `AudioRecorderService` seams should run the
Thread Sanitizer lane (`reliability-hardening.yml`) before merge.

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

1. **K0–K6 · Knowledge Engine, then K7.** The wiki refactor above is built
   through K6; what remains is device validation and the K5.4 benchmark. K7
   starts with K7.0, which decides the order of the rest. Of the Graphiti
   follow-ups, G1, G3, G4 and G5 are done or closed; G2 is built but returned no `knownEntity` in any
   holdout run and needs its diagnosis. What the K-track still needs is listed under K7.6 and K8.
   F2 can run in parallel — they share no code.
2. **F2 · Meeting glossary.** Its WER effect is measurable, and the pure half
   is verifiable on Linux.
3. **F4 · Calendar context.** Feeds F2 real names and supplies the candidate
   names cross-meeting voice matching lacks.
4. **F5 · Reminders and F6 · Import.** Independent of each other and of the
   rest; slot them in as room appears. F6 widens the capture surface, so it
   lands with the same fault-injection discipline as capture itself.
5. **U0–U5 · UI simplification and accessibility.** U0, U0b (as a prototype
   review), most of U1, U2 and U2b 1–4 and U3 landed with the design review on
   `feature/ui-design-review`; what remains is U1.6/U1.8, U2b 5–7, U4 and U5.
6. **D4's decision.** The per-file measurement is recorded (`docs/pipeline-evaluation.md`, "D4 per file"); what is left is removing sherpa-onnx and deciding Nemotron 3's place.
7. **Reassess F7–F10.** F7 after the on-device availability number exists.

The follow-ups above are picked up opportunistically, ahead of any feature that
widens the surface they concern.
