import KurnCore

extension ModelSet {
    /// What downloading this set costs, shown before consent. Approximate by
    /// design: the server reports the exact size once the transfer starts.
    var approximateBytes: Int64 {
        switch self {
        // English EOU plus the multilingual streaming model.
        case .liveTranscriptionASR: return 850_000_000
        case .onDeviceASR: return FluidAudioASRModel.parakeetV3.approximateBytes
        case .diarization: return FluidAudioDiarizationModel.pyannote.approximateBytes
        case .vad: return 1_100_000
        case .fluidAudioASR(let model): return model.approximateBytes
        case .fluidAudioDiarization(let model): return model.approximateBytes
        case .fluidAudioUnifiedStreaming: return FluidAudioASRModel.nemotronUnified.approximateBytes
        case .whisperCppASR(let model): return model.approximateBytes
        case .sherpaOnnxDiarization: return 35_000_000
        }
    }

    /// Free space a download asks for: room for the files and their compiled
    /// copy plus a margin, never more than the general download floor, so a
    /// 2 MB model is not refused on a phone with 2 GB free.
    var requiredFreeBytes: Int64 {
        min(ResourceGuard.minimumFreeStorageForModelDownload, approximateBytes * 2 + 300 * 1_024 * 1_024)
    }

    var isFluidAudioVariant: Bool {
        switch self {
        case .fluidAudioASR, .fluidAudioDiarization, .fluidAudioUnifiedStreaming: return true
        default: return false
        }
    }
}

extension FluidAudioASRModel {
    var requiredModelSet: ModelSet {
        self == .parakeetV3 ? .onDeviceASR : .fluidAudioASR(self)
    }
}

extension FluidAudioDiarizationModel {
    var requiredModelSet: ModelSet {
        self == .pyannote ? .diarization : .fluidAudioDiarization(self)
    }
}

extension FluidAudioLiveModel {
    var requiredModelSet: ModelSet {
        self == .automatic ? .liveTranscriptionASR : .fluidAudioUnifiedStreaming
    }
}
