# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Overview

Kurn is a local-first iOS + watchOS app (Swift 6, SwiftUI, SwiftData) for recording
meetings, transcribing audio, diarizing speakers, and generating structured AI
summaries. Everything is stored on device; optional models require explicit
user-approved downloads, and cloud (Whisper-compatible) transcription and cloud
AI features send data only to the selected provider. ASR, diarization, and live
preview load cached models locally, never downloading as runtime recovery.

Beyond the summary, a transcript also feeds three further derived artifacts, each
opt-in and each described in a guide of its own ("Guides" below): **Knowledge** (the Knowledge
Engine's canonical facts across meetings), free-form **documents** synthesized
across meetings (`GeneratedDocument`), and an optional **LLM correction pass** over
the fused segments. All three are LLM-backed and therefore off by default — the rule
throughout is that a fresh install transcribes offline and asks before it ever
reaches the network.

The iOS app targets **iOS 26.0** and uses the system's Liquid Glass chrome
directly (see "Navigation chrome" in the [Interface](docs/guide/interface.md) guide); the watchOS companion still targets
watchOS 10.0. There is no `#available` fallback for pre-26 iOS — the floor is the
deployment target.

The project is an Xcode project (`Kurn.xcodeproj`) with three app targets: `Kurn`
(app), `KurnWatch` (watchOS companion), and `KurnLiveActivityExtension`
(widget/Live Activity). Tests live in `KurnTests` (Swift Testing, not XCTest),
`KurnSwiftDataTests` (SwiftData store boot/salvage and concurrency-sensitive
suites, split into their own target for process isolation), `KurnUITests`
(accessibility audit and fastlane screenshots) and `KurnWatchUITests`.
There is no root `Package.swift`; five local packages live under `Packages/`:
`Packages/KurnCore` (pure-Foundation logic — `AppError`, `ReliabilityEvent`,
the filesystem/clock seams, the transcript pipeline value types — compiled and
tested with `swift test` on Linux, no Xcode needed; see
`Packages/KurnCore/Package.swift`), `Packages/KurnKnowledge` (the Knowledge Engine's
pure logic — closed vocabularies, extraction and evidence validation, temporal reducer, lifecycle,
wiki/timeline/graph/community projections, search ranking, inference, review hints and the processing
policy — split out of KurnCore; it depends only on KurnCore, KurnCore never on it, and
`KnowledgeFailureReason` stays in KurnCore because `AppError` reads it; its tests and the
`Fixtures/knowledge*` golden sets live in `Packages/KurnKnowledge/Tests`; `Tools/check_static_policy.py`
enforces the direction), `Packages/AgentHarness` (standalone Foundation-only
agent loop, context compaction and vendor wire formats, with no dependencies),
`Packages/KurnProviders` (the provider layer's pure logic — per-model `ContextBudget`, `/models` listing
decoding, `ModelPricing`, the decoding of cloud transcription (`WhisperVerboseTranscript`, `ScribeTranscript`) and
Gemini speech (`GeminiSpeechAudio`) responses, the request bodies each vendor is sent — summary and buffered text
(`AnthropicTextRequest`, `OpenAIChatRequest`, `GeminiTextRequest`, taking plain values, not `TextGenerationOptions` or
`AIProvider`), the transcription upload (`MultipartFormBody`, `TranscriptionRequestFields`) and speech synthesis
(`SpeechRequestBody`) —, and `Retry-After`/error-body reading (`ProviderHTTPHeaders`); it
depends on KurnCore and AgentHarness, none of the other packages depends on it, and `Tools/check_static_policy.py`
keeps it free of Kurn, Apple UI/audio/network frameworks and `os` so it builds on Linux. The vendor clients stay in
`Kurn/Providers/`: they need URLSession delegate streaming, `AppLog`, the Network framework and FoundationModels,
and they wrap these decoders with logging and `AppError` mapping),
and `Packages/WhisperCpp`, whose only target
is a `.binaryTarget` pointing at whisper.cpp's official prebuilt XCFramework
release asset (see "On-device Whisper (whisper.cpp)" in the [Transcription](docs/guide/transcription.md) guide). The only remote
package is FluidAudio.

## Guides

The detail of each subsystem is in `docs/guide/`, one file per area. **Before changing code in an area, read its guide**:
it holds the contracts, the reasons and the traps the code alone does not show. Code comments and documents cite a section
by its name (`CLAUDE.md, "Cloud consent"`); this table says which file holds it, and
`grep -rn "^#.*<name>" docs/guide` finds the subsections it does not list.

| Guide | Read it before touching | Sections |
| --- | --- | --- |
| [Agent harness](docs/guide/agent-harness.md) | `Packages/AgentHarness/`, `Kurn/Application/Agent/`, `Kurn/Persistence/Agent/`, `Kurn/ViewModels/Chat/` | Agent harness · Harness recovery and presentation reads · Awaited runtime persistence and initial session owner |
| [Build, CI and release](docs/guide/build-and-release.md) | `.github/`, `fastlane/`, `Tools/` checks; before reading a CI result | Verifying without a local macOS/Xcode toolchain · Releasing · CI supply chain |
| [Evaluation](docs/guide/evaluation.md) | `Tools/evaluation/`, `KurnEvaluation`, the evaluation suites and workflows | Live provider qualification · Ask evaluation (K7.0) · Identity evaluation (K0.4 / K7.6) · Measuring accuracy (WER / DER) · Pipeline evaluation matrix on public datasets |
| [Data and storage](docs/guide/data-and-storage.md) | `Kurn/Models/`, `Kurn/Persistence/`, `Kurn/Services/Storage/`, `Kurn/Services/Security/` | Data model · Audio storage format · Secure local storage for recordings · Attached documents (PDFs) · Imported audio |
| [Capture and playback](docs/guide/capture-and-playback.md) | `Kurn/Services/Capture/`, `RecordingControl/`, `Playback/`, `Enhancement/`, `Speech/`, `KurnWatch/`, `KurnLiveActivityExtension/` | Cross-device control · Minimizable recorder · Frictionless capture · Capture continuity · Playback · Enhanced playback copies · Read aloud (text-to-speech) |
| [Transcription](docs/guide/transcription.md) | `Kurn/Services/Transcription/`, `Pipeline/`, `FluidAudio/`, `ModelDownload/` | Transcription pipeline · Live transcription |
| [Providers, consent and settings](docs/guide/providers-and-settings.md) | `Kurn/Providers/`, `Packages/KurnProviders/`, `Kurn/Services/Generation/`, `Kurn/Settings/` | Providers · Cloud consent · Settings & secrets |
| [Search, documents and export](docs/guide/search-and-documents.md) | `Kurn/Services/Search/`, `Embedding/`, `Export/`, `Kurn/Persistence/KurnSchema*.swift` | Semantic search & chat · Derived artifacts: documents · Export formats |
| [Durability and diagnostics](docs/guide/durability.md) | `Kurn/Services/Recovery/`, `Kurn/Infrastructure/`, anything that writes audio or the store, any operation a person waits for | Durability & recovery · Crash and hang diagnostics · Operation log and outcomes |
| [Knowledge Engine](docs/guide/knowledge-engine.md) | `Packages/KurnKnowledge/`, `Kurn/Application/Knowledge/`, `Kurn/Models/Knowledge*.swift` | Knowledge Engine decisions · Knowledge known entities (G2) · Global wiki projection (K2.1) · Knowledge maintenance lint (K2.2) · Knowledge settings and explicit backfill (K2.7) · Knowledge deletion (K2.8) · Whole-library reader (K8.3–K8.5) · Knowledge source set (K8.1) · Knowledge entity-indexed reads (K8.2) |
| [Reading Knowledge](docs/guide/knowledge-reading.md) | `Kurn/Views/Knowledge/`, `Kurn/ViewModels/Knowledge/`, `Kurn/Application/Agent/Tools/` | Meeting detail Knowledge mode (K2.3) · Scoped Knowledge reader and navigation prototype (K2.4 / K0.5) · Knowledge local search (K2.5) · Knowledge review inbox (K2.6) · Temporal reducer (K3.1) · Lifecycle state machines (K3.2) · Knowledge timeline (K3.3) · Knowledge comparison (K3.4) · Knowledge source time (K7.1) · Knowledge derived edges (K7.4) · Knowledge communities (K7.5) · Knowledge late arrivals (K3.5) · Knowledge written events (K7.2) · Knowledge graph query (K4.1) · Knowledge graph layout (K4.2) · Knowledge graph explorer (K4.3) · Knowledge in Ask (K5.1) |
| [Interface](docs/guide/interface.md) | `Kurn/Views/`, `Kurn/DesignSystem/`, `KurnUITests/` | Visual system · Navigation chrome · Accessibility |

## Where documentation lives

This file holds the rules, the map and the index of the guides; `docs/guide/` is the
architecture reference, one file per area ("Guides"); `README.md` describes
what the app does; `SECURITY_MODEL.md` is the threat model security scans
rerank findings against (keep its component names stable). `docs/` holds only documents with a lasting job:
`docs/architecture.md` (the module/layer/flow map, pointing back here for depth),
`docs/contracts/` (the native-harness contract and its machine-checked catalog),
`docs/roadmap.md` (the single list of open work — nothing shipped is described
there), `docs/pipeline-evaluation.md` (the recorded accuracy history of the transcription pipeline),
`docs/knowledge-evaluation.md` (the same for Ask over knowledge, entity identity and library scale),
`docs/design/` (`design-system.md`, the guide to tokens and components; historical prototypes, design decisions and accessibility audit history),
`docs/supported-languages.md`, and the two release checklists
(`docs/app-store-submission-checklist.md`, `docs/release-physical-checklist.md`).
Do not add a separate plan or review document for a new track: put its open
items in the roadmap and, as items ship, move what stays true into the guide of its area
or the README and delete them from the roadmap. Keep this file short: it is read whole by every
agent session (`Tools/tests/test_developer_guide.py` holds its size and checks that every cited section exists). Code comments cite types or
`CLAUDE.md` sections, never a plan document that will be deleted.

## Commands

Builds/tests require macOS with Xcode 27 (the iOS 27 SDK, which App Store Connect requires from April 2027; the
deployment target stays iOS 26.0). CI's macOS jobs run on the `xcode-27` image with the Xcode that
`.github/actions/select-xcode` pins, and use `iPhone 17` as the simulator
destination (see `.github/workflows/swift.yml`); substitute an installed simulator
name locally if needed.

```bash
# Build
xcodebuild -project Kurn.xcodeproj -scheme Kurn \
  -destination 'platform=iOS Simulator,name=iPhone 17' build

# Run all tests
xcodebuild -project Kurn.xcodeproj -scheme Kurn \
  -destination 'platform=iOS Simulator,name=iPhone 17' test

# Run a single test (Swift Testing uses -only-testing:Target/Suite/test)
xcodebuild -project Kurn.xcodeproj -scheme Kurn \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  test -only-testing:KurnTests/SummaryJSONParsingTests

# Lint (must pass before build in CI)
swiftlint lint --config .swiftlint.yml

# Xcode-free checks that also run in CI (work on Linux)
python3 Tools/check_static_policy.py
(cd Packages/KurnCore && swift test)
(cd Packages/KurnKnowledge && swift test)
(cd Packages/KurnProviders && swift test)
(cd Packages/AgentHarness && swift test)
```

Unit tests compare localized output against the same `NSLocalizedString` the code formats, never against an
English literal, so they pass on a simulator in any language; to reproduce the CI runner exactly, pass
`-testLanguage en` or use a simulator set to English. `KurnUITests` has a 26.5 deployment target, so a 26.4.x
simulator cannot run the UI suites.

If `xcodebuild`/SwiftLint can't find SourceKit, point the toolchain at Xcode:
`sudo xcode-select -s /Applications/Xcode.app/Contents/Developer`.

## Verifying a change

Builds and tests need macOS and Xcode. Where you cannot run them, **do not claim a change compiles or passes: verify it
through the `iOS CI` workflow** on a pull request, and say that results are pending until then.

- Every pull request runs the Linux jobs; the macOS job (`app-tests`) runs only when the changed paths need it. Never claim
  a change passes from a run that skipped it. Read compile errors and test failures in the `app-tests` log.
- New logic needs a test in the same pull request: `coverage-gate` asks for 80% of the in-scope lines added and holds a
  floor per layer. Never lower a floor or add an exclusion to make a pull request pass.
- A runner that was never acquired is infrastructure, not code: re-run the failed jobs.
- A test that touches only package types lives in that package, where it runs on Linux.

The jobs, the gate and the release pipeline are in [Build, CI and release](docs/guide/build-and-release.md).

## Architecture

MVVM with `@Observable` `@MainActor` view models, value-type async services, and a
single app-wide SwiftData `ModelContainer`. The layers (under `Kurn/`):

- **Models/** — SwiftData `@Model` classes (`Meeting`, `Recording`, `Transcript`,
  `Speaker`, `Summary`, `Tag`, `Folder`, `SmartFolder`, `SemanticChunk`,
  `GeneratedDocument`, `ChatSession`, `MeetingPhoto`,
  `MeetingAttachment`) plus
  shared value types grouped by subject — `AIProvider.swift`,
  `PipelineEngines.swift` (one engine enum per pipeline stage),
  `ProgressPhases.swift` (the progress vocabulary reported to the UI),
  `LibraryEnums.swift`, `CaptureEnums.swift`, `Highlight.swift` — plus
  `MeetingFilter`, `MeetingLanguage`, `TranscriptionCheckpoint`, `FolderCatalog`,
  `SummarySection`, `SummaryTemplate`, `UsageStats`, `DocumentSourceResolver`).
- **Services/** — audio capture, transcription pipeline (`Services/Pipeline/`),
  on-device FluidAudio engines, diarization, live transcription preview,
  summaries and document generation, folder analytics, auto-tagging. These
  are mostly `struct`/`actor` types operating on plain values so they stay
  decoupled from SwiftData and safe off the main actor. Grouped by feature
  (`Capture/`, `Storage/`, `RecordingControl/`, `Transcription/`, `Pipeline/`,
  `FluidAudio/`, `ModelDownload/`, `Generation/`, `Search/`,
  `Embedding/`, `Enhancement/`, `Playback/`, `Speech/`, `Media/`, `Security/`,
  `Export/`, `Recovery/`, `Library/`, `Notifications/`); a new file goes in the folder of its
  feature, not the root.
- **Providers/** — vendor clients behind one protocol per capability:
  `LLMProvider` (text generation — Apple's on-device `FoundationModelsProvider`
  plus the cloud vendors), `TranscriptionProvider` (cloud speech-to-text) and
  `SpeechSynthesisProvider` (read aloud). Shared
  networking is split by responsibility: `ProviderHTTPPolicy` owns budgets and
  request/replay semantics,
  `ProviderURLPolicy` owns destination validation, `ProviderHTTPTransport` owns
  bounded execution/retry, and `ProviderResponseParsing` owns decoding contracts.
- **Application/** — `@MainActor` use cases over the store that sit below the
  UI, driven by the scene and by non-UI entry points alike:
  - `MeetingLibrary` owns every user-initiated library mutation (create and
    delete meetings, recordings, photos, attachments, summaries; tags, folders, smart
    folders, generated documents), with their rules — trimmed names,
    case-insensitive tag uniqueness, journaled file cleanup — and throws the
    save failure as `AppError`. Views call it; they never `insert`/`delete`
    into a `ModelContext` themselves.
  - `TranscriptionCoordinator` owns every transcription run: start, pause,
    stop, resume budget, persisting the transcript, speaker reconciliation
    (`+Speakers`), correction retry, and the post-transcription enrichment
    it hands to `AITitleCoordinator`, `SemanticIndexCoordinator` and the
    Knowledge compiler. It is `@Observable` because the meeting screen renders
    per-recording progress from it, but it serves the `BGProcessingTask`
    runner as much as the UI, which is why it is not a view model.
- **ViewModels/** — `@MainActor @Observable` state for one kind of screen, in feature
  subfolders (`Chat/`, `Knowledge/`, `Recording/`, `ModelDownload/`, `Export/`, `Meeting/`,
  `Recovery/`): `SummaryViewModel` (generate/translate summaries), `RecorderViewModel`,
  `MeetingChatViewModel`, …, the presentation policies beside them, and the two owners that
  keep a view model alive past its screen (`ChatConversationHost`, `RecordingSessionController`,
  which stay here because Application/ may not name a view model). A type that is not screen
  state belongs in the layer that owns its subject (`ChatArtifactStore` in `Application/Agent/`,
  `DocumentExport` and `MeetingExportItem` in `Services/Export/`).
- **Views/** — SwiftUI screens, plus the UIKit glue that hosts them
  (`SecurityCoverWindow`), grouped by feature (`Chat/`, `Knowledge/`,
  `MeetingDetail/`, `MeetingsList/`, `Library/`, `Recording/`, `Security/`,
  `Settings/`, `Shared/` for components several screens use).
- **DesignSystem/** — the UI tokens the Views read: `Theme` (colour roles and
  typography; `Theme+Layout` spacing, corners and sizes, `Theme+Motion`,
  `Theme+Stage` for the always-dark recorder and camera), the localized colour and icon names VoiceOver
  reads (`ColorAccessibility.swift`) and `kurnAnimation`
  (`MotionSafeAnimation.swift`). It sits below the screens and, unlike Views/,
  is measured by the coverage gate (`ThemeContrastTests`).
- **Persistence/** — the SwiftData store itself: the versioned schemas and
  their frozen copies (`KurnSchema*.swift`), the store's boot, protection,
  backup and salvage (`ModelStore*.swift`, `ModelContainerBootstrap`), and the
  chat's session store and recovery records (`Persistence/Agent/`:
  `SwiftDataAgentSessionStore`, `ChatRunRecord`, `ChatRunRecovery`,
  `ChatReplayHistory`, …). It sits on Models/ and names no Services/ or
  Providers/ type; Models/ and Providers/ never name it.
- **Settings/** — `AppSettings` (the observable preferences and their
  `UserDefaults` keys, split into `AppSettings+*.swift` by subject, with
  cohesive subjects in stores of their own that it owns: `PipelineSettings`,
  `settings.pipeline`, holds every stage's engine, model variant and download
  consent and the large-transfer network policy; `CaptureSettings`,
  `settings.capture`, the microphone, bit rate, live preview and Live Activity
  title; `DiagnosticsSettings`, `settings.diagnostics`, the log level, the
  verbose-logging window and the diagnostic-reports consent), the
  observable key status `CredentialStore`, template sync (`CloudSettingsSync`,
  `TemplateSyncMerger`), and the small extensions that read settings on behalf
  of a lower layer (`TranscriptionPreset+Settings`,
  `ModelCatalogUpdater+Settings`, `ReadAloudController+Settings`). It sits
  above Services/ and Providers/ (it builds `PipelineConfiguration`) and below
  Application/; Models/, Providers/, Services/ and Persistence/ never name it —
  they take values or closures from above.
- **Infrastructure/** — errors, logging, keychain, the protected export
  temporary file, extensions, the durable provider circuit used only by
  automatic cloud enrichment, the large-transfer policy shared by cloud audio
  and model downloads, file protection and reliability events: utilities that
  name no type of Models/, Services/, Providers/, Persistence/ or Settings/.
  The resource scheduler and model-download consent are in Services/, the
  background transcription scheduler in `Application/Background/`. The recording durability layer (trash, operation journal,
  quarantine, recording and transcription recovery, capture reliability events)
  is feature code in `Services/Recovery/` — see "Durability & recovery" in [its guide](docs/guide/durability.md).
- **AppIntents/** — `StartRecordingIntent`/`KurnShortcuts` (Siri, Shortcuts);
  the matching Control Center control lives in `KurnLiveActivityExtension`.
- **Composition root** — `Kurn/AppComposition.swift` builds every
  store-dependent coordinator (`TranscriptionCoordinator`, `SummaryViewModel`,
  `SemanticIndexCoordinator`, `KnowledgeCompilationCoordinator`, …) with its dependencies
  passed at construction, runs the launch recovery sweeps once per container,
  and owns the instances for the life of the process. The scene
  (`KurnApp.appEnvironment`) and the `BGProcessingTask` runner
  (`TranscriptionScheduler`, via `BackgroundTranscriptionContext`) both get
  them from there — never build a second view model or `AppSettings` for a
  non-UI entry point, and never inject a dependency by assigning a property
  after construction.
- **DebugSupport/** — `#if DEBUG` only, compiled out of Release.
  `ScreenshotSeedData` seeds a handful of plausible meetings (text from
  `ScreenshotSeedText`, in the launch language) into the in-memory
  container `KurnApp` builds when launched with `"UI-Testing-Screenshots"`,
  backing both the fastlane screenshot run and `AccessibilityAuditUITests`. It
  never seeds a real recording or transcript.

Dependencies point down: Models/Providers/Services/Persistence/Infrastructure/Application/
AppIntents never name a type declared in ViewModels/, Views/ or DesignSystem/,
ViewModels/ never name one declared in Views/ or DesignSystem/, and
DesignSystem/ names no view model or View. `Tools/check_static_policy.py` enforces this
(`upward-dependency`), together with no store mutations (`view-store-mutation`)
and no `KeychainManager` (`view-keychain`) in Views. There are no
grandfathered exceptions; keep it that way by moving a shared type down or
inverting the dependency, not by adding a baseline entry.

Below the UI the same check (`lower-layer-dependency`, table
`LOWER_LAYER_FORBIDDEN`) keeps Models/, Providers/, Services/, Persistence/,
Settings/ and Infrastructure/ from naming a type declared in Application/ or
AppIntents/, Models/ from naming one in Services/, Providers/ or Persistence/,
Providers/ from naming one in Services/ or Persistence/, Persistence/ from naming
one in Services/ or Providers/, and Models/, Providers/, Services/ and
Persistence/ from naming one in Settings/, and Infrastructure/ from naming one in
Models/, Services/, Providers/, Persistence/ or Settings/. It reads top-level declarations only, since nested names such
as `Result` repeat across layers. Its baseline is empty: the edges that
predated it (2026-12-20) were fixed, and show the shapes to use.
`extension-member-dependency` applies both rules' directions to members an
extension adds (`.supportsAgentChat` declared in Application/ on a Providers/
type): a `.name` use of a non-private member of a top-level extension in a layer
above, counted only for member names declared once in the app, watch, widget and
package sources, since a shared name says nothing about which one a use means. Its
baseline is empty too; its first finding moved the start-request notification
names into the Live Activity contract file.
`ContextBudget` moved down to Providers/, `RecordingControlAction` into the Live
Activity contract file both targets compile, the background schedulers drive
`BackgroundTranscriptionWork` / `BackgroundKnowledgeWork` protocols that
Application/ adopts, `RecordingLauncher` takes a meeting factory that
Application/ supplies, the value types a model stores or returns
(`ChatMessage`, `TokenUsage`, `AudioSinkFailure`, `SemanticSearchCandidate`,
`MeetingTranscriptGroup`) live in Models/, a model's file URL is an extension
beside its file store in Services/ (`Recording.fileURL`, `MeetingPhoto.fileURL`,
`MeetingAttachment.fileURL`), and `ChatDocumentEffectWriter`, which replays the
chat's document tools, is in Application/Agent/; `ChatSession.harnessSnapshot()`,
which reads the session store, is an extension in Persistence/Agent/; a lower
layer that needs a preference takes the value (`ReadAloudController.start(_:provider:preferences:)`)
or a closure (`ModelCatalogUpdater(usesCloud:)`), and shares a key constant by declaring
it itself (`ChatReasoningPreference.storageKey`); Persistence's salvage takes the meeting export's
renderer as a closure (`ModelStoreSalvage+MeetingExport` in Services/), and `RecordingProtection`'s
legacy migration takes the quarantine as one (`RecordingProtection+Quarantine`). For Infrastructure/,
`ResourceScheduler` and `ModelDownloadConsent` moved to Services/, `TranscriptionScheduler` to
`Application/Background/`, `ModelSet` is a bare enum in Models/ whose `isInstalled` is an extension in
`Services/ModelDownload/`, and `DiagnosticsSubscriber` takes its consent check as a closure from `KurnApp`
(`DiagnosticPayloadIntake.consentKey` is the key `AppSettingsKeys` reuses).

### Change discipline

Prefer coherent architectural boundaries over incremental patches. Before extending
an already large type or test suite, extract cohesive responsibilities into focused
files and keep dependencies directional. Remove obsolete paths when compatibility no
longer requires them, keep legacy adapters isolated from active production flows, and
make tests mirror the production boundary they verify. Treat approaching SwiftLint
file/type limits as a refactoring signal rather than using the remaining line budget.

## Conventions

- **Errors:** surface recoverable failures as `AppError` (`Packages/KurnCore/Sources/KurnCore/Infrastructure/AppError.swift`),
  a `LocalizedError` whose messages come from `NSLocalizedString`. New error cases
  must add a matching localization key.
- **Localization:** user-facing strings use `NSLocalizedString`; the app ships
  **seven languages** — English, Brazilian Portuguese, Spanish, French, Italian,
  German, and Simplified Chinese (`Kurn/Resources/{en,pt-BR,es,fr,it,de,zh-Hans}.lproj/`).
  Every new user-facing string must be added as a key to **all seven**
  `Localizable.strings` files in the same change — none skipped. `displayName` on
  enums is the localization seam. CI runs `Tools/check_localization.py` across
  all three targets, checks `InfoPlist.strings` and `AppShortcuts.strings`, and
  requires literal code keys to exist in the target's English `Localizable.strings`.
- **Logging:** use `AppLog.<category>` (subsystem `ai.kurn.app`), which wraps
  `os.Logger` in a `CategoryLogger` that gates every message by `AppLog.minimumLevel`.
  Pick the severity per call site — `.debug` for high-frequency/per-iteration traces,
  `.info` for details (counts, formats, timings), `.notice` for lifecycle milestones,
  `.error`/`.fault` for failures. The user controls the threshold in Settings
  (persisted via `AppSettings.diagnostics.logLevel`); `.off` silences everything. The launch
  default is `.notice`, overridable with `KURN_LOG_LEVEL=debug|info|notice|error|off`
  or `KURN_LOG=0`. Mark interpolated values `privacy:` explicitly. Never log an
  error's `localizedDescription` at `.public`: log `error.publicLogCode`
  (`Infrastructure/Extensions/Error+LogCode.swift` — an `AppError`'s `logCode`,
  otherwise NSError domain and numeric code) at `.public` and the text at
  `.private`. `Tools/check_static_policy.py` fails CI on a new `.public`
  description, and its baseline only shrinks (a stale entry is an error).
  A failure log always names its cause: the `publicLogCode` of the caught error
  and, where it applies, what happens next (what was removed, what stays
  disabled and until when). A cancellation is not an error and is logged as a
  notice with its reason. A code shown to the person goes through a pure table
  rather than a catch-all sentence: `KnowledgeFailureReason` (KurnCore) maps every
  Knowledge stop code to a localized explanation and keeps the code itself
  when it does not know it, so no stop reads as a bare "deferred" or "failed".
- **Reliability events:** a failure the user may need to recover from later —
  capture, store boot, journal replay, model install, provider circuit,
  transcription/document stages — is recorded as a `ReliabilityEvent`
  (`KurnCore`) via `ReliabilityLog.record`, never only as a log line. Events
  carry fixed codes and short IDs (`OperationID`), no content, paths or error
  text; `CaptureReliability` is the seam for the capture path.
- **Concurrency:** services are `Sendable` value types callable off the main actor;
  view models and anything touching SwiftData/UI are `@MainActor`. Preserve these
  boundaries when adding code. Heavy pipeline work (preprocessing, ASR, diarization,
  enhancement, model loading) reserves its `ResourceWorkKind` weight through
  `withResourceReservation(_:on:_:)` (`Services/ResourceScheduler.swift`),
  which releases in the same async flow on return, throw and cancellation — do not
  pair `acquire` with a `defer { Task { release } }`.
- **Tests:** Swift Testing (`@Test`, `#expect`). Use
  `TestModelContainer.make()` for an in-memory `ModelContainer` when exercising real
  SwiftData relationship behavior. Suites whose fixtures live in the shared
  recordings directory belong inside `RecordingsDirectorySuite`: its serialized
  parent prevents recovery sweeps or directory-wide deletion from moving another
  test's file while its writer is open. `tempFileTestLock` alone does not serialize
  against those recording-directory operations.
- **Git & PRs:** write all commit messages and pull request titles/descriptions in
  English, regardless of the language used in chat. (User-facing app strings are
  still localized per the localization convention above — this rule is only about
  repository metadata.) Use **Conventional Commits** for the commit subject line:
  `<type>(<optional scope>): <summary>`, type one of `feat`, `fix`, `docs`,
  `chore`, `refactor`, `test`, `perf`, `style`, `build`, `ci` — e.g.
  `fix(chat): dismiss the keyboard on tap outside the composer`. Existing history
  is mixed (older commits predate this rule); new commits should follow it.
- **Meeting content leaving the app's sandbox:** copy to the clipboard only
  through `MeetingPasteboard` (local-only, expiring), never
  `UIPasteboard.general.string`; LLM-written Markdown is rendered with links
  disabled (`MarkdownPresentation.inlineAttributedString`), since a transcript
  can steer the model into a link that exfiltrates it; and a downloaded model
  is fetched from an immutable revision with a `pinnedSHA256` in its catalog
  entry — `ModelFileDownloader` refuses to install a file it has no digest to
  check against.
- **Branch names say what the work is:** `<type>/<topic>`, where `<type>` is one of the
  Conventional Commit types above and `<topic>` is 2–5 lowercase words in kebab case
  naming the subject, not the day or the author — `feat/knowledge-known-entities`,
  `fix/chat-keyboard-dismiss`, `docs/roadmap-ask-eval-results`, `ci/split-ui-shards`.
  One branch carries one line of work; a PR that merged is not reused, so the next piece
  of work gets a new name. A name a tool or session assigns (`claude/<adjective>-<surname>-<id>`
  says nothing about the change) is used only where the environment forbids pushing elsewhere;
  otherwise rename before the first push of a new line of work, and never push a different
  name to a remote without the owner's approval.
- **Do not commit directly to `main`:** create a feature branch for every change,
  push it, and open a pull request. Only merge through the GitHub PR workflow so
  CI runs before the change lands on `main`. The only exceptions are fastlane
  version/tag bumps run explicitly by a maintainer.
- **Every UI change respects the design system or extends it.** Before writing or changing a view, read
  `docs/design/design-system.md` and build the screen from its tokens and components; never draw by hand what one of
  them already offers. When nothing there fits, extend the design system in the same change instead of styling the
  screen: add a parameter to an existing component, or a new token (`Kurn/DesignSystem/`) or component
  (`Kurn/Views/Shared/Components/`), with its accessibility built in, its row in the guide and its place in
  `DesignSystemGallery`. A shape or value one screen needs once may stay there, made of tokens; the second use moves it.
  A View already off the design system is brought back to it when the change touches it. An allow comment is for what the
  design system should not hold, never for saving the work.
- **Accessibility is not optional on any UI change:** every new icon-only
  control needs an `.accessibilityLabel`, every view carrying a tap/long-press
  gesture needs either an `.isButton`/`.isLink` trait or a documented
  `// swiftlint:disable:next accessibility_trait_for_button` with the reasoning
  (see "Accessibility" above for the existing pattern and why the disable
  comment attributes to the *enclosing view's declaration line*, not the
  modifier). Both rules are `severity: error` in `.swiftlint.yml` and fail CI,
  not just warn — check this before pushing UI changes, not after `lint-and-validate`
  fails.
- **Operations a person waits for** end in an `OperationOutcome`, run under an `OperationScope` and are listed in
  `Tools/operation_registry.json` ("Operation log and outcomes" in [Durability and diagnostics](docs/guide/durability.md)).
- **Workflows:** actions are pinned to a commit, inputs reach scripts through `env:`, and paid or release secrets live in
  protected environments ("CI supply chain" in [Build, CI and release](docs/guide/build-and-release.md)).
