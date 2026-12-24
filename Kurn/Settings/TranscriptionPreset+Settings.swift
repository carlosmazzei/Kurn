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
    init(settings: AppSettings, includingInactive: Bool = false) {
        engine = settings.pipeline.transcriptionEngine
        // `asrModel` is only live while the Parakeet engine runs it; any
        // other engine leaves the stored pick inert, so it compares as `nil`.
        asrModel = includingInactive || settings.pipeline.transcriptionEngine == .fluidAudioParakeet
            ? settings.pipeline.fluidAudioASRModel : nil
        diarization = settings.pipeline.diarizationEngine
        diarizationModel = includingInactive || settings.pipeline.diarizationEngine == .fluidAudio
            ? settings.pipeline.fluidAudioDiarizationModel : nil
        preprocessing = settings.pipeline.preprocessingEngine
        vad = settings.pipeline.vadEngine
        if includingInactive || settings.pipeline.transcriptionEngine == .whisperAPI {
            cloudProviderID = settings.transcriptionProviderID
            cloudModel = settings.transcriptionModel(for: settings.transcriptionProvider)
        } else {
            cloudProviderID = nil
            cloudModel = nil
        }
    }

    /// Restores selections after a preset stops mid-application. A downloaded
    /// model and any permission already granted can still be used later.
    @MainActor
    func restoreSelections(in settings: AppSettings) {
        let pipeline = settings.pipeline
        pipeline.transcriptionEngine = engine
        pipeline.diarizationEngine = diarization
        pipeline.preprocessingEngine = preprocessing
        pipeline.vadEngine = vad
        if let asrModel { pipeline.fluidAudioASRModel = asrModel }
        if let diarizationModel { pipeline.fluidAudioDiarizationModel = diarizationModel }
        if let cloudProviderID { settings.transcriptionProviderID = cloudProviderID }
    }
}

extension TranscriptionPreset {
    /// The preset matching the current configuration, if any.
    @MainActor
    static func current(settings: AppSettings) -> TranscriptionPreset? {
        matching(TranscriptionPipelineChoice(settings: settings), language: settings.defaultLanguage)
    }
}
