# Durability and diagnostics

Part of the developer guide indexed in [`CLAUDE.md`](../../CLAUDE.md). Recovery, trash, journals, operation log, operation outcomes and crash reports.

## Durability & recovery (`Services/Recovery/`, `Infrastructure/`)

The H1–H10 resilience track (closed; its remaining gaps are in
`docs/roadmap.md`) came out of a repository-wide failure-path audit and turned
six operational invariants into tested contracts:

- **H-I1** Once capture is acknowledged as running, a write failure is detected
  and surfaced; the app never keeps counting while silently dropping audio.
- **H-I2** The only copy of user audio is never automatically deleted merely
  because its metadata is missing, malformed or unreadable.
- **H-I3** Success is reported only after the authoritative state is durable; a
  failed save cannot leave the UI claiming an operation completed.
- **H-I4** A fallback may preserve useful work, but it is recorded and visible;
  degraded output is never indistinguishable from the requested pipeline
  succeeding (`PipelineReport`, the transcript's "completed with warnings"
  banner).
- **H-I5** A custom network destination is exact: invalid configuration fails
  closed and never falls through to another vendor or host.
- **H-I6** Cancellation, transient failure, permanent failure, degradation and
  resource deferral are distinct states, with bounded automatic retry
  (`Recording.automaticResumeAttempts`, default 3, reset by a manual retry).

A green CI run proves the tested paths pass, not that disk exhaustion, a locked
background launch, process death or a malformed provider response behaves
safely — so **every new durability or state transition lands with a
deterministic fault-injection test in the same PR** (the fakes live in
`KurnTests/Support/FaultInjection`, `DebugSupport/` holds the debug hooks), and
the failures no simulator can reproduce are the release gate in
`docs/release-physical-checklist.md`. Diagnostics stay on device; no
recording, transcript, title, key, provider body or URL query ever goes into a
reliability event, a fixture or an export. Keep these when touching anything
that writes audio, the store, or the network:

- **The store never silently opens somewhere else.** `ModelStoreBootCoordinator`
  is a boot state machine (`KurnSchema` is the versioned SwiftData schema
  baseline). If Application Support can't be resolved it enters
  `.recoveryRequired(.applicationSupportUnavailable)` instead of falling back to
  a temporary directory; `ModelStoreBootViews` hides restore/salvage/fresh-start
  when there is no durable directory to act on. `ModelStoreProtection`,
  `ModelStoreBackupManager` and `ModelStoreSalvage` own protection, protected
  backup/restore and salvage. **Never let a `@Model` instance outlive the
  `ModelContainer` it was fetched from**: SwiftData resets a deallocated
  container's context and destroys its instances, which is why
  `ModelStoreSalvage.recoverReadOnly` fetches *and* exports inside the
  container's lifetime and returns only value types.
- **Move, then purge.** `RecordingTrash` deletes by atomically moving files into
  a protected trash folder before the model mutation and purging only once the
  save committed; `sweep(context:)` reconciles a crash mid-delete on the next
  launch. `RecordingOperationJournal` records every delete/replace boundary with
  `intent` → `trashed` → `committed` states; unreadable records are quarantined
  under `Journal/Unreadable` (never dropped), and `advance(_:to:)` returns `Bool`
  so a failed rewrite surfaces as a reliability event.
- **"Delete All Data" erases the recovery copies too.** Every durability
  mechanism above keeps meeting content somewhere on purpose — store backups
  and quarantined stores are whole copies of every transcript, the recordings'
  trash/quarantine/journal hold audio — so the user's explicit erase goes
  through `LibraryEraser` (`Application/`), never an ad hoc model delete in a
  view. It deletes every content model (including library-wide `ChatSession`s
  and `GeneratedDocument`s, which no meeting cascade reaches), saves, and only
  then removes audio, photos, attachments and every recovery location
  (`ModelStoreBackupManager.eraseAllRecoveryCopies()` is that type's one
  deletion of anything but a redundant backup). Tags, folders, smart folders,
  reliability events and diagnostic reports are kept — none carries meeting
  content. A new store of meeting-derived content must be added there. API keys are not meeting content: the dialog
  offers a second choice that also removes them (`CredentialStore.removeAllKeys`, by Keychain service, after the erase).
- **Malformed or future data is not accepted silently.** `JSONStorage` wraps
  authoritative JSON in a versioned envelope; `JSONDecodeOutcome` distinguishes
  `.corrupted(originalData:)` from `.unsupportedVersion(_, originalData:)` and
  preserves the original bytes in both cases. `RecordingProtection`,
  `RecordingQuarantine` and `RecordingRecovery` handle protected audio,
  quarantine of files that fail integrity checks, and explicit (never automatic)
  recovery; `TranscriptionRecovery` resumes from durable checkpoints keyed by a
  pipeline fingerprint (`PipelineDigest`).
- **Capture failures are visible.** `CaptureReliability` and
  `RecordingSink`/`RecordingFileFinalizer` treat sink write failures, stalls
  and storage headroom as first-class outcomes; `Services/Storage/RecordingCompactor`
  re-encodes to a temporary file, verifies it and only then swaps it in
  atomically, and only when the user asks from Settings → Storage.
- **Network and models have limits and rollback.** `LargeTransferPolicy` gates
  model downloads by network cost (Wi-Fi-only unless
  `allowsExpensiveNetworkTransfers`), `ModelFileDownloader` resumes and stages
  into a verified location, and `ModelVerification` checks integrity before a
  model replaces the previous one. `KeychainManager` returns typed outcomes and
  credential saves are explicit.
- **Concurrency has one owner.** `ResourceScheduler` is the global admission
  scheduler with per-kind weights and cooldowns; wrap work in
  `withResourceReservation(_:on:_:)` so the reservation is released on success,
  error and cancellation in the same async flow (never `defer { Task { … } }`).
  `TranscriptionScheduler` and `ResourceGuard` sit on top of it.
- **Reliability events are redacted, bounded and durable.**
  `ReliabilityEvent` (KurnCore) carries an operation ID, a kind and a log code —
  never a path, title, audio, raw text or `localizedDescription`; use
  `Error.publicLogCode` (`Extensions/Error+LogCode.swift`) for anything logged
  with `privacy: .public`. `ReliabilityEventStore` keeps at most `maxEvents`
  (500) JSONL records, protected until the first unlock; `LogExport` produces the redacted export, and
  `Views/Settings/HealthRecoveryView.swift` is the single repair surface that
  dispatches to the existing per-item recovery functions rather than
  reimplementing them.

`Tools/check_static_policy.py` enforces the log-redaction and unchecked-save
rules statically, alongside the layer rules described under "Architecture"
(baseline in `Tools/static_policy_baseline.txt`; a stale baseline entry fails
the check), and `DebugSupport/` holds the debug-only fault
injection hooks the recovery tests use.

## Crash and hang diagnostics

`Infrastructure/CrashReporting/` turns MetricKit payloads into readable reports
that stay on the device unless the user explicitly shares one.

`DiagnosticsSubscriber` registers with `MXMetricManager` unconditionally in
`KurnApp.init()` — so subscription never depends on `AppSettings`' construction
order — and checks consent at **delivery** time instead, reading `UserDefaults`
directly in `didReceive(_:)`. Without consent every payload is discarded without
touching disk. Nothing is transmitted automatically under either setting:
reports leave the device only through the explicit Share action in
`DiagnosticReportsListView`. iOS usually delivers these in a batch on the next
launch after the crash or hang, not at the moment it happens.

`DiagnosticReportFormatter` is pure and MetricKit-free *in its signature* — it
takes primitives the caller already extracted from the live payload — so it is
unit-testable against hand-authored fixture JSON rather than OS-constructed
objects. It re-serializes Apple's own `jsonRepresentation()`, which already
carries symbolicated-if-available frames and thread state, instead of walking
the call stack by hand and risking silent information loss.
`DiagnosticReportStore` owns the on-disk side.

## Operation log and outcomes

- **Operation log (OF1):** `OperationLogStore` (`Infrastructure/`) writes one protected JSON Lines file per
  launch under Application Support (`OperationLog/`), the last 7 launches within 2 MiB
  (`OperationLogRetention`, KurnCore), so a report carries earlier launches and background runs, which
  `OSLogStore(scope: .currentProcessIdentifier)` cannot. It and `ReliabilityEventStore` append through
  `DurableLineLog`: `.completeUntilFirstUserAuthentication`, so a locked recording's lines are kept (under
  `.completeUnlessOpen` a closed file cannot be reopened while locked), and a file that cannot be opened is never
  replaced. That class is only for content-free logs. Every `ReliabilityEvent` is mirrored into it
  (`KurnApp`), scene changes write `foreground`/`background` markers (a launch whose last marker is
  neither is exported as "ended while in the foreground"), and call sites without an event use
  `OperationLogStore.note`. Records are content-free (`OperationLogRecord.sanitize` collapses and clips
  them). Operations run under KurnCore's `OperationScope` (`begin`, `step`, `succeed`/`fail`/`cancel`/`skip`), which gives every sink of `ReliabilityLog` the same `OperationID`, the elapsed time and an opaque `subject` reference. Log a meeting as `OperationLogStore.reference(for:)` at `.public` instead of its ID at
  `.private`, which an export shows as `<private>`; the salt lives in the log directory and "Delete all
  data" removes both. `LogExport` writes the operation log, the reliability events and the harness trace.
  Knowledge compilation and backfill, summary, translation, auto-tagging, the semantic index, playback enhancement, storage compaction and the post-transcription work run under that scope; no `.private` interpolation hides an ID any more (what stays `.private` is `detail=` error text). Model downloads and the transcription coordinator keep their own events and run IDs (the coordinator's carry the recording's `subject` reference); moving them onto the scope is open in the roadmap.
  The export opens with an environment header (`LogExport.environmentHeader`: build, system, log level, low
  power mode, free disk, never a provider, title or path). Settings → Diagnostics offers "Log everything for 1
  hour" (`AppSettings.diagnostics.startVerboseLogging`): it raises the level to debug and stores the level to return to in
  a `VerboseLogWindow`, which `endVerboseLoggingIfExpired` ends at launch and on activation, so a killed
  process never leaves debug logging on.
- **Operation outcomes (OF0):** an operation a person waits for ends in an `OperationOutcome` (KurnCore: `running(step,
  completed, total)`, `succeeded`, `upToDate`, `partial(Tally)`, `skipped(code)`, `failed(code)`, `cancelled`), never in a
  bare "skipped" or an absent result. `OperationSkipReason` is the closed vocabulary for why nothing ran;
  `OperationOutcomePresentation` decides tone, headline key, progress, haptic and whether the result stays on screen
  (a `partial`, `failed` or a `skipped` that needs action stays with its reason and a retry; the rest leaves after about
  4 s). `OperationFeedbackText` (Application) words it from the localization tables, trying
  `<headline key>.<operation>` first; `OperationFeedbackBanner` (Views) is the one view, and it owns the haptic and the
  VoiceOver announcement. A silent automatic skip publishes nothing.
  A coordinator listed in `Tools/operation_registry.json` must publish an `OperationOutcome` and record its operation
  through `OperationScope`; `Tools/check_operation_registry.py` (run by `check_static_policy.py`) fails otherwise. Add a
  new waited-for operation to the registry in the same change.
- **Operation results per operation (OF2):** the Knowledge backfill (`OperationBatchReport`)
  keeps a per-item result on screen until dismissed ("Stopped after n of m — reason", the first failures, "Retry the
  ones not done"). After a transcription, KurnCore's `PostTranscriptionReport` (title, index, Knowledge) is kept
  per recording by `PostTranscriptionWork` (`TranscriptionCoordinator.postTranscription`) and shown by `PostTranscriptionResultLine`
  ("Title ✓ · Index ✓ · Knowledge ✗", reasons on tap, kept until seen); a new failure is announced once
  (`claimPostTranscriptionAnnouncement`), and the run is the registered `post_transcription` operation. The
  recording row's transcription line is decided by `RecordingStatusLine` (reason plus the `AppError.recoveryAction`
  step, "Queued to resume — attempt n of 3", "Completed with warnings (n)"); after a relaunch only the fixed failure
  code remains, read back from the reliability store by `OperationFailureIndex` (the `transcription` events carry the
  recording's `subject` reference; no schema change). The Summary tab names the staged part ("Condensing part n of m…", then "Writing the final summary", which is not counted as a part)
  and says when a rejected single request fell back to stages (`onFellBackToStaged`). Storage compaction reports
  complete / stopped early / nothing done (`RecordingCompactionResult`, never "compacted" after a stop), and a PDF
  import batch reports files without readable or with truncated text (`AttachmentImportSummary`). Their mappings to
  `OperationOutcome` are swept by `OperationOutcomeContractTests` (no `skipped`/`failed` without a code, nothing stays
  on screen without a haptic).
