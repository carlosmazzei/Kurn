//
//  AppComposition.swift
//  Kurn
//
//  The app's composition root: the one place that builds the store-dependent
//  coordinators and wires them together, and the one owner of their instances
//  for the life of the process.
//
//  It exists because two entry points need the *same* objects. The scene reads
//  them through `KurnApp.appEnvironment`; a `BGProcessingTask` window
//  (`TranscriptionScheduler`) can fire in a background launch where no scene
//  has observed anything yet. The background runner used to build its own
//  `AppSettings` and transcription view model, whose semantic-index
//  coordinator was never set — so a transcription finished in the background
//  was silently left unindexed — and the two
//  view models could only keep a recording from transcribing twice through a
//  process-global static. Dependencies are now passed at construction, never
//  assigned later, so no coordinator can run before it is wired.
//

import SwiftData

/// The app-wide state that only exists once the store has opened — every
/// coordinator `ContentView` and its descendants reach through the
/// environment.
@MainActor
struct AppEnvironment {
    let modelContainer: ModelContainer
    let transcription: TranscriptionCoordinator
    let summaries: SummaryViewModel
    let playbackEnhancement: PlaybackEnhancementViewModel
    let semanticIndex: SemanticIndexCoordinator
    let knowledgeJobs: KnowledgeJobQueue
    let knowledge: KnowledgeCompilationCoordinator
    let knowledgeSettings: KnowledgeSettingsCoordinator
    /// What a background processing window runs: the confirmed backfill, then on-device queue work.
    let knowledgeBackground: KnowledgeBackgroundWorkRunner
    /// Purges what deleted meetings and recordings supported (K2.8).
    let knowledgeDeletion: KnowledgeDeletionCoordinator
    /// The live recording session, app-wide so the recorder can be minimized
    /// while the rest of the app stays usable.
    let recordingSession: RecordingSessionController
    /// Queues a meeting for a recording started from outside the UI (Siri,
    /// Shortcuts, Control Center, the Action Button, the Watch); listens only
    /// while this environment is the current one.
    let recordingLauncher: RecordingLauncher
    /// Times the App Store rating request after finished transcripts and
    /// summaries; presented by `reviewPromptPresenter()`.
    let reviewPrompt: ReviewPromptCoordinator
    /// Chat conversations, retained beyond the views showing them so a reply keeps running
    /// when its sheet or tab is dismissed (NH05).
    let chatConversations: ChatConversationHost
}

@MainActor
final class AppComposition {
    let settings: AppSettings
    /// The remote model catalog: store-independent, applied from its saved copy at launch and
    /// checked on activation while a cloud provider is in use.
    let modelCatalog: ModelCatalogUpdater
    private var environment: AppEnvironment?

    init(settings: AppSettings, modelCatalog: ModelCatalogUpdater? = nil) {
        self.settings = settings
        self.modelCatalog = modelCatalog ?? ModelCatalogUpdater(usesCloud: { [unowned settings] in
            ModelCatalogUpdater.usesCloud(settings)
        })
        self.modelCatalog.loadStored()
    }

    /// The environment for `container`, built the first time it is asked for
    /// — from the synchronous launch path, the foreground-activation retry or
    /// a background processing window, whichever comes first — and returned
    /// unchanged afterwards. A different container (the store was replaced by
    /// a restore or a fresh start) gets a freshly built environment.
    func environment(for container: ModelContainer) -> AppEnvironment {
        if let environment, environment.modelContainer === container {
            return environment
        }
        environment?.knowledgeJobs.setForeground(false)
        environment?.recordingLauncher.stopListening()
        let built = Self.makeEnvironment(container: container, settings: settings)
        // Lets `StartRecordingIntent` (Siri/Shortcuts/Control Center/Action
        // Button) and a Watch `.start` create a meeting and queue it for
        // `RecordingSessionPresenter` to start, without any View having to hand
        // it a `ModelContext`.
        built.recordingLauncher.startListening()
        Self.runLaunchSweeps(container: container, settings: settings)
        // A tombstone left by a process that died before its purge resumes now.
        built.knowledgeDeletion.observeStoreSaves()
        built.knowledgeDeletion.drain()
        environment = built
        return built
    }

    /// Builds every store-dependent coordinator with its dependencies passed
    /// at construction. Pure wiring, no side effects — internal so the wiring
    /// itself is testable.
    static func makeEnvironment(container: ModelContainer, settings: AppSettings) -> AppEnvironment {
        let context = container.mainContext
        let semanticIndex = SemanticIndexCoordinator(modelContext: context, appSettings: settings)
        let jobs = KnowledgeJobQueue(container: container, foreground: false)
        let knowledge = KnowledgeCompilationCoordinator(queue: jobs, settings: settings)
        let knowledgeSettings = KnowledgeSettingsCoordinator(compilation: knowledge, alerts: UserNotificationKnowledgeAlerts())
        let reviewPrompt = ReviewPromptCoordinator()
        let transcription = TranscriptionCoordinator(
            modelContext: context,
            appSettings: settings,
            semanticIndexCoordinator: semanticIndex,
            knowledgeCoordinator: knowledge,
            reviewPrompt: reviewPrompt
        )
        return AppEnvironment(
            modelContainer: container,
            transcription: transcription,
            summaries: SummaryViewModel(modelContext: context, appSettings: settings, reviewPrompt: reviewPrompt),
            playbackEnhancement: PlaybackEnhancementViewModel(modelContext: context),
            semanticIndex: semanticIndex,
            knowledgeJobs: jobs,
            knowledge: knowledge,
            knowledgeSettings: knowledgeSettings,
            knowledgeBackground: KnowledgeBackgroundWorkRunner(queue: jobs, backfill: knowledgeSettings),
            knowledgeDeletion: KnowledgeDeletionCoordinator(queue: jobs),
            recordingSession: RecordingSessionController(
                modelContext: context,
                settings: settings,
                makeRecorder: { makeRecorder() },
                onLiveTranscript: { [weak transcription] in transcription?.saveLiveTranscript($1, recordingID: $0) },
                onActivityChanged: { jobs.setRecording($0) }
            ),
            recordingLauncher: RecordingLauncher(modelContext: context, settings: settings),
            reviewPrompt: reviewPrompt,
            chatConversations: ChatConversationHost(makeConversation: {
                MeetingChatViewModel(harnessService: HarnessChatService(knowledge: ChatKnowledgeSource(coordinator: knowledge)))
            })
        )
    }

    private static func makeRecorder() -> AudioRecorderService {
        #if DEBUG
        if let recorder = UITestLaunchOptions.recorderWithDeniedMicrophone() { return recorder }
        #endif
        return AudioRecorderService()
    }

    /// The launch recovery sweeps, run once per container so every entry point
    /// converges on identical behavior once a store exists.
    private static func runLaunchSweeps(container: ModelContainer, settings: AppSettings) {
        let context = container.mainContext

        RetiredModelFiles.remove()
        // A restored or newly created store file carries no backup flag yet.
        settings.applyDeviceBackupChoice()

        // Clean up after a process that died mid-recording (orphaned Live
        // Activity + an unsaved audio file with no matching `Recording` row).
        RecordingRecovery.recoverOrphans(modelContainer: container)
        // A capture killed while the app was in the background is rebuilt from
        // its journal right away, so a launch the person never opens (the
        // system relaunching for a Live Activity button) still leaves the audio
        // readable instead of waiting for the next foreground activation.
        Task { await RecordingRecovery.repairFromCaptureJournals(modelContainer: container) }
        // Reconcile any delete or replace whose trash-then-purge was
        // interrupted by a process death. Journaled operations resolve from
        // their own durable record (replay forward past a committed mutation,
        // roll back an uncommitted one — see `RecordingOperationJournal`'s
        // header comment); the sweep remains as the heuristic fallback for
        // pre-journal trash folders.
        RecordingOperationJournal.replay(context: context)
        RecordingTrash.sweep(context: context)
        // And after one that died mid-transcription: recordings stuck at
        // known on-device `.inProgress` work becomes `.pending`; cloud or
        // unknown work becomes `.failed` to prevent ambiguous paid replay.
        TranscriptionRecovery.sweepStaleTranscriptions(modelContainer: container)
        // And after one that died mid-reply: a chat run still marked running is interrupted. Its
        // question was saved before the run started and reopens as the retryable one.
        ChatRunRecovery.sweep(context: context)
    }
}
