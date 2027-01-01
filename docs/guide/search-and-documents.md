# Search, documents and export

Part of the developer guide indexed in [`CLAUDE.md`](../../CLAUDE.md). Semantic search, the schema history, generated documents and export formats.

## Semantic search & chat (`Services/Embedding/`, `Services/Search/SemanticSearchService.swift`, `Application/Agent/HarnessChatService.swift`)

On-device semantic search over transcripts plus "chat with your meetings", built
with **no new external dependency**: embeddings come from Apple's `NaturalLanguage`
framework (`NLContextualEmbedding`, multilingual, loaded once via the
`EmbeddingModelStore` actor — same coalesced-load pattern as
`FluidAudioModelStore`), and chat is the agent harness over the cloud providers.

- **Indexing.** After a transcript is persisted, `TranscriptChunker` (KurnCore) splits it
  into short passages (absolute meeting timestamps + dominant speaker; a passage joins several people's turns, so the chat's
  search reads them back from the transcript with `ChatSourcePassage.attributingTurns` rather than showing it under one name),
  `SemanticIndexService` embeds them off-main, and `SemanticIndexCoordinator`
  (`Application/`, `@MainActor`, app-wide, built by `AppComposition`) persists them as `SemanticChunk`
  rows. Indexing is automatic after transcription completion and a low-priority
  launch/foreground **backfill** re-indexes meetings transcribed before the
  feature existed (or by an older embedder, tracked via `modelIdentifier`). Gated
  by `AppSettings.semanticSearchEnabled` (on by default). Title generation,
  indexing, and optional Knowledge extraction run as independent best-effort
  post-transcription work: the recording is already `.done`, and the UI reports
  each enrichment phase separately instead of holding the transcription bar at
  "Finalizing".
- **Search.** `SemanticSearchService` embeds the query once and ranks stored
  chunk vectors by cosine similarity (`vDSP` dot product on unit-normalized
  vectors). The meetings list searches through `MeetingsListSearch` (`ViewModels/Meeting/`): titles and notes match on
  every letter on the main actor, and `MeetingLibrarySearch` (`Application/`, an actor) reads the transcripts and then the
  passages close in meaning once typing pauses, each joining the list when ready. Never match transcripts in a view body:
  with 500 hour-long meetings it held the keyboard for about 1.1 s per letter on the CI simulator, because their 62 MB pass
  `TranscriptSegmentsCache`'s limit (`MeetingListSearchScaleTests` prints `[list-search-scale]` figures in every CI run).
  The actor reads through contexts of its own, a batch at a time, and keeps the transcript text in memory only while a search
  is open; a store save drops it and asks again. Until the transcripts were read an empty list says it is still searching.
  The picker that adds a shared file to a meeting (`AttachToMeetingViewModel`) runs the same search, without the meaning.
- **Chat.** `MeetingChatViewModel` + `MeetingChatView` drive an agent conversation
  (`HarnessChatService`, see "Agent harness") whose source tools read transcripts,
  summaries and attachments (compiled knowledge joins the search, see "Knowledge in Ask") and search with
  `SemanticSearchService.hybridSearch` (dense `NLContextualEmbedding` cosine + BM25,
  fused with Reciprocal Rank Fusion). BM25 compares `HybridSearchRanking.terms` (KurnCore, shared with the Knowledge search): accent-folded words plus the first five letters of
  longer ones; common words are kept, since dropping them measured worse. The search tools' `query` description
  (`ChatSourceTools.queryDescription`) tells the model to write the words the meeting probably used, not the question. Replies cite `[m:ss]` and answer in the
  question's language. It is surfaced as the "Ask" sheet (`MeetingAskSheet`): per
  meeting from the floating bar at the bottom of `MeetingDetailView`, and
  library-wide from the bottom bar of `MeetingsListView`; cited timestamps are
  tappable and seek the transcript (the sheet closes first). Conversations are saved as `ChatSession`
  (`Models/ChatSession.swift`) — the same "reopen a past chat, start a new one,
  delete one" affordances Claude's own mobile app offers, via the history/new
  toolbar buttons on `MeetingChatView` and `Views/Chat/ChatSessionListView.swift`'s
  history sheet. A session is created when the conversation's first question is
  sent: the question is saved before any request (the NH05 persistence barrier),
  so a crash or suspension mid-reply never loses it. A cancelled/failed reply is
  never saved (`dropPartialReply` removes those turns first), and a chat opened
  and abandoned with nothing sent leaves no row in history. Turns (including steps, artifacts and token usage/cost) are
  JSON-encoded into `ChatSession.turnsData`, the same `Transcript.segmentsData`
  pattern; like every other `@Model`, it's encrypted at rest by
  `ModelStoreProtection` with the rest of the store. Scoped like the feature
  itself: a per-meeting conversation's `ChatSession.meeting` cascade-deletes
  with the meeting, same as `summaries`/`semanticChunks`; a library-wide one
  has `meeting == nil` and its own history list. `KurnSchemaV2`
  (`Persistence/KurnSchema.swift`) is the first real use of
  `KurnSchemaMigrationPlan` — a lightweight stage, since adding `ChatSession`
  and its relationship is purely additive. **Only the current version lists
  the live `@Model` classes.** `KurnSchemaV1.models` resolves to the frozen
  copies in `Persistence/KurnSchemaV1Models.swift` (`KurnSchemaV1.Meeting`,
  …, nested types with just the stored properties), because a `VersionedSchema`
  built from the live classes is redefined by every edit to them: the first
  cut of V2 did exactly that, so "V1" already contained `chatSessions`, no
  real 1.0.0 store matched it, and the migration failed on upgrade while
  `LegacyStoreAdoptionTests` stayed green (its fixture was written with the
  same live classes). `KurnSchemaV3` (1.2.0, adding `MeetingPhoto`) and
  `KurnSchemaV4` (1.3.0, adding `MeetingAttachment`) followed that recipe;
  V5 (1.4.0) adds optional session scope/artifacts and generated-document artifact
  provenance, with V4 frozen in `KurnSchemaV4Models.swift` and
  `KurnSchemaV4LibraryModels.swift`. `SchemaV4MigrationTests` writes every V4 entity
  and verifies migration and persisted harness state. V6 (1.5.0) adds the canonical
  harness session storage and V7 (1.6.0) the Knowledge Engine's canonical layer, with V6
  frozen in `KurnSchemaV6Models.swift`, `KurnSchemaV6LibraryModels.swift` and
  `KurnSchemaV6HarnessModels.swift`; `SchemaV6MigrationTests` writes every V6 entity to
  disk and opens it through the plan. V8 (1.7.0) adds `KnowledgePageProjection` (K8.3's rebuildable
  per-entity page rows, a cache never read as truth), with V7 frozen in `KurnSchemaV7Models.swift`,
  `KurnSchemaV7LibraryModels.swift`, `KurnSchemaV7HarnessModels.swift` and
  `KurnSchemaV7KnowledgeModels.swift`; `SchemaV7MigrationTests` writes a V7 store and opens it through
  the plan. Every purge ("Delete Knowledge", a deleted meeting or source) and "Delete all data" removes
  the page rows. V9 (1.8.0) removes the per-meeting article (`WikiArticle`), with V8 frozen in
  `KurnSchemaV8Models.swift`, `KurnSchemaV8LibraryModels.swift`, `KurnSchemaV8HarnessModels.swift` and
  `KurnSchemaV8KnowledgeModels.swift`; its stage is custom (`KurnSchemaV9Removal`): before the entity goes
  it deletes every article and every job of the retired `meetingArticle` kind, and `SchemaV8MigrationTests`
  writes a V8 store with both and opens it through the plan. Suites that open a frozen schema live in
  `KurnSwiftDataTests`, serialized: beside a live container SwiftData can mix up two classes of one entity name and end the
  process. The next model change means: edit the live
  class, add a new schema listing live classes, freeze V9, add the stage, and bump
  `KurnModelGraph.currentSchemaVersion` (which backup metadata records).

## Derived artifacts: documents

`GeneratedDocument` sits on top of finished transcripts. It is a `@Model` in the one
app store, so its text is encrypted at rest by `ModelStoreProtection` with everything
else — the same rule as `SemanticChunk`: transcript-derived text never goes to a
loose file or a cache.

There used to be a second one, a condensed article per meeting (`WikiArticle`,
read by the chat's `read_wiki`). It was removed (V9): it was a paid cloud call per
transcription, was never in the chat's default sources, duplicated the summary's
notes, and the Ask evaluation measured answers over canonical knowledge, not over
extra text, as what improves accuracy. Old chat traces still name `read_wiki`, and a
saved source scope that selected `wiki` decodes without it.

**`GeneratedDocument`** (`Models/GeneratedDocument.swift`) is a saved agent artifact.
The Documents library's plus button opens library chat. Ask the agent for a
document, report, or minutes; document tools create versioned workspace artifacts.
Ordinary assistant replies cannot be saved as documents.

- `ChatArtifactCard` previews the latest workspace version, including from older
  turns, and offers Markdown copy and Markdown/Word/HTML export through the same
  `DocumentExport` adapter used by `DocumentDetailView`.
- `ChatArtifactStore` owns save/update decisions and source snapshots resolved
  through `SourceScopeResolver`. A newer artifact updates the same saved document;
  an up-to-date artifact is marked saved, and deleting it enables saving again.
  Provenance records the session, artifact and version. Optional per-artifact turn
  metadata preserves the generating question/model through retries and reopening;
  older conversations leave an unknown model empty rather than inventing it.
- **Source labels and meeting ids are snapshots.** Deleting a meeting, retagging
  it, or moving it between folders must not retroactively damage a document that
  was already generated, so the document keeps its own copy of what it was built
  from rather than a live relationship.
- Chat artifacts persist independently of reply completion. Failed/limited runs
  retain artifact references and provenance on the pending question, including
  across retries. There is no separate one-shot document generation flow.

## Export formats

The share sheet (`MeetingShareSelectionView`) exports each selected summary or
transcript as its own file in one `MeetingExportFormat`: Markdown, Obsidian,
PDF, Word (.docx), HTML or plain text. **There is one document and many
renderers**: `MeetingExport` turns SwiftData into a format-neutral
`ExportDocument` (KurnCore, `Export/`), and every format renders that value —
so a section added to the export shows up everywhere, not just in whichever
renderer remembered it. The app side lives in `Services/Export/`; the protected
temporary file every export (meeting, document, logs, salvage) is written to is
`ExportTemporaryFile` (Infrastructure/), which knows nothing about meetings.

- `ExportDocument.blocks` is semantic and keeps LLM Markdown as written, which
  is what lets `MarkdownExportRenderer` emit it verbatim (its output is pinned
  byte for byte by `MeetingExportTests.markdownKeepsItsExactLayout`).
  `richBlocks` expands it through `MarkdownBlockParser` and `InlineMarkdown`
  into styled runs, and the other renderers consume only that — none parses
  Markdown itself. Transcript text and user notes are never parsed as
  Markdown. Links keep only their text, for the same reason
  `MarkdownPresentation` disables them on screen.
- Word is written directly as Office Open XML into a stored (uncompressed)
  ZIP by `ZipArchiveWriter` — no dependency, deterministic output. Lists are
  indented paragraphs with a glyph rather than `numbering.xml`.
- `PDFExportRenderer` (app target) typesets with Core Text into a Core
  Graphics PDF context — not UIKit's renderers or TextKit — because neither is
  main-actor-bound, so the share sheet renders off the main actor
  (`MeetingExportItem.writeTemporaryFile`). Core Text draws no strikethrough
  or backgrounds; those are carried by colour and font instead.
- The words the export adds — section headings, the duration label, the
  date — follow the language of the exported content, not the app's UI:
  `ExportLanguage` (app, `NLLanguageRecognizer`) reads the summary, else the
  transcript, else the notes, and falls back to `Meeting.language` below
  `minimumSampleLength`/`minimumConfidence`, then English. `ExportLabels`
  (KurnCore) is a table rather than `Localizable.strings` because a meeting
  can be in a language the app is not localized into; HTML's `lang` and
  Word's proofing `w:lang` carry the same code.
- Copy puts the format's own text on the clipboard for Markdown, Obsidian and
  plain text, and Markdown for the file formats.
- **Several meetings at once** come from the list's selection mode
  (`MeetingsListSelectionMode`, which only renders `MeetingListSelection` —
  picks, chrome titles and the delete), which bulk-deletes through
  `MeetingLibrary.deleteMeetings` — one journaled
  operation, refused whole if any meeting is being recorded. The same bar offers Export, Move
  (to a folder) and Tags for the selection. Actions apply to
  the selected meetings *shown*, never to ones the current filter hides.
  `MeetingBulkExportView` renders `MeetingBulkExportViewModel` (file writing
  and the pasteboard injected), and `MeetingBulkExport` plans the export: each meeting's latest summary and/or
  transcripts, either one file per meeting (named `yyyy-MM-dd title`, one note
  each in a vault) or a single file built by KurnCore's
  `ExportDocument.combining`, which puts each meeting's own document under a
  level-1 heading — so every renderer handles a collection with no code of
  its own.
