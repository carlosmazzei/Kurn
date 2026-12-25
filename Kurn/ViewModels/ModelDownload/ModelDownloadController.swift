//
//  ModelDownloadController.swift
//  Kurn
//
//  Owns the FluidAudio model-download machinery that Settings drives: which set
//  is currently downloading, the per-set consent dialogs, the engine choices
//  waiting on a successful download, and the list of what's installed on disk.
//
//  This used to live as a dozen `@State` properties on `SettingsView`, which was
//  fine while Settings was one screen. It no longer is: Transcription, Live transcription
//  and Storage are separate destinations that all read `downloadingModel` and all
//  can trigger a download, so the state has to outlive any one of them. Settings
//  creates it and puts it in the environment; each screen reads it from there.
//
//  `AppSettings` is passed per call rather than held, so the controller can be
//  constructed without one (a `@State` initializer can't reach the environment).
//

import Foundation
import KurnCore

@MainActor
@Observable
final class ModelDownloadController {
    nonisolated static let operationName = "model_download"

    /// Which model set is currently downloading (`nil` when idle), so
    /// toggles/pickers can't be re-triggered mid-download and the matching
    /// section can surface a progress indicator.
    var downloadingModel: ModelSet?

    /// Byte-level progress and current FluidAudio download phase.
    var downloadProgress: ModelDownloadStatus?
    private(set) var downloadOutcome: OperationOutcome?
    private(set) var downloadOutcomeModel: ModelSet?
    private(set) var downloadFailure: AppError?

    /// Downloaded model entries, refreshed when Storage appears and after any
    /// download or deletion.
    var installedModels: [ModelStore.InstalledModel] = []

    /// Model entry awaiting a delete confirmation, if any.
    var pendingModelDeletion: ModelStore.InstalledModel?

    /// Validation errors from choosing a model or engine.
    var error: AppError?

    // MARK: - Consent dialogs

    var showingASRConsent = false
    var showingBatchASRConsent = false
    var showingDiarizationConsent = false
    var showingSherpaOnnxConsent = false
    var showingVADConsent = false
    var showingWhisperCppConsent = false
    var showingFluidAudioModelConsent = false
    var pendingFluidAudioSelection: FluidAudioModelSelection?

    /// Variant chooser shown when whisper.cpp is picked and its weights aren't on
    /// disk yet. This is a separate presentation from `showingWhisperCppConsent`
    /// because the engine picker can't offer a size — the size picker only makes
    /// sense once the engine is the selected one, which is *after* the download.
    /// The chooser breaks that circle: the user picks the size and consents in
    /// the same step.
    var showingWhisperCppModelChoice = false

    // MARK: - Choices awaiting a download

    /// Engine choices awaiting a successful on-device-ASR model download before
    /// they're applied (both the transcription and language-detection pickers
    /// can require that model).
    var pendingTranscriptionEngine: TranscriptionEngine?
    var pendingLanguageDetectionEngine: LanguageDetectionEngine?
    var pendingDiarizationEngine: DiarizationEngine?
    var pendingVADEngine: VADEngine?

    /// whisper.cpp weight file awaiting its download. Set both when the engine
    /// itself is picked (using the currently selected variant) and when the user
    /// switches variants, since either can require a fetch.
    var pendingWhisperCppModel: WhisperCppModel?

    /// True while any set is downloading. Controls across every Settings screen
    /// disable on this so two screens can't start competing downloads.
    var isDownloading: Bool { downloadingModel != nil }

    /// The in-flight download, so it can be cancelled (H7 PR 15). Not stored
    /// as part of `download(...)`'s local scope because cancellation has to
    /// be reachable from outside that function, by whichever screen is
    /// showing `downloadProgress`.
    private var activeDownloadTask: Task<Void, Never>?

    /// Performs one consented download and reports progress. Production is
    /// `ModelDownloadConsent.download` (network policy, headroom, the real
    /// FluidAudio/whisper.cpp/sherpa-onnx downloaders); tests inject a script.
    typealias Downloader = @Sendable (
        ModelSet,
        LargeTransferPolicy,
        @escaping @Sendable (ModelDownloadStatus) -> Void
    ) async throws -> Void

    private let downloader: Downloader
    private let recordsInstallation: Bool
    private let isWhisperCppInstalled: (WhisperCppModel) -> Bool
    let isFluidAudioASRInstalled: (FluidAudioASRModel) -> Bool
    let isFluidAudioDiarizationInstalled: (FluidAudioDiarizationModel) -> Bool
    let isFluidAudioUnifiedStreamingInstalled: () -> Bool
    let isAutomaticFluidAudioLiveInstalled: () -> Bool

    init(
        downloader: Downloader? = nil,
        isWhisperCppInstalled: @escaping (WhisperCppModel) -> Bool = WhisperCppModelDownloader.isInstalled,
        isFluidAudioASRInstalled: @escaping (FluidAudioASRModel) -> Bool = FluidAudioModelAvailability.isASRInstalled,
        isFluidAudioDiarizationInstalled: @escaping (FluidAudioDiarizationModel) -> Bool = FluidAudioModelAvailability.isDiarizationInstalled,
        isFluidAudioUnifiedStreamingInstalled: @escaping () -> Bool = FluidAudioModelAvailability.isUnifiedStreamingInstalled,
        isAutomaticFluidAudioLiveInstalled: @escaping () -> Bool = { FluidAudioModelAvailability.automaticLive }
    ) {
        self.downloader = downloader ?? { set, policy, onProgress in
            try await ModelDownloadConsent.download(set, policy: policy, onProgress: onProgress)
        }
        // A scripted download exercises the flow without installing or verifying files.
        self.recordsInstallation = downloader == nil
        self.isWhisperCppInstalled = isWhisperCppInstalled
        self.isFluidAudioASRInstalled = isFluidAudioASRInstalled
        self.isFluidAudioDiarizationInstalled = isFluidAudioDiarizationInstalled
        self.isFluidAudioUnifiedStreamingInstalled = isFluidAudioUnifiedStreamingInstalled
        self.isAutomaticFluidAudioLiveInstalled = isAutomaticFluidAudioLiveInstalled
    }

    // MARK: - Engine selection (consent gates)

    /// Apply a transcription-engine choice, intercepting the FluidAudio engine
    /// to trigger a one-time model download (and deferring the change until it
    /// succeeds). Whisper without a configured provider is ignored (the row is
    /// disabled); `transcriptionProviders` is passed in because it depends on
    /// Keychain state the view tracks via its key revision.
    func selectTranscriptionEngine(
        _ engine: TranscriptionEngine,
        settings: AppSettings,
        transcriptionProviders: [AIProvider]
    ) {
        guard !isDownloading else { return }
        if interceptFluidAudioTranscription(engine, settings: settings) { return }
        if engine == .whisperAPI {
            guard let first = transcriptionProviders.first else { return }
            // Point the transcription provider at a configured, capable provider
            // if the stored one is no longer valid.
            if !transcriptionProviders.contains(where: { $0.id == settings.transcriptionProviderID }) {
                settings.transcriptionProviderID = first.id
            }
        }
        let required = engine.requiredModelSet(
            whisperCppModel: settings.pipeline.whisperCppModel,
            fluidAudioASRModel: settings.pipeline.fluidAudioASRModel
        )
        switch required {
        case .whisperCppASR(let model) where needsWhisperCppDownload(model):
            // Don't commit to a size here — let the chooser offer all of them.
            pendingTranscriptionEngine = engine
            showingWhisperCppModelChoice = true
        default:
            settings.pipeline.transcriptionEngine = engine
        }
    }

    /// Apply a whisper.cpp variant choice from the size picker, downloading its
    /// weights first when they aren't on disk yet.
    func selectWhisperCppModel(_ model: WhisperCppModel, settings: AppSettings) {
        if needsWhisperCppDownload(model) {
            pendingWhisperCppModel = model
            showingWhisperCppConsent = true
        } else {
            settings.pipeline.whisperCppModel = model
        }
    }

    /// A size picked in the first-run chooser. Downloading it is the consent, so
    /// an already-installed variant is applied immediately with no second prompt.
    func chooseWhisperCppModel(_ model: WhisperCppModel, settings: AppSettings) {
        guard needsWhisperCppDownload(model) else {
            settings.pipeline.whisperCppModel = model
            if let engine = pendingTranscriptionEngine {
                settings.pipeline.transcriptionEngine = engine
            }
            pendingTranscriptionEngine = nil
            return
        }
        pendingWhisperCppModel = model
        confirmWhisperCpp(settings: settings)
    }

    /// Keyed on the file rather than on `whisperCppModelsConsented`, because
    /// each variant is a separate download and Storage lets the user delete one
    /// while keeping another — the consent flag can't express that.
    private func needsWhisperCppDownload(_ model: WhisperCppModel) -> Bool {
        !isWhisperCppInstalled(model)
    }

    /// Apply a language-detection choice, intercepting the FluidAudio detector
    /// to trigger the same one-time on-device-ASR model download.
    func selectLanguageDetectionEngine(_ engine: LanguageDetectionEngine, settings: AppSettings) {
        guard !isDownloading else { return }
        if engine.requiredModelSet == .onDeviceASR &&
            (!settings.pipeline.fluidAudioBatchASRModelsConsented || !isFluidAudioASRInstalled(.parakeetV3)) {
            pendingLanguageDetectionEngine = engine
            showingBatchASRConsent = true
        } else {
            settings.pipeline.languageDetectionEngine = engine
        }
    }

    func selectDiarizationEngine(_ engine: DiarizationEngine, settings: AppSettings) {
        guard !isDownloading else { return }
        if interceptFluidAudioDiarization(engine, settings: settings) { return }
        if engine == .sherpaOnnx && !settings.pipeline.sherpaOnnxModelsConsented {
            pendingDiarizationEngine = engine
            showingSherpaOnnxConsent = true
        } else {
            settings.pipeline.diarizationEngine = engine
        }
    }

    /// Apply a VAD choice, intercepting the FluidAudio engine to trigger the
    /// one-time Silero VAD model download.
    func selectVADEngine(_ engine: VADEngine, settings: AppSettings) {
        if engine.requiredModelSet == .vad && !settings.pipeline.fluidAudioVADModelsConsented {
            pendingVADEngine = engine
            showingVADConsent = true
        } else {
            settings.pipeline.vadEngine = engine
        }
    }

    func setLiveTranscriptionEnabled(_ enabled: Bool, settings: AppSettings) {
        guard !isDownloading else { return }
        if interceptFluidAudioLive(enabled, settings: settings) { return }
        settings.capture.liveTranscriptionEnabled = enabled
    }

    // MARK: - Confirmed downloads

    func confirmLiveTranscriptionASR(settings: AppSettings) {
        download(.liveTranscriptionASR, recordingAs: .liveTranscription, policy: settings.pipeline.largeTransferPolicy) { [self] in
            settings.pipeline.fluidAudioASRModelsConsented = true
            if !applyPendingDefaultFluidAudioSelection(for: .liveTranscriptionASR, settings: settings) {
                settings.capture.liveTranscriptionEnabled = true
            }
        } cleanup: { [self] in
            clearPendingFluidAudioSelection(for: .liveTranscriptionASR)
        }
    }

    func confirmBatchASR(settings: AppSettings) {
        download(.onDeviceASR, recordingAs: .onDeviceLanguage, policy: settings.pipeline.largeTransferPolicy) { [self] in
            guard validatePendingFluidAudioSelection(for: .onDeviceASR, settings: settings) else { return }
            settings.pipeline.fluidAudioBatchASRModelsConsented = true
            _ = applyPendingDefaultFluidAudioSelection(for: .onDeviceASR, settings: settings)
            // Apply whichever picker requested the download.
            if let engine = pendingTranscriptionEngine {
                settings.pipeline.transcriptionEngine = engine
            }
            if let engine = pendingLanguageDetectionEngine {
                settings.pipeline.languageDetectionEngine = engine
            }
        } cleanup: { [self] in
            pendingTranscriptionEngine = nil
            pendingLanguageDetectionEngine = nil
            clearPendingFluidAudioSelection(for: .onDeviceASR)
        }
    }

    func cancelBatchASR() {
        pendingTranscriptionEngine = nil
        pendingLanguageDetectionEngine = nil
        clearPendingFluidAudioSelection(for: .onDeviceASR)
    }

    func confirmDiarization(settings: AppSettings) {
        guard let engine = pendingDiarizationEngine else { return }
        pendingDiarizationEngine = nil
        download(.diarization, recordingAs: .diarization, policy: settings.pipeline.largeTransferPolicy) { [self] in
            settings.pipeline.fluidAudioDiarizationModelsConsented = true
            _ = applyPendingDefaultFluidAudioSelection(for: .diarization, settings: settings)
            settings.pipeline.diarizationEngine = engine
        } cleanup: { [self] in
            clearPendingFluidAudioSelection(for: .diarization)
        }
    }

    func cancelDiarization() {
        pendingDiarizationEngine = nil
        clearPendingFluidAudioSelection(for: .diarization)
    }

    func confirmSherpaOnnx(settings: AppSettings) {
        guard let engine = pendingDiarizationEngine else { return }
        pendingDiarizationEngine = nil
        download(.sherpaOnnxDiarization, recordingAs: .sherpaOnnxDiarization, policy: settings.pipeline.largeTransferPolicy) {
            settings.pipeline.sherpaOnnxModelsConsented = true
            settings.pipeline.diarizationEngine = engine
        }
    }

    func cancelSherpaOnnx() {
        pendingDiarizationEngine = nil
    }

    func confirmVAD(settings: AppSettings) {
        guard let engine = pendingVADEngine else { return }
        pendingVADEngine = nil
        download(.vad, recordingAs: .vad, policy: settings.pipeline.largeTransferPolicy) {
            settings.pipeline.fluidAudioVADModelsConsented = true
            settings.pipeline.vadEngine = engine
        }
    }

    func cancelVAD() {
        pendingVADEngine = nil
    }

    func confirmWhisperCpp(settings: AppSettings) {
        guard let model = pendingWhisperCppModel else { return }
        download(.whisperCppASR(model), recordingAs: .whisperCpp, policy: settings.pipeline.largeTransferPolicy) { [self] in
            settings.pipeline.whisperCppModelsConsented = true
            settings.pipeline.whisperCppModel = model
            // Set only when the engine picker (rather than the variant picker)
            // started this download.
            if let engine = pendingTranscriptionEngine {
                settings.pipeline.transcriptionEngine = engine
            }
        } cleanup: { [self] in
            pendingTranscriptionEngine = nil
            pendingWhisperCppModel = nil
        }
    }

    func cancelWhisperCpp() {
        pendingTranscriptionEngine = nil
        pendingWhisperCppModel = nil
    }

    /// The shared download body: mark the set as in flight, keep a finite
    /// background window so the download isn't aborted the moment Settings
    /// leaves the foreground, then apply `onSuccess` only if it actually landed.
    func download(
        _ set: ModelSet,
        recordingAs group: ModelStore.ModelGroup,
        policy: LargeTransferPolicy,
        onSuccess: @escaping @MainActor () -> Void,
        cleanup: @escaping @MainActor () -> Void = {}
    ) {
        guard !isDownloading else { return }
        let scope = OperationScope.begin(Self.operationName)
        downloadingModel = set
        downloadOutcomeModel = set
        downloadFailure = nil
        error = nil
        publishProgress(.init(fractionCompleted: 0, phase: .preparing), scope: scope)
        activeDownloadTask = Task { [self] in
            let background = BackgroundActivity()
            background.begin(name: "ai.kurn.modelDownload")
            defer { background.end() }
            let state: OperationOutcome.State
            do {
                try Task.checkCancellation()
                let before = recordsInstallation ? ModelStore.snapshot() : nil
                try await downloader(set, policy) { status in
                    Task { @MainActor in
                        guard self.downloadOutcome?.operationID == scope.id,
                              self.downloadOutcome?.isRunning == true else { return }
                        self.publishProgress(status, scope: scope)
                    }
                }
                try Task.checkCancellation()
                if let before {
                    ModelStore.recordDownload(for: group, before: before)
                    // whisper.cpp and sherpa-onnx record their own health probe.
                    // FluidAudio loads its models as part of a successful download.
                    if !group.isSelfVerifying {
                        ModelStore.recordVerification(for: set, group: group)
                    }
                }
                onSuccess()
                scope.succeed()
                state = .succeeded
            } catch where Task.isCancelled || error is CancellationError {
                scope.cancel()
                state = .cancelled
            } catch {
                let failure = (error as? AppError)
                    ?? (error as? URLError).map(AppError.networkError)
                    ?? .modelDownloadFailed(error.localizedDescription)
                downloadFailure = failure
                scope.fail(code: failure.logCode)
                state = .failed(code: failure.logCode)
            }
            cleanup()
            downloadOutcome = OperationOutcome(
                operation: scope.operation, state: state, operationID: scope.id, finishedAt: Date()
            )
            downloadingModel = nil
            downloadProgress = nil
            activeDownloadTask = nil
            refreshInstalledModels()
        }
    }

    private func publishProgress(_ progress: ModelDownloadStatus, scope: OperationScope) {
        if downloadProgress?.phase != progress.phase { scope.step(progress.phase.rawValue) }
        let fraction = progress.fractionCompleted.isFinite ? min(1, max(0, progress.fractionCompleted)) : 0
        downloadProgress = ModelDownloadStatus(fractionCompleted: fraction, phase: progress.phase)
        downloadOutcome = OperationOutcome(
            operation: scope.operation,
            state: .running(step: nil, completed: Int((fraction * 100).rounded()), total: 100),
            operationID: scope.id
        )
    }

    func dismissDownloadOutcome() {
        guard downloadOutcome?.isRunning == false else { return }
        downloadOutcome = nil
        downloadOutcomeModel = nil
        downloadFailure = nil
    }

    /// Cancel the in-flight download, if any. `ModelFileDownloader` captures
    /// resume data when the transfer had already started, so retrying (by
    /// re-triggering the same consent flow) continues instead of starting
    /// over (H7 PR 15).
    func cancelDownload() {
        activeDownloadTask?.cancel()
    }

    // MARK: - Installed models

    /// Recompute installed model entries off the main thread.
    func refreshInstalledModels() {
        Task { @MainActor in
            installedModels = await Task.detached {
                ModelStore.installedModels()
            }.value
        }
    }

    /// Delete a model entry from disk and turn off any feature that uses it so
    /// the UI reflects the removal and it can be re-downloaded later.
    func deleteModel(_ model: ModelStore.InstalledModel, settings: AppSettings) {
        ModelStore.delete(model)
        guard let group = model.group else {
            pendingModelDeletion = nil
            refreshInstalledModels()
            return
        }
        switch group {
        case .liveTranscription:
            disableDeletedLegacyFluidAudioLive(settings: settings)
            settings.pipeline.fluidAudioASRModelsConsented = false
        case .onDeviceLanguage:
            settings.pipeline.fluidAudioBatchASRModelsConsented = false
            // Turn off the engines that depend on the multilingual on-device
            // model so the UI doesn't point at a now-missing model.
            if settings.pipeline.transcriptionEngine == .fluidAudioParakeet && settings.pipeline.fluidAudioASRModel == .parakeetV3 {
                settings.pipeline.transcriptionEngine = .appleSpeech
            }
            if settings.pipeline.languageDetectionEngine == .fluidAudioLID {
                settings.pipeline.languageDetectionEngine = .byTranscriber
            }
        case .diarization:
            settings.pipeline.fluidAudioDiarizationModelsConsented = false
            disableDeletedLegacyFluidAudioDiarization(settings: settings)
        case .fluidAudioASR, .nemotronDiarization:
            handleDeletedFluidAudioVariant(model, settings: settings)
        case .sherpaOnnxDiarization:
            settings.pipeline.sherpaOnnxModelsConsented = false
            if settings.pipeline.diarizationEngine == .sherpaOnnx {
                settings.pipeline.diarizationEngine = .heuristic
            }
        case .vad:
            settings.pipeline.fluidAudioVADModelsConsented = false
            settings.pipeline.vadEngine = .none
        case .whisperCpp:
            // Variants are listed and deleted one at a time, so only tear the
            // engine down once the last set of weights is gone.
            let remaining = WhisperCppModel.allCases.filter(isWhisperCppInstalled)
            if remaining.isEmpty {
                settings.pipeline.whisperCppModelsConsented = false
                if settings.pipeline.transcriptionEngine == .whisperCpp {
                    settings.pipeline.transcriptionEngine = .appleSpeech
                }
            } else if !remaining.contains(settings.pipeline.whisperCppModel) {
                // The active variant was the one deleted; point at one that is
                // still installed rather than leaving the engine with no weights.
                settings.pipeline.whisperCppModel = remaining[0]
            }
        }
        pendingModelDeletion = nil
        refreshInstalledModels()
    }
}
