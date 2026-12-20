import Foundation
import KurnCore
import Testing
@testable import Kurn

@MainActor
struct FluidAudioSettingsTests {
    private func withSettings(_ body: (AppSettings, UserDefaults) throws -> Void) throws {
        let name = "FluidAudioSettingsTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        try body(AppSettings(cloudStore: InMemoryCloudKeyValueStore(), defaults: defaults), defaults)
    }

    @Test func freshInstallPreservesModelsAndDoesNotGrantNewConsent() throws {
        try withSettings { settings, _ in
            #expect(settings.pipeline.fluidAudioASRModel == .parakeetV3)
            #expect(settings.pipeline.fluidAudioLiveModel == .automatic)
            #expect(settings.pipeline.fluidAudioDiarizationModel == .pyannote)
            #expect(settings.pipeline.fluidAudioSegmentationBatchSize == .maximum)
            #expect(settings.pipeline.transcriptionEngine == .appleSpeech)
            #expect(!settings.pipeline.selectedFluidAudioASRModelsConsented)
            #expect(!settings.pipeline.selectedFluidAudioLiveModelsConsented)
            #expect(!settings.pipeline.selectedFluidDiarizationConsented)
            #expect(settings.pipeline.fluidAudioASRModelConsents.isEmpty)
        }
    }

    @Test func modelChoicesAndConsentPersistIndependently() throws {
        try withSettings { settings, defaults in
            settings.pipeline.fluidAudioASRModel = .nemotronUnified
            settings.pipeline.fluidAudioLiveModel = .nemotronUnified
            settings.pipeline.fluidAudioDiarizationModel = .nemotron3
            settings.pipeline.fluidAudioSegmentationBatchSize = .balanced
            settings.pipeline.fluidAudioASRModelConsents = [FluidAudioASRModel.nemotronUnified.rawValue]
            settings.pipeline.fluidAudioUnifiedStreamingConsented = true
            settings.pipeline.fluidAudioNemotronModelsConsented = true
            let restored = AppSettings(cloudStore: InMemoryCloudKeyValueStore(), defaults: defaults)
            #expect(restored.pipeline.fluidAudioASRModel == .nemotronUnified)
            #expect(restored.pipeline.fluidAudioLiveModel == .nemotronUnified)
            #expect(restored.pipeline.fluidAudioDiarizationModel == .nemotron3)
            #expect(restored.pipeline.fluidAudioSegmentationBatchSize == .balanced)
            #expect(restored.pipeline.selectedFluidAudioASRModelsConsented)
            #expect(restored.pipeline.selectedFluidAudioLiveModelsConsented)
            #expect(restored.pipeline.selectedFluidDiarizationConsented)
            #expect(!restored.pipeline.fluidAudioBatchASRModelsConsented)
            #expect(!restored.pipeline.fluidAudioASRModelsConsented)
            #expect(!restored.pipeline.fluidAudioDiarizationModelsConsented)
        }
    }

    @Test func legacyConsentDoesNotAuthorizeADifferentModel() throws {
        try withSettings { settings, _ in
            settings.pipeline.fluidAudioBatchASRModelsConsented = true
            settings.pipeline.fluidAudioASRModelsConsented = true
            settings.pipeline.fluidAudioDiarizationModelsConsented = true
            #expect(settings.pipeline.selectedFluidAudioASRModelsConsented)
            #expect(settings.pipeline.selectedFluidAudioLiveModelsConsented)
            #expect(settings.pipeline.selectedFluidDiarizationConsented)
            settings.pipeline.fluidAudioASRModel = .bark3
            settings.pipeline.fluidAudioLiveModel = .nemotronUnified
            settings.pipeline.fluidAudioDiarizationModel = .nemotron3
            #expect(!settings.pipeline.selectedFluidAudioASRModelsConsented)
            #expect(!settings.pipeline.selectedFluidAudioLiveModelsConsented)
            #expect(!settings.pipeline.selectedFluidDiarizationConsented)
        }
    }

    @Test func unknownStoredChoicesFallBackToLegacyDefaults() throws {
        try withSettings { _, defaults in
            for key in ["fluidAudioASRModel", "fluidAudioLiveModel", "fluidAudioDiarizationModel"] {
                defaults.set("future-model", forKey: "settings.\(key)")
            }
            defaults.set(999, forKey: "settings.fluidAudioSegmentationBatchSize")
            let restored = AppSettings(cloudStore: InMemoryCloudKeyValueStore(), defaults: defaults)
            #expect(restored.pipeline.fluidAudioASRModel == .parakeetV3)
            #expect(restored.pipeline.fluidAudioLiveModel == .automatic)
            #expect(restored.pipeline.fluidAudioDiarizationModel == .pyannote)
            #expect(restored.pipeline.fluidAudioSegmentationBatchSize == .maximum)
        }
    }

    @Test func pipelineUsesTheSelectedModelsAndTheirOwnConsent() throws {
        try withSettings { settings, _ in
            settings.pipeline.transcriptionEngine = .fluidAudioParakeet
            settings.pipeline.fluidAudioASRModel = .nemotronUnified
            settings.pipeline.fluidAudioASRModelConsents.insert(FluidAudioASRModel.nemotronUnified.rawValue)
            settings.pipeline.fluidAudioDiarizationModel = .nemotron3
            settings.pipeline.fluidAudioNemotronModelsConsented = true
            settings.pipeline.fluidAudioSegmentationBatchSize = .lowMemory
            let config = settings.pipelineConfiguration
            #expect(config.fluidAudioASRModel == .nemotronUnified)
            #expect(config.fluidAudioASRConsented)
            #expect(config.fluidAudioDiarizationModel == .nemotron3)
            #expect(config.fluidAudioSegmentationBatchSize == .lowMemory)
            #expect(config.effectiveDiarization == .fluidAudio)
        }
    }

    @Test func anotherASRModelDoesNotPrewarmParakeetUnlessLanguageDetectionNeedsIt() throws {
        try withSettings { settings, _ in
            settings.pipeline.transcriptionEngine = .fluidAudioParakeet
            settings.pipeline.fluidAudioBatchASRModelsConsented = true
            settings.pipeline.fluidAudioASRModel = .nemotronUnified
            #expect(!settings.pipeline.usesFluidAudioModel)
            settings.pipeline.languageDetectionEngine = .fluidAudioLID
            #expect(settings.pipeline.usesFluidAudioModel)
            settings.pipeline.fluidAudioBatchASRModelsConsented = false
            #expect(!settings.pipeline.usesFluidAudioModel)
        }
    }
}
