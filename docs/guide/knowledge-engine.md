# Knowledge Engine

Part of the developer guide indexed in [`CLAUDE.md`](../../CLAUDE.md). Decisions, extraction, the canonical store, jobs, settings, deletion and library scale.

## Knowledge Engine decisions

The Knowledge Engine (the wiki refactor; what is still open is in `docs/roadmap.md`,
"Knowledge Engine — what is left") follows an external specification (v1.3 with its §20 private-corporate
extension) that is deliberately not kept in the repository. These decisions
hold for every phase; code comments cite this section.

**Naming note (2026-12-21, replacing the 2026-11-22 "Wiki" naming):** the
engine's name is the name the person sees. Every visible string says
**Knowledge** — *Conhecimento*, *Conocimiento*, *Connaissances*, *Conoscenza*,
*Wissen*, 知识 — for the destination, the meeting tab, the reader, the Settings
row and the update action ("Update Knowledge"), so a button that reprocesses
the layer says what it updates. "Wiki" was the name while a per-meeting
article existed beside the layer; with it removed (V9) the word described
nothing. Identifiers and localization keys already used `knowledge` and did not
change (a few keys keep a historical `wiki` in their name, e.g.
`error.wiki_deferred.*`). The Knowledge settings are one `KnowledgeSettingsView`
reached from `settings.link.knowledge`, and the reader opens on this week's
meetings with a scope chip instead of a "Choose sources" empty state. See
"Visual system" for the rule.

- **Canonical facts, projected views** (ADR-001). Attributed, evidence-backed
  assertions and events are the source of truth; the global wiki, the timeline,
  the graph and the search documents are projections of one canonical revision
  and never updated by independent pipelines. Markdown is never the only record
  of a decision, and nothing extracted from a generated page counts as evidence.
- **SwiftData, locally** (ADR-002); **bitemporal from the first schema** (ADR-003:
  valid time and transaction time apart, half-open intervals, explicit
  precision, no "latest meeting wins").
- **Full context first, evidence-grounded** (ADR-004): `ContextBudget` decides
  between the whole transcript and semantic blocks; the strategy and coverage
  are recorded, never a silent truncation; the meeting's summary may
  orient extraction but is never evidence.
- **Knowledge as a primary destination** (ADR-005) and **timeline before graph
  animation** (ADR-006); navigation changes wait for review.
- **Read-only agent access** (ADR-007): knowledge is queried through more
  `AgentTool`s registered in `Application/Agent/Tools/` on the existing
  `NativeHarness`, answering in the compact text form of `ChatSourceToolText`
  with a final revision/coverage/warnings line, not a second harness or JSON
  envelopes. `AgentBudgetPlanner` keeps sizing runs; hop, evidence and node
  bounds are per-tool argument limits. Reading knowledge (pages, timeline,
  graph, search) works offline with no provider; only Ask needs an `AgentModel`.
- **Separate opt-in, default-deny egress** (ADR-008, spec §20.5).
  `AppSettings.knowledgeEnabled` (off by default) gates everything. KurnKnowledge's `KnowledgePolicyEvaluator`
  decides each operation (`KnowledgeOperation`: extraction, page narrative,
  semantic lint, embedding, answer synthesis, export) under the intersection of
  every `KnowledgeProcessingPolicy` in play — workspace, sources, contexts —
  so a derivative inherits the strictest restriction and the most restricted
  `KnowledgeClassification` of its sources. The default policy keeps all work
  on the device and exports nothing; a remote destination needs the policy to
  name the provider, a classification ceiling covering every source, and then
  the user's consent, checked in that order because consent never substitutes
  for corporate authorization. No policy, or no source, is a refusal. Denials
  are a fixed snake-case vocabulary safe for logs, and
  `KnowledgePolicyEvaluator.revisionKey` names the policy revisions every cache
  key must include. It is checked before retrieval, before a prompt is
  assembled, before egress and before export.
- **Closed vocabularies and host-side checks (K1.1).** KurnKnowledge's `Knowledge/`
  holds the canonical layer's persisted vocabularies (`KnowledgeEntityKind`,
  `KnowledgeModality`, `KnowledgePolarity`, `KnowledgeReviewState`,
  `KnowledgeConfidenceBand`, `KnowledgeClaimKind`, `KnowledgeAuthorityStatus`,
  `KnowledgeContextKind`, `KnowledgeOrganizationRole`) — raw values never change
  once shipped, and an unknown term from a model is rejected or queued for
  review, never stored as a free string. `KnowledgePredicate` is the closed
  predicate set with a versioned registry (`registryVersion`, `rule`: allowed
  subject kinds, entity object kinds or value types, symmetry, and whether an
  explicit statement is required — ownership, assignment, influence, adoption);
  `KnowledgePredicate.violation(subjectKind:objectKind:value:)` checks that rule
  and then the value's closed vocabulary (`hasStatus` takes only
  `KnowledgeStatus`, the spec's decision/action/risk states plus open, blocked,
  revised and ready), returning a fixed snake-case `KnowledgeSchemaViolation`.
  `KnowledgeTemporalValue` keeps the stated precision (`yyyy-MM`, `yyyy-MM-dd`,
  an instant in UTC), accepts ASCII digits only and rejects impossible dates; `KnowledgeTypedValue` is the string/number+unit/boolean/date/enum
  object whose wire form always carries the value as a string.
  `KnowledgeEvidenceValidator` checks every citation against the transcript
  revision being compiled — known, distinct segments, contiguous and cited in
  transcript order (so a quote cannot be stitched across a skipped "not" or a
  reordered line), a quote verbatim under a conservative normalization
  (canonical composition, typographic quotes folded, whitespace collapsed;
  case, diacritics and punctuation kept) and a time range whose both ends fall
  inside a cited segment (it may cross a pause between them, never sit in one)
  — and returns a fixed `KnowledgeEvidenceRejection`.
  Quote hashing needs CryptoKit and is the app's job.
- **The canonical store (K1.2, `KurnSchemaV7`).** Ten models in
  `Models/KnowledgeCanonicalModels.swift` (`KnowledgeEntity`, `KnowledgeAssertion`,
  `KnowledgeEvidence`, `KnowledgeEvent`, `KnowledgeRelation`) and
  `Models/KnowledgeOperationalModels.swift` (`KnowledgeJob`, `KnowledgeRevision`,
  `KnowledgeReview`, `KnowledgeContext`, `SourceContextLink`). They relate by persisted
  UUIDs, never by a relationship to `Meeting` or to each other, and store every closed
  vocabulary as its KurnCore raw value (`KnowledgeStoreVocabulary.swift` adds the job,
  review-item and event vocabularies). An assertion keeps valid time as stated
  (`validFromText`/`validToText` at their precision, half-open) apart from transaction
  time (`recordedAt`, `retractedAt`) and records the predicate registry version it was
  checked under; a merged entity is a redirect (`mergedIntoID`); evidence carries the
  transcript fingerprint it cites and `isAvailable` for when that revision is gone.
  `KnowledgeJob.idempotencyKey` and `KnowledgeRevision.number` are unique, and a
  revision is the projection outbox while `projectionPending`. A meeting without a
  `SourceContextLink` is in context `unknown`, so the V6 → V7 stage is lightweight and
  writes nothing. `LibraryEraser` deletes all ten. `KnowledgeStore` (K1.5) is
  their canonical writer. K1.6 wires the shared queue and
  disabled-by-default canonical extraction.
- **Transcript revisions and anchors (K1.3).** KurnKnowledge's
  `KnowledgeTranscriptSnapshot` freezes transcript array order and UUID anchors
  (lowercase strings), and produces versioned, length-prefixed UTF-8 canonical
  bytes over language and every segment's ID, speaker label, exact IEEE time
  and confidence bits, and unnormalized text. Creation dates, pipeline reports
  and speaker display names are not revision inputs. Duplicate IDs, non-finite
  values, inverted/negative or unrepresentable times fail closed; millisecond
  anchors round start down/end up without dropping sub-millisecond spans.
  The app's `KnowledgeTranscriptRevision` hashes those bytes with SHA-256
  (lowercase hex) and resolves evidence only when its fingerprint matches;
  preserving a quote or UUID after an edit never makes an old revision valid.
  `Transcript.knowledgeRevision()` decodes authoritative bytes directly and
  rejects corruption rather than fingerprinting the presentation getter's empty
  fallback. There is no transcript history or new persisted field/migration.
  `KnowledgeStore` recaptures the revision at commit and marks replaced
  evidence unavailable when its source revision is gone. Readers must still
  resolve against the current fingerprint: an edit may precede recompilation.
- **Extraction contract (K1.4).** KurnKnowledge's `KnowledgeExtraction.decode`
  validates the complete version-1 Codable document before it can leave a pass:
  known fields/vocabularies only, local unique references, predicate/object rules,
  stated dates, original contiguous verbatim evidence, cited attribution anchors
  and explicit examined-segment coverage. Models cannot set review state, confer
  human confirmation, or emit merge/context-link operations. Events require a
  supporting assertion with a compatible predicate; a superseded event belongs
  to the object of `supersedes` (the replaced entity). Replies are capped at 2 MB;
  decoding errors expose fixed codes rather than content. **Partial acceptance
  (user decision, 2026-11-22):** a reply that cannot be trusted still rejects the
  whole pass — unknown fields/vocabularies outside an assertion, most assertions malformed (a repair recovers more),
  duplicate or unresolved refs, coverage outside the supplied segments, any fabricated/stitched/misattributed quote in a
  well-formed assertion, on the first attempt — on the repair (user decision, 2026-12-26) a fact whose citation does
  not hold is dropped and the proven ones are kept, unless none is — but (since 2026-12-24) a malformed assertion among well-formed ones
  (`KnowledgeExtractionShape.keepingWellFormedFacts`: a date in words, an unexpected key) and
  a well-formed, cited fact that only breaks a domain rule (predicate/kind/value
  mismatch, inferred where an explicit statement is required, unsupported
  authority status, invalid date) is dropped with its events and the rest of the
  pass is kept (`decodeReport` returns the counts; the service logs them). An omitted `aliases` reads as none. The
  prompt labels segments `s1…sN` per pass and the service maps them back to the
  real IDs before validation; the extraction's output budget follows the model's
  output limit (`TextModelProfile`; 32k cap; 64k on Anthropic), thinking included. On Anthropic the extraction is
  streamed (`AnthropicProvider.chat` with `requiresCompleteJSON`, under `HTTPPolicy.streamingSummary`),
  because every non-streaming Messages call clamps `max_tokens` to
  `AnthropicTextRequest.nonStreamingMaxOutputTokens` (16,384, KurnProviders): the vendor rejects
  a buffered request whose output could run past ten minutes (a 400 at
  `max_tokens` > ~21,333 for a 128k-output model). A stream that ends without a stop
  reason is a lost connection, never a complete reply.
  `Application/Knowledge/KnowledgeExtractionService` is value-in/value-out: K1.6b
  composes it through `KnowledgeCompilationCoordinator`. It accepts an injected `LLMProvider`, `ContextBudget` and live
  authorization callback. Full context goes first when it fits; otherwise
  segment-aligned blocks retain every anchor. Planning reserves half the response
  allowance for assertions/evidence and budgets the UUID coverage list against
  the other half. Both initial and targeted input use the full allowance when
  possible. Provider-reported output truncation permits one split of a pass
  into two smaller passes, never recursive, within the same 64-pass ceiling.
  The effective output allowance follows the provider: Apple extraction reserves
  from its 1,024-token ceiling, including coverage planning and repair/split calls.
  Structured calls ask the Apple adapter to reject unfinished JSON as truncation,
  enabling the bounded split rather than repeating an oversized repair; balanced
  schema errors still use the normal single repair. Prose calls are unaffected.
  Oversized individual segments fail explicitly. One targeted round requests unexamined anchors; a remaining gap
  fails the run. At most 64 extraction passes, each with one fresh repair on a
  schema/validation error (never on transport failure); repair sends only the
  original input and a fixed diagnostic, never echoes the bad reply. Validation
  uses the full original transcript order even for noncontiguous targeted input,
  preventing stitched evidence across omitted segments. Pass-local references
  stay separate for K1.7 entity resolution. Policy/consent is re-evaluated before
  constructing prompts and before each provider call, including repairs; output
  records source fingerprint, strategy, examined anchors and targeted pass count.
  This does not enable cloud processing, write canonical rows, or establish
  semantic extraction accuracy: K0.4 benchmarking remains.
- **Canonical writer and projection outbox (K1.5).** `KnowledgeStore` is a
  `@ModelActor` over the existing protected container. The host must own one
  writer per container; K1.6a's `KnowledgeStoreHost` constructs it off-main,
  lazily and once for its queue; UI
  continues to read through its own context. Only Sendable source snapshots,
  encoded extraction documents and receipts cross its boundary. Each operation
  opens a fresh context, avoiding cached source bytes across commits.
  A source token covers the meeting's complete, UUID-ordered recording set
  (including missing transcripts), transcript identities/fingerprints, recording
  dates and capture state, meeting metadata and the persisted context. Missing,
  corrupt, unready or ambiguously contextualized sources fail closed. Compilation
  must cover every nonempty transcript; each pass is decoded and evidence-checked
  again against persisted source order. Local refs remain separate per pass and
  recording. K1.7 emits lexical review candidates while retaining distinct IDs;
  neither people nor shared names are auto-linked.
  A live authorization callback is awaited immediately before the synchronous
  transaction; persisted context classification cannot lower the host's source
  classification, and a named context policy must be present. Source, policy
  revision and canonical revision are rechecked before mutation. The canonical
  graph, succeeded job, retained attribution/ref-map provenance, coverage and
  `KnowledgeRevision.projectionPending` outbox are saved together; failures roll
  back all rows and retractions. Authoritative JSON (provenance, coverage, aliases,
  typed values and evidence anchors) uses `JSONStorage` envelopes with checksums; unreadable/future job data is refused
  without overwriting its bytes. The injected `beforeSave` seam proves rollback.
  KurnKnowledge's `KnowledgeCompilationIdentity` encodes an unambiguous, reversible
  job key over scope, meeting ID, meeting source fingerprint, extractor version
  and extraction schema version (independent of SwiftData's schema version).
  Completed retries return the original receipt even after an unrelated
  canonical commit or writer recreation. A later compilation in the same scope
  makes the earlier job obsolete: restoring A after A → B cannot replay retracted
  A as current knowledge; it fails explicitly and requires a new generation.
  Replay also requires the original assertions to remain unretracted and
  supported, covering invalidation caused by a compilation in another scope. Changed source or policy is never a replay;
  a completed key under an earlier policy revision is refused and requires an
  explicit rebuild/generation change. Cancelled jobs cannot be committed.
  Recompilation retracts previous machine assertions in its own scope, retaining
  history and human-confirmed assertions whose evidence still resolves. Evidence
  from changed/removed recordings is marked unavailable across scopes and
  unsupported assertions are invalidated. Relations and events remain historical
  records tied to their assertion/revision; readers must filter through them.
  The latest pending projection is durable across reopening. K2.1 publishes
  pages and acknowledges covered revisions in the same transaction, requiring
  the exact current canonical/source/policy snapshot. There is no standalone
  acknowledgement API; a stale worker cannot erase newer work.
  No schema migration or cloud processing is enabled by this boundary.
- **Durable job scheduling (K1.6a).** `KnowledgeJobQueue` is owned by
  `AppEnvironment` and is generic over job kinds; canonical extraction is its one
  producer since the per-meeting article was removed.
  Typed host intents and lease-checked, versioned checkpoints live in
  `KnowledgeJob`, written through the environment's one `KnowledgeStoreHost`.
  A stale worker cannot checkpoint or resurrect erased work. A failed clear keeps
  its original cutoff and publication barrier, retrying on later opportunities.
  Obsolete source/provider cancellations allow a fresh coalesced generation,
  while deliberate cancellations remain final. Deferrals do not
  consume the failure limit; three genuine failures require manual retry.
  `ResourceWorkKind.knowledgeGeneration` reserves 50 units locally or 5 remotely
  (initial estimates); the reservation is released before completion is observed.
  Recording-session start cancels admission/in-flight work before capture starts;
  ending the session permits resume. Backgrounding pauses, foreground activation
  resumes, and automatic admission is capped at five jobs per activation. Direct
  user requests do not silently grant another automatic quota. Deferred original
  user requests remain distinct from fresh permission to override a circuit.
  A launched provider call interrupted remotely requires explicit retry; crashes
  before resource admission can resume. A producer's recovery hook can report its
  output already committed, so a crash between saving the output and completing the
  job does not repeat a paid call. Foreground resume remains authoritative. The optional
  `ai.kurn.knowledge.processing` BG window admits on-device work, and the work of
  a backfill the person confirmed (`KnowledgeQueuedWork.batchID`) with any
  provider: a cloud one only under its automatic grant, checked live as for
  every extraction (user decision, 2026-12-21). It checks protected-data/store
  availability, asks for the network only when such a batch uses a cloud
  provider, and expires cooperatively without late publication or a model
  download. No other cloud work runs in the background.
  The `knowledgeEnabled` flag remains off by default.
- **Canonical extraction producer (K1.6b).** `KnowledgeCompilationCoordinator`
  is retained by `AppEnvironment` and owns the queue's extraction jobs. Successful
  transcription submits canonical work only while `knowledgeEnabled`; there is
  no implicit library backfill or new Settings/navigation UI. The selected
  Knowledge provider/model is captured. A cloud provider is admitted only under
  its automatic grant in the cloud-consent ledger (see "Cloud consent"), checked
  at submission, before every request and in the queue's eligibility, even if an
  injected policy permits more; on-device needs no grant. A cloud run uses the
  `.conservative` context budget, on-device keeps `.onDevice`. No model download
  is triggered. The stable host-owned workspace policy (`localPolicy`) names every
  provider with a grant for `.internal` sources and keeps the default's revision
  (a new grant must not hide Knowledge compiled before it; egress is re-checked
  live against the ledger), and is default-deny without one; named context
  policies must be supplied explicitly, never silently replaced by that default.
  Local scope/control preferences and backfill UI are described in K2.7 below;
  corporate-policy editing remains gated.
  `KnowledgeCompilationIdentity` retains exact v1 keys and adds reversible v2
  keys with a generation digest covering provider configuration, model, policy
  revisions and an explicit rebuild operation UUID. Retries keep their operation
  identity; restoring an obsolete/cancelled compilation requires an explicit
  new rebuild identity rather than silently minting a generation.
  Recording dates are UTC instants; the host does not invent a historical
  capture timezone. Persisted context kind is supplied to extraction.
  Completed recording passes are checkpointed in the protected job, bound to
  its exact source/policy identity and revalidated on restore. An interrupted
  recording restarts; earlier complete recordings do not. Source/context and
  live authorization are rechecked before retrieval, prompts, every call/repair,
  each checkpoint and commit. A changed source/provider/policy discards the old
  intent; disabling the feature defers it. Deleting a meeting purges unfinished
  extraction jobs, preventing late publication; its canonical history is then
  purged through a deletion tombstone ("Knowledge deletion (K2.8)" below).
  Canonical commit requires the running queue lease and saves that same job's
  succeeded state, graph, provenance and projection outbox atomically. Expired
  or erased leases cannot publish or recreate jobs. Generic queue completion
  cannot mark extraction successful, and operational erasure retains succeeded
  canonical provenance. Completed submissions validate replay/current support
  before the terminal shortcut. No schema migration or cloud activation is
  introduced by this integration. Genuine producer failures emit content-free
  `knowledge_compilation` reliability events with operation ID, elapsed time and
  fixed error code; expected deferrals/obsolete intents are not failures.
- **Review-only entity resolution and reversible redirects (K1.7).**
  KurnKnowledge's `KnowledgeEntityResolver` normalizes case/diacritics and whitespace,
  preserves punctuation for exact matching, and records exact-name, alias and
  token-Jaccard features, plus a spelling feature (G1,
  `KnowledgeEntityResolution+Spelling`): one minus the edit distance between the
  names' letters and digits over the longer one's length, measured only for names
  of 6–64 letters and digits with at least 2 bits of character entropy and lengths
  that could reach 0.8, so an ASR misspelling ("Kubernets", "cuber netes",
  "Moreyra") is a candidate while "Alex"/"Alix" is not. A spelling of at least 0.8
  makes a candidate on its own, and the name share of the score takes the stronger
  of the word and spelling similarities. A spelling under 0.8 is neither recorded nor
  scored, and the distance is computed in a band that stops once 0.8 is out of reach.
  `characterSimilarity` is optional on the match so earlier review payloads decode. Different kinds and generic shared words
  alone are excluded. Ties sort by UUID. The external specification's numeric weights
  were unavailable; `experimental-v1` is an explicit, configurable STARTING
  profile, not a reproduction of those numbers or a calibrated probability:
  0.60 exact name + 0.15 alias + 0.25 token similarity, minimum 0.15, top five.
  Every match requires human review, including every person/homonym. The only
  automatic path is K7.6's `knowledgeAutomaticExactLinks` setting (**on by default
  since 2026-12-13**, owner decision: the holdout measured 0 false positives in
  600 negative pairs across two vendors and two seeds; a stored `false` stays
  off): after a commit it links a newly
  introduced entity to exactly one same-named existing entity of the same kind
  (`KnowledgeAutomaticLinking.links`, rule `exactName`) or, when no name matches, to
  exactly one whose aliases carry the new entity's name or vice versa (rule
  `exactAlias`, the resolver's own alias relation), never a person, and never a
  name — or matching alias — of fewer than two tokens (`isGuarded`, bounding
  single-word generic names the holdout did not measure), through the same
  audited/undoable merge rows a review decision uses (`origin: .automaticExactName`
  / `.automaticExactAlias`; the Review inbox's "Linked automatically" list says which);
  ambiguity under either rule stays in review. No other threshold or flag enables automatic linking.
  Canonical commit retains separate UUIDs and stages `mergeCandidate` reviews in
  the same graph/provenance transaction. Candidate origins are restricted to the
  already-authorized meeting, compilation scope and current policy revision.
  Up to 128 historical jobs, 1,024 entities and 128 suggestions are considered;
  truncation and the profile are retained in optional provenance metadata.
  Cross-meeting reads require the host's explicit authorized meeting-ID set
  (up to 16), never just a scope label. Each current source/context passes live
  local policy before origin-bound provenance, names or aliases are returned.
  Unauthorized redirect targets are omitted, with incomplete resolution marked;
  alias unions are scoped views, never destructive writes to the target row.
  `KnowledgeStore.mergeEntities` / `undoEntityMerge` are host-only seams for an
  explicit human decision, not model tools. They check fresh source/policy and
  canonical revision, kind, visible state, all affected inbound origins, cycles
  and depth. Redirects are not path-compressed. Assertions, relations, events,
  evidence and original names/aliases are never reassigned or rewritten.
  Mutation proofs are separate from discovery limits: fresh write snapshots
  contain source tokens only, origin discovery pages through matching jobs, and
  audits pin exact origin job IDs for all affected identities. Undo verifies
  those specific jobs even after 128 newer compilations or 1,024 other entities.
  The edge, versioned/checksummed review audit, candidate state and a new
  projection-outbox revision commit atomically. Operation UUIDs are idempotent;
  undo records its own receipt and reopens its candidate. An undone operation
  cannot accidentally reapply itself. Undo may prove historical origins under
  CURRENT live policy without exposing old-policy names as fresh candidates.
  Unknown/corrupt audit data is refused without overwriting its bytes. The
  extraction pipeline is `knowledge-extractor-v2`; queued older versions are
  discarded rather than relabelled as current work. Existing provenance remains
  readable; no schema migration, navigation or cloud activation is introduced.
  Review UI, broader authorized candidate browsing and holdout calibration stay
  in K2.6/K0.4; numeric/semantic matching accuracy has not been established.
- **Public material is synthetic.** The golden set
  (`Packages/KurnKnowledge/Tests/KurnKnowledgeTests/Fixtures/knowledge/`, format
  `kurn.knowledge-fixture` v1) holds fictional meetings in Portuguese and
  English with stable segment IDs, the entities and assertions a correct
  extraction yields, what it must not assert and which entities it must not
  merge. `KnowledgeFixtureTests` checks that every quote is verbatim in the
  segments it cites, every reference resolves, values use the spec's closed
  vocabularies, organizations are named `Example …`, and each hard case the
  set claims (negation, irony, homonyms, wrong speaker, provisional decisions,
  relative dates, late arrival, reopening, supersession, units, corrected
  transcripts, prompt injection, external contexts, forecasts that are not
  decisions; G4's work that is not ownership, a later assignment, statuses on
  different days, a later restatement) is structurally present: every case names the segments that
  exhibit it (`caseSegments`), each of those is cited as evidence or named by a
  refusal (a refusal must name it for irony, injection, wrong speaker,
  provisional decisions and forecasts), every refusal quotes its tempting span
  verbatim (a planted instruction in full; a corrected value from the earlier
  revision and absent from the current one), every relative-date segment resolves to a date or a month, and a
  reopening is an asserted status change — so removing or rewording the
  segment that makes a case hard fails the suite. Fixtures, screenshots, issues and
  commits never name a real organization or use real meeting content.

Where the checkout makes the specification bend:

| Spec says | The checkout has | Decision |
| --- | --- | --- |
| A separate `KnowledgeHarness` with its own tool loop and JSON envelopes `{data, revision, coverage, …}` | `NativeHarness` (AgentHarness) driving `HarnessChatService`; source tools return compact plain text (`ChatSourceToolText`) because JSON per item cost ~45% of a page | Register knowledge tools as more `AgentTool`s in `Application/Agent/Tools/`; keep the compact text form and add a final `revision: … coverage: … warnings: …` line instead of a JSON envelope. Tool *arguments* stay JSON. No second harness |
| Harness limits of 8 tool calls / 2 hops / 12k context tokens | `AgentBudgetPlanner` sizes 10–48 turns and 20–192 calls from the workload; the context window is resolved per model | Keep the planner; the 2-hop / 20-evidence / 40-node bounds become per-tool argument limits, not run limits |
| A local planner + synthesis call when the provider has no tool calling | Chat requires an `AgentModel`; Apple's on-device model shows `ChatArtifactProviderNotice` | Ask stays agent-only. What must work without a provider is *reading*: Knowledge Home, pages, timeline, graph and lexical/semantic search, all offline |
| Full-context-first extraction for meetings up to 2–3 h | `ContextBudget` already fits a whole transcript per model window, with `SummaryService`'s map/reduce as the overflow path; the on-device model's window is far too small for a full transcript | Reuse `ContextBudget` for the full-vs-blocks decision; the on-device model may run only the blocks strategy, and only once the K1 evaluation shows it meets the gates. No silent truncation: the strategy and coverage are recorded on the job |
| `transcriptRevisionID`, evidence pointing at a transcript revision | `Transcript` has no revision identity and keeps no history; `TranscriptSegment.id` is a UUID that a re-transcription regenerates | K1 adds a revision fingerprint (SHA-256 over the canonical segment encoding) and segment IDs as evidence anchors. With no retained history, evidence from a superseded revision is marked unavailable (spec §12.1 permits this) rather than pretending to be verifiable |
| Single writer `ModelActor` for commits | Coordinators are `@MainActor` over the app's main `ModelContext`; services run off-main on value types | ADR: a `KnowledgeStore` `@ModelActor` on the same container for canonical commits and the projection outbox, with Sendable DTOs at its boundary; UI reads stay on the main context. Measure main-thread fetch cost before adding any second store |
| New models alongside existing ones | `KurnSchemaV6` (1.5.0, the harness session storage) listed the live classes | Done in K1.2: `KurnSchemaV7` (1.6.0) freezes V6, adds the ten knowledge models additively through a lightweight stage, and `SchemaV6MigrationTests` writes every V6 entity |
| Graph as SwiftData relations | `Meeting` cascades its derived artifacts; there is no shared-entity model yet | Entities, assertions and evidence relate by persisted UUIDs, never by `@Relationship` to `Meeting` (no blind cascade across shared entities, spec §13). Deletion is explicit: `MeetingLibrary` commits a tombstone with each meeting or transcribed-recording deletion, `KnowledgeDeletionCoordinator` purges it, and `LibraryEraser` removes every knowledge row ("Knowledge deletion (K2.8)") |
| Typed `AppRoute` and `kurn://entity/…` deep links | The app deliberately declares no URL scheme (any app could open one, see "Cross-device control") | Typed in-process routes only; Markdown links in generated pages resolve through a router that accepts `entity:`/`evidence:` IDs and nothing else, consistent with `MarkdownPresentation` disabling links. No registered URL scheme |
| Embeddings and hybrid retrieval | `SemanticSearchService.hybridSearch` (on-device `NLContextualEmbedding` + BM25 + RRF) over `SemanticChunk` | Extend the same index with typed documents (page, assertion, event, alias) carrying `modelIdentifier`; no cloud embeddings, so no extra consent for indexing |
| Export bundle (JSONL, Markdown, GraphML) | Meeting export via share sheet (`MeetingExport`, `DocumentExport`) | Knowledge export (K6.2) is off by default (`AppSettings.knowledgeExportEnabled`, which sets the local policy's `exportAllowed` and `.export`); the browser saves a `kurn.knowledge-export` JSON bundle through `fileExporter`, with no generic share sheet |
| Settings → Knowledge with provider, scope, backfill | Settings → Wiki (`WikiSettingsView`) with the per-meeting article's toggle and bulk missing/rebuild | Settings → Knowledge (shown as Wiki until 2026-12-21); the per-meeting article and its settings were removed (V9) |
| `ProcessingPolicy`, `KnowledgeWorkspace`, `KnowledgeContext` (§20.1) | Provider consent is per feature (`correctionEnabled`, `knowledgeEnabled`, …); the provider circuit breaker gates automatic calls | One workspace in `mode=privateCorporate`; `KnowledgeProcessingPolicy` (KurnCore, pure) evaluates destination × operation × classification and is checked before retrieval, prompt assembly, egress and export. Folders are not ACLs |

## Knowledge known entities (G2)

Each meeting used to mint its own "Portal". An extraction pass now also sees a bounded list of entities other meetings
already compiled (`context.knownEntities`, under per-pass IDs `k1`…`kN` mapped back like segment aliases), and an entity
may answer `knownEntity` with one of them. Sending those names is egress of material derived from other meetings, so
(user decision, 2026-12-06) it is allowed under the same consent as the extraction itself: a cloud provider only with its
automatic grant (the Knowledge permission in Privacy & Cloud), on-device always.

- **Which meetings.** `KnowledgeStore.knownEntities` (`KnowledgeKnownEntityRows`) takes other meetings of the scope with a
  succeeded extraction, newest first, at most `KnowledgeSourceSet.maximumMeetings`, each allowed by the Knowledge
  controls and passing `KnowledgeStoreRows.authorize` for the destination with its own context classification and policy;
  their classifications join the live authorization of every request that carries the list. Entities come from the
  existing origin-bound pool (current policy, visible, merges folded). A failed read offers nothing and the extraction
  runs as before.
- **Which entities.** KurnKnowledge's `KnowledgeKnownEntities.select` keeps only entities whose name, an alias or a
  distinctive word of the name (5+ characters) occurs in the recording's transcript, best mention first, at most 64
  (12 on-device), names over 80 characters never offered, 3 aliases each. An entity this meeting never mentions is
  never sent.
- **Contract.** `knownEntity` is an optional entity key. Decoding at extraction checks it against what was offered: an
  ID not offered rejects the pass (unresolved reference, so one repair); one of another kind is dropped and the entity
  kept. The commit re-decodes with no offer list and checks the target in the store instead.
- **Never a merge.** At commit the allocator follows the target through merges; a visible identity of the same kind
  becomes a `mergeCandidate` review (`KnowledgeEntityResolver.knownReference`: lexical features as usual, score at least
  the exact-name weight, `knownReference: true`), a missing, hidden or other-kind one is counted in
  `knownReferencesIgnored`. People included, every link stays a human decision, and the review inbox shows it only
  when the selection proves both identities' origins.

## Global wiki projection (K2.1)

`KnowledgeWikiProjector` in KurnKnowledge builds deterministic structured entity
pages from host-checked assertions. Redirects group views without rewriting
fact or evidence IDs; incoming relationships preserve their direction. Every
claim retains modality, negation, authority, confidence, review state,
attribution, valid-time precision and transaction time. It makes no temporal
state inference or last-mention-wins choice; that remains K3. Sections and
entries have stable ordering. Markdown escapes all untrusted text and emits
only host-owned `entity:`/`evidence:` links, with no registered URL scheme.

`KnowledgeStore.wikiProjectionSnapshot` requires an explicit allowed meeting-ID
set (currently at most 16), live feature/policy authorization for local page
processing, and every persisted context policy. It binds assertions to exact
succeeded compilation provenance in the requested scope/current policy,
revalidates evidence against current transcript bytes, and resolves attribution
through the original segment. Retracted/rejected/unsupported claims and
redirects outside the selected origins do not contribute pages, names or IDs.
Scope strings are not ACLs. Candidate-discovery caps are not projection caps:
entity origin proofs traverse authorized history. Projection bounds are 2,048
entities, 4,096 active source assertions, 16,384 evidence items and an 8 MiB
stored envelope; exceeding them is an explicit refusal, never silent truncation.

`publishWikiProjection` re-reads and compares all inputs, rebuilds pages, and
atomically saves a versioned checksummed projection in a succeeded `.projection`
job's `checkpointData` in the existing protected store. Its stable key covers
scope and selected source IDs. Only revisions whose complete source/scope
dependencies are covered are acknowledged; unrelated and unrecognized work
stays pending. Old-policy work is retired only when a newer succeeded
compilation in the same scope/current policy covers every affected source and
its current fingerprint; no historical canonical rows are deleted. Human
merge/undo coverage is checked against its retained audit.
Invalid output or save failure preserves the previous valid pages and outbox;
unreadable/future payloads are never overwritten. Reads recheck authorization,
policy, source tokens, canonical revision and canonical content before returning
a cached page; stale caches return nil. No provider is needed to build/read.

Optional local narrative output is a versioned list of plain-text paragraphs
with assertion IDs. Each paragraph needs unique citations belonging to that
page; the host renders their evidence links. Missing/foreign/future/oversized
output is refused for the whole publication. This checks citation integrity,
not semantic entailment. Narratives stay visibly separate from attributed
claims and never become canonical evidence. "Rebuild pages" generates them
(`KnowledgeSettingsCoordinator.pageNarratives`): KurnKnowledge's
`KnowledgeNarrativePrompt` shows the model a page's claims (up to 40) as `[c1]`
references and keeps only paragraphs citing them, within the projector limits.
Narratives go to the 24 pages with the most claims, from the Knowledge provider
under the extraction host checks (`narrativeModel`: a cloud provider only with its
automatic grant, `.pageNarrative` evaluated over the meetings' classifications,
checked before every request and again once the scheduler admits it). Generation is best effort: a failed or uncited page
keeps its claims alone. The browser read loads the published narratives and drops
any that no longer validate; the entity page shows them under "Notes", labelled
as generated, above the claims, and Ask reads them with `get_wiki_page`.

## Knowledge maintenance lint (K2.2)

`KnowledgeMaintenanceLinter` in KurnKnowledge returns the v1 Codable maintenance
schema: stable deduplicated finding IDs, closed codes/recommendations, canonical
revision, completeness and per-recording segment examination counts. These are
measured coverage counts, not semantic recall/precision. Broken entity/evidence
links identify only the readable source page; unknown targets never appear in
reports. Stale caches are not inspected for old IDs or counts. Duplicate identity
candidates stay suggestions for human review, with reversed/repeated pairs folded
into one finding. Recommendations never execute merges, deletion or repairs.

`KnowledgeStore.maintenanceReport` is a host-only read API with fresh contexts and
no awaits after authorization. The shared `KnowledgeSourceAuthorization` (also
available as `KnowledgeWikiAuthorization`) checks the local `.semanticLint`
operation independently of `.pageNarrative`, plus the explicit source-ID ACL,
feature flag, inherited classification and persisted context policies. It reads
only the requested scope's source-bound compilations. The latest canonical job
in that scope determines coverage; an old policy/fingerprint is an explicit gap.
Invalid/duplicate/unknown examined anchors cannot count as complete coverage.
Only current visible, unmerged entities without a readable evidence-backed claim
are orphan candidates; historical identities retained by recompilation are not
reported as garbage. Selected candidate subject envelopes and current source/
policy/entity bindings are verified before reading review payloads.

The report contains no names, quotes, prompts, Markdown or free-form error text.
Canonical corruption produces an incomplete report and suppresses speculative
identity/page details; unrecognized future selected schemas are refused without
rewriting bytes. Unselected review subjects disclose no IDs, payloads or counts
and cannot block this scope on their schema. Well-formed but broken projection
pages can be diagnosed through the envelope-only reader; normal wiki reads still
require full validation. No job/review/page/canonical/outbox state changes during
inspection. Reports are freshly computed, never a cached authority for later
reads or repair. The JSON maintenance contract does not change SwiftData schema.

Limits fail explicitly rather than returning a clean truncated report: 16 source
meetings, 4,096 succeeded jobs examined per source, existing wiki entity/fact/
evidence limits, 1,024 recording coverage entries and 8,192 review rows/findings.
This step enables no model calls, semantic LLM lint, egress, automatic scheduling,
new navigation or maintenance UI; the latter remains K2.6–K2.7.

## Knowledge settings and explicit backfill (K2.7)

**Layout (settings review, 2026-12-14).** Settings → Knowledge is organised by task, top to bottom: the switch plus a status
line (`KnowledgeSettingsStatus`: off / compiling n of m / paused / on with or without automatic updates), *New
recordings* (automatic, pause), *Write with* (the Knowledge provider and, for a cloud one, its model), *Which meetings* (scope with "n of m meetings" and
the link to `KnowledgeOlderMeetingsView`), *Whole library*, *Links and export* and *Delete Knowledge*. The per-meeting
article's section (*Meeting pages*, its own switch, writer and bulk actions) was removed with the article. The older-meetings batch is its own screen with
numbered steps (choose, preview, start) whose progress, result and spinners (`KnowledgeSettingsViewModel.runningAction`,
`pagesRebuilt`) sit beside the button that caused them. Identifiers are unchanged; the batch's are reached through
`knowledge.settings.older`.

Settings → Knowledge (`KnowledgeSettingsView`) exposes the separate, off-by-default feature flag, an
opt-in future-transcription trigger, a compilation pause, on-device provider,
source scope/exclusions, explicit batch preview/confirmation, segment coverage
and page rebuilding. Turning Knowledge on never enumerates older meetings or
starts a backfill. The summary provider remains independent, and so can the model:
`AppSettings.knowledgeModel(for:)` is the provider's summary model until the person turns "Same model as summaries and
chat" off and picks one, which extraction and page notes then use while Ask keeps the summary model. Changing it marks
no compiled meeting out of date; canonical cloud
processing is still refused even under an injected permissive policy. Its UI
control and corporate-policy administration remain future reviewed work.

`KnowledgeControls` is a versioned, bounded value stored through observable
`AppSettings` accessors. Missing controls use safe local defaults; wrong types,
corrupt bytes and future versions remain unreadable. Draft revisions and reset
generations prevent stale/ABA writes. Reset turns the feature off, preserves
meeting/canonical data and never falls back to a wider scope silently. All vs
explicitly selected meetings (including an empty selection) are distinct;
exclusions win. Preferences contain IDs/configuration only, not source content.
They narrow the live source ACL without changing corporate policy revisions or
invalidating still-authorized canonical evidence. Reader, search, playback,
review and source-picker lifecycles invalidate on control changes.

`KnowledgeJobQueue` has per-producer live eligibility and refresh. Pausing or
revoking canonical extraction cannot cancel another kind's active job. Execution
invalidation is separate from the durable cancellation-request epoch, preventing
one producer's settings update from stranding another producer's cancellation
barrier. Publication checks the active execution epoch and live source/provider
permissions. The automatic toggle governs new transcription triggers; already
approved pending jobs may resume, with Pause as the explicit execution stop.

`KnowledgeStore.backfillRead` authorizes an explicit 1–16-meeting selection
before metadata/coverage reads and bounds input to 8 MiB. Preview never enqueues,
repairs, loads a model or calls a provider. It distinguishes current, missing,
no-transcript and explicit-rebuild cases, including a restored source whose normal
identity was already cancelled, for the Knowledge provider in use (on-device or
cloud). On-device provider fees are zero; runtime is not estimated as a guarantee.
Unavailable Apple models remain unavailable, with no asset download or cloud
fallback. Source content is never written to preference storage.

**A confirmed batch is durable (user decision, 2026-12-21).** A backfill is one
`KnowledgeBackfillBatch` (KurnKnowledge, pure: the meeting IDs in order, the
`OperationBatchReport` of what each came back with, automatic resends per
meeting, the confirmed `Scope` of the controls, phase running/paused/finished),
stored as the one `KnowledgeJob` of kind `backfill` (`KnowledgeBackfillBatchRows`,
JSONStorage envelope; the queue never runs that kind, and "Delete Knowledge" and
"Delete all data" remove it with the other jobs). It is either the previewed
selection or "all meetings missing Knowledge": every meeting the controls allow
with a transcript, up to 2,000, with no preview — a meeting already current is
passed over when reached, and one compiled and then changed gets the batch's own
rebuild generation. `KnowledgeSettingsCoordinator+Batch` runs it one meeting at a
time through the ordinary explicit `compile` (every authorization check, with the
fresh source fingerprint as the expectation), tagging its work with the batch, and
saves the batch after every meeting before showing it (saves are chained; the first
save of a batch precedes showing it). It resumes on launch and activation
(`KurnApp`), and in the background window (`KnowledgeBackgroundWorkRunner`, which
the scheduler drives through `BackgroundKnowledgeWork`); in the background without
a window, during a recording, while paused or while the provider's circuit is open
it waits instead of reporting the meeting skipped. A meeting interrupted mid-request
is sent again on its own once for a cloud provider (the request may already have
reached it), up to three times on device; after that it is left for Retry.
Another provider, meeting scope or reset, Knowledge turned off or the automatic
grant withdrawn ends the batch with that reason, never by skipping every meeting.
Pause takes effect after the meeting in progress; Cancel stops it (nothing is
published). A finished batch
names every meeting it left undone and "Try again only the ones not done" starts a new batch with just those
(`retryNotDone`); one the queue finished on its own afterwards is counted as done (`settleFinishedLater`). A reply that
breaks the extraction contract does not open the provider's circuit. A batch that finishes out of sight posts one local notification with
counts only (`KnowledgeBatchAlert`, provisional authorization). A failed save
stops the runner and offers only to clear the batch; meetings already compiled
keep their Knowledge.
While it runs, the section counts the time on the meeting being compiled and, once one was compiled, estimates the rest
(KurnKnowledge's `KnowledgeBatchPace`: the average compiled meeting times those left; never stored).

`KnowledgeSettingsViewModel` owns asynchronous presentation, request epochs,
source/control checks and recoverable errors; stale/cancelled responses cannot
restore metadata after invalidation. The native view only binds controls and
forwards user actions. Scope-edit transformations live in tested KurnCore values.

Page rebuilding uses the existing fresh projection snapshot/publication boundary
without an LLM. Coverage reports examined segments, not accuracy or semantic
recall. Seven languages cover the controls, safe-reset notice, scope editor,
preview, local-cost confirmation, the batch status and its notification. Synthetic UI captures use a
separate in-memory store; no real sources or paid calls are involved. "Delete
Knowledge" goes through K2.8's resumable purge (below). No canonical schema
migration is introduced.

## Knowledge deletion (K2.8)

Knowledge relates to meetings by UUID, so no cascade reaches it; deletion is a
durable **tombstone** plus a purge. A tombstone is a `KnowledgeJob` of the
existing `.deletion` kind (no schema change): `KnowledgeDeletionRows` keys it
`knowledge.deletion.v1:<scope>:<id>` and stores its `KnowledgeDeletionScope` in
`strategyRaw` (raw values never change). `MeetingLibrary` inserts it in the SAME
journaled commit that deletes a meeting (`.meeting`) or a recording that had a
transcript (`.source`), so a process death between the two cannot leave rows
quoting a deleted transcript. "Delete Knowledge" in Settings → Knowledge saves a
`.corpus` tombstone first, re-authenticates through `SensitiveActionAuthorizer`
like "Delete all data", and interrupts only an active canonical extraction
(`KnowledgeJobQueue.refresh(kind:)` is producer-scoped, so another kind's job is
not cut off).

`KnowledgeDeletionCoordinator` (built by `AppComposition`) drains tombstones at
launch, on activation and after any store save (the save notification is only a
signal), coalescing requests. `KnowledgeStore.purgeNextDeletion` handles the
oldest tombstone in one transaction: the canonical rows, the cache removals, a
revision bump and the tombstone's own deletion commit in one save, and a failed
save (fault seam `beforeSave`) or a process death leaves all of it for the next
drain. Failures record a content-free `knowledge_deletion` reliability event once
per code per process; an unknown scope or pipeline is refused, never dropped.

- **Ask question set and scorer (K0.4/K5.4).** `Fixtures/knowledge-questions/questions.json`
  (format `kurn.knowledge-questions` v1, synthetic, Portuguese and English) asks questions over
  the golden fixtures. For each one it lists the assertion refs a correct answer states, the
  `mustNotAssert` entries it must not state, whether it must decline, and the `source/segment` IDs
  it may cite. KurnKnowledge's `KnowledgeAnswerScorer` scores an answer for precision, recall, tempting
  claims stated, refusal honoured and resolvable citations, and summarizes a run so Ask variants
  can be compared. `KnowledgeQuestionFixtureTests` checks every reference against its fixture, that
  an oracle answer scores perfectly and that declining everything does not. K7.0 adds temporal multi-hop questions (`traits`
  such as `multiHop`, `asOf`, `lateArrival`, `deadlineMoved`, plus `hops`) over the `en-moved-deadline` fixture and
  the existing ones, and `KnowledgeAskFailureClassifier` (KurnKnowledge) sorts a failed answer into
  `KnowledgeAskFailureClass` — `extraction`, `island`, `lostHop` or `temporal`, tried from the cause furthest
  upstream — so the K7 steps are ordered by measured failures, not guessed ones. Running variants A–F
  on a device to produce observations is still to do.
- **Meeting/source:** every assertion, event and evidence row of that meeting,
  their relations and all its extraction jobs (provenance included). Entities
  named by its provenance, assertions or events are removed unless another
  source's assertion or event still names them. A survivor merged into a
  removed identity has its redirect cleared; its own name, aliases and claims
  are untouched. Reviews whose subjects include a removed entity, or whose
  candidate/merge audit names the meeting, are removed. Page caches whose source
  set includes it are removed, as is any cache that cannot be decoded (it cannot
  prove it excludes the source). `.meeting` also removes the meeting's
  `SourceContextLink`; `.source` keeps it, because the meeting remains and can be
  recompiled from its other recordings (passes are per recording, but
  provenance and entity origins are per compilation, so the whole meeting is
  purged rather than a partial job rewritten).
- **Corpus:** all entities, assertions, evidence, events, relations, reviews and
  every job but deletion tombstones; meetings, contexts and links are kept. Other tombstones are kept and purged after it, since only
  a meeting's own purge removes its context link.
- **Revisions** are content-free and kept: a revision whose job or merge audit
  was removed stops waiting for projection (it could never be acknowledged),
  and a new revision (`policyRevisionKey` = `knowledge-deletion-v1`, not
  pending) makes every page, search or review snapshot taken before the purge
  stale. The search index is in-memory only, so the bump is its purge.

`LibraryEraser` still deletes every knowledge row, tombstones included.

## Whole-library reader (K8.3–K8.5)

Above 16 meetings the reader does not take a snapshot; it reads stored entity pages. `KurnSchemaV8`'s
`KnowledgePageProjection` row holds one page per entity under a scope key (scope + meeting set + policy revision)
with its `claimDigest` (KurnKnowledge `KnowledgePageDigest`, over the page's claims, never the global revision), and
`KnowledgePageRows.publish` upserts the pages of a `KnowledgeDirtySet` in one transaction after rechecking sources
and policy (a failed save keeps the previous pages). The dirty set is recorded in the outbox
(`KnowledgeRevision.dirtyEntitiesData`, written with every compilation commit, merge and undo, closed over merge
groups; a missing or unbounded set reads as everything, never empty), and `publishPendingWikiPages` publishes exactly
what the pending revisions dirtied and acknowledges them in the same transaction. `currentWikiPage` returns the stored
page only when its digest equals the freshly projected one. Scopes of at most 16 meetings keep the per-scope blob;
the page-row path serves only libraries past it, up to `KnowledgeSourceSet.libraryMaximumMeetings` (256).

The source picker offers "Read the whole library" (`KnowledgeWholeLibraryView`, `KnowledgeLibraryViewModel`,
`KnowledgeLibraryCoordinator`): the newest allowed meetings up to 256, pending pages published once on open, the
stored entities listed 50 at a time from the page rows (`KnowledgePageRows.entities`: name, kind and claim count,
no claim read), each page opened on its own. The decoded name/kind/claim-count headers are cached in memory per
scope, keyed by the scope key plus the stored row count and newest `updatedAt`, so a session's repeated listings
decode each page once and any publication replaces the entry (the first listing at 256 meetings is the decode,
~1.3 s debug; warm listings ~0.4 s — `KnowledgeLibraryScaleTests`). The list is searchable: `entities(query:)` keeps the pages KurnKnowledge's
`KnowledgeLibraryNameMatch` selects — every query token a prefix of some token of the name or an alias after
`KnowledgeEntityResolver.normalizedName`, order-free, so "ori port" finds "Orion portal" — and `total` is the matched
count; the query is passed per call (never stored in the model or a route) and a search reloads without republishing
(`reload(query:)`, 250 ms debounce in the view, late results fenced by the request ID). A library page shows claims,
notes and sources as text and no inline timeline, graph, comparison or evidence link, because those routes read a
chosen set of up to 16 meetings; its "Explore relations" button opens the scoped `KnowledgeBrowserView` on the
A stored page is bounded (`KnowledgeWikiPage.bounded`, `KnowledgePageRows.storedForm`): it keeps its first 400 claims (fewer only while its bytes pass the 8 MiB row limit), says how many it left out (`omittedClaims`, shown by the page view, `get_library_entity` and the Markdown) and the library list still counts every claim; one huge entity never blocks the other pages. page's own meetings instead (`KnowledgeLibraryExplore.scope`: the newest 16 by each meeting's latest claim time, the
omitted count named in the scope chip), straight on the entity page, so every scoped route works from there under
the reader's own authorization; the sheet closes when the feature is turned off or the page becomes unavailable. Settings → Knowledge's "Whole library" section (`KnowledgeLibraryStatusSection`,
`KnowledgePageRows.status`) shows pages stored, revisions waiting (and whether the next publication rebuilds every
page) and an "Update library pages" button; counts only, no model.

**Ask over the library (K8.4).** A run whose selected meetings pass the 16 the scoped tools read (up to 256, the
newest by date, `ChatKnowledgeGate.newest`) takes the same `answerSynthesis` decision, consent and live controls
(`ChatKnowledgeGate.libraryMeetings`) and offers two tools over the stored entity pages (`ChatKnowledgeLibraryTools`):
`search_library` (the busiest entities first, or those a query names, paged) and `get_library_entity` (claims with their
first passage), plus a `knowledge_brief` read from the stored rows (`ChatKnowledgeLibraryBrief`, no claim loaded), under
`HarnessChatService.knowledgeLibraryPolicy`. Relationships, timeline, comparison, communities, `get_evidence` and
`get_coverage` stay scoped to 16 meetings, and open actions and latest changes are not in the library brief. No stored
page means no answer: pages are published from Settings → Knowledge → Whole library, never by a chat tool. Every knowledge
tool's footer reads `revision: R; meetings: N; with knowledge: M` (`KnowledgeBrowserRead.meetingsWithKnowledge`, the
selected meetings holding a visible claim; omitted for an entity read, which cannot say), so "absent" is never read as
"never said" at library scale. Measured timings are in `docs/knowledge-evaluation.md`.

## Knowledge source set (K8.1)

KurnKnowledge's `KnowledgeSourceSet` is the meetings one Knowledge read may draw from: an `explicit` ID set or a
`library` rule from `KnowledgeControls` (exclusions win), resolved against the meetings that exist with their
source tokens. `resolve` refuses an empty result and one above `maximumMeetings` (16, the single constant the
reader, search index, projection, review and Ask gate now share), never truncating. `Resolved` carries the
meetings in UUID order, their tokens and a root digest (FNV-1a over length-prefixed lines, a change detector, not a
security hash); `changedMeetings(from:)` names which meeting moved the root. The scoped readers, tools and projection
still resolve at most 16 meetings; only the stored-page path of K8.3–K8.5 reaches
`libraryMaximumMeetings` (256). A scope string is still no ACL.

## Knowledge entity-indexed reads (K8.2)

`KnowledgeStore.browserRead(entityID:)` reads only the claims of one entity and its merge group, in both
directions (`KnowledgeWikiSourceRows.entitySnapshot`), under the full read's authorization and per-claim proofs, and
`KnowledgeBrowserRead(onlyEntity:)` keeps that one page, without narratives and with `meetingsWithKnowledge` nil
(its footer cannot say). Ask takes it (`ChatKnowledgeTools.narrowedEntity`, falling back to the full read on any
failure) for the tools that answer wholly from one page: `get_entity`, `compare_state` and `trace_influence`;
`ChatKnowledgeEntityReadTests` proves their output equal to the full read's for every entity of the golden fixtures.
`get_timeline`, `list_open_actions` and `get_context_pack` keep the full read even with an `entityID`, each for a
measured reason: the timeline's lifecycle anomalies are judged against the other entities' claims, the action list
scans other entities' pages, and the pack shows the claims between neighbours. `search_knowledge` shares one
`KnowledgeSearchEntityCache` per run. `KnowledgeEntityOriginRows.ProofCache` lives for one read: it memoizes each
job's entity set and, once a meeting's extraction jobs were paged to the end, their IDs (`jobIDsByMeeting`), so a
second `prove` in the same read fetches nothing; a meeting left early because nothing was missing is not recorded.
The reader's own screens still take the full scoped read (home, timeline and graph need every page).
