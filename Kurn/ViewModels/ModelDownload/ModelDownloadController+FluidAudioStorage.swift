import KurnCore

extension ModelDownloadController {
    func handleDeletedFluidAudioVariant(_ model: ModelStore.InstalledModel, settings: AppSettings) {
        switch model.group {
        case .fluidAudioASR:
            let removed = FluidAudioASRModel.allCases.filter {
                $0 != .parakeetV3 && model.folderNames.contains($0.folderName)
            }
            settings.pipeline.fluidAudioASRModelConsents.subtract(removed.map(\.rawValue))
            if removed.contains(settings.pipeline.fluidAudioASRModel) {
                settings.pipeline.fluidAudioASRModel = .parakeetV3
                if settings.pipeline.transcriptionEngine == .fluidAudioParakeet &&
                    !(settings.pipeline.fluidAudioBatchASRModelsConsented && isFluidAudioASRInstalled(.parakeetV3)) {
                    settings.pipeline.transcriptionEngine = .appleSpeech
                }
            }
            if removed.contains(.nemotronUnified) {
                settings.pipeline.fluidAudioUnifiedStreamingConsented = false
                if settings.pipeline.fluidAudioLiveModel == .nemotronUnified {
                    if settings.activeCloudLiveModel == nil { settings.capture.liveTranscriptionEnabled = false }
                    settings.pipeline.fluidAudioLiveModel = .automatic
                }
            }
        case .nemotronDiarization:
            handleDeletedNemotronDiarization(settings: settings)
        default:
            break
        }
    }

    func disableDeletedLegacyFluidAudioLive(settings: AppSettings) {
        if settings.liveTranscriptionEngine == .onDevice(.automatic) { settings.capture.liveTranscriptionEnabled = false }
    }

    func disableDeletedLegacyFluidAudioDiarization(settings: AppSettings) {
        if settings.pipeline.diarizationEngine == .fluidAudio && settings.pipeline.fluidAudioDiarizationModel == .pyannote {
            settings.pipeline.diarizationEngine = .heuristic
        }
    }

    private func handleDeletedNemotronDiarization(settings: AppSettings) {
        settings.pipeline.fluidAudioNemotronModelsConsented = false
        if settings.pipeline.fluidAudioDiarizationModel == .nemotron3 {
            settings.pipeline.fluidAudioDiarizationModel = .pyannote
            if settings.pipeline.diarizationEngine == .fluidAudio &&
                !(settings.pipeline.fluidAudioDiarizationModelsConsented && isFluidAudioDiarizationInstalled(.pyannote)) {
                settings.pipeline.diarizationEngine = .heuristic
            }
        }
    }
}
