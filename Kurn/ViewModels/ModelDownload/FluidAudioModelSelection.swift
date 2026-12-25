import Foundation
import KurnCore

enum FluidAudioModelSelection {
    case asr(FluidAudioASRModel, selectEngine: Bool)
    case diarization(FluidAudioDiarizationModel, selectEngine: Bool)
    case live(FluidAudioLiveModel, enable: Bool)

    var modelSet: ModelSet {
        switch self {
        case .asr(let model, _): return model.requiredModelSet
        case .diarization(let model, _): return model.requiredModelSet
        case .live(let model, _): return model.requiredModelSet
        }
    }

    var group: ModelStore.ModelGroup {
        switch self {
        case .asr(let model, _): return model == .parakeetV3 ? .onDeviceLanguage : .fluidAudioASR
        case .diarization(let model, _): return model == .pyannote ? .diarization : .nemotronDiarization
        case .live(let model, _): return model == .automatic ? .liveTranscription : .fluidAudioASR
        }
    }

    var displayName: String {
        switch self {
        case .asr(let model, _): return model.displayName
        case .diarization(let model, _): return model.displayName
        case .live(let model, _): return model.displayName
        }
    }

    var approximateBytes: Int64 {
        switch self {
        case .asr(let model, _): return model.approximateBytes
        case .diarization(let model, _): return model.approximateBytes
        case .live: return FluidAudioASRModel.nemotronUnified.approximateBytes
        }
    }

    @MainActor
    func isInstalled(using controller: ModelDownloadController) -> Bool {
        switch self {
        case .asr(let model, _): return controller.isFluidAudioASRInstalled(model)
        case .diarization(let model, _): return controller.isFluidAudioDiarizationInstalled(model)
        case .live(.automatic, _): return controller.isAutomaticFluidAudioLiveInstalled()
        case .live(.nemotronUnified, _): return controller.isFluidAudioUnifiedStreamingInstalled()
        }
    }

    @MainActor
    func hasLegacyConsent(settings: AppSettings) -> Bool {
        switch modelSet {
        case .onDeviceASR: return settings.pipeline.fluidAudioBatchASRModelsConsented
        case .diarization: return settings.pipeline.fluidAudioDiarizationModelsConsented
        case .liveTranscriptionASR: return settings.pipeline.fluidAudioASRModelsConsented
        default: return false
        }
    }

    @MainActor
    func apply(settings: AppSettings) {
        switch self {
        case .asr(let model, let selectEngine):
            settings.pipeline.fluidAudioASRModel = model
            if model == .parakeetV3 {
                settings.pipeline.fluidAudioBatchASRModelsConsented = true
            } else {
                settings.pipeline.fluidAudioASRModelConsents.insert(model.rawValue)
            }
            if selectEngine { settings.pipeline.transcriptionEngine = .fluidAudioParakeet }
        case .diarization(let model, let selectEngine):
            settings.pipeline.fluidAudioDiarizationModel = model
            if model == .pyannote {
                settings.pipeline.fluidAudioDiarizationModelsConsented = true
            } else {
                settings.pipeline.fluidAudioNemotronModelsConsented = true
            }
            if selectEngine { settings.pipeline.diarizationEngine = .fluidAudio }
        case .live(let model, let enable):
            settings.clearCloudLive()
            settings.pipeline.fluidAudioLiveModel = model
            if model == .automatic {
                settings.pipeline.fluidAudioASRModelsConsented = true
            } else {
                settings.pipeline.fluidAudioUnifiedStreamingConsented = true
            }
            if enable { settings.capture.liveTranscriptionEnabled = true }
        }
    }
}
