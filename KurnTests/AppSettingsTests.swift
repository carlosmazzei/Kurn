//
//  AppSettingsTests.swift
//  KurnTests
//
//  Covers the derived/computed surfaces of AppSettings: the per-stage pipeline
//  assembly, provider selection fallback, and summary-model fallback, plus the
//  legacy→engine migration. AppSettings reads/writes `UserDefaults.standard`, so
//  each test runs inside a scope that clears the relevant keys and restores the
//  user's real values afterward (no pollution of the app's defaults).
//

import Foundation
import Testing
@testable import Kurn

@MainActor
struct AppSettingsTests {

    static let keys = [
        "settings.aiProvider", "settings.aiProviders", "settings.defaultTranscriptionMode",
        "settings.transcriptionProviderID", "settings.transcriptionModels",
        "settings.defaultLanguage", "settings.micPickup", "settings.audioQuality",
        "settings.alwaysUseBuiltInMic",
        "settings.summaryModels", "settings.wikiProviderID", "settings.wikiModels",
        "settings.summaryTemplates", "settings.lastSummaryTemplate",
        "settings.templatesSyncEnabled",
        "settings.liveTranscriptionEnabled", "settings.diarizationEngine", "settings.transcriptionEngine",
        "settings.diarizationPreprocessingEnabled", "settings.preprocessingEngine",
        "settings.vadEngine", "settings.languageDetectionEngine",
        "settings.fluidAudioASRModelsConsented", "settings.fluidAudioBatchASRModelsConsented",
        "settings.fluidAudioDiarizationModelsConsented", "settings.fluidAudioVADModelsConsented",
        "settings.whisperCppModel", "settings.whisperCppModelsConsented",
        "settings.fluidAudioASRModel", "settings.fluidAudioLiveModel", "settings.fluidAudioDiarizationModel",
        "settings.fluidAudioSegmentationBatchSize", "settings.fluidAudioASRModelConsents",
        "settings.fluidAudioNemotronModelsConsented", "settings.fluidAudioUnifiedStreamingConsented",
        "settings.allowsExpensiveNetworkTransfers", "settings.allowsConstrainedNetworkTransfers",
        "settings.cloudTranscriptionConsentKeys",
        "settings.cloudConsents.v1",
        "settings.logLevel", "settings.meetingsSortOrder", "settings.hideLiveActivityMeetingTitle",
        AppSettingsKeys.diagnosticReportsConsented, "settings.usageStats"
    ]

    /// Run `body` against a freshly-defaulted AppSettings, restoring the user's
    /// real UserDefaults (and `AppLog.minimumLevel`) afterward.
    private func withScopedDefaults(_ body: (AppSettings) -> Void) {
        let defaults = UserDefaults.standard
        let snapshot = Self.keys.reduce(into: [String: Any]()) { acc, key in
            if let value = defaults.object(forKey: key) { acc[key] = value }
        }
        let originalLogLevel = AppLog.minimumLevel
        defer {
            for key in Self.keys {
                if let value = snapshot[key] { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
            }
            AppLog.minimumLevel = originalLogLevel
        }
        for key in Self.keys { defaults.removeObject(forKey: key) }
        body(AppSettings())
    }

    @Test func logLevelUpdatesTheLoggingThresholdWithoutChangingItsValue() {
        withScopedDefaults { settings in
            for level in LogLevel.allCases {
                settings.diagnostics.logLevel = level
                #expect(AppLog.minimumLevel == level)
                #expect(AppLog.isEnabled == (level != .off))
            }
        }
    }

    @Test func pipelineConfigurationReflectsIndividualEngineChoices() {
        withScopedDefaults { settings in
            settings.pipeline.preprocessingEngine = .none
            settings.pipeline.vadEngine = .fluidAudio
            settings.pipeline.languageDetectionEngine = .fluidAudioLID
            settings.pipeline.diarizationEngine = .fluidAudio
            settings.pipeline.transcriptionEngine = .whisperAPI
            settings.pipeline.diarizationPreprocessingEnabled = false

            let config = settings.pipelineConfiguration
            #expect(config.preprocessing == .none)
            #expect(config.vad == .fluidAudio)
            #expect(config.languageDetection == .fluidAudioLID)
            #expect(config.diarization == .fluidAudio)
            #expect(config.transcription == .whisperAPI)
            #expect(config.diarizationPreprocessingEnabled == false)
        }
    }

    @Test func pipelineCarriesCloudConsentAndLargeTransferPolicy() {
        withScopedDefaults { settings in
            let provider = settings.transcriptionProvider
            settings.recordCloudTranscriptionConsent(for: provider)
            settings.pipeline.allowsExpensiveNetworkTransfers = true
            settings.pipeline.allowsConstrainedNetworkTransfers = true

            let config = settings.pipelineConfiguration
            #expect(config.cloudTranscriptionConsented)
            #expect(config.largeTransferPolicy.allowsExpensiveAccess)
            #expect(config.largeTransferPolicy.allowsConstrainedAccess)
        }
    }

    @Test func cloudConsentIsInvalidatedWhenProviderDestinationChanges() {
        withScopedDefaults { settings in
            let first = AIProvider(
                id: "custom-test",
                displayName: "Custom",
                kind: .openAICompatible,
                baseURLString: "https://one.example.com/v1"
            )
            let changed = AIProvider(
                id: first.id,
                displayName: first.displayName,
                kind: first.kind,
                baseURLString: "https://two.example.com/v1"
            )

            settings.recordCloudTranscriptionConsent(for: first)
            #expect(settings.hasCloudTranscriptionConsent(for: first))
            #expect(!settings.hasCloudTranscriptionConsent(for: changed))
        }
    }

    @Test func cloudEngineSelectionWaitsForDestinationConsent() {
        withScopedDefaults { settings in
            let controller = CloudTranscriptionConsentController()
            let downloads = ModelDownloadController()

            controller.selectEngine(
                .whisperAPI,
                settings: settings,
                providers: [.openAI],
                downloads: downloads
            )
            #expect(controller.isPresented)
            #expect(settings.pipeline.transcriptionEngine != .whisperAPI)

            controller.confirm(
                settings: settings,
                providers: [.openAI],
                downloads: downloads
            )
            #expect(settings.hasCloudTranscriptionConsent(for: .openAI))
            #expect(settings.pipeline.transcriptionEngine == .whisperAPI)
        }
    }

    @Test func freshSettingsUseAlwaysAvailablePipeline() {
        withScopedDefaults { settings in
            #expect(settings.pipelineConfiguration == PipelineConfiguration())
        }
    }

    @Test func pipelineConfigurationCarriesTheSelectedWhisperCppModel() {
        withScopedDefaults { settings in
            #expect(settings.pipeline.whisperCppModel == .small)
            settings.pipeline.transcriptionEngine = .whisperCpp
            settings.pipeline.whisperCppModel = .largeTurbo

            let config = settings.pipelineConfiguration
            #expect(config.transcription == .whisperCpp)
            #expect(config.whisperCppModel == .largeTurbo)
        }
    }

    /// Selecting whisper.cpp must not be mistaken for needing FluidAudio's
    /// batch ASR model — the two have separate consent flags and downloads.
    @Test func whisperCppDoesNotRequestTheFluidAudioModel() {
        withScopedDefaults { settings in
            settings.pipeline.transcriptionEngine = .whisperCpp
            settings.pipeline.fluidAudioBatchASRModelsConsented = true
            #expect(settings.pipeline.usesFluidAudioModel == false)
        }
    }

    /// A fresh install (no stored `aiProviderID`) must default to the
    /// on-device provider, not a cloud vendor requiring a key — otherwise a
    /// user who never opens Settings gets nothing beyond transcription, which
    /// is the gap F1 exists to close.
    @Test func aiProviderDefaultsToAppleOnDeviceOnFreshInstall() {
        withScopedDefaults { settings in
            #expect(settings.aiProviderID == AIProvider.appleOnDevice.id)
            #expect(settings.aiProvider.kind == .appleOnDevice)
        }
    }

    @Test func aiProviderFallsBackToFirstWhenSelectedIDMissing() {
        withScopedDefaults { settings in
            settings.aiProviderID = "no-such-provider"
            #expect(settings.aiProvider.id == settings.providers.first?.id)
        }
    }

    @Test func aiProviderResolvesSelectedID() {
        withScopedDefaults { settings in
            settings.aiProviderID = AIProvider.anthropic.id
            #expect(settings.aiProvider.id == "anthropic")
        }
    }

    @Test func summaryModelFallsBackToProviderDefaultThenStored() {
        withScopedDefaults { settings in
            #expect(settings.summaryModel(for: .openAI) == AIProvider.openAI.defaultModel)
            settings.setSummaryModel("custom-model", for: .openAI)
            #expect(settings.summaryModel(for: .openAI) == "custom-model")
        }
    }

    /// With no pick the Wiki writer is "Same as summaries": provider and
    /// model both follow the summary configuration.
    @Test func wikiGenerationDefaultsToTheSummaryProviderAndModel() {
        withScopedDefaults { settings in
            settings.aiProviderID = AIProvider.openAI.id
            settings.setSummaryModel("gpt-custom", for: .openAI)
            #expect(settings.wikiProviderID == nil)
            #expect(settings.wikiGenerationProvider.id == AIProvider.openAI.id)
            #expect(settings.wikiGenerationModel == "gpt-custom")
        }
    }

    /// A picked Wiki writer with no Wiki model uses that provider's default —
    /// even when a summary model was stored for it — until the user picks a
    /// Wiki model, which then wins without touching the summary model.
    @Test func wikiWriterPickUsesProviderDefaultThenExplicitWikiModel() {
        withScopedDefaults { settings in
            settings.aiProviderID = AIProvider.openAI.id
            settings.setSummaryModel("claude-summary", for: .anthropic)
            settings.wikiProviderID = AIProvider.anthropic.id

            #expect(settings.wikiGenerationProvider.id == AIProvider.anthropic.id)
            #expect(settings.wikiGenerationModel == AIProvider.anthropic.defaultModel)

            settings.setWikiModel("claude-wiki", for: .anthropic)
            #expect(settings.wikiGenerationModel == "claude-wiki")
            #expect(settings.summaryModel(for: .anthropic) == "claude-summary")
        }
    }

    /// Picking the summary provider explicitly still inherits its summary
    /// model — the Wiki pick only diverges once a Wiki model is stored.
    @Test func wikiWriterOnTheSummaryProviderInheritsItsSummaryModel() {
        withScopedDefaults { settings in
            settings.aiProviderID = AIProvider.openAI.id
            settings.setSummaryModel("gpt-custom", for: .openAI)
            settings.wikiProviderID = AIProvider.openAI.id
            #expect(settings.wikiGenerationModel == "gpt-custom")
        }
    }

    /// A stale or removed pick silently returns to "Same as summaries".
    @Test func wikiWriterWithAnUnresolvablePickFallsBackToSummaries() {
        withScopedDefaults { settings in
            settings.aiProviderID = AIProvider.openAI.id
            settings.wikiProviderID = "no-such-provider"
            #expect(settings.wikiGenerationProvider.id == AIProvider.openAI.id)
        }
    }

    @Test func transcriptionProviderDefaultsToOpenAIAndResolvesSelection() {
        withScopedDefaults { settings in
            #expect(settings.transcriptionProvider.id == AIProvider.openAI.id)
            settings.transcriptionProviderID = AIProvider.groq.id
            #expect(settings.transcriptionProvider.id == "groq")
        }
    }

    @Test func transcriptionProviderFallsBackWhenSelectedCannotTranscribe() {
        withScopedDefaults { settings in
            // Anthropic can't transcribe, so it must not be resolved as the
            // transcription provider even when stored.
            settings.transcriptionProviderID = AIProvider.anthropic.id
            #expect(settings.transcriptionProvider.supportsTranscription)
            #expect(settings.transcriptionProvider.id != AIProvider.anthropic.id)
        }
    }

    @Test func transcriptionProviderIDPersists() {
        withScopedDefaults { settings in
            settings.transcriptionProviderID = AIProvider.groq.id
            #expect(AppSettings().transcriptionProviderID == "groq")
        }
    }

    @Test func transcriptionModelFallsBackToProviderDefaultThenStored() {
        withScopedDefaults { settings in
            #expect(settings.transcriptionModel(for: .openAI) == "whisper-1")
            #expect(settings.transcriptionModel(for: .groq) == "whisper-large-v3")
            settings.setTranscriptionModel("whisper-large-v3-turbo", for: .groq)
            #expect(settings.transcriptionModel(for: .groq) == "whisper-large-v3-turbo")
        }
    }

    @Test func pipelineConfigurationCarriesTranscriptionProviderAndModel() {
        withScopedDefaults { settings in
            settings.pipeline.transcriptionEngine = .whisperAPI
            settings.transcriptionProviderID = AIProvider.groq.id
            settings.setTranscriptionModel("whisper-large-v3-turbo", for: .groq)

            let config = settings.pipelineConfiguration
            #expect(config.transcriptionProvider.id == "groq")
            #expect(config.transcriptionModel == "whisper-large-v3-turbo")
        }
    }

    @Test func whisperModeMigratesToWhisperRegardlessOfLanguage() {
        #expect(
            AppSettings.migratedTranscriptionEngine(
                mode: .whisperAPI, language: .portuguese, multilingualConsented: false
            ) == .whisperAPI
        )
    }

    @Test func hideLiveActivityMeetingTitleDefaultsToTrueAndPersists() {
        withScopedDefaults { settings in
            #expect(settings.capture.hideLiveActivityMeetingTitle == true)
            settings.capture.hideLiveActivityMeetingTitle = false
            #expect(AppSettings().capture.hideLiveActivityMeetingTitle == false)
        }
    }

    @Test func diagnosticReportsConsentedDefaultsToFalseAndPersists() {
        withScopedDefaults { settings in
            #expect(settings.diagnostics.diagnosticReportsConsented == false)
            settings.diagnostics.diagnosticReportsConsented = true
            #expect(AppSettings().diagnostics.diagnosticReportsConsented == true)
        }
    }

    @Test func usageStatsIncrementsAndResets() {
        withScopedDefaults { settings in
            #expect(settings.usageStatsSnapshot == UsageStats())

            settings.recordRecordingCompleted()
            settings.recordRecordingCompleted()
            settings.recordTranscriptionEngineUsed(.appleSpeech)
            settings.recordTranscriptionEngineUsed(.appleSpeech)
            settings.recordTranscriptionEngineUsed(.whisperAPI)
            settings.recordSummaryTemplateUsed(SummaryTemplate.general.id)

            #expect(settings.usageStatsSnapshot.recordingsCompleted == 2)
            #expect(settings.usageStatsSnapshot.transcriptionEngineUsage["appleSpeech"] == 2)
            #expect(settings.usageStatsSnapshot.transcriptionEngineUsage["whisperAPI"] == 1)
            #expect(settings.usageStatsSnapshot.summaryTemplateUsage[SummaryTemplate.general.id] == 1)
            #expect(settings.usageStatsSnapshot.mostUsedTranscriptionEngine == .appleSpeech)

            // Persists across a fresh instance.
            #expect(AppSettings().usageStatsSnapshot.recordingsCompleted == 2)

            settings.resetUsageStats()
            #expect(settings.usageStatsSnapshot == UsageStats())
        }
    }
}
