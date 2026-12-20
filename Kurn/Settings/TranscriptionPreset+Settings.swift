//
//  TranscriptionPreset+Settings.swift
//  Kurn
//
//  Reads the pipeline the person configured from `AppSettings`, so the preset
//  types in Models/ never name the Settings layer (`lower-layer-dependency`).
//

import Foundation
import KurnCore

extension TranscriptionPipelineChoice {
    /// The pipeline as it is currently configured in `AppSettings`. Cloud
    /// provider/model only count while the engine is remote, and each Fluid
    /// model only while its engine uses it — a stale stored model must not
    /// stop a preset that ignores the field from matching.
    @MainActor
    init(settings: AppSettings) {
        engine = settings.transcriptionEngine
        // `asrModel` is only live while the Parakeet engine runs it; any
        // other engine leaves the stored pick inert, so it compares as `nil`.
        asrModel = settings.transcriptionEngine == .fluidAudioParakeet
            ? settings.fluidAudioASRModel : nil
        diarization = settings.diarizationEngine
        diarizationModel = settings.diarizationEngine == .fluidAudio
            ? settings.fluidAudioDiarizationModel : nil
        preprocessing = settings.preprocessingEngine
        vad = settings.vadEngine
        if settings.transcriptionEngine == .whisperAPI {
            cloudProviderID = settings.transcriptionProviderID
            cloudModel = settings.transcriptionModel(for: settings.transcriptionProvider)
        } else {
            cloudProviderID = nil
            cloudModel = nil
        }
    }
}

extension TranscriptionPreset {
    /// The preset matching the current configuration, if any.
    @MainActor
    static func current(settings: AppSettings) -> TranscriptionPreset? {
        matching(TranscriptionPipelineChoice(settings: settings), language: settings.defaultLanguage)
    }
}
