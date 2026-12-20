//
//  PipelineSettings+Selection.swift
//  Kurn
//
//  What the stored choices add up to: whether the selected FluidAudio model
//  has its download consent, whether the pipeline needs the shared Parakeet
//  model, and the network policy for large transfers.
//

import KurnCore

extension PipelineSettings {
    var selectedFluidAudioASRModelsConsented: Bool {
        fluidAudioASRModel == .parakeetV3
            ? fluidAudioBatchASRModelsConsented
            : fluidAudioASRModelConsents.contains(fluidAudioASRModel.rawValue)
    }

    var selectedFluidDiarizationConsented: Bool {
        fluidAudioDiarizationModel == .pyannote
            ? fluidAudioDiarizationModelsConsented
            : fluidAudioNemotronModelsConsented
    }

    var selectedFluidAudioLiveModelsConsented: Bool {
        fluidAudioLiveModel == .automatic
            ? fluidAudioASRModelsConsented
            : fluidAudioUnifiedStreamingConsented
    }

    /// Whether the selected pipeline relies on the FluidAudio on-device ASR model
    /// (as the Parakeet transcriber or the auto-language detector) *and* the user
    /// has consented to downloading it. Gates foreground pre-warming so the model
    /// is only loaded for users who will actually use it, and never downloaded
    /// without consent. See `FluidAudioModelStore.prewarm()`.
    var usesFluidAudioModel: Bool {
        let needsOnDeviceASR = (transcriptionEngine == .fluidAudioParakeet && fluidAudioASRModel == .parakeetV3)
            || languageDetectionEngine.requiredModelSet == .onDeviceASR
        return needsOnDeviceASR && fluidAudioBatchASRModelsConsented
    }

    var largeTransferPolicy: LargeTransferPolicy {
        LargeTransferPolicy(
            allowsExpensiveAccess: allowsExpensiveNetworkTransfers,
            allowsConstrainedAccess: allowsConstrainedNetworkTransfers
        )
    }
}
