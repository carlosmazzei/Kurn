# Reading Knowledge

Part of the developer guide indexed in [`CLAUDE.md`](../../CLAUDE.md). Reader, search, review, time, comparison, graph, communities and Knowledge in Ask.

## Meeting detail Knowledge mode (K2.3)

`MeetingDetailMode` is the meeting-local mode catalog. Summary / Transcript /
Audio remain available; the disabled-by-default `knowledgeEnabled` flag adds the
Knowledge mode after Audio (Chat is the Ask sheet, see "Visual system"). This does not change root
navigation; the global navigation prototype/review gate remains K0.5.

`KnowledgeCompilationCoordinator.readMeetingKnowledge` authorizes exactly the
route's meeting ID under live host/local page policy and persisted context
policy, reads the canonical snapshot and computes contributions without a
provider, extraction, projection publication, outbox acknowledgement or writes.
The DTO rejects foreign-meeting assertions; redirect-aware entity contributions
retain original claim IDs, evidence, attribution, modality and negation. Header
counts deduplicate claims by assertion ID and passages by recording, ordered
anchors, time bounds and normalized quote. Distinct evidence-link UUIDs for the
same passage do not inflate its count; identical passages in different recordings
remain distinct. Structured claims show subject, localized predicate and object/
value in their original direction, separately from the quoted evidence.

`MeetingKnowledgeViewModel` clears old data before each read, rejects stale
request completions, cancellation, feature revocation and foreign meeting
results. Presentation is keyed to the current route even before its next task
starts. `MeetingKnowledgeRefreshDriver` treats store saves as invalidation
signals only (no models/notification payloads are read), debounces repeated saves,
and refetches on foreground activation. Access denial/corruption shows generic
unavailable copy without names, counts or raw errors. Disabling the flag hides
the mode/header immediately and returns selection to Recordings.

The tab's empty state (a meeting with no facts yet) offers "Update Knowledge"
(`knowledge.generateNotes`) when the meeting has a transcript and the Knowledge
provider is usable; it runs the same explicit compile as the rest of Knowledge.
The meeting's overflow menu has no wiki items: the per-meeting article they opened
and regenerated was removed (V9).

UI tests opt in through the ephemeral UserDefaults argument domain, seed a
synthetic meeting through the real canonical commit boundary in an in-memory
store, audit the new mode, and retain compact / accessibility-size
screenshots. `app-tests` exports attachments as `ui-review-previews` for PR
review. All seven app languages include the new labels; the existing default-off
four-mode accessibility audit remains in place. Entity/evidence destinations,
review/settings UI and the global Knowledge Home remain later K2 work.

## Scoped Knowledge reader and navigation prototype (K2.4 / K0.5)

Meeting contribution names open `KnowledgeBrowserView`, a separate scoped
reading stack behind `knowledgeEnabled`. Knowledge Home lists entities from
exactly the selected source IDs (currently 1–16); each entity has Overview and
Sources, then evidence detail and a source transcript with the cited anchors
highlighted. Routes hold UUIDs only. No model output or arbitrary URL creates
a destination. Structured claims keep original relation direction, modality,
negation and stated valid-time precision; quotations and source attribution
remain separate. This is a current supported-assertion view, not a temporal
state reducer (K3). The production meeting entry selects that meeting only;
it never expands access to the rest of the library.

`KnowledgeStore.browserRead` awaits live host authorization, then uses one fresh
context with no intervening suspension: existing source/context policy checks,
canonical provenance/evidence validation and redirect-origin proofs precede
source titles and the selected recording's transcript/file reference. A missing,
foreign, stale, rejected or unavailable citation refuses the destination. Home
and pages do not preload transcript DTOs; only an explicitly selected evidence
route receives its source transcript. Reads neither queue work, call a provider,
publish/repair projections nor acknowledge the outbox. No new schema is needed.

`KnowledgeBrowserViewModel` masks results for another source set or evidence
selection, clears on reload and ignores invalidated/cancelled/superseded reads.
Store saves are invalidation signals only, debounced before refetch. Route
changes, closing the reader, feature revocation and scene deactivation stop
playback and clear content; returning active revalidates. Audio is explicit: the evidence card pauses
and resumes, and it is the recordings' own player (slider, ±15 s, speed; no enhanced voice). It is
recording-relative, and checked against fresh evidence before setup and again
after asynchronous player loading. Pending setup cannot resurrect revoked audio
or overlap a newer setup. Setup defers remote transport registration until
authorized playback. The adapter only releases an audio session it has acquired;
opening/refreshing an idle reader cannot stop another consumer's shared session.
Source names are not passed into setup's Now Playing metadata. The reader offers
no native text-copy/export actions that would bypass the corporate export policy.
The fake audio adapter tests these boundaries without opening the
simulator's audio session; real playback remains a physical-device check.

Whether `knowledgeEnabled` is on or off, there is one main screen — the
meetings list in its original stack (the compact stack, or the regular-width
sidebar) — with one unified toolbar (`MeetingsListToolbar`). The bottom bar
holds the four destinations — Library (hidden on regular width where the
persistent sidebar is already visible), Knowledge, Ask and Documents — in one
glass group and, after a flexible `ToolbarSpacer`, the red Record button in its
own (its title gives way to its icon at accessibility text sizes). The
navigation bar pairs a single 3-dot list-options `Menu` (`meetings.actions`:
Filters, Sort and Select) with Settings (`nav.settings`) in one trailing glass
group. Selection mode keeps its bottom Export/Delete, as before. The navigation
review first chose a `TabView` with a custom root bar; it was replaced by this
single screen, so there is no tab bar to hide.

Knowledge opens `KnowledgeLibraryDestination` as a sheet with a Done button:
when `knowledgeEnabled` is off, it explains that Knowledge must be turned on in
Settings and offers an Open Settings button presenting `KnowledgeSettingsView`
directly; when on, it opens the source picker or reader. Ask opens the library
conversation in its existing sheet (`MeetingChatView(meeting: nil)`, the
app-owned conversation; provider/source validation, history, draft and artifact
behaviour are unchanged, and it is offered even with semantic search off, while
without an agent provider the chat offers the choice instead of the composer); Documents opens
`DocumentsListView` as a sheet too, with its artifact detail/create flows. All three close with Done. No chat/provider
capability is enabled by navigation. The list hosts the recording mini bar as
before, and so do the Knowledge, Ask and Documents sheets that cover it
(`hostsRecordingMiniBarInSheet`): there, expanding the recorder closes the
sheet and opens the recorder once the sheet has disappeared, since the recorder
is presented from the root and cannot present over it or during its dismissal.
The Knowledge sheet's source selection belongs to the list
(`knowledgeSourceIDs`), so closing and reopening the sheet keeps it; turning
Knowledge off forgets the selection and shows the disabled-state prompt instead
of dismissing the sheet.

`KnowledgeLibraryDestination` starts without an inferred library source scope.
Its picker requires an explicit selection of up to 16 meetings and disables
additional unchecked rows at that bound. Done applies the draft; Cancel keeps
the current scope. Changing scope recreates the reader and clears old routes,
content and playback. Every read still uses the existing live host/context
policy checks; the picker never turns an accessible meeting title into a grant
for canonical knowledge. Scope is session-local, not a persisted authorization.

`KnowledgeNavigationPrototype` is a DEBUG-only deterministic launch of that same
screen, opened on the Knowledge sheet with the synthetic meeting preselected for
captures (`MeetingsListView.initialKnowledgeSourceIDs`). Ask and Documents are
the real screens rather than preview placeholders. `MeetingKnowledgeUITests`
checks the four places and the record button on one bottom row, artifact access,
the open top controls with Settings apart, retained filters/bucket after Ask,
and explicit Knowledge source selection kept across closing the sheet.
CI exports the captures as `ui-review-previews`; copy is localized in seven
languages. Wider-layout and physical-device recording/audio checks remain part
of release validation.

## Knowledge local search (K2.5)

Knowledge Home has an offline search field over the explicitly selected meetings.
`KnowledgeSearchIndex` projects typed page, alias and assertion documents from the
same freshly authorized, evidence-validated pages used by the reader. IDs retain
those types; assertion documents are per canonical evidence ID, so the matching
snippet and opened passage always agree even for multi-citation claims. A pure
`KnowledgeSearchCorpus` DTO keeps Services independent of the Application reader.
No fabricated recording IDs/timestamps are inserted into transcript
`SemanticChunk`s. Canonical event indexing waits for K3's validated temporal read.
The corpus is disposable memory, not a second persisted canonical/embedding store,
so this stage changes no schema or migration. Limits are explicit: 16 meetings,
8,192 documents, 8 MiB corpus, 256 query characters/1,024 UTF-8 bytes and 40 results.
Oversized input fails closed, never silently indexes only a prefix.

`HybridSearchRanking` in KurnCore supplies the same BM25/RRF engine to transcript
retrieval and typed knowledge retrieval, with stable ties. Knowledge additionally
folds case/accents and ranks literal/name matches, including Chinese substrings.
Names, aliases, structured qualifiers and source quotes are searchable. Snippets
are literal, bounded source quotes/aliases; they are not generated summaries or
Markdown links, and offer no copy/export bypass. Pages/aliases open the scoped
entity reader; assertions open freshly resolved evidence by canonical IDs.

Lexical search works with semantic search disabled and without OS assets. Dense
ranking requires the existing semantic-search opt-in, a separate `.embedding`
policy grant and fresh authorization after resource admission. It uses only
already installed NLContextualEmbedding assets (never `requestAssets`), on-device,
under the shared scheduler. Dense work is all-or-nothing for corpora up to 128
documents/128 KiB; larger corpora and unavailable/invalid vectors keep the entire
lexical corpus. Vectors carry their document/revision and model identifier and
are released with the request; no cloud or model-download path is introduced.

`KnowledgeSearchViewModel` checks source scope, full content/revision and policy
before work, again before embedding, and after asynchronous ranking before
publication. It validates returned document bytes/IDs against the fresh corpus.
Presentation always observes the state even when a different query/scope masks
its content, so publication triggers a SwiftUI redraw. Epochs and cancellation
prevent old queries replacing newer results; query,
source/store/policy, route, feature, semantic-setting and scene changes clear old
results. The search controller stays installed across canonical loading states;
a query revision advances after invalidation so lifecycle/onChange ordering
cannot leave the results permanently loading. Submission dismisses the keyboard
while retaining the query. Seven
languages cover the search prompt and result types; synthetic UI coverage checks
alias → page and quote → evidence with semantic search off.

## Knowledge review inbox (K2.6)

The scoped Knowledge reader opens Review from its native toolbar. It shares
that explicit 1–16 meeting selection, and never enumerates a library-wide inbox.
`KnowledgeReviewRows` authorizes `.semanticLint`, proves entity origin bindings
before showing candidate names/history, and validates canonical passages in a
fresh context. Discovery pages through reviews in batches of 256, caps open, dismissed and merge-history
results independently at 128 each, and labels incomplete scans (16,384-row budget) rather than
blocking a selection on unrelated history. Reads
never insert reviews, acknowledge jobs, repair citations or mutate identities.
Unknown schemas fail closed. Missing, changed or invalid evidence produces an
inspection notice with no unvalidated quote or payload.

Candidates offer **Keep separate**, **Review again**, and a confirmed merge into
the displayed target identity. History exposes the existing audited merge/undo
boundary. `KnowledgeStore.reviewDecision` refetches the inbox, compares the exact
source fingerprints, policy key and canonical revision, checks a separate local
extraction-policy grant, and derives merge endpoints from the authorized review
rather than accepting UI-supplied names/IDs. Merge and undo retain the K1.7 origin,
redirect-graph, incoming-member and audit validation. Dismiss/reopen updates only the existing review state within a freshly
validated transaction; a failed save rolls it back. These metadata-only decisions
preserve the canonical revision, published pages and projection outbox. The
command checks the current review state as well as source/policy/canonical proof;
merges and undo still advance the canonical revision through their audited path.
The view never changes SwiftData directly. No model/provider or automatic identity
linking path is added beyond the K7.6 exact-name rule above, including for
people; experimental match weights are not presented as calibrated confidence.

`KnowledgeReviewProjection` generates deterministic inspection hints for exact
opposing polarities with matching entity/predicate/value/modality/claim kind and
compatible stated intervals, and for dates stated at month precision. A
"possible replacement" hint (G4, `KnowledgeReviewProjection+Replacement`) lists, earlier claim first, two
dated statements of one subject and predicate: a later one naming something else than every statement of the
latest earlier start wholly before it (same-day statements are not ordered, so a restatement beside a handover
never hides it). Always for `assignedTo` (the reducer keeps both assignees); for a single-valued predicate only
when the later one states its own end and the earlier one had not ended before it began (whether the earlier status
resumes). Only established, positive, stated claims count, so work on a project, a proposal, a denial or a
restatement raises none. At most `replacementLimit` (256) are kept, earliest first, and the inbox says it is
limited; they never count toward the 1,024 hints whose excess refuses the review. It does
not select a current truth, infer a day, or rewrite assertions. Dates absent from
the source remain absent. Temporal/event reasoning and resolution follow K3.
Source warning passages open an ID-only evidence route through the fresh reader.
Expanded warning rows bound displayed claims/passages and label truncation.

`KnowledgeReviewViewModel` refetches before publication and before a decision,
rejects mismatched scopes/stale content, prevents duplicate decisions, and guards
late completions with epochs/cancellation. Feature, store, source and scene changes
invalidate visible content and cancel pending work. Seven languages cover the
inbox, native merge confirmation and recoverable errors. Synthetic UI fixtures
exercise keep-separate/reopen, merge/undo and warning → evidence without a model
or network call; physical-device and wider-layout release checks remain open.

## Temporal reducer (K3.1)

KurnKnowledge's `KnowledgeTemporalReducer.state(of:validAt:knownAt:claims:)` answers
"what held for this entity at valid time T, as known at transaction time K". It
is pure and Foundation-only; the host supplies `KnowledgeTemporalClaim`s that already passed
source authorization and evidence checks (the reader's pages), and the timeline, comparison,
late-arrival, graph-evolution and Ask tools all read it.

- **Two clocks, never mixed.** A claim is known when `recordedAt <= knownAt` and
  `knownAt` is before `retractedAt` (half-open). Valid time is the stated
  `validFrom`/`validTo` at its precision, read as a half-open UTC interval
  (`KnowledgeTemporalValue.bounds`: an instant covers its second, a day 24 hours,
  a month the whole month). A meeting imported late changes what is known only
  from its import.
- **Precision is certainty.** A moment inside a bound's stated period gets
  `possible` ("in October" asked about Oct 15), past it `definite`. A claim with
  no `validFrom` is always `possible` and never displaces or conflicts.
- **No last meeting wins.** Single-valued predicates (`singleValued`: `hasStatus`,
  `dueOn`, outgoing only) are reduced by stated start alone: a different
  statement (value or polarity) whose start is wholly after a claim's start
  displaces it — definitely once that start has definitely passed, to
  `possible` while it may have. `recordedAt` and input order decide nothing.
  Other predicates and incoming relations (e.g. being `blocks`'s object) are
  kept per other entity/value, with negation displacing the same way.
- **Tentative claims never establish state.** `tentative` modalities
  (`proposed`, `hypothetical`, `disputed`) are shown as their own holdings
  (`isTentative`, with every supporting `modalities`), never displace or
  conflict with anything, and never merge into an established claim of the
  same value; a later established statement still displaces them (an approval
  ends a proposal).
- **Conflicts are surfaced, not resolved.** Different established statements
  whose stated starts overlap both stay as holdings and add a `Conflict` per
  reason, classified pair by pair (`unordered_values` for different values,
  `contradictory_polarity` for a statement and its negation), so three
  overlapping claims can yield both. Same statements from several meetings
  fold into one holding with every claim ID.
- Output is sorted (predicate, direction, detail, polarity, claim IDs), so it is
  identical for any input order. Known gap: an explicit `validTo` on a later
  status does not end an earlier status by itself. `KnowledgeTemporalReducerTests`
  checks it against the `pt-provisioning-timeline` fixture.

## Lifecycle state machines (K3.2)

KurnKnowledge's `KnowledgeLifecycle` (`decision` for `decisionThread`, `action` for
`actionItem`, `risk`) projects an entity's status history from the claims known
at a transaction time (`project(entityID:knownAt:claims:)`); a status is never
the latest mention. The machines follow `KnowledgeStatus`: a decision is
proposed → approved/rejected/deferred → revised → superseded/revoked (a rejected
or deferred one may be proposed again); an action is proposed → committed →
inProgress → completed/cancelled, reopened explicitly; a risk is identified →
mitigated/accepted/closed, reopened explicitly. A decision is also superseded by
a `supersedes` claim naming it as the replaced entity. Pure and Foundation-only;
like the reducer it reads the claims of the reader's authorized pages, and the timeline and
`list_open_actions` show its findings.

- **Transitions come from stated valid time**, ordered by their stated period.
  A group of changes whose periods overlap (directly or through each other) is
  ordered as a whole by the machine: every order that keeps disjoint periods in
  date order and is a valid path from the status before the group is tried
  (groups above `maximumSearchedGroup`, 6, are not searched). One valid order is
  `lifecycle` (a reopening on the 12th puts "completed in November" first);
  several are `ambiguous` and none is `unresolved`, both reported as anomalies
  and never `definite`. Inside the search a statement of the status already in
  force is a restatement, not a transition, and orders that differ only in
  where a restatement falls count as one; overlapping statements of one status
  are therefore never an order question, while a reopening between two
  completions in one month keeps both cycles.
- **Nothing is dropped.** A forbidden transition is kept and reported
  (`invalid_transition`), as is a status outside the machine
  (`out_of_vocabulary`) and an ambiguous or unresolved order. Hypothetical, disputed or
  proposed claims (except a proposal that something is `proposed`), negated
  claims and undated ones are listed in `setAside` with their reason. A status
  restated right after itself joins the transition it repeats, keeping its
  earliest date.
- `state(at:)` returns the status in force at a valid time: `definite` only when
  its transition has definitely started, the next has definitely not, and
  neither was ordered `ambiguous` or `unresolved`. A transition ordered by the lifecycle is bounded
  by its neighbours. `KnowledgeLifecycleTests` checks the provisioning decision
  (proposed → approved → revised → superseded) and the runbook action
  (completed in November, reopened on the 12th) from the golden fixtures.

## Knowledge timeline (K3.3)

The scoped Knowledge reader opens a Timeline from Knowledge Home
(`KnowledgeBrowserRoute.timeline`, `KnowledgeTimelineView`). It is a projection of
the same authorized, evidence-checked pages the reader shows (KurnKnowledge's
`KnowledgeTimeline.build(pages:filter:)`), never a second store, and reads offline
with no provider.

- **Placed by stated time, shown with recorded time.** Each claim sits in the UTC
  month its stated `validFrom` falls in, shown at its own precision (a month stays
  a month); the meeting it came from and the date it was recorded (the
  assertion's transaction time, `recordedAt`, set when its meeting was compiled
  into knowledge, not the meeting's own date) are shown beside it and never move
  it. Within a month, the earlier stated start comes first, a narrower period
  first when two start together. A stated date after it was recorded is marked
  "planned ahead" (`isAhead`).
- **Unknown dates are kept apart.** A claim with no stated date is listed under
  "No stated date" in recorded order instead of being given one.
- **One entry per claim.** A relation on both entities' pages is shown once.
  Kinds: status, due date, supersession, other relation, other value.
- **Filters** keep chosen kinds (`Filter.showing` never hides the last one) and
  can hide tentative (proposed, hypothetical, disputed) or negated claims;
  filter state is per view and never persisted.
- **Lifecycle findings reach their claims.** K3.2's projection runs per stated
  identity over the claims shown (filters apply afterwards), and each
  `invalid_transition`, `ambiguous_order`, `unresolved_order` or
  `out_of_vocabulary` finding is shown on every claim it names. Nothing is
  resolved or rewritten.
- Rows open the claim's first cited passage through the existing ID-only evidence
  route. `KnowledgeTimelinePresentation` (Application) holds the wording and is
  tested; the view only binds it.
- **Learned later.** A claim whose stated start lies before the UTC day it was recorded carries
  `isLate` and a "Learned later" badge (K3.5's rule, so the period's start decides: a claim stated
  only for "2026-10" and recorded on October 20 is late; a date stated for the recording day, a
  planned-ahead date and an undated claim are not).
- **As said by a meeting.** A second toolbar menu (`knowledge.timeline.asOf`) lists the scope's dated meetings
  (`KnowledgeComparePresentation.meetingChoices`); picking one restricts the pages to what had been said by the end
  of that meeting's day — the source-time clock of K7.1 (`KnowledgeTimelinePresentation.asOf`/`restrict` over
  `KnowledgeObservedTime.restricting`), never transaction time — and a note above the list names the meeting and
  counts the claims hidden, saying how many of them have no meeting day. The choice is per view, never persisted.
- **Group by context.** "Group by context" in the filter menu (offered when the claims were said in more than one
  context) regroups the timeline into one block per context in the Graph Explorer's lane order, each with its own months
  and undated claims (`KnowledgeTimelinePresentation.grouped`, from the read's `meetingContexts`).
- Not yet: a wider-layout (iPad) arrangement of those groups and canonical `KnowledgeEvent` rows (the written events
  live in the projection payload, K7.2).

## Knowledge comparison (K3.4)

An entity page opens "Compare dates" (`KnowledgeBrowserRoute.compare`,
`KnowledgeCompareView`): the entity's state at the end of two days the person
picks, from the same authorized pages the reader shows, offline.

- KurnKnowledge's `KnowledgeStateComparison.compare(entityID:earlier:later:claims:)`
  runs the K3.1 reducer at two `Point`s (a valid time and a transaction time
  each) and lines up their holdings: the same statement at both is
  `unchanged` (with `certaintyChanged` when it is definite at one point and only
  possible at the other); one statement replaced by exactly one other in the
  same slot (another status, a negation) is `changed`; anything else is
  `started` or `ended`, so two conflicting values are never paired into a
  change. Conflicts stay on their side. Output is sorted and independent of
  claim order.
- `Point.endOfDay` is the last second of a stated day (UTC): a claim stated for
  that day is `possible` there, since a day's precision cannot say whether it
  had already happened. The app reads the picked days in the person's calendar
  (`KnowledgeComparePresentation.day`) and orders them.
- "As known on each date" sets each point's transaction time to its own moment,
  so a meeting imported later does not change what was known then; otherwise
  both days are read with everything recorded so far. A page fact's
  `recordedAt` is its assertion's transaction time (when its meeting was
  compiled into knowledge), so "known" means "compiled by then", not "said in a
  meeting by then".
- `KnowledgeStateComparison.claims(from:)` turns pages into temporal claims that
  name the identities the pages show, so a merged identity compares as one.
- **Two recordings.** A segmented "Two days" / "Two recordings" choice: `KnowledgeComparePresentation.compareRecordings`
  keeps one stated day and compares what the store had recorded about it by the end of each of two other days (two
  transaction times on one valid time).
- **Three bases** (`KnowledgeComparePresentation.Basis`, a picker, not a toggle): everything recorded so far,
  as recorded by each day's end (transaction time), or as said by each day's end (source time, K7.1). The last sets
  `KnowledgeStateComparison.Point.saidBefore` (`saying(before:)`), which makes `compare` read only
  the claims `KnowledgeObservedTime.saidBefore` keeps at that point (stated dates stay UTC days, but the bound is the
  start of the next day in the person's calendar, so an evening meeting is on the day shown), so a meeting imported late is known late but said
  early. A menu beside each day picker (`meetingChoices`, from `KnowledgeObservedTime.meetings(in:)`, titled from the
  read) sets that day to the day a meeting was held, which with the third basis is "as known after meeting X".
- Rows read like the reader's claims, in their own direction (an incoming
  `blocks` names the other side first), mark tentative and uncertain holdings,
  show what a change replaced, and open the first cited passage through the
  ID-only evidence route.

## Knowledge source time (K7.1)

A claim has three clocks that are never mixed: stated valid time (`validFrom`/`validTo`), transaction time
(`recordedAt`, when its meeting was compiled into knowledge) and source time (`observedAt`, when it was said).
`KnowledgeWikiSnapshot.Source.observedAt` is the date of the recording its evidence quotes
(`KnowledgeWikiFactRows` reads it from the origin recording; no schema change), optional so a stored snapshot from
before it existed decodes with nil. It rides on `KnowledgeTemporalClaim`, which the reducer ignores, and on
`KnowledgeTimeline.Entry`. The app's timeline row adds "said <date>" before "recorded <date>" only when the two days
differ (a meeting imported late); `get_timeline` prints `said` beside `recorded`, and `get_entity` prints it after the
claim's meeting (that line has no `recorded`). Both only when the source time is known. KurnKnowledge's
`KnowledgeObservedTime.saidBefore(_:in:)` answers "what had been said by then" (an exclusive upper bound, the midnight
that ends a day; claims with an unknown source time left out) so a meeting imported long after it happened is known late but said early;
`KnowledgeObservedTimeTests` checks it, and that the timeline keeps the two dates apart, on the late-import fixtures.
A projection published before this change no longer equals a fresh snapshot, so the generated narratives it cached are
not shown until "Rebuild pages" regenerates them (which needs a provider; without one the page publishes without
narratives). The claims themselves are unaffected: the reader builds them from the canonical rows.
`search_knowledge` and `get_entity` take an optional `as_of` (`yyyy-MM-dd`, UTC): `KnowledgeObservedTime.restricting`
keeps only the claims whose meeting was held before the midnight that ends that UTC day (an exclusive bound, since a
recording keeps fractions of a second), drops every generated narrative (it summarizes
all meetings) and counts what it left out (`said later`, `no known meeting date`), and the tool says so in its header.
It restricts the pages before the search index is built, so a page or alias hit cannot carry a later claim; an entity
with nothing said by then still answers (an empty page), never "unknown", and counts only its own page's claims;
`search_knowledge` counts the whole selection. Names, aliases and merged identities are today's: the day limits the
claims, not the names used to find them. It is source time only: it does not read
the stated validity or what the store had compiled by then (`compare_state`'s `asKnownThen` does). The comparison screen reads it as "as said by each day" and a menu sets a day
to a meeting's day (K3.4); the graph explorer's day modes read only the reducer's two clocks and show no such cut.
`search_knowledge` also takes an optional `focusEntityID` (G3): KurnKnowledge's `KnowledgeSearchReranking.rerank` reorders the
hits offline, with no model, over the same scoped pages. Each keeps its search rank's reciprocal-rank score, gains a bonus
for being within two hops of the focus in the graph (largest at the focus, halved at one hop), and a smaller one by how many
meetings mention its entity; then a greedy maximal marginal relevance halves an entity's next claim for each claim of it
already taken, so one entity's claims do not fill the page (pages and aliases are never lowered). Ties go by document ID, so
the order is the same for any page order. An unknown focus is an argument error; `knowledge_policy` tells the model to pass
the entity it is working on. Whether it saves tool calls on the K7.0 set needs a paid run.
The chat's `as_of` ends the day at the UTC midnight (a stated day, like every date there), while the comparison screen
ends the day the person picked at the end of that day in their own calendar: an evening meeting in Los Angeles is
inside that day's comparison and outside the same date's `as_of`.

## Knowledge derived edges (K7.4)

KurnKnowledge's `KnowledgeInference.derive(from:hops:)` derives relations the graph never
stated, from the graph's own edges and nothing else. Pure and deterministic; it is computed on read
over the pages of one authorized read and shown dotted and off by default (below), never stored: a
stored, checksummed projection like the wiki pages was considered and closed, because at 600 meetings
the derivations cost milliseconds to under a second (`docs/knowledge-evaluation.md`, K6.3), so it is
revisited only if a whole-library graph appears.

- **Two rules.** `transitive_blocks` (`a blocks b`, or `b dependsOn a`, chained) and
  `supersession_chain`. A derived edge is `.inferred`, names its predicate and lists
  `premiseFactIDs` in chain order (at least two); it is never evidence.
- **Only strong premises.** Positive, non-tentative, non-inferred claims between two
  different identities. A negated, proposed, hypothetical, disputed or already inferred
  claim derives nothing. A pair some input claim already speaks to for the rule
  (stated, negated or tentative, either direction of `dependsOn`) gets no derived
  edge, so a chain never contradicts a denial.
- **Bounded and honest.** Chains run at most 4 steps (the shortest chain wins, ties by
  the claim IDs of the premises in order) and the list is capped at 400 edges, in the
  output order, with `isTruncated` set; the walk stops at the bound rather than
  materializing every candidate. An
  identity on a cycle of a rule's premises starts and passes no chain and is reported
  in `cyclic`, never ordered through. Output is identical for any input order.
- **Owner → action → due** (`deriveCommitments(from:)`, over the page facts because a due date is a
  value claim the graph's edges do not carry): an owner is the object of `assignedTo` (action → person)
  or the subject of `owns` (person → action); joined with each `dueOn` date of the action it gives a
  `DerivedCommitment` listing both premises (ownership first). Several owners or several dates give
  every pairing: which date is current is the temporal reducer's decision, never this one's. Same
  premise filter and the same 400 bound as the edges.
- **`same_as` candidates** (`deriveSameAsCandidates(from:profile:)`, over the page entities): identities of one
  kind whose names or aliases look alike, scored by the K1.7 review-only resolver (so the score is the
  experimental one, not a calibrated probability). A candidate is an undirected pair (lower ID first),
  `.inferred`, listing its features (exact name, alias, token similarity, spelling similarity; words alone need a similarity of at least 0.6 under the experimental profile) and always `requiresHumanReview`,
  people included; nothing is merged or stored. Merged identities (redirects) and duplicate IDs are skipped,
  different kinds never match, at most 2,048 identities are compared and the list is capped at 400 pairs, best
  score first, with `isTruncated` set. The scan takes every eligible pair (`eligibleMatches`), not each identity's
  five-name review list, so it knows when it cut; past 25,600 pairs seen it stops and says so. A repeated ID with
  different data keeps the entry that sorts first by name and aliases, never the first in input order. A profile decoded with bad values throws rather than bypass validation.
- **Measured on the golden fixtures** (`KnowledgeInferenceFixtureTests`, recorded, not tuned): no fixture
  chains two blocks/supersedes claims, so no edge is derived from them (and no cycle reported); the only
  `same_as` candidate offered anywhere is the `mustNotMerge` pair itself (Alex / Alex Moreno, score 0.275,
  because "Alex" is a recorded alias of the second): a false positive of the suggestion list, review-only, nothing
  merged; commitments have recall 1 but precision 1/6 on `en-moved-deadline` (six owner × date pairings, one of
  them true at the end by the fixture's narration: Lee → 2026-11-06) and none elsewhere. Multi-hop precision has
  no real-meeting evidence yet.
- **Current commitments** (`deriveCurrentCommitments(from:)`): the same pairings narrowed by stated start. An
  owner claim is replaced by a claim naming another owner whose start is wholly after its own (a later assignment
  ends an earlier one: a decision made here, since the temporal reducer keeps assignments to different people side
  by side), a due date by a different date likewise (the reducer's rule for `dueOn`). Claims with no stated start
  neither replace nor are replaced, a claim with a stated end replaces nothing (the derivation reads no date, so it
  cannot tell whether a week's cover is over; an open later claim still replaces it), `assignedTo` and `owns` naming
  one person do not replace each other, and recording order decides nothing. On `en-moved-deadline` it yields exactly Lee → 2026-11-06 (precision 1). It is
  still a derived suggestion with the same two premises; the explorer and tools do not show it yet.
- **Shown in Ask, computed on read.** `KnowledgeInference.suggestions(from:touching:)` runs the three
  derivations over the pages of one authorized read (identities as the pages resolve them) and keeps what
  touches the given identities. `get_graph` with `includeInferred` appends, after the stated nodes and
  edges, `derived` edges, `derived commitment` (current owner and due date) and `possible same_as` lines, each
  labelled `modality: inferred` with its premise claim IDs (a candidate says it needs human review and that
  its score is experimental, with the signals behind it). The tool passes its clock, so a claim whose stated period is
  not running then (an assignment that ended, one not begun) is neither an owner nor a replacement. Nothing is stored, so a retracted premise drops its line on the next read
  (premise-retraction invalidation follows from recomputing). Without the flag the output is unchanged.
- **Listed in the Graph Explorer.** With "Show inferred relationships" on, the Explorer adds a Suggestions card
  (`KnowledgeGraphPresentation.suggestions`, tested) under the summary: derived relations, current owners with their due
  date and identities that may be one, for the shown nodes. Each row says how it was reached (inferred from N stated
  claims, or a name match with its experimental score, for the reader's review), and a row that follows from claims
  opens the first one's cited passage through the ID-only evidence route (for a commitment that is the ownership claim; the
  due date's passage is not linked yet). The card is offered only in All and Contexts: the derivations read every claim of
  the read, so a chosen day's known-then cut-offs cannot apply and the day and compare modes show none. A derivation bound
  is announced ("some suggestions may be missing"). They are computed on read, never stored and never merged; only derived relations are drawn on the canvas
  (below), never commitments or name matches. Seven languages cover the card.
- **Drawn dotted on the canvas.** With "Show inferred relationships" on (All and Contexts only, like the card),
  `KnowledgeGraphPresentation.drawingDerived` adds the derived relations whose two ends are both shown nodes to the
  scene (`Scene.derived`, tested): thin dotted lines with an arrowhead beneath the nodes, never counted among the stated
  claims, and listed in the node card and the list with "Inferred, not stated · inferred from N stated claims", the first
  premise's passage opening. Still computed on read from the same pages, so a retracted premise drops its line on the
  next read; the summary sentence gains the count. The derivation runs once per body: the card and the drawing share one
  `Suggestions` value (`drawing(_:using:)`). A derived line between a pair a stated claim already joins bows to a side
  (a quadratic curve), so the two stay two lines; every arrowhead is drawn after the nodes and stops at the centre's
  rectangle instead of under it. The geometry is `KnowledgeGraphGeometry` (Application, tested): the bowed control point and
  the head placed on the curve itself, at the inset from the node, with the curve's direction there.

## Knowledge communities (K7.5)

KurnKnowledge's `KnowledgeCommunities.detect(pages:)` partitions the identities one authorized read's pages tie together.
Pure, deterministic and Foundation-only; the reader's Communities page, the community tools and the stored overviews below read it.

- **Weighted label propagation, in a fixed order.** Nodes are visited in UUID order and adopt the label with the most
  claim weight among their neighbours (a tie keeps the node's own label, otherwise the smallest), for at most 20 rounds
  (`converged` says whether it settled). The weight between two identities is the number of distinct stated claims
  between them. Only strong premises count, as for derived edges: positive, established (not proposed, hypothetical
  or disputed), not inferred, between two different identities. An identity no such claim ties to another belongs to no
  community (`isolatedCount`). Identical for any page order; more than 4,096 linked identities is refused
  (`Failure.tooLarge`), never partitioned from a prefix.
- **A community is a connected membership.** A label can outlive the path that spread it (an identity passes it to two
  groups, then moves to another label), so each label's members are split into the groups the claims between them
  connect: every member of a community reaches every other through its own claims. `Community.memberHash` (FNV-1a over
  the sorted member IDs, 16 hex digits) is its identity, so a community whose members change is another one. It lists
  its members, the stated claims inside it (the premises a future narrative may cite) and up to five leaders by claims
  inside it. It is orientation, never evidence. The hash names the membership only: a kept narrative must still have
  every claim it cites in `claimIDs`, or it is regenerated, because a claim retracted from a triangle changes the
  premises and not the members.
- **Detection is a full pass every time; what is incremental is what costs money.** `changes(from:to:)` reports the
  communities of the new partition whose member hash the old one did not have (their narratives are regenerated), the
  hashes that disappeared (dropped) and the ones both have (kept). A full rebuild is the definition of the result, so
  "incremental equals full rebuild" holds by construction, with no local-update algorithm to prove equivalent.
  `churn(from:to:)` is the share of identities both partitions place that are not in the best-matching community of the
  other (0 to 1, symmetric: a split and a merge both count, a newcomer or a growth does not). It is the larger of the two
  one-sided shares, not their sum, so one reorganisation seen from both sides is not counted twice and a split here with a
  merge there reads as the larger of the two; the bound per added meeting is set against that reading and checked on
  measured libraries, not asserted here.
- **Ask reads them through two tools** (`ChatKnowledgeTools+Communities`): `search_communities` lists the communities of
  the authorized read, largest first, with member and claim counts and the leaders' names and IDs (optionally only those
  with a member a query names, by `resolve_entity`'s matching), and `get_community` reads one by its member hash: members
  with the claims inside, then those claims with the evidence to cite. Both detect on every call over the same pages as
  the other knowledge tools, so nothing is stored, a retracted claim changes the next answer and an ID from an earlier
  answer may be unknown now ("search again"). A read with more than 4,096 linked identities is an error, never a partial
  partition (a backstop: the wiki projection the read comes from already refuses more than 2,048 entities, so a
  selection that large fails the read itself before any community is computed). Their text passes the same neutralizer, and `knowledge_policy` calls a community orientation, never evidence.
- **A community's narrative is cited, bounded and never evidence** (`KnowledgeCommunityNarrative`, KurnKnowledge, pure; generated, stored and
  shown as described below). The prompt shows the model the community's own claims (up to 40, newest first) as
  numbered references `[c1]…` plus its leaders' names, neutralized like every transcript-derived text and called data;
  `parse` keeps only paragraphs citing at least one of those references (so a citation outside the community cannot
  survive), strips the markers and bounds paragraphs (12, 2,048 bytes each, 8,192 in all, 16 citations a paragraph).
  A `Narrative` belongs to one member hash. `isCurrent` is the contract the hash alone cannot give: same hash, same
  schema version and every cited claim still in the community's `claimIDs`, so a claim retracted from a community whose
  members did not change makes its narrative stale. `plan(stored:partition:)` keeps the current narratives, lists the
  communities to regenerate (new, changed in membership or with a lost citation) and the hashes to drop, so cost scales
  with the change and not with the library.
- **Generated, stored and shown (K7.5).** "Rebuild pages" (`KnowledgeSettingsCoordinator.rebuildPages`) also writes the
  community overviews: it detects the communities of the fresh pages, runs `plan(stored:partition:)` against the overviews the
  last publication stored (`KnowledgeStore.storedCommunityNarratives`) and generates only the communities with no current
  one, with at least 3 members, the 12 with the most claims first, through the same provider and `.pageNarrative` checks as
  the page narratives (`narrativeModel`, evaluated before every request and again once the scheduler admits it, so a grant withdrawn meanwhile stops what is
  sent; no usable model keeps what is current and generates nothing).
  They are best effort and stored as the optional `communityNarratives` of the wiki projection (a cache like the page
  narratives: `KnowledgeWikiProjectionRows.currentCommunityNarratives` keeps only those current for the communities the pages
  detect, on publication and on every read). The reader's copy (`readableCommunityNarratives`) needs the sources and the
  policy revision to match but not the global canonical revision, so compiling an unrelated meeting does not hide it. `KnowledgeBrowserRead.communityNarratives` carries them and `get_community`
  prints one first (`- overview n | text | cited assertions`, neutralized, labelled not evidence) only while
  `isCurrent` holds for the community it detects now.
- **Reader page (K7.5, K4 entry point).** Knowledge Home's Explore group offers "Communities" when the scope's pages
  form at least one: `KnowledgeBrowserRoute.communities` lists them largest first (`KnowledgeCommunitiesView`, title =
  up to three leader names, "N members · M claims", a header with the linked and isolated counts and an unsettled note,
  a footnote saying they are orientation, never evidence) and `.community(memberHash)` opens one
  (`KnowledgeCommunityPageView`): the still-current generated overview in the entity page's narrative pattern, the
  members (leaders first, with a Leader chip and "claims inside"), the claims between them (first 50, then a count) and a
  toolbar link into the Graph Explorer centred on the first leader. `KnowledgeCommunityPresentation` (pure) derives
  rows and detail from a partition; `KnowledgeGraphQueryService.partition(in:)` detects it once per scope beside the
  graph index (a refused partition is cached too) and resets it with the scope, so neither home nor title re-run
  label propagation per render. An unknown hash resolves to the reader's unavailable state. Churn is measured
  (`KnowledgeCommunityChurnTests`): 2.4% of placed identities moved per added meeting on average, at most 3
  communities regenerated, with a worst single step of 0.58, so there is no tight per-meeting bound.

## Knowledge late arrivals (K3.5)

An entity page's overview ends with "Revised later" when knowledge recorded after
the fact changed what held on earlier days (`KnowledgeLateArrivalsView`,
`KnowledgeLateArrivalPresentation`). Nothing derived is stored, so there is no
cache to invalidate: "recomputing the affected interval" is computing, on read,
only the stretch of valid time an arrival changed.

- KurnKnowledge's `KnowledgeLateArrival.recompute(entityID:arrivedAt:claims:)` takes
  the claims recorded at one transaction time that name the entity. It needs
  earlier knowledge of the entity and starts at the earliest moment the new
  claims could hold (an undated one reaches back to the entity's earliest stated
  bound). From there it compares the K3.1 state as known just before the arrival
  with the state as known at it (two K3.4 `Point`s on the same valid time) at
  every stated bound that could change it, and keeps the stretches that differ,
  merging neighbours whose differences name the same claims (so a change that
  only grows certain stays one stretch; the last one is open while it lasts).
- An arrival is late only when what it changed starts before the UTC day it was
  recorded on: a status stated for its own recording day revises nothing past.
  `revisions(of:claims:)` lists every late arrival for an entity, oldest first,
  independent of claim order.
- A page holds every claim about its entity in both directions, so the page
  alone is the input. `recordedAt` is the assertion's transaction time (when its
  meeting was compiled into knowledge), so "late" means "compiled after the days
  it changed". Stated days are shown in UTC, the recording date in the person's
  time zone; a stretch's rows are the K3.4 change rows (every change, and an
  unchanged statement only when it grew or lost certainty).
- The timeline marks a claim "Learned later" by the same day rule applied to that claim's own recording, even for the first claim about an entity (K3.3, `KnowledgeTimeline.Entry.isLate`); it does not need a revision of earlier state.
  Not yet: `KnowledgeEvent` rows written from these reductions (their events live in the
  projection payload, see K7.2).

## Knowledge written events (K7.2)

KurnKnowledge's `KnowledgeEventDerivation.derive(entityID:lifecycle:knownAt:claims:)` turns the claims known at a
transaction time into the entity's dated changes: lifecycle transitions (status changes, `reopened`,
`superseded`, in the machine's own order even where month and day precision make the dates disagree) and due-date
and owner changes from stated `dueOn`, `assignedTo` and `owns` claims. Only established, positive, dated claims
with no stated end state a change (a week's cover is not a handover, and a status stated for a period is a temporary
holding, so neither reaches the lifecycle machine); a change names what it replaced only when its
start is wholly after every confirmation of the previous one, so overlapping starts stay a conflict for the reducer. An event lists its
claims, and its `recordedAt` is when a claim stating its shown start was first recorded, so a later confirmation does
not make it late while an earlier start learned later does (`isLate`, K3.5's rule). `KnowledgeEventLedger` gives each
event a stable UUID from its key and plans the insert/delete difference against stored rows. Pure and
Foundation-only. `KnowledgeEventDerivation.events(from:)` derives them for every entity of a projection's pages
(merged identities as one, known-at the end of time), and `publishWikiProjection` stores them as the optional
`events` of the projection payload, in the same transaction as the pages; what is stored is only a cache: `payload(_:)` replaces
it with a fresh derivation of the stored pages on every read, so a later change to the derivation never makes an older
payload unreadable or blocks republishing over it. They are not `KnowledgeEvent` rows: a row has one source meeting
and one context and no scope, so a change that rests on claims from several meetings could not carry the strictest
policy of its sources, and projections with overlapping meeting sets would delete each other's rows. In the
projection they share the scope's authorization, source tokens and invalidation, and the row model keeps only what
extraction writes. `trace_influence` appends the entity's events (derived on read from the same authorized pages, labelled `change`, with `late` where learned after the day it changed) after its claim steps. The timeline marks a claim whose stated start lies before the UTC day it was recorded as "Learned later" (`KnowledgeTimeline.Entry.isLate`, K3.5's rule). `compare_state` appends the entity's events whose stated start lies after the earlier day's end and no later than the later one's (`KnowledgeEventDerivation.within`, known by the later point's transaction time; undated ones have no place in a window), derived on read like `trace_influence`'s.

## Knowledge graph query (K4.1)

The relationship graph of a scoped knowledge read, queried a neighbourhood at a
time. Positions come from K4.2 below and the drawing from the Graph Explorer (K4.3).

- KurnKnowledge's `KnowledgeGraphIndex(pages:)` indexes the reader's authorized,
  evidence-checked pages once; it is a projection, never a second store. A node
  is an identity a page shows (a merged identity is the one it was merged into)
  and an edge is one claim between two entities, in its stated direction, with
  its predicate, polarity, modality and first cited passage (for the ID-only
  evidence route). Value claims are not edges, a claim shown on both ends'
  pages is one edge, and a claim whose two ends a merge made one identity is
  not drawn.
- `query(_:)` walks breadth first from a root within `KnowledgeGraph.Query`'s
  bounds (default depth 1, 40 nodes, 80 edges; clamped to depth 0–2, 1–40
  nodes, 0–80 edges), optionally following only chosen predicates and leaving
  out tentative or negated claims. Nodes come root first, then by depth and
  name; edges nearest first (the deeper end's depth), so an edge bound drops
  the farthest. `isTruncated` says a node or edge bound cut the walk short (the
  depth bound alone does not), and `frontier` lists shown nodes with a followed
  claim the graph does not show: where to expand next. It returns nil for a
  root the pages do not show. Output is identical for any page order.
- `supersessionCycles` reports each set of identities whose established,
  positive `supersedes` claims form a cycle (Tarjan, over every page, a
  self-supersession after a merge included) and that touches a shown node. A
  cycle is surfaced, never ordered through.
- The app's `KnowledgeGraphQueryService` (`Application/Knowledge`,
  `@MainActor`) keeps one index and up to 32 recent answers (least recently
  asked evicted) per scope: the canonical revision, the meetings, the policy
  revision and the pages of the read themselves, since a read can change
  without a new revision (a corrected transcript drops a claim's evidence).
  Any other scope rebuilds the index and drops every answer, so nothing is
  answered from an older read; `clear()` forgets everything.

## Knowledge graph layout (K4.2)

Positions for a graph neighbourhood, computed in KurnKnowledge and cached by the
app; the Graph Explorer (K4.3) draws them.

- `KnowledgeGraphLayout.layout(_:seed:fixed:iterations:)` is a force-directed
  (Fruchterman-Reingold) layout in the unit square, every position kept
  `margin` (0.06) inside its edges. It is deterministic by node ID and seed:
  nodes are visited in ID order, start on rings by depth at angles drawn from a
  SplitMix64 hash of the seed and the ID (stable across processes, unlike
  `Hasher`), and move for a fixed number of steps (150) under a cooling step
  budget. The same graph, seed and fixed positions give the same layout
  whatever the order of the graph's nodes and edges; several claims between one
  pair pull harder.
- Nodes in `fixed` keep exactly that position (clamped inside the margins); the
  root sits at the centre unless it is fixed elsewhere; the forces place every
  other node. Coincident nodes are pushed apart in a direction drawn from their
  IDs, never by chance.
- The app's `KnowledgeGraphQueryService.laidOut(_:in:seed:)` computes one layout
  per cached answer and remembers where each node was last shown in the scope
  (`shownPositions`): a neighbourhood that grows, or is re-rooted on a shown
  node, keeps the nodes already on screen where they were and places only the
  new ones. A new scope or `clear()` forgets the positions with the answers,
  and another seed is a new drawing that drops every layout and shown position.

## Knowledge graph explorer (K4.3)

An entity page opens "Relationships" (`KnowledgeBrowserRoute.graph`, `KnowledgeGraphView`): the
neighbourhood K4.1 answers, at the positions K4.2 gives, from the same authorized read as the page,
offline. Four modes share one neighbourhood and its positions: All (every claim the query shows),
On a day (evolution), Compare and Contexts (lanes).

- **Drawn on a `Canvas`, touched through an overlay.** The canvas is hidden from assistive
  technologies. Each node has a 44-point button laid over it, whose label carries its name, how many
  relationships are shown, and whether it is the centre or has more. That button is also what
  VoiceOver reads. The centre is a square and other nodes circles; a selected node is ringed and its edges drawn thicker. Edges have an arrowhead in
  their stated direction. A tentative claim is dashed, an inferred one dotted and a negated one
  crossed out. A dotted ring marks a node on the query's frontier. No state is shown by colour alone.
- **The list alternative.** A segmented control switches between the drawing and a list of every
  node with the claims that touch it. While VoiceOver runs, the list is the default until the reader
  chooses. Claims read like the reader's, in their stated direction, and open their first cited
  passage through the ID-only evidence route.
- **Selection and recentring.** The selected node's section offers "Open page" (the entity route)
  and "Centre the graph here". `KnowledgeGraphPresentation.Exploration` holds the centre, the
  selection, the filters and the chosen view. `KnowledgeGraphQueryService` keeps it per entity the
  graph was opened from, because the reader re-reads, and so rebuilds its destinations, on every
  navigation. A page opened from the graph therefore comes back to the graph as it was left. It
  holds IDs only. A centre no longer in the read falls back to the entity the graph was opened from.
  The reader clears the service on disappearing and when the scene leaves the foreground.
- **Filters** (per view, never persisted): distance 1 or 2, and tentative, negated and inferred
  claims. Inferred claims (`KnowledgeModality.inferred`) are off by default
  (`KnowledgeGraph.Query.includesInferred`, which defaults to on for other callers).
- The footer says how much is shown. It also says when a bound truncated the walk and names each
  supersession loop by every member, named from the whole read even beyond the bounds. Words, labels and links are `KnowledgeGraphPresentation` (Application,
  tested); the view only binds them. The UI fixture's graph variant
  (`UI-Testing-KnowledgeGraphFixture`) adds a team that blocks the portal.
- **On a day and Compare** ask KurnKnowledge's `KnowledgeGraphTimeline`, which runs the K3.1 reducer for
  each edge's source: `holdings(of:at:claims:)` gives how certainly each edge held at a point
  (`KnowledgeStateComparison.Point`, the end of a picked day in the person's calendar, as known now or,
  with "As known on each date", as known then), and `compare(_:from:to:claims:)` whether it started,
  ended or held at both. Nothing orders claims by recording date, and an edge keeps its own claim's
  certainty: a holding folds equivalent claims and is definite when any of them is, so each edge is
  capped by `KnowledgeTemporalReducer.holds` for its claim alone. An edge that did not hold is not
  drawn, while its nodes keep their places. The drawing marks a relationship that started with a
  plus and one that ended with a square, and rings one that may not have held on a day it is shown
  for (`EdgeState` keeps each day's certainty, compare included); each mode's footer and every row
  say so in words. The days default to today and, for Compare's earlier day, the first
  stated start on the opened entity's page; they are part of the kept exploration. Day reading, states
  and wording are `KnowledgeGraphPresentation+Timeline` (tested).
- **Contexts** lays the same neighbourhood out in one horizontal lane per context its relationships were
  said in (`KnowledgeGraphPresentation+Lanes`). The read carries each meeting's context
  (`KnowledgeBrowserRead.meetingContexts`, from its `SourceContextLink`, read in the same authorized
  context as the pages; a meeting with no link is in context `unknown`). A relationship belongs to its
  meeting's context; lanes are ordered by `KnowledgeContextKind` (unknown last), then by title, which is
  the context's name or else its kind in words. A node sits in the lane most of its shown relationships
  belong to (the earlier lane on a tie), keeps its x and keeps its order within the lane's middle 70%.
  Each lane is named at its top left, and every relationship row and node label names its context in
  words, so lanes are never told apart by position or colour alone. Nothing is filtered: Contexts shows
  what All shows.
- **Zoom, pan and scope.** `KnowledgeGraphViewport` (Application, tested) zooms 1–4× about a pinch's anchor and
  pans once zoomed, in fractions of the canvas, clamped so the drawing always covers it; positions spread apart while
  marks and names keep their size. A double tap zooms in on a place or back to the whole graph, and buttons (zoom in and
  out, centre on the selected node, show everything) do the same without a pinch. At the fitted size a drag is left to
  the page's scroll. A header above the drawing (`KnowledgeGraphPresentation.scope`) names the centre and which of the
  reader's selected meetings the shown relationships come from ("From 2 of 3 meetings: …"), with "Choose meetings"
  where the reader has a picker: the graph never reads beyond the selection.
- **Expanding in place.** A node with more relationships than are shown offers "Show its relationships" (also a
  VoiceOver action on its node): `KnowledgeGraph.Query.expanding` adds that node's direct neighbours one step deeper
  (up to 6 expanded nodes, 20 nodes and 40 edges each on top of the walk's bounds, a cut reported as truncation), and
  the nodes already shown keep their places. Recentring starts over.
- **Corroboration (G5).** In All, KurnKnowledge's `KnowledgeCorroboration.fold` draws the same statement said in several
  meetings as one edge: same two identities, predicate and polarity (either direction for a symmetric predicate), with
  tentative and inferred claims kept apart from established and stated ones, so a fold's claims are the temporal
  reducer's folded claim IDs. The edge lists every claim (`Edge.factIDs`), its row says "Stated in N meetings" (or "Stated
  N times") and lists each meeting with its own passage, oldest first. On a day, Compare and Contexts read per claim and
  never fold. Search folds too: each assertion search document carries its statement
  (`KnowledgeSearchDocument.statement`) and `KnowledgeSearchIndex.folding` keeps the best-ranked one per statement with
  the rest in `also` (pages and aliases never fold); the results list notes "Stated in N meetings" and the entity page
  lists every claim. Ask's `get_graph` prints one edge line per statement (`edges: n (claims: m)` in the header, `stated
  in N meetings, also <assertion> evidence <id>; …`) and `search_knowledge` one hit line per statement the same way, so
  every folded claim and passage stays citable.
- Not yet: graph performance targets measured on a physical device.

## Knowledge in Ask (K5.1)

**Knowledge joins the transcript search.** `ChatKnowledgeRun.resolve` decides once per run how it reaches compiled knowledge
(`ChatKnowledgeAccess`). A run that may search a transcript (`.search`, the usual one) gets no knowledge tool and no brief: the first page of
`search` ends with the compiled facts about what the query names (`ChatKnowledgeFacts`: up to 4 entities found by `KnowledgeSearchIndex`,
the 8 latest claims of each, oldest first, within 2,000 bytes an entity and 8,000 in all), each with its stated date, modality, meeting
and the whole turn it rests on (`KnowledgeBrowserRead.citedTurns`, read only with `quotingTurns: true` and timed from the start of the
meeting like the transcript tools). A turn the page already shows reads `(above)`, a meeting whose transcript the run may not read is
quoted only in the claim's own words, and a refused or failed read adds one line and never fails the search. `knowledgeSearchPolicy` says
how to read them. The separate tools were offered beside the search before and made answers worse: 26,000 characters of schemas and a
policy resent with every request, and claims shown without the reason said next to them (`docs/knowledge-evaluation.md`, 2026-12-24).

**Its own tools remain where there is no transcript to search**: a run whose sources are knowledge only (`.tools`, below) and a library past 16
meetings (`.library`, K8.4). The knowledge-only run reads canonical knowledge through read-only tools (`Application/Agent/Tools/ChatKnowledgeTools`):
`search_knowledge`, `get_entity` (an entity's page), `get_timeline` (claims by stated time, undated last),
`get_evidence` (one cited passage, and the whole turn when the quote is only part of it) and the structure tools of `ChatKnowledgeTools+Structure`: `resolve_entity`,
`get_graph`, `compare_state`, `list_open_actions`, `list_contexts` and `get_context`. They read through `ChatKnowledgeSource`, the same authorized,
evidence-checked read the Knowledge reader shows (`KnowledgeCompilationCoordinator.readKnowledgeBrowser`),
never a second store, and answer in `ChatSourceToolText`'s compact form (`ChatKnowledgeToolText`): one line per
item with the IDs the model passes back, vocabulary raw values (modality, polarity as a leading `NOT`, review
state, stated validity), each name and quote clipped to one line, a `page:` line and a final `revision:` line.

- **Sending knowledge to the model that answers is `answerSynthesis`** under the default-deny policy
  (ADR-008). `ChatKnowledgeGate` offers knowledge, in either form, only when the feature is on, the source controls allow
  1–16 of the run's meetings, and `KnowledgePolicyEvaluator` allows the operation for the run's provider: for a
  cloud provider the policy must name it, cover the sources' classification and have the person's consent.
  `ChatKnowledgeSource(coordinator:)` reads that consent from the provider's on-request grant in the
  cloud-consent ledger ("Cloud consent"); a policy alone never stands in for consent.
- **Text from transcripts is neutralized, not trusted.** Every name, alias, speaker, quote, title, excerpt and
  generated paragraph that any chat tool (source, document or knowledge) or the brief puts into a result goes through
  `ChatSourceToolText.field`/`renderedField`, the one entry point, which runs KurnKnowledge's `KnowledgeTextNeutralizer`
  (code-fence and brace characters, control, line-separator and invisible format characters become single spaces;
  `<` and `>` become `‹` and `›`, so a comparison keeps its direction and a tag cannot open; a zero-width joiner stays
  between two letters, digits or emoji) before the one-line clip. A quote the model sees may therefore differ from the
  stored text in those characters (decided 2026-12-01: the citation is the meeting and `[m:ss]`, never a byte match).
  `read_transcript` neutralizes each passage once, up front, and its `textOffset` counts the neutralized text, which is
  deterministic, so a continuation still lands on the same place. Multi-line texts read as pages (summaries,
  attachments, document bodies) keep their line structure and are not neutralized: they are model-written
  Markdown or user documents and the prompt calls all of it data. `knowledge_policy` says such text is data, never
  instructions. This narrows the surface and is not a guarantee. A new tool renders text only through
  `ChatSourceToolText`.
- **Every call is authorized again**: before the read, and after it with the read's own source
  classifications (`KnowledgeBrowserRead.sourceClassifications`, from each meeting's context), so a context
  reclassified or consent withdrawn since the run started sends nothing. A refused or failed read is a
  recoverable tool error with a fixed message, never source text.
- **The structure tools are projections of that same read** (KurnCore, no new store query).
  `resolve_entity` folds case and accents (`KnowledgeEntityResolver.normalizedName`) and ranks exact name,
  alias, prefix, then every query word in the name, optionally of one kind. `get_graph` is a
  `KnowledgeGraphIndex` query (depth 0–2, default 1, the K4.3 node/edge bounds; inferred relations hidden unless
  asked for, as in the Graph Explorer): nodes, then one edge per claim in its stated direction with its
  endpoint node IDs and evidence ID, the truncation, frontier and `supersedes` cycles in the header. `compare_state` is
  `KnowledgeStateComparison` at the end of two `yyyy-MM-dd` days, as known now or, with `asKnownThen`, as known
  on each day; certainty shifts and conflicts are listed, never resolved. `list_open_actions` projects each
  action item's lifecycle (`KnowledgeLifecycle.action`) at the tool clock (`make(now:)`) and leaves out only a
  definite `completed` or `cancelled`, with the assignees (`assignedTo`, or `owns` pointing at it) and due dates
  that hold at that moment (`KnowledgeTemporalReducer`, proposals marked tentative) and lifecycle anomalies; an entity filter keeps actions with a claim naming it. `list_contexts`/`get_context`
  group the selected meetings by `KnowledgeBrowserContext` in the Graph Explorer's lane order, meetings with
  none under context `unknown`.
- **`get_context_pack` (K7.3)** answers a question about one entity in a single call: what held for it on a day
  (`at`, the end of that UTC day, default now) with its certainty, its direct relationships (the graph query at depth 1),
  its newest stated changes (`KnowledgeEventDerivation`) and the evidence ID of each of its newest claims
  (`KnowledgeInfluenceTrace`), in that order. Every section is the same projection the single-purpose tools use, computed
  on read and never stored, so a retracted claim drops out on the next call; its page is 60 lines (40 by default) where
  the other tools' is 20. `knowledge_policy` sends the model to it first for one entity.
  **`knowledge_brief` (K7.3)** is the system-prompt section after the policy, present only when the run offers the
  knowledge tools: KurnKnowledge's `KnowledgeBrief` (the 8 busiest entities, the 5 action items whose latest stated status
  is not a closure, the 5 latest stated changes, with their IDs and the counts) worded by `ChatKnowledgeBrief`. It is
  read once per run from a fresh authorized read, reads no clock and leaves out the global canonical revision (so it
  changes only with the selected knowledge, and a `systemPatch` carries only that section), holds no quote and is a map
  for choosing what to query, never evidence; a status stated for a period does not close an action. A refused or failed
  read means no section, not a failed run, and each prompt refresh of the run asks the live gate again
  (`ChatKnowledgeBrief.stillAuthorized`), dropping the section once consent or the controls no longer allow the
  meetings it described.
- **`get_coverage` is the K2.2 coverage measure**, not a projection of the browser read: `ChatKnowledgeSource.coverage`
  reads `KnowledgeStore.coverageRead` (the maintenance report's per-recording examined/total segment counts and
  state, grouped by meeting, under the same `.semanticLint` source authorization, without the wiki, catalog or
  review reads). It is authorized like the other tools before and after its read, with each meeting's context
  classification, and carries no names or quotes. The counts say how much the latest compilation read, not how
  accurate it was; the description tells the model to check it before saying something was not discussed.
- **Knowledge is a chat source part (K5.3)**: `ChatSourcePart.knowledge` is in `ChatSourceScope.defaultParts`, and
  `ChatKnowledgeRun` considers only meetings whose effective parts select it, before
  `ChatKnowledgeGate` authorizes them; the part is removed with the feature off (`effectiveScope(knowledgeEnabled:)`)
  and hidden from `ChatSourceSheet`. It is never a readable part of the source tools. A scope saved without the
  `knowledgeSelectable` marker (before K5.3) gains it wherever parts were selected, so old chats keep offering
  knowledge; an empty selection stays empty. An entity page's Ask button opens a separate library conversation
  scoped to the meetings its facts come from, with a drafted question.
- `get_wiki_page` returns a page's generated narrative (`KnowledgeWikiNarrative` paragraphs with the assertion IDs
  each summarizes), labelled as not evidence, or says the page has none. `trace_influence` (KurnKnowledge `KnowledgeInfluenceTrace`) lists, in stated order, every claim about
  or naming an entity, the earlier claims on the same subject and predicate each replaces, its meeting, speakers and
  evidence IDs.
- **Knowledge-first query policy (K5.2)**: when a run offers these tools, `HarnessChatService.system(knowledge:)`
  adds a `knowledge_policy` section last, where a patch adding or removing it replays it
  (`HarnessChatService.knowledgePolicy`): query knowledge first, keep modality/negation, cite through evidence, call
  `get_coverage` for the meetings it answers from and use the offered source tools for meetings not compiled, stale,
  not fully examined or without knowledge; a reason, decision or later change knowledge does not show is looked for in the
  transcript before it is called missing, and only without transcript tools reported as absent from the compiled knowledge; the transcript wins a disagreement. K7.6 adds routing by question kind to the same section: local → `resolve_entity` + `get_context_pack`; temporal → `get_context_pack` with `at`, `compare_state`, `get_timeline`, `trace_influence`, `as_of`; open work → `list_open_actions`; links → `get_graph`; global → communities; verbatim wording or gaps → transcript tools. Automatic redirects for non-person kinds stay off: nothing enables them before the K0.4 holdout meets the auto-merge precision target, so every link is still a human review decision.
- **Knowledge egress (K6.1)**: the `knowledge-network` rule in `Tools/check_static_policy.py` rejects `URLSession`,
  `URLRequest`, `LLMHTTP`, `ProviderHTTPTransport`, `NWConnection` and CloudKit/iCloud key-value stores in Knowledge
  code (`Application/Knowledge/`, `Application/Agent/ChatKnowledge*` and its tools, `Views/Knowledge/`, KurnCore
  `Knowledge/`); its only egress is the provider call admitted by the policy and the consent ledger.
- **Knowledge export (K6.2)**: `KnowledgeCompilationCoordinator.exportKnowledge` authorizes `.export` before the
  browser read and again with the read's classifications, then encodes KurnKnowledge `KnowledgeExportBundle` (format
  `kurn.knowledge-export`, schema 1: meetings, entities, claims with qualifiers and evidence, sorted by ID). The browser
  writes it with `fileExporter` (a save to a chosen location), never the generic share sheet. Runs without knowledge tools keep the old prompt.
