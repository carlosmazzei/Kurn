# Data and storage

Part of the developer guide indexed in [`CLAUDE.md`](../../CLAUDE.md). The SwiftData model, audio format, file protection, the lock and imported files.

## Data model

`Meeting` is the aggregate root. It cascades deletes to its `recordings`,
`speakers`, `summaries`, `semanticChunks`, `chatSessions` and
`attachments` —
every transcript-derived artifact dies with the meeting it came from, which is
what makes "delete the meeting" a complete erasure rather than a partial one.
`GeneratedDocument` is the deliberate exception: it snapshots its sources
instead of relating to them, so deleting a meeting cannot destroy a document
already generated from it.

The spoken language is `MeetingLanguage` (`Models/MeetingLanguage.swift`),
carrying both the BCP-47 locale for the on-device recognizer and the code
Whisper expects in its `language` hint, plus `.autoDetect`. It is table-driven
rather than switch-driven so SwiftLint's cyclomatic-complexity and
function-length limits stay unaffected as languages are added. Its rawValues are
persisted in `Meeting.languageRaw` — **never rename or remove an existing
case.** Not every engine handles every language, so
`TranscriptionLanguageSupport.isSupported(_:by:)` pairs a `MeetingLanguage` with
a `TranscriptionEngine` and lets the picker warn up front, rather than letting
the user discover the gap as a transcription-time error. `.autoDetect` always
counts as supported — every engine either detects or ignores the hint.

Key persistence convention: **SwiftData can't store
arbitrary `Codable` arrays**, so `Transcript.segments` (`[TranscriptSegment]`) and
similar collections are encoded to/from JSON `Data` via computed properties
(`Transcript.segmentsData`). Relationships are set by assigning the parent (e.g.
`Recording(meeting:)`) — SwiftData maintains the inverse, so never append to the
parent collection manually. `Recording.transcriptionCheckpointData` uses the same
JSON-`Data` pattern to persist a `TranscriptionCheckpoint` (see "Resumable
transcription" below), and `Transcript.pipelineReportData` to persist the run's
`PipelineReport` (H5 PR 11) — which engine each stage was asked for, which one
ran, and whether it succeeded, degraded, was skipped or failed. It is optional
and `nil` means *unknown*, never *clean*: transcripts written before it existed
have no report. It carries only closed vocabularies and engine `rawValue`s, no
free text, so it stays exportable in diagnostics.

Organization is layered on top of `Meeting` rather than replacing the aggregate
root:

- `isFavorite: Bool` and `archivedAt: Date?` (`isArchived`) are plain fields on
  `Meeting`; `MeetingsLibraryBucket`/`LibrarySelection` (`Models/LibraryEnums.swift`)
  bucket meetings into All/Inbox/Favorites/Archive.
- `Folder` (`Models/Folder.swift`) — one folder per meeting (`Meeting.folder`,
  `.nullify`, so deleting a folder detaches rather than deletes its meetings).
  Self-referential `parent`/`children` support subfolders, with breadcrumb
  drill-down navigation (`Views/Library/FolderSidebarView.swift`, driven by a
  `NavigationStack(path:)` of drilled-into folders). Icon/color are picked from
  the curated lists in `FolderCatalog.swift` (`FolderIconCatalog`,
  `FolderColorPalette`) via `Views/Library/FolderFormView.swift`, so free-form
  icon/hex entry can't produce an invalid symbol or color. `FolderPickerView`
  mirrors the same drill-down to move a meeting into a folder.
  `FolderSidebarView` itself is host-agnostic — it only depends on a
  `Binding<LibrarySelection>` — so `ContentView` presents it two ways off the
  same binding: a sheet on compact width (from `MeetingsListView`'s toolbar,
  unchanged) and, on regular width (iPad, Mac Catalyst), a persistent
  `NavigationSplitView` sidebar column.
  `selection` lives on `ContentView` for both paths, so `MeetingsListView`
  holds it as a `@Binding` rather than owning it; `MeetingsListToolbar`'s
  library button is hidden on regular width since the sidebar column already
  shows the same picker persistently.
- `Tag` (`Models/Tag.swift`) — many-to-many via `Meeting.tags` (`.nullify`).
  `AutoTaggingService` (`Services/Generation/AutoTaggingService.swift`) can suggest
  existing/new tags from a transcript excerpt through the configured summary
  LLM provider; it's off by default and gated in Settings. Suggestions are
  reviewed in `AutoTagConfirmView` before `MeetingAutoTaggingViewModel`
  applies them — attaching existing tags by id and creating new `Tag` rows for suggested names.
- `MeetingFilter` (`Models/MeetingFilter.swift`) — a `Codable` value type (not a
  `@Model`) ANDing date range, tags, status, summary presence, and duration.
  Used as live UI filter state and as a `SmartFolder`'s persisted predicate.
- `SmartFolder` (`Models/SmartFolder.swift`) — stores a JSON-encoded
  `MeetingFilter` and does not own meetings; `meetings(matching:)` filters an
  in-memory list dynamically, like a saved search rather than a folder.
- `FolderAnalytics` (`Services/Library/FolderAnalytics.swift`) — pure value type
  computing counts/durations/status/tag/speaker breakdowns for a folder or any
  `[Meeting]`, rendered by `Views/Library/FolderAnalyticsView.swift`.

## Audio storage format

Recordings are **always stored as mono AAC at
`AudioRecorderService.storageSampleRate` (24 kHz)**, never at the microphone's
native format. The recorder used to derive its encoder settings from
`inputNode.outputFormat`, which meant a 48 kHz file spending bits on a 24 kHz
band that nothing reads back: every machine consumer resamples to 16 kHz
(`AudioPreprocessor`, `DiarizationPreprocessor`, `VADAudioLoader`,
`SpeakerDiarizer`, `WhisperCppTranscriber`, and Apple Speech / FluidAudio
internally), and the only full-fidelity consumer is `AudioPlayerService`, for
which 24 kHz mono is transparent. Audio is never exported — `MeetingExport`
produces documents only (see "Export formats").

Three things follow from the fixed format:

- **`RecordingSink`** (`Services/Capture/RecordingSink.swift`, split out of the recorder)
  owns an `AVAudioConverter` and resamples every tap buffer on its way to the
  file. `AVAudioFile.write(from:)` requires buffers in the file's
  `processingFormat`, so this is not optional — the sample-rate conversion needs
  `convert(to:error:withInputFrom:)`, not the frame-count-preserving overload.
  The converted buffer is also what `onAudioBuffer` hands the live-transcription
  preview.
- **`AudioQuality`** (`Models/CaptureEnums.swift`) is now bit rate only — 64/48/32 kbps,
  defaulting to `.standard` — because the sample rate is no longer a free
  variable. The pairing is what makes the low tier clean: 32 kbps over a 12 kHz
  band is fine, over 24 kHz it artefacts. `approximateBytesPerHour` backs the
  Settings row.
- **A mid-recording input format change no longer invalidates the file.**
  `recoverEngineIfNeeded` rebuilds the tap and the sink's converter for the new
  input and keeps writing to the same `.m4a`; pausing with the
  `recorder.engine_stalled` banner is now only the fallback when that fails.

The capture session's category follows the input, in
`Services/Capture/CaptureAudioSession.swift`: the built-in mic records under `.record`,
never `.playAndRecord`. An output route is what makes iOS stream to connected
hearing aids or earbuds and switch them into their streaming program for the
whole meeting, even when the iPhone mic is capturing and nothing is played.
`.playAndRecord` + Bluetooth HFP is kept only when an external input is chosen
or the system route is left alone. `CaptureInputSelection` is the pure,
unit-tested decision. The recorder's microphone picker reads its inputs through
`CaptureAudioSession.availableInputs`, off the main actor because a category change blocks
while the session is active; during a built-in capture it stays under `.record` and only
adds Bluetooth HFP (`CaptureInputListing`), so opening the picker opens no output route.

`Recording.fileSize` caches each file's byte count (`0` = not measured yet, which
is also what lets the field be added without a SwiftData migration plan).
`RecordingRecovery` backfills it during the launch/foreground sweep it already
runs, and `Recording.effectiveBitRate` derives the stored rate from it.

Capture ownership is persisted before the audio file opens. New recordings use
`Recording.id` in their filename and move through `RecordingCaptureState`
(`preparing`, `recording`, `finalizing`, `ready`, `recoveryNeeded`). Playback,
transcription, export, compaction, and enhancement must gate on
`Recording.isReadyForConsumption`. `RecordingFileFinalizer` is the single
production definition of ready: after the sink closes, it reopens the file,
measures duration/bytes, and applies/verifies `.completeUnlessOpen`; both normal
stop and `RecordingRecovery` use it. The simulator cannot observe iOS file
protection, so enforcement is covered by the release device matrix while tests
inject protection failure through the finalizer seam.

**A killed capture keeps its audio through `CaptureJournal`**
(`Services/Capture/CaptureJournal.swift`). An `.m4a`'s sample table (`moov`) is only
written when `AVAudioFile` closes, so a process killed mid-recording — swiped
away from the app switcher, jetsammed — used to leave a file full of audio
that nothing could decode, and "recover" could only fail. So the capture file
the engine opens is a `JournaledCaptureFile`: every buffer also goes to an
ADTS stream in `Recordings/Capture/<name>.aac`, which has a header per frame
and no trailer, so it is decodable up to its last whole frame wherever it was
cut. The journal is a safety net, never a reason to lose the recording — one
that fails to open or write is detached and the recording carries on — and
the storage runway counts it (`CaptureJournal.storageMultiplier`).
Write-failure reporting uses a dedicated utility thread owned by
`CaptureJournalFailureReporter`, independent of the main-runloop meter timer.
The render thread only stores an atomic pending flag and signals a semaphore:
no reporting I/O, allocation or lock. The worker records `journal_write_failed`
once per file; poll, pause and close flushes remain idempotent backups. File
deinitialization signals the worker to flush pending failure before exiting;
the worker retains the reporter, not the file. An immediate process kill can
still beat worker scheduling or persistence, but a hung main thread no longer
prevents reporting.
`RecordingFileFinalizer` discards it once the `.m4a` is accepted and never on
a failure. After a kill, `CaptureJournalRepair` remuxes it (passthrough
export, no second lossy generation) into a verified temporary `.m4a` that
replaces the undecodable one; it never replaces a readable file. That runs
from the user's recover action (`RecordingRecovery.retryRecovery`, now
`async`) and on every activation after the sweeps
(`repairFromCaptureJournals`), for `.recoveryNeeded` rows only — which keeps
a live capture's file out of reach — leaving the row `.recoveryNeeded` as
`.interruptedDuringCapture` for the user to confirm. Journals follow their
recording through `AudioFileStore.delete`, `RecordingTrash` and "Delete All
Data". Separately, `RecordingCommandRouter` stops and saves the live
recording on `UIApplication.willTerminateNotification`, which iOS posts to a
background-audio app swiped away from the app switcher; when it does, the
recording finalizes normally and needs no recovery at all.

`RecordingCompactor` (`Services/Storage/RecordingCompactor.swift`) re-encodes
already-transcribed recordings down to the current quality, for libraries
recorded before the fixed format. It is user-triggered from Settings → Storage
via `RecordingCompactionViewModel`, never automatic, and is the app's only
destructive operation that isn't an explicit delete — so: only
`transcriptionStatus == .done` recordings (anything else is still going to be
read by the pipeline, and a checkpointed resume would be corrupted), only files
more than `minimumExcessRatio` above the target, never upsampling, no DSP chain
(the diarizer reads this file and depends on natural timbre), and a re-encode to
`kurn_compact_*` in the temp directory that is verified (frames rendered, then
decodable and long enough) and `RecordingProtection`-stamped before
`replaceItemAt` swaps it in. Any failure leaves the original untouched.

`OfflineAudioRenderer` (`Services/Pipeline/OfflineAudioRenderer.swift`) is the
shared offline manual-rendering loop behind `AudioPreprocessor`,
`DiarizationPreprocessor` and the compactor. Reading the app's own AAC files
**must** go through an `AVAudioEngine` player-node render — `AVAudioFile.read`
and `AVAudioConverter` both fail on them with a generic "erro 0" on device.
`VADAudioBufferReader` owns the synchronous pull-render loop; keep it in sync
with `OfflineAudioRenderer`. `VADAudioLoader.monoSamples` accumulates its output
for callers that still need an array; `VADAudioChunkReader` instead delivers
bounded sample chunks. The heuristic `SpeakerDiarizer` retains only per-100ms
features, not the decoded recording, preserving its frame boundaries and
strictly-greater-than-one-third trailing-frame threshold.

Silero `FluidAudioVAD` uses `VADProbabilityReader` to await inference between
4096-sample chunks from the same continuous mono render. It carries the SDK's
recurrent model state across chunks and retains one probability per chunk.
It ignores streaming start/end events and applies the SDK's original offline
segmentation to those probabilities, preserving padding, maximum-duration splits
and end-of-file handling. Raw decoded audio is bounded to chunk/render buffers;
probabilities, heuristic features and output regions still grow with duration.

Both loops create engines through `OfflineAudioEngine`, enabling offline manual
rendering on the stopped engine before attaching nodes or accessing the mixer.
`AVAudioEngine.h` recommends this order: early mixer/I/O-node access can configure
device rendering. This keeps offline setup off the device-rendering path implicated
by a RemoteIO teardown RPC that aborted a test host at the manual-mode switch.

## Secure local storage for recordings

Audio files live in `Documents/Recordings/` (not `Documents/` itself) with
`FileProtectionType.completeUnlessOpen` set on the directory so new `.m4a`
files inherit it. iOS wraps each file's AES key with a key derived from the
device passcode, so the bytes cannot be read off a locked device. That covers the
device only: recordings and the store are part of an iCloud or computer backup, under
that backup's encryption (`PRIVACY.md`, "Device backups"), so never claim Data
Protection for a backup. `.completeUnlessOpen` (rather than `.complete`) is
chosen so an in-progress recording survives the screen locking mid-meeting.

Whether a device backup takes the meetings is the person's choice (Privacy & Cloud,
`AppSettings.meetingsInDeviceBackups`, on by default because there is no sync).
`DeviceBackupScope` (`Services/Storage/`) says which files that covers (the glossary's directory among them): a flag on the recordings
directory covers all it holds, and the store's files are flagged one by one, again on every
store open and every time the app goes to the background, since a replaced file loses its flag.
Enhanced copies, the recordings trash and the pre-update store backups are never in a backup;
quarantined files follow the choice, because one may be the only copy left. The setting is saved
only after the files were flagged. New meeting content kept outside those places is added there.

`RecordingProtection` (`Infrastructure/RecordingProtection.swift`) owns the
directory setup, the per-file attribute application, and the one-shot
migration of any legacy `.m4a` left in `Documents/` from older versions —
called from `RecordingRecovery.recoverOrphans` at launch. Every read path
resolves files through `AudioFileStore.resolveURL(fileName:)`, which prefers
the protected directory and falls back to `Documents/` for any
not-yet-migrated leftovers.
The diarization preprocessor's `kurn_diar_` WAV is stamped `.completeUnlessOpen` via
`RecordingProtection.applyAndVerify` before any audio is written, and is removed if
protection or writing fails. Before the diarizer opens that WAV,
`TranscriptionService` waits for protected data (`ProtectedDataAvailability`), so a
lock during preprocessing delays diarization instead of collapsing it to one speaker.
If protected data is lost during diarization and the result looks like the unreadable
fallback (one speaker or degraded), it reruns diarization up to three attempts because
the WAV cannot be reopened while the device is locked.

A separate access layer, `RecordingAccessGate`
(`Services/Security/RecordingAccessGate.swift`), guards the app behind
`LAContext.evaluatePolicy(.deviceOwnerAuthentication, ...)` (Face ID /
Touch ID / passcode) once per foreground session, re-locking on every
`scenePhase == .background` transition. Disabling
`AppSettings.requireAuthForRecordings` (Settings → Recording) turns off the
prompt while leaving the on-disk encryption in place.

**The lock is a window, not a view branch** — and that distinction is the
whole design. It used to be `if isLocked { LockedRecordingsView } else { … }`
inside `MeetingsListView` (and a second copy in `DocumentsListView`), which
conflated "what is visible" with "what exists in the hierarchy": every
`.sheet` attached to the unlocked branch was *destroyed* on lock. That made
protecting content and preserving the user's work mutually exclusive, one
sheet at a time — keeping the Settings sheet inside the branch discarded an
in-progress template edit and reopened at the Settings root, while moving it
out preserved the edit. Moving the *wrong* ones out (meeting detail, the Ask
chat, share) silently removed the only thing keeping a pushed transcript off
the screen of a borrowed unlocked device, since `MeetingDetailView` has no
gate of its own.

So the cover now lives above everything, in its own `UIWindow`:

- `SecurityCoverState` (`Infrastructure/SecurityCoverState.swift`) is the pure,
  unit-tested decision — `.hidden` / `.privacy` / `.locked` resolved from scene
  phase plus gate state. A non-active scene always wins, so even a locked app
  shows the neutral privacy cover mid-transition, which is what the
  app-switcher photographs. Only `.locked` takes key window status, because
  only it has controls and a keyboard to feed.
- `SecurityCoverWindow` (`Views/Security/SecurityCoverWindow.swift`) owns the
  window at `UIWindow.Level.alert + 1` and the `securityCover(…)` modifier
  `KurnApp` attaches. It hides rather than tears down, and learns its
  `UIWindowScene` from a `didMoveToWindow` probe rather than guessing through
  `connectedScenes`.
- `SecurityCoverView` (`Views/Security/SecurityCoverView.swift`) renders
  `PrivacyCoverView` or `LockedRecordingsView` and hosts the Settings escape
  hatch — required because a device with no passcode configured can never
  authenticate, and nothing below the cover window is reachable. The hatch is
  offered **only** in that case (`RecordingAccessGate.offersSettingsEscapeHatch`)
  and is a minimal screen holding the require-authentication toggle alone,
  never the full `SettingsView`: anything reachable from the lock screen is
  reachable without authenticating, so it must not read meeting content,
  change where content is sent, or destroy it.

Being past the lock once is not enough for changes that weaken it or redirect
content. `SensitiveActionAuthorizer` (`Services/`) re-authenticates — when
`requireAuthForRecordings` is on — before turning the lock off, saving or
adding a provider (its key or base URL decides where transcripts go), "Delete
all data", and the store-recovery shell's salvage/restore/fresh start, which
run before the cover exists. A device with no passcode is authorized (there is
no protection to preserve); a dismissed prompt is a no-op, not an error. New
actions of the same kind should go through it rather than a bare tap.

Two consequences worth keeping: sheet placement in `MeetingsListView` is no
longer a security decision (nothing is torn down, so presentations go wherever
reads best), and the cover closes a gap the old `PrivacyCoverView` `ZStack`
sibling never could — a presented sheet renders *above* the root view, so the
app-switcher snapshot used to capture the Ask chat's transcript excerpts.

`RecordingRecovery` also no longer deletes unreadable orphans ≥1 MB outright.
`AudioRecorderService` separately recovers from
`AVAudioEngineConfigurationChange` (e.g. the engine bouncing when the device
locks) by restarting in place, or pausing with a banner if the audio format
changed.

## Attached documents (PDFs)

A meeting can carry PDFs as reference material for its summaries
(`MeetingAttachment`, one-to-many on `Meeting`, `.cascade`). Unlike a
`MeetingPhoto`, an attachment belongs to the meeting rather than a recording:
it has no moment on a timeline.

- **Two entry points, one importer.** "Add PDF" in the Audio tab's attachments
  section opens a `.fileImporter`; a PDF shared from another app arrives
  through `CFBundleDocumentTypes` (PDF, `LSHandlerRank` Alternate,
  `LSSupportsOpeningDocumentsInPlace` **false**, so iOS copies it into
  `Documents/Inbox/`) and `onOpenURL` → `IncomingFileInbox`, which
  `ContentView` turns into `AttachToMeetingView` (pick a meeting or start a new
  one). Both call `MeetingAttachmentImporter`: copy into
  `AttachmentFileStore` (`Recordings/Attachments/`, same protection and
  shallow-scan invisibility as `Photos/`), extract the text off main under the
  `.photoTextRecognition` reservation (`PDFTextExtractor` — PDFKit's text
  layer, Vision OCR for at most `maxOCRPages` scanned pages), then
  `MeetingLibrary.addAttachment`. Each step undoes the previous on failure; a
  locked or unreadable PDF is refused (`AppError.attachmentImportFailed`), one
  with no readable text is kept and adds nothing to prompts.
- **The two screens hold no logic.** `MeetingDetailAttachments` renders
  `MeetingAttachmentsViewModel` (picker, Quick Look preview, import in flight,
  delete) and `AttachToMeetingView` renders `AttachToMeetingViewModel` (search
  via `Meeting.matches(search:)`, attach to a meeting, or
  `MeetingAttachmentImporter.importPDFsIntoNewMeeting`, which deletes the new
  meeting again when nothing went in); the row text is
  `MeetingAttachment.detailsText`. Both view models take their importer and
  library as factories, and `MeetingLibrary`'s `persist` seam lets tests fail
  a commit to reach every rollback.
- **The Inbox copy is unprotected, so it never outlives the decision.**
  `IncomingFileInbox.finish()` deletes it whichever way the sheet closes,
  deletes only files inside the Inbox (never a URL elsewhere), and
  `sweepStaleCopies` on every activation removes what a killed process left.
  The sheet sits below `SecurityCoverWindow` like every other presentation.
- **Prompts read it through `Meeting.assembledContextText()`** — the
  transcript followed by KurnCore's `AttachmentPromptContext` block — used by
  summaries, the per-meeting
  chat and generated documents. The block is capped per document and in total,
  hard-wraps long lines (`SummaryService.splitTranscript` only breaks on lines),
  and is empty when nothing is transcribed: a document is context for a meeting,
  not a meeting. `SummaryPrompt`, the map-stage `notesTemplate` and the
  full-context chat prompt tell the model the documents are reference material,
  never speech, and carry no `[mm:ss]`.
- Deletion goes through the journal like photos (`RecordingTrash` knows the
  `attachments` source and the sweep counts attachment rows), and
  `LibraryEraser` deletes the rows and `AttachmentFileStore.deleteAllAttachments`.

## Imported audio

Audio recorded elsewhere (Voice Memos, another recorder, a downloaded file) becomes an ordinary
`Recording` segment, so playback, transcription and export need no special case. Three entry points:
"Import audio" in a meeting's Audio tab and overflow menu (`MeetingAudioImportViewModel`), "Import audio"
in the meetings list's options menu, and another app's share sheet (`public.audio` in
`CFBundleDocumentTypes`); the last two go through `IncomingFileInbox` → `AttachToMeetingView`, which asks
which meeting. `MeetingFileImporter` sends each file to the importer for its `ImportableFileKind` (audio →
`MeetingAudioImporter`, PDF → `MeetingAttachmentImporter`) and owns the "new meeting, removed again when
nothing went in" rule. `MeetingAudioImporter` converts with `SpeechAudioEncoder` (shared with
`RecordingCompactor`; no DSP chain) into a `kurn_import_` temporary file, verifies and protects it, then
moves it into the recordings directory and saves the row in one main-actor step, so the orphan sweep cannot
adopt it in between. The source is never modified; `recordedAt` is its creation date. Anything Core Audio
cannot read (Ogg/Opus voice notes, for one) is refused with `AppError.audioImportFailed`.
