//
//  ModelSet+Installation.swift
//  Kurn
//
//  Whether a model set's files are on disk, read from each family's own
//  store or downloader. Beside the downloads, since it names their types;
//  the value `ModelSet` itself lives in Models/.
//

import Foundation
import KurnCore

extension ModelSet {
    var isInstalled: Bool {
        switch self {
        case .whisperCppASR(let model):
            WhisperCppModelDownloader.isInstalled(model)
        case .sherpaOnnxDiarization:
            SherpaOnnxModelDownloader.isInstalled
        case .liveTranscriptionASR:
            FluidAudioModelAvailability.automaticLive
        case .onDeviceASR:
            FluidAudioModelAvailability.isASRInstalled(.parakeetV3)
        case .diarization:
            FluidAudioModelAvailability.isDiarizationInstalled(.pyannote)
        case .vad:
            ModelStore.isInstalled(.vad)
        case .fluidAudioASR(let model):
            FluidAudioModelAvailability.isASRInstalled(model)
        case .fluidAudioDiarization(let model):
            FluidAudioModelAvailability.isDiarizationInstalled(model)
        case .fluidAudioUnifiedStreaming:
            FluidAudioModelAvailability.isUnifiedStreamingInstalled()
        }
    }
}
