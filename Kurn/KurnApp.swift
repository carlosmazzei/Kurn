//
//  KurnApp.swift
//  Kurn
//
//  App entry point. Registers background callbacks and hands the store to
//  `ModelStoreBootCoordinator`, which walks the store boot state machine
//  (`waitingForProtectedData` -> `opening` ->
//  `ready`/`recoveryRequired`) instead of the old inline `fatalError` on
//  construction failure. On the common path — protected data available, store
//  opens cleanly — `beginBoot()` resolves to `.ready` synchronously inside
//  `init()`, before `body` is ever evaluated, so behavior is identical to
//  before this file existed. The two states this PR actually targets —
//  `waitingForProtectedData` (a background-only launch while the device is
//  locked) and `recoveryRequired` (a genuine open failure) — render a
//  minimal, store-independent shell instead (`ModelStoreBootViews.swift`) and
//  retry on every foreground activation.
//

#if canImport(MetricKit)
import MetricKit
#endif
import KurnCore
import SwiftData
import SwiftUI

#if canImport(UIKit)
/// Minimal app delegate: SwiftUI has no scene hook for background-URLSession
/// relaunch events, and without answering this callback iOS stops relaunching
/// the app for finished Whisper chunk uploads.
final class KurnAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        handleEventsForBackgroundURLSession identifier: String,
        completionHandler: @escaping @Sendable () -> Void
    ) {
        WhisperBackgroundUploader.handleEvents(identifier: identifier, completionHandler: completionHandler)
    }

    /// Read at every rotation attempt, so `AppOrientationLock` can pin the
    /// app to portrait for the duration `RecorderView`/`PhotoCaptureView`
    /// are on screen without every other screen losing landscape support.
    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        AppOrientationLock.shared.mask
    }
}
#endif

@main
struct KurnApp: App {
    #if canImport(MetricKit)
    /// Retained for the process; registered in `init`, consent read at delivery.
    private static let diagnosticsSubscriber = DiagnosticsSubscriber(isConsented: {
        DiagnosticPayloadIntake.isConsented(in: AppSettings.defaultDefaults)
    })
    #endif
    #if canImport(UIKit)
    @UIApplicationDelegateAdaptor(KurnAppDelegate.self) private var appDelegate
    #endif
    /// Shared, observable preferences (provider, default mode/language).
    /// Store-independent, so it exists regardless of boot state. The same
    /// instance as `composition.settings`.
    @State private var settings: AppSettings
    /// Builds and owns the store-dependent coordinators, so the scene and a
    /// background processing window share one instance of each.
    @State private var composition: AppComposition
    /// Per-session Face ID / passcode gate guarding the recordings UI. Reset
    /// on every background transition so a borrowed-unlocked device cannot
    /// expose meeting audio just by reopening the app.
    @State private var accessGate = RecordingAccessGate()
    /// Owns the FluidAudio download state. App-level rather than owned by
    /// Settings: the diarization models can now be offered from a meeting's
    /// transcript, where the fallback to the heuristic engine is visible, and
    /// two controllers each holding their own `isDownloading` would disagree.
    @State private var downloads = ModelDownloadController()
    /// PDFs shared into the app from another one, waiting for the user to
    /// pick their meeting (`AttachToMeetingView`). App-level because
    /// `onOpenURL` can deliver one before the store has finished booting.
    @State private var incomingFiles = IncomingFileInbox()
    /// The H2 boot state machine. Assigned explicitly in `init()`, like
    /// `recoveryViewModel` below, rather than via a default-value expression:
    /// both need the *same* coordinator instance, and reading `self.boot`
    /// to build `recoveryViewModel` before `recoveryViewModel` itself is
    /// initialized is illegal for a struct's stored properties — Swift
    /// disallows any access to `self` until every stored property without a
    /// default has been assigned.
    @State private var boot: ModelStoreBootCoordinator
    /// `nil` until boot reaches `.ready`; every store-dependent coordinator
    /// lives here instead of as separate top-level `@State` properties, since
    /// none of them can exist before a container does.
    @State private var appEnvironment: AppEnvironment?
    /// Backs `ModelStoreRecoveryView`'s restore/salvage/diagnostics/fresh-start
    /// actions (H2 PR 4). Assigned in `init()` via the underscore pattern,
    /// like `appEnvironment`, because it needs `boot`'s `appSupportDirectory`
    /// and a retry callback — neither available to a bare default-value
    /// expression before `self` exists.
    @State private var recoveryViewModel: ModelStoreRecoveryViewModel

    @Environment(\.scenePhase) private var scenePhase

    init() {
        #if DEBUG
        UITestLaunchOptions.apply()
        if let scriptedDownloads = UITestLaunchOptions.modelDownloads() {
            _downloads = State(initialValue: scriptedDownloads)
        }
        #endif
        // KurnCore has no `os` dependency (it needs to build on Linux), so it
        // exposes this seam instead of logging directly. Wired once, here,
        // before any transcription can run.
        TranscriptQualityFilter.logHandler = { AppLog.transcription.atInfo.info("\($0, privacy: .public)") }
        // Same shape as above, for the cross-cutting `ReliabilityEvent`
        // vocabulary: `logLine` is content-free by construction, so `.public`
        // is safe here without a redaction pass.
        ReliabilityLog.handler = { event in
            switch event.outcome {
            case .failed:
                AppLog.reliability.atError.error("\(event.logLine, privacy: .public)")
            default:
                AppLog.reliability.atInfo.info("\(event.logLine, privacy: .public)")
            }
            // H9 PR 22, item 6: `os.Logger` above is ephemeral (Console.app
            // only, on a connected Mac) — this is the durable, bounded,
            // protected local buffer the export/health screens read from.
            ReliabilityEventStore.record(event)
            // OF1: the same event in the per-launch operation log, which, unlike
            // the unified log, survives the process and reaches the export.
            OperationLogStore.record(OperationLogRecord(event: event))
        }
        OperationLogStore.begin()
        _ = NetworkPathObserver.shared

        #if DEBUG
        let settings = UITestLaunchOptions.makeSettings()
        #else
        let settings = AppSettings()
        #endif
        // Built once, here, as a local value rather than read from `self`:
        // `boot` and `recoveryViewModel` both need this exact instance, and
        // neither is initialized yet, so nothing below may touch `self` until
        // both `_boot` and `_recoveryViewModel` are explicitly assigned.
        let bootCoordinator = KurnApp.makeBootCoordinator(credentials: settings.credentials)
        _boot = State(initialValue: bootCoordinator)
        let composition = AppComposition(settings: settings)
        _settings = State(initialValue: settings)
        _composition = State(initialValue: composition)

        #if canImport(BackgroundTasks)
        // Registered before the app finishes launching, and — per the H2 boot
        // state machine — before the store has even been opened: the launch
        // handler only reads `bootCoordinator.container` when a task actually
        // fires, never at registration time, so a background-only launch that
        // never gets past `.waitingForProtectedData` still registers cleanly.
        // The context comes from `composition`, so a window that fires before
        // any scene exists still gets the app's own, fully wired view model.
        TranscriptionScheduler.register(contextProvider: { [bootCoordinator, composition] in
            guard let container = bootCoordinator.container else { return nil }
            return BackgroundTranscriptionContext(
                container: container,
                transcription: composition.environment(for: container).transcription,
                settings: composition.settings
            )
        })
        KnowledgeBackgroundScheduler.register {
            guard let container = bootCoordinator.container else { return nil }
            return composition.environment(for: container).knowledgeBackground
        }
        #endif

        _recoveryViewModel = State(initialValue: ModelStoreRecoveryViewModel(
            appSupportDirectory: bootCoordinator.appSupportDirectory,
            requiresAuthentication: { [settings] in settings.requireAuthForRecordings },
            onStoreReplaced: { [bootCoordinator] in bootCoordinator.retryIfNeeded() }
        ))

        // The Live Activity's buttons (`RecordingControlIntent`) run in this
        // process and reach the recorder through this hook.
        RecordingControlRouting.handler = { RecordingCommandRouter.shared.handle($0) }
        PhoneSessionController.shared.activate()
        #if canImport(UIKit)
        ResourcePressureMonitor.shared.start()
        #endif
        #if canImport(MetricKit)
        // Registered unconditionally (consent is checked at delivery time in
        // DiagnosticsSubscriber.didReceive) so subscription doesn't depend on
        // AppSettings' construction order relative to this init.
        MXMetricManager.shared.add(Self.diagnosticsSubscriber)
        #endif
        // Migrate keychain items to AfterFirstUnlock accessibility so background
        // transcription tasks (WhisperBackgroundUploader, BGProcessingTask resume)
        // can read API keys while the device is locked after the first unlock.
        KeychainManager.shared.migrateToBackgroundAccessible()

        boot.beginBoot()
        if boot.state == .ready, let container = boot.container {
            _appEnvironment = State(initialValue: composition.environment(for: container))
        } else {
            _appEnvironment = State(initialValue: nil)
        }
    }

    var body: some Scene {
        WindowGroup {
            content
                .onOpenURL { incomingFiles.receive($0) }
                .onChange(of: scenePhase, initial: true) { _, phase in
                    OperationLogStore.recordScenePhase(phase)
                    if phase == .active {
                        settings.diagnostics.endVerboseLoggingIfExpired()
                        settings.glossary.loadIfNeeded()
                    }
                    // A background-only launch while locked, or a launch that
                    // failed to open, gets one retry attempt per activation —
                    // this is what lets an app that started in
                    // `.waitingForProtectedData`/`.recoveryRequired` recover
                    // once the device unlocks or the user taps Retry, without
                    // waiting for a fresh cold launch.
                    if appEnvironment == nil {
                        boot.retryIfNeeded()
                        if boot.state == .ready, let container = boot.container {
                            appEnvironment = composition.environment(for: container)
                        }
                    }
                    guard let appEnvironment else { return }
                    handleScenePhaseChange(phase, environment: appEnvironment)
                }
        }
    }

    @ViewBuilder
    private var content: some View {
        if let appEnvironment {
            ContentView()
                .environment(settings)
                .environment(accessGate)
                .environment(downloads)
                .environment(appEnvironment.transcription)
                .environment(appEnvironment.summaries)
                .environment(appEnvironment.playbackEnhancement)
                .environment(appEnvironment.semanticIndex)
                .environment(appEnvironment.knowledge)
                .environment(appEnvironment.knowledgeSettings)
                .environment(appEnvironment.knowledgeDeletion)
                .environment(appEnvironment.recordingSession)
                .environment(appEnvironment.recordingLauncher)
                .environment(appEnvironment.reviewPrompt)
                .environment(appEnvironment.chatConversations)
                .environment(incomingFiles)
                .environment(MeetingDetailTabMemory())
                // Both the app-switcher privacy placeholder and the lock screen
                // live in a window above everything this hierarchy presents.
                // They used to be an in-hierarchy `ZStack` branch and a view
                // swap inside `MeetingsListView` respectively, neither of which
                // could cover a presented sheet — and the swap destroyed
                // whatever it replaced. Neither is needed before `.ready`: no
                // meeting is on screen yet, and the recovery shell's actions
                // that do read meetings (salvage, restore) re-authenticate on
                // their own (`ModelStoreRecoveryViewModel`).
                .securityCover(gate: accessGate, settings: settings)
                .modelContainer(appEnvironment.modelContainer)
        } else if case .recoveryRequired(let failure) = boot.state {
            ModelStoreRecoveryView(failure: failure, retry: { boot.retryIfNeeded() }, viewModel: recoveryViewModel)
        } else {
            // `.waitingForProtectedData`, `.opening`, or (transiently, on the
            // deferred path only) `.ready` with `appEnvironment` not yet
            // built. Never visible on the common synchronous-success launch.
            ModelStoreLaunchProgressView()
        }
    }

    /// Exactly the scene-phase logic this file always had, now reading the
    /// store-dependent coordinators from `environment` instead of bare
    /// top-level properties.
    private func handleScenePhaseChange(_ phase: ScenePhase, environment: AppEnvironment) {
        // Lock the recordings gate whenever the app leaves the foreground so
        // the next time it comes back the user has to authenticate again.
        // Only `.background` triggers this: `.inactive` also fires for
        // transient interruptions (a system alert, Control Center, the
        // biometric prompt itself), and demanding a fresh Face ID after every
        // one of those would be its own bug. Content is still not exposed in
        // the meantime — `.inactive` raises the privacy cover, which is what
        // the app-switcher snapshot captures.
        if phase == .background {
            environment.knowledgeJobs.setForeground(false)
            accessGate.lock()
            // Unsent chat text survives the process (A68).
            environment.chatConversations.saveDrafts()
            // Backups run while the device is locked, so files created in this
            // session are flagged before that.
            settings.applyDeviceBackupChoice()
            #if canImport(BackgroundTasks)
            // Ask the system for a processing window to advance any
            // interrupted transcription while we're backgrounded.
            TranscriptionScheduler.scheduleIfWorkRemains(
                container: environment.modelContainer, settings: settings
            )
            Task { await KnowledgeBackgroundScheduler.scheduleIfWorkRemains(queue: environment.knowledgeBackground) }
            #endif
        }
        // Resume transcriptions interrupted by backgrounding or a process
        // death. `.pending` recordings carry a checkpoint, so each continues
        // from its last completed chunk.
        if phase == .active {
            environment.knowledgeJobs.setForeground(true)
            environment.knowledgeDeletion.drain()
            // A confirmed Knowledge backfill continues where the app left it, killed process included.
            environment.knowledgeSettings.resumeBatch()
            // A chat reply the background wind-down stopped resumes once (NH05).
            Task { await environment.chatConversations.resumeAfterForeground() }
            // Reviewed model capacities and prices published between releases; daily at most,
            // and only while a cloud provider is in use.
            Task { await composition.modelCatalog.refreshIfDue() }
            Task { await ProviderModelMetadataService().refresh(ProviderModelMetadataService.modelsInUse(settings)) }
            // Reattach any orphaned recording (and end stuck Live
            // Activities) without waiting for the next cold launch. No-op
            // while a recorder session is live.
            RecordingRecovery.recoverOrphansOnActivate(modelContainer: environment.modelContainer)
            // Same reconciliation as at launch, so a delete interrupted by a
            // background death doesn't wait for the next cold launch either.
            // Journaled operations replay from their recorded state first;
            // the sweep only handles pre-journal leftovers.
            RecordingOperationJournal.replay(context: environment.modelContainer.mainContext)
            RecordingTrash.sweep(context: environment.modelContainer.mainContext)
            // Shared PDFs whose process ended before the user picked a
            // meeting: their Inbox copies are outside protected storage.
            incomingFiles.sweepStaleCopies()
            // A capture killed mid-recording (e.g. swiped away from the app
            // switcher) leaves an undecodable `.m4a`; rebuild it from its
            // crash-safe journal now that the sweeps above have marked it
            // `.recoveryNeeded`.
            Task { await RecordingRecovery.repairFromCaptureJournals(modelContainer: environment.modelContainer) }
            // Sweep again on every activation, not just at launch: a
            // background relaunch while the device was locked can't read the
            // protected store, leaving recordings stuck at `.inProgress`
            // that only a later, unlocked pass can fix. Runs genuinely in
            // flight in this process are excluded.
            TranscriptionRecovery.sweepStaleTranscriptions(
                modelContainer: environment.modelContainer,
                excluding: environment.transcription.activeTranscriptionIDs
            )
            environment.transcription.resumePendingTranscriptions(settings: settings)
            // Backfill the on-device semantic index for meetings transcribed
            // before indexing existed (or by an older embedder). Low-priority,
            // cancellable, and a no-op when the feature is off or everything
            // is already indexed.
            Task(priority: .utility) { await environment.semanticIndex.backfill() }
        }
        // Pre-warm the FluidAudio ASR model while the app is in the
        // foreground. The one-time CoreML/ANE compilation costs tens of
        // seconds and fails outright if first attempted from the background
        // ("could not communicate with a helper application"), so doing it
        // here — gated to users who've selected and consented to the
        // on-device engine — keeps later transcriptions fast and reliable.
        guard phase == .active, settings.pipeline.usesFluidAudioModel else { return }
        prewarmFluidAudioModel(policy: settings.pipeline.largeTransferPolicy)
    }

    private func prewarmFluidAudioModel(policy: LargeTransferPolicy) {
        #if canImport(FluidAudio)
        Task.detached(priority: .utility) {
            do {
                try ModelDownloadConsent.validateNetworkIfDownloadNeeded(
                    for: [.onDeviceASR],
                    policy: policy
                )
            } catch {
                return
            }
            await FluidAudioModelStore.shared.prewarm()
        }
        #endif
    }

    // MARK: - Boot

    private static func makeBootCoordinator(credentials: CredentialStore) -> ModelStoreBootCoordinator {
        #if DEBUG
        // UI-test-only: forces `.waitingForProtectedData` so
        // `KurnUITests` can exercise the locked-background-launch shell
        // without a real locked device. Compiled out of Release entirely,
        // matching the existing "UI-Testing-Screenshots" seam below.
        if ProcessInfo.processInfo.arguments.contains("UI-Testing-StoreWaitingForProtectedData") {
            return ModelStoreBootCoordinator(makeStore: KurnApp.makeStore, isProtectedDataAvailable: { false })
        }
        #endif
        return ModelStoreBootCoordinator(
            makeStore: KurnApp.makeStore,
            prepareFirstInstall: { credentials.removeKeysOfPreviousInstallation() }
        )
    }

    @MainActor
    private static func makeStore() throws -> ModelContainer {
        #if DEBUG
        // App Store screenshot automation (fastlane `snapshot` + KurnUITests):
        // an in-memory store pre-populated with mock meetings/transcripts/
        // summaries, never touching the real on-disk store. Compiled out of
        // Release builds entirely, so this can never ship to the App Store.
        if ProcessInfo.processInfo.arguments.contains("UI-Testing-Screenshots") {
            let configuration = ModelConfiguration(schema: KurnModelGraph.schema, isStoredInMemoryOnly: true)
            let container = try ModelContainer(
                for: KurnModelGraph.schema,
                migrationPlan: KurnModelGraph.migrationPlan,
                configurations: [configuration]
            )
            if ProcessInfo.processInfo.arguments.contains("UI-Testing-EmptyLibrary") {
                return container
            }
            ScreenshotSeedData.seed(
                into: container.mainContext,
                includesFailedTake: !ProcessInfo.processInfo.arguments.contains(ScreenshotSeedData.storeImagesArgument)
            )
            if ProcessInfo.processInfo.arguments.contains("UI-Testing-AskReview") {
                try AskReviewSeed.seed(in: container.mainContext)
            }
            if ProcessInfo.processInfo.arguments.contains("UI-Testing-LongLibrary") {
                try ScreenshotSeedData.appendOlderMeetings(into: container.mainContext)
            }
            if ProcessInfo.processInfo.arguments.contains("UI-Testing-KnowledgeFixture") {
                try AppSettings(defaults: UITestLaunchOptions.settingsDefaults()).resetKnowledgeControls()
                try KnowledgeMeetingSeed.seed(container: container)
            }
            return container
        }
        // UI-test-only synthetic failure injection, so `KurnUITests` can
        // exercise every classified `.recoveryRequired` reason without a
        // real full disk, incompatible store, or corrupt file. The launch
        // environment (not `.arguments`) carries which reason, matching
        // `XCUIApplication.launchEnvironment`. Compiled out of Release.
        if let reasonRaw = ProcessInfo.processInfo.environment["UI_TESTING_STORE_OPEN_FAILURE_REASON"],
           let reason = ModelStoreOpenFailureReason(rawValue: reasonRaw) {
            throw ModelStoreDebugInjection.error(for: reason)
        }
        #endif
        return try ModelContainerBootstrap.makeStore()
    }
}
