//
//  AppSettings+Keys.swift
//  Kurn
//

extension AppSettings {
    enum Keys {
        static let provider = "settings.aiProvider"
        static let providers = "settings.aiProviders"
        static let transcriptionProvider = "settings.transcriptionProviderID"
        static let transcriptionModels = "settings.transcriptionModels"
        static let defaultMode = "settings.defaultTranscriptionMode"
        static let defaultLanguage = "settings.defaultLanguage"
        static let micPickup = "settings.micPickup"
        static let audioQuality = "settings.audioQuality"
        static let alwaysUseBuiltInMic = "settings.alwaysUseBuiltInMic"
        static let summaryModels = "settings.summaryModels"
        /// The removed per-meeting article's preferences (its switch, writer and models),
        /// deleted at launch.
        static let retiredMeetingArticleKeys = ["settings.wikiEnabled", "settings.wikiProviderID", "settings.wikiModels"]
        /// The chat's reasoning level (`ChatReasoningPreference`); absent means the vendor's default.
        static let chatReasoningLevel = ChatReasoningPreference.storageKey
        static let summaryTemplates = "settings.summaryTemplates"
        static let lastSummaryTemplate = "settings.lastSummaryTemplate"
        static let liveTranscriptionEnabled = "settings.liveTranscriptionEnabled"
        static let cloudLiveModel = "settings.cloudLiveModel"
        static let cloudLiveDestination = "settings.cloudLiveDestination"
        static let diarizationEngine = "settings.diarizationEngine"
        static let fluidAudioSpeakerCount = "settings.fluidAudioSpeakerCount"
        /// Superseded by `fluidAudioSpeakerCount`; read once at init to migrate.
        static let legacyFluidAudioMinSpeakers = "settings.fluidAudioMinSpeakers"
        static let diarizationPreprocessingEnabled = "settings.diarizationPreprocessingEnabled"
        static let playbackEnhancementEnabled = "settings.playbackEnhancementEnabled"
        static let transcriptionEngine = "settings.transcriptionEngine"
        static let preprocessingEngine = "settings.preprocessingEngine"
        static let vadEngine = "settings.vadEngine"
        static let languageDetectionEngine = "settings.languageDetectionEngine"
        static let fluidAudioASRModelsConsented = "settings.fluidAudioASRModelsConsented"
        static let fluidAudioBatchASRModelsConsented = "settings.fluidAudioBatchASRModelsConsented"
        static let fluidAudioDiarizationModelsConsented = "settings.fluidAudioDiarizationModelsConsented"
        static let fluidAudioVADModelsConsented = "settings.fluidAudioVADModelsConsented"
        static let whisperCppModel = "settings.whisperCppModel"
        static let fluidAudioASRModel = "settings.fluidAudioASRModel"
        static let fluidAudioLiveModel = "settings.fluidAudioLiveModel"
        static let fluidAudioDiarizationModel = "settings.fluidAudioDiarizationModel"
        static let fluidAudioSegmentationBatchSize = "settings.fluidAudioSegmentationBatchSize"
        static let fluidAudioASRModelConsents = "settings.fluidAudioASRModelConsents"
        static let fluidAudioNemotronModelsConsented = "settings.fluidAudioNemotronModelsConsented"
        static let fluidAudioUnifiedStreamingConsented = "settings.fluidAudioUnifiedStreamingConsented"
        static let whisperCppModelsConsented = "settings.whisperCppModelsConsented"
        static let allowsExpensiveNetworkTransfers = "settings.allowsExpensiveNetworkTransfers"
        static let allowsConstrainedNetworkTransfers = "settings.allowsConstrainedNetworkTransfers"
        static let cloudTranscriptionConsentKeys = "settings.cloudTranscriptionConsentKeys"
        static let logLevel = "settings.logLevel"
        static let verboseLogWindow = "settings.verboseLogWindow.v1"
        static let requireAuthForRecordings = "settings.requireAuthForRecordings"
        static let meetingsInDeviceBackups = "settings.meetingsInDeviceBackups"
        static let hideLiveActivityMeetingTitle = "settings.hideLiveActivityMeetingTitle"
        static let meetingsSortOrder = "settings.meetingsSortOrder"
        static let exportFormat = "settings.exportFormat"
        static let transcriptReadingMode = "settings.transcriptReadingMode"
        static let autoTaggingEnabled = "settings.autoTaggingEnabled"
        static let usageStats = "settings.usageStats"
        static let semanticSearchEnabled = "settings.semanticSearchEnabled"
        static let knowledgeEnabled = "settings.knowledgeEnabled"
        static let knowledgeModels = "settings.knowledgeModels"
        static let knowledgeExportEnabled = "settings.knowledgeExportEnabled"
        static let knowledgeAutomaticExactLinks = "settings.knowledgeAutomaticExactLinks"
        static let correctionEnabled = "settings.correctionEnabled"
        static let aiTitleCloudEnabled = "settings.aiTitleCloudEnabled"
        static let templatesSyncEnabled = "settings.templatesSyncEnabled"
        static let readAloud = "settings.readAloud"
    }
}
