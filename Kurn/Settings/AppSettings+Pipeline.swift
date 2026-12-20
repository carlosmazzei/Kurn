//
//  AppSettings+Pipeline.swift
//  Kurn
//

import KurnCore

extension AppSettings {
    /// The full per-stage pipeline configuration assembled from the engine
    /// preferences (`pipeline`) and the providers they send to, passed to
    /// `TranscriptionService`.
    var pipelineConfiguration: PipelineConfiguration {
        PipelineConfiguration(
            preprocessing: pipeline.preprocessingEngine,
            vad: pipeline.vadEngine,
            languageDetection: pipeline.languageDetectionEngine,
            diarization: pipeline.diarizationEngine,
            diarizationConsented: pipeline.selectedFluidDiarizationConsented,
            sherpaOnnxConsented: pipeline.sherpaOnnxModelsConsented,
            transcription: pipeline.transcriptionEngine,
            transcriptionProvider: transcriptionProvider,
            transcriptionModel: transcriptionModel(for: transcriptionProvider),
            cloudTranscriptionConsented: hasCloudTranscriptionConsent(for: transcriptionProvider),
            largeTransferPolicy: pipeline.largeTransferPolicy,
            fluidAudioSpeakerCount: pipeline.fluidAudioSpeakerCount,
            diarizationPreprocessingEnabled: pipeline.diarizationPreprocessingEnabled,
            whisperCppModel: pipeline.whisperCppModel,
            fluidAudioASRModel: pipeline.fluidAudioASRModel,
            fluidAudioASRConsented: pipeline.selectedFluidAudioASRModelsConsented,
            fluidAudioDiarizationModel: pipeline.fluidAudioDiarizationModel,
            fluidAudioSegmentationBatchSize: pipeline.fluidAudioSegmentationBatchSize,
            correction: correctionEnabled ? .llm : .none,
            correctionProvider: aiProvider,
            correctionModel: correctionEnabled ? summaryModel(for: aiProvider) : "",
            correctionConsented: correctionEnabled && aiProvider.isUsable && allowsCloud(aiProvider, for: .automatic)
        )
    }
}
