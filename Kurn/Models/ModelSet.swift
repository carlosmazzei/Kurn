//
//  ModelSet.swift
//  Kurn
//
//  Which downloadable model family a consent or a download is about. A value
//  only: whether a set is installed is `ModelSet.isInstalled`
//  (`Services/ModelDownload/ModelSet+Installation.swift`), which reads the
//  model stores, and the download itself is `ModelDownloadConsent`.
//

import Foundation
import KurnCore

enum ModelSet: Sendable, Equatable {
    case liveTranscriptionASR
    case onDeviceASR
    case diarization
    case vad
    case fluidAudioASR(FluidAudioASRModel)
    case fluidAudioDiarization(FluidAudioDiarizationModel)
    case fluidAudioUnifiedStreaming
    /// whisper.cpp GGML weights. Carries the variant because, unlike the
    /// FluidAudio sets, the user chooses which weight file to download.
    case whisperCppASR(WhisperCppModel)
    /// sherpa-onnx's diarization model pair (segmentation + speaker embedding
    /// ONNX files). Brings its own downloader, unrelated to FluidAudio's —
    /// same shape as `whisperCppASR`.
    case sherpaOnnxDiarization
}
