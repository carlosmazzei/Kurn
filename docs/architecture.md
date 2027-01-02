# Kurn architecture

This is the map of how Kurn is built: its modules, how they depend on each other, and the paths
data takes from microphone to transcript, summary and chat. It stays at the level of modules and
flows. The detailed contracts, including invariants, edge cases and the reasons behind them, live in
the guides under `docs/guide/` that [`CLAUDE.md`](../CLAUDE.md) indexes by section name, and each section below says which one to read. The agent
harness has its own module guide: [`Packages/AgentHarness/README.md`](../Packages/AgentHarness/README.md).

## Principles

- **Local first.** Recordings, transcripts, summaries, the search index and chat history live on the
  device, in one encrypted SwiftData store and in protected files. A fresh install transcribes
  offline. Nothing reaches the network until the user picks a cloud provider or approves a model
  download.
- **Directional dependencies.** Lower layers never name a type from a higher one, and a static
  policy check enforces it.
- **Durable before visible.** Success is reported only after the authoritative state is saved. A
  fallback is recorded and shown, never silent.
- **Seams over special cases.** Every pipeline stage, provider capability and framework adapter
  sits behind a protocol, so engines can be swapped and logic is tested without hardware, models
  or the network.

## Modules

```mermaid
flowchart TB
    subgraph Targets["App targets"]
        APP["Kurn<br/>(iOS 26 app)"]
        WATCH["KurnWatch<br/>(watchOS remote)"]
        LA["KurnLiveActivityExtension<br/>(Live Activity, widget, control)"]
    end
    subgraph Packages["Local packages (Packages/)"]
        CORE["KurnCore<br/>Foundation-only domain logic"]
        KNOW["KurnKnowledge<br/>Foundation-only Knowledge Engine logic"]
        PROV["KurnProviders<br/>Foundation-only provider logic"]
        AH["AgentHarness<br/>Foundation-only agent runtime"]
        WCPP["WhisperCpp<br/>binary XCFramework"]
    end
    FA["FluidAudio<br/>(remote package)"]
    APP --> CORE
    APP --> KNOW
    KNOW --> CORE
    APP --> PROV
    PROV --> CORE
    PROV --> AH
    APP --> AH
    APP --> WCPP
    APP --> FA
    LA -. "shares RecordingActivityAttributes" .- APP
    WATCH -. "WatchConnectivity, duplicated wire constants" .- APP
```

| Module | Role | Built and tested |
| --- | --- | --- |
| `Kurn` | The iOS app: capture, pipeline, providers, SwiftData, UI | Xcode, `KurnTests`, `KurnSwiftDataTests`, `KurnUITests` |
| `KurnCore` | Pure Foundation logic: errors, reliability events, transcript pipeline value types, export documents, chat domain types, policies | `swift test` on Linux |
| `KurnKnowledge` | The Knowledge Engine's pure logic: vocabularies, extraction and evidence validation, temporal reducer, lifecycle, wiki/timeline/graph/community projections, search ranking, inference, processing policy; depends on `KurnCore` only | `swift test` on Linux |
| `KurnProviders` | The provider layer's pure logic: per-model context budgets, model-list decoding, list-price estimates, cloud transcription and speech response decoding, `Retry-After`; depends on `KurnCore` and `AgentHarness`. The vendor clients stay in the app | `swift test` on Linux |
| `AgentHarness` | The agent loop, context management, sessions and vendor wire formats ([module guide](../Packages/AgentHarness/README.md)) | `swift test` on Linux |
| `WhisperCpp` | A `.binaryTarget` pointing at whisper.cpp's official XCFramework | Linked by the app only |
| `KurnWatch` | Watch remote for pause/resume/stop, sharing no source with the app | Xcode |
| `KurnLiveActivityExtension` | Lock Screen Live Activity, Control Center control, start-recording widget | Xcode |

`KurnCore` and `AgentHarness` are independent: neither imports the other. `KurnKnowledge` builds on `KurnCore`, never the reverse, and `KurnProviders` on `KurnCore` and `AgentHarness`, which never depend on it. The app composes all four. `KurnCore` also ships `KurnEvaluation` (WER, DER, RTTM), a second
library product that only test targets import.

## Layers of the app target

```mermaid
flowchart TB
    V["Views/<br/>SwiftUI screens"] --> VM["ViewModels/<br/>@MainActor @Observable screen state"]
    V --> DS["DesignSystem/<br/>UI tokens"]
    VM --> APPL["Application/<br/>@MainActor use cases over the store"]
    APPL --> SET["Settings/<br/>preferences, credential status"]
    SET --> S["Services/<br/>value-type and actor pipelines"]
    SET --> P["Providers/<br/>vendor clients per capability"]
    APPL --> PER["Persistence/<br/>schemas, store boot, session store"]
    S --> M["Models/<br/>SwiftData @Model + value types"]
    P --> M
    PER --> M
    M --> I["Infrastructure/<br/>logging, keychain, file protection, events"]
    COMP["AppComposition<br/>(composition root)"] -.builds.-> APPL
    COMP -.builds.-> VM
```

| Layer | Contents |
| --- | --- |
| **Models** | `@Model` classes (`Meeting` is the aggregate root) and shared value types. |
| **Services** | Capture, the transcription pipeline, on-device engines, summaries, search, export and recovery, one folder per feature. Mostly `Sendable` structs and actors working on plain values, safe off the main actor. |
| **Providers** | One protocol per capability: `LLMProvider`, `TranscriptionProvider` and `SpeechSynthesisProvider`, backed by shared HTTP policy, URL validation and transport. |
| **Application** | Every library mutation goes through `MeetingLibrary`; every transcription run through `TranscriptionCoordinator`. The agent chat composition lives in `Application/Agent`. |
| **Settings** | `AppSettings` and its stores (pipeline, capture, diagnostics), the observable key status and template sync. Models, Providers, Services and Persistence never name it: they take values or closures. |
| **Persistence** | The versioned SwiftData schemas, store boot, protection, backup and salvage, and the chat's session store. |
| **Infrastructure** | Utilities that name no type of the layers above. |
| **DesignSystem** | Colour roles, typography, spacing and motion, read by Views. |
| **ViewModels** | State for one kind of screen. |
| **Views** | Render that state. They never insert into or delete from a `ModelContext` and never touch the Keychain. |

Dependencies point down. `Tools/check_static_policy.py` rejects:

- an upward dependency;
- a store mutation inside a view;
- Keychain access from a view;
- an import that crosses the `KurnCore`/`AgentHarness` boundary, a `KurnCore` import of `KurnKnowledge`, a package below `KurnProviders` importing it, or `KurnProviders` importing the app or a framework that does not build on Linux;
- an unredacted log of error text.

`AppComposition` builds every store-dependent coordinator once per container. The scene and the
background-task runner both get them from there.

See `CLAUDE.md`, "Architecture", for the full layer descriptions.

### Screens and navigation

```mermaid
flowchart LR
    L["Meetings list<br/>(day groups · quick chips)"] -->|push| D["Meeting detail<br/>Summary · Transcript · Audio · Knowledge"]
    L -->|sheet| LIB["Library<br/>buckets · folders · smart folders · tags"]
    L -->|sheet| F["Filters"]
    L -->|sheet| W["Knowledge reader<br/>home · page · timeline · graph · review"]
    L -->|sheet| A["Ask (library scope)"]
    L -->|push| DOCS["Documents"] -->|push| DOC["Document"]
    L -->|sheet| SET["Settings"]
    L -->|sheet| REC["Recorder"] -.minimized.-> MB["Mini bar over any screen"]
    D -->|floating bar → sheet| AM["Ask (this meeting)"]
    D -->|pill menu| CMP["Compare summaries"]
    D -->|menu| SH["Share"]
```

One rule per destination type (`CLAUDE.md`, "Navigation chrome"): a *place* you go deeper into
(meeting, document, folder analytics) is pushed; a *task* that returns you to
where you were (Library, Filters, Knowledge reader, Ask, Settings, the recorder and
every picker) is a sheet with an explicit Cancel/Done. The recorder is the one
sheet that can collapse into a floating bar (`RecordingSessionPresenter`).
The visual rules these screens share — colour roles, grouped lists, the paper
reading surface, one word and one glyph per concept — are in `CLAUDE.md`,
"Visual system".

## Data model

```mermaid
erDiagram
    Meeting ||--o{ Recording : has
    Meeting ||--o{ Speaker : has
    Meeting ||--o{ Summary : accumulates
    Meeting ||--o{ SemanticChunk : indexed-as
    Meeting ||--o{ ChatSession : "per-meeting chat"
    Meeting ||--o{ MeetingAttachment : references
    Recording ||--o| Transcript : produces
    Recording ||--o{ MeetingPhoto : "photos on its timeline"
    ChatSession ||--o{ HarnessSessionEntry : "canonical log"
    ChatSession ||--o{ HarnessArtifactRevision : "document revisions"
    Meeting }o--o| Folder : "filed in"
    Meeting }o--o{ Tag : tagged
```

Deleting a meeting cascades to every artifact derived from its transcript. That cascade is what
makes "delete the meeting" a complete erasure.

- **Generated documents** are the deliberate exception: they snapshot their sources instead of
  relating to them.
- **Library chat sessions** have no meeting, so no cascade reaches them; "Delete all data" removes
  them explicitly.
- **Collections stored as JSON.** Arrays SwiftData cannot store (such as transcript segments) are
  JSON `Data` behind computed properties.
- **Schema changes.** The schema is versioned (`KurnSchema`) with frozen copies of earlier versions.

See `CLAUDE.md`, "Data model" and "Semantic search & chat".

## Flow 1: recording to transcript

```mermaid
flowchart LR
    MIC["Microphone"] --> REC["AudioRecorderService<br/>+ RecordingSink<br/>(24 kHz mono AAC)"]
    REC --> J["CaptureJournal<br/>(ADTS safety net)"]
    REC --> FIN["RecordingFileFinalizer<br/>(ready = verified + protected)"]
    FIN --> TC["TranscriptionCoordinator"]
    TC --> TS["TranscriptionService"]
    subgraph Pipeline
        PRE["Preprocess"] --> VAD["VAD"] --> LID["Language"] --> ASR["Transcribe"]
        VAD --> DIA["Diarize"]
        ASR --> FUS["Fuse spans + turns"]
        DIA --> FUS
        FUS --> GLO["Glossary"] --> COR["Correct (opt-in LLM)"] --> GATE["Integrity gate"]
    end
    TS --> PRE
    GATE --> SAVE["Transcript + PipelineReport"]
    SAVE --> ENR["Enrichment:<br/>AI title, semantic index, Knowledge (opt-in)"]
```

- **Every stage is a protocol.** The engine per stage is chosen in settings.
- **The defaults need no download,** except neural diarization, which falls back to the heuristic
  diarizer until the user consents.
- **Long runs are chunked** and checkpointed after every chunk. They survive backgrounding and
  termination, with a background processing task and recovery sweeps at launch.
- **Each transcript records its pipeline report:** what each stage was asked for, what ran, and
  whether it degraded.

While a capture runs, `CaptureContinuityGuard` holds a background window, restarts an engine the
system stopped, leaves a heartbeat in the operation log and records whether iOS applied each Live Activity update.

See `CLAUDE.md`: "Audio storage format", "Capture continuity", "Transcription pipeline", "Resumable transcription",
"Choosing the diarizer", "Speaker identity".

## Flow 2: summaries, Knowledge and documents

```mermaid
flowchart LR
    T["Transcript + attached PDFs<br/>(assembledContextText)"] --> CB["ContextBudget<br/>(per model, in tokens)"]
    CB -->|fits| ONE["Single streamed request"]
    CB -->|too long| MR["Map: condense blocks<br/>Reduce: summarize notes"]
    ONE --> MD["Markdown → SummaryMarkdown<br/>→ [SummarySection]"]
    MR --> MD
    MD --> SUM["Summary (one per run)"]
```

- **Templates** shape each summary. A meeting accumulates summaries rather than holding one.
- **The Knowledge Engine** (called Knowledge in the interface too; off by default) compiles attributed,
  evidence-backed, bitemporal assertions from transcripts into canonical rows. Pages, the timeline,
  comparison, graph, communities and search are projections of that one layer and are read offline;
  Ask reads the same layer through read-only tools. Every read is authorized again against the
  consent ledger and the processing policy, and the pure logic lives in `KurnKnowledge`.
- **Documents** are artifacts the chat agent writes (flow 3) and the user saves into the library.

See `CLAUDE.md`: "Providers", "Derived artifacts: documents", "Knowledge Engine decisions"
and the K-sections after it, "Export formats". Measurements of the Knowledge Engine are in
`docs/knowledge-evaluation.md`.

## Flow 3: chat through the agent harness

```mermaid
sequenceDiagram
    participant U as User
    participant VM as MeetingChatViewModel
    participant HC as HarnessChatService
    participant SES as AgentSession (AgentHarness)
    participant NH as NativeHarness (AgentHarness)
    participant M as AgentModel (Providers)
    participant T as Source and document tools
    participant DB as SwiftDataAgentSessionStore

    U->>VM: question
    VM->>DB: save question (barrier) + ChatRunRecord .running
    VM->>HC: start(owner, runID)
    HC->>SES: start(commandID = question)
    SES->>DB: agent.run-start.v1 (authorization, prompt, tools)
    SES->>NH: run with replayed canonical history
    loop until answered or a limit
        NH->>DB: user/assistant/result messages, usage (awaited)
        NH->>M: streamTurn
        M-->>NH: blocks, calls, usage
        NH->>T: execute calls (bounded, authorized reads)
    end
    SES->>DB: agent.run-end.v1
    SES-->>VM: coalesced snapshots, then settle
    VM->>DB: presentation state + ChatRunRecord .ended
```

The app's side of the harness:

- **Composition.** `HarnessChatService` resolves the model's context window and capabilities and
  composes the harness with Kurn's tools, prompts and pricing. Capacities, capabilities and prices
  come from the bundled catalogs, corrected between releases by the remote model catalog
  (`catalog/model-catalog-v1.json`, applied by `ModelCatalogUpdater` only while a cloud provider is
  in use).
- **Effects.** Read tools run freely; replacing a document's body is destructive and asks first
  (`ChatChangeConfirmation`). The document card can undo the last change.
- **Tools.** `ChatSourceTools` are read-only and read only the sources the run's frozen
  authorization allows. `ChatDocumentTools` also write: they create, replace and append to the
  run's versioned document artifacts, which persist immediately with a receipt, even if the reply
  is later cancelled. Results are compact plain text.
- **Store.** `SwiftDataAgentSessionStore` is the store adapter. Each run is a branch off the question
  it answers, and it never moves the selected leaf. The presentation state shown in the UI is its
  own entry.
- **Ownership.** `ChatConversationHost` keeps one conversation per scope alive, so a reply survives
  dismissing its screen.
- **Recovery.** Launch recovery closes runs a dead process left open. An interrupted run is resumed
  at most once.
- **Replay.** The next question replays earlier runs canonically, but only those authorized for
  sources the current run may read.
- **Tree and archive.** Conversations branch, navigate, fork and clone (`AgentSessionTree`), and they
  export and import as native archives (`AgentSessionArchive`).

See the [harness module guide](../Packages/AgentHarness/README.md) for the runtime, and `CLAUDE.md`,
"Agent harness" and "Awaited runtime persistence and initial session owner", for the app integration.
The specification the harness is held to is [`docs/contracts/native-harness-v1.md`](contracts/native-harness-v1.md).

## Security and privacy

- **Files at rest.** Recordings, photos and attachments live in `Documents/Recordings/` with
  `completeUnlessOpen` protection.
- **The store.** The SwiftData store has the same protection. No meeting-derived text or vectors
  ever go to a loose file or `UserDefaults`.
- **The lock.** It is a window above the whole scene (`SecurityCoverWindow`), not a view branch, so
  no sheet is destroyed or exposed. Actions that weaken protection or redirect content
  re-authenticate (`SensitiveActionAuthorizer`).
- **Secrets.** API keys live only in the Keychain. Provider destinations are HTTPS-validated and
  fail closed.
- **Leaving the sandbox.** Content copies only through an expiring local pasteboard. Model Markdown
  renders with links disabled. Downloaded models are pinned by SHA-256.
- **Diagnostics.** Reliability events, harness diagnostics and crash reports carry fixed codes and
  counts, never content. A protected per-launch operation log (7 launches, 2 MiB) mirrors every event;
  an operation is logged under one `OperationScope` ID and refers to a meeting by an opaque salted
  reference, never its ID or title. "Delete all data" erases the log and its salt.
- **Operation results.** A long operation ends in one `OperationOutcome` (succeeded, up to date, partial,
  skipped, failed or cancelled, always with a code), shown by one banner that owns the haptic and the VoiceOver
  announcement. See `CLAUDE.md`, "Operation outcomes (OF0)" and "Operation results per operation (OF2)".

See `CLAUDE.md`, "Secure local storage for recordings", and [`SECURITY_MODEL.md`](../SECURITY_MODEL.md).

## Durability and recovery

The durability layer (`Services/Recovery/`, `Persistence/` and `Infrastructure/`) turns six invariants
(H-I1 to H-I6) into tested contracts:

| Concern | Mechanism |
| --- | --- |
| Store boot | A boot state machine that never silently opens elsewhere |
| Backup | Protected backup, restore and salvage |
| Deletes | Move-then-purge into a trash folder, with an operation journal |
| Bad data | Quarantine instead of deletion |
| Persisted JSON | Versioned envelopes |
| Concurrency | One resource scheduler for heavy work |
| Reliability log | A bounded, redacted, encrypted event log |

Every new state transition lands with a fault-injection test.

See `CLAUDE.md`, "Durability & recovery".

## Testing and CI

| Suite | Scope |
| --- | --- |
| `KurnTests` | App logic, with seams injected as constructor defaults |
| `KurnSwiftDataTests` | Store boot, salvage and concurrency, process-isolated |
| `KurnUITests` | The accessibility audit and user flows |
| Package tests | `swift test` on Linux |

GitHub Actions runs:

- lint, localization and store metadata checks;
- the static policy and the harness contract checker;
- simulator unit and UI tests;
- the Linux package suites;
- a coverage gate (80% on changed in-scope lines, plus per-layer floors).

Accuracy is measured separately on public datasets, recorded in `docs/pipeline-evaluation.md`.

See `CLAUDE.md`: "Commands", "Verifying without a local macOS/Xcode toolchain", "Measuring accuracy".

## Where to go next

| Question | Document |
| --- | --- |
| What does the app do? | [`README.md`](../README.md) |
| Conventions, and the index of the guides with invariants and the reasons behind them | [`CLAUDE.md`](../CLAUDE.md) |
| How the agent runtime works | [`Packages/AgentHarness/README.md`](../Packages/AgentHarness/README.md) |
| What the harness must satisfy, and what is verified | [`docs/contracts/native-harness-v1.md`](contracts/native-harness-v1.md) |
| What is still open | [`docs/roadmap.md`](roadmap.md) |
| What was measured (transcription, Knowledge) | [`docs/pipeline-evaluation.md`](pipeline-evaluation.md), [`docs/knowledge-evaluation.md`](knowledge-evaluation.md) |
| Threat model | [`SECURITY_MODEL.md`](../SECURITY_MODEL.md) |
