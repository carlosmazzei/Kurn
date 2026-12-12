//
//  AppError.swift
//  KurnCore
//
//  Central error type surfaced to the UI via app dialogs or non-blocking banners.
//

import Foundation

/// All recoverable failures the app can produce. Conforms to `LocalizedError`
/// so UI presentation code can render a human-readable message directly.
public enum AppError: LocalizedError, Identifiable {
    case noAPIKey(provider: String)
    case networkError(URLError)
    case apiError(statusCode: Int, message: String)
    case invalidProviderURL
    case providerResponseTooLarge
    case ambiguousProviderResult
    case networkPolicyRestricted
    case transcriptionFailed(String)
    case transcriptionLanguageUnsupported(MeetingLanguage, TranscriptionEngine)
    case audioError(String)
    case decodingError(String)
    case permissionDenied(String)
    /// The person refused speech recognition in iOS (Apple Speech). Unlike
    /// `permissionDenied`, only the system Settings app can grant it again.
    case speechRecognitionDenied
    case persistenceFailed(String)
    case protectedStorageUnavailable(String)
    case modelDownloadRequired(String)
    case modelDownloadFailed(String)
    case resourceUnavailable(String)
    /// The device is too hot or short on memory right now; waiting helps, freeing storage does not.
    case resourcePressure(String)
    case authenticationRequired
    case authenticationFailed(String)
    case authenticationNotAvailable
    case autoTaggingFailed(String)
    case summaryTruncated
    case generationTruncated
    case logExportFailed(String)
    case embeddingUnavailable(String)
    case semanticIndexFailed(String)
    case wikiGenerationFailed(String)
    /// An explicit wiki generation request was deferred or short-circuited
    /// before reaching the provider. The associated string is a
    /// closed-vocabulary reason code (`KnowledgeJobDeferred.Reason` raw value,
    /// or "no_transcript"/"last_attempt_failed"), never free text.
    case wikiGenerationDeferred(reason: String)
    case wikiUnavailable
    case titleGenerationFailed(String)
    case summaryTranslationFailed(String)
    case onDeviceModelUnavailable(String)
    /// A finished transcription run failed the final integrity gate (H5 PR
    /// 12) and was discarded before it could replace an existing transcript.
    /// The associated string is a closed-vocabulary `TranscriptIntegrityFailure`
    /// raw value, never free text.
    case transcriptIntegrityFailed(String)
    /// A Keychain read or write for a provider credential didn't simply
    /// succeed (H7 PR 14) — retryable, and never a sign the credential is
    /// missing. The associated string is a closed-vocabulary
    /// `KeychainFailureReason` raw value ("locked"/"denied"/"transient"),
    /// never a raw `OSStatus` or free text.
    case keychainAccessFailed(String)
    /// A provider was asked to summarize/chat but its `AIProviderKind`
    /// doesn't expose that route (e.g. ElevenLabs, transcription-only). The
    /// associated string is the provider's display name for the message.
    case summarizationUnsupported(provider: String)
    /// Reading a summary, wiki article or document aloud failed — the speech
    /// provider returned nothing playable, or the audio could not be opened.
    /// Provider HTTP failures keep their own cases (`.apiError`, `.noAPIKey`, …).
    case speechSynthesisFailed(String)
    /// A file the user attached to a meeting (a PDF picked from Files or
    /// shared into the app) could not be added: it is not a readable PDF, it
    /// is password-protected, or it could not be copied into protected
    /// storage. The associated string is the localized reason.
    case attachmentImportFailed(String)

    /// Stable identity for item-based presentation and comparisons.
    public var id: String { errorDescription ?? "AppError" }

    /// Content-free identifier safe to include in diagnostic logs. Provider
    /// messages and user data remain available to the UI but are never copied
    /// into this value.
    public var logCode: String {
        switch self {
        case .noAPIKey: return "missing_api_key"
        case .networkError: return "network"
        case .apiError: return "provider_api"
        case .invalidProviderURL: return "provider_configuration"
        case .providerResponseTooLarge: return "provider_response_too_large"
        case .ambiguousProviderResult: return "provider_result_ambiguous"
        case .networkPolicyRestricted: return "network_policy_restricted"
        case .transcriptionFailed: return "transcription"
        case .transcriptionLanguageUnsupported: return "transcription_language_unsupported"
        case .audioError: return "audio"
        case .decodingError: return "decoding"
        case .permissionDenied: return "permission"
        case .speechRecognitionDenied: return "speech_permission"
        case .persistenceFailed: return "persistence"
        case .protectedStorageUnavailable: return "protected_storage"
        case .modelDownloadRequired: return "model_download_required"
        case .modelDownloadFailed: return "model_download"
        case .resourceUnavailable: return "resource"
        case .resourcePressure: return "resource_pressure"
        case .authenticationRequired: return "authentication_required"
        case .authenticationFailed: return "authentication"
        case .authenticationNotAvailable: return "authentication_unavailable"
        case .autoTaggingFailed: return "auto_tagging"
        case .summaryTruncated: return "summary_truncated"
        case .generationTruncated: return "generation_truncated"
        case .logExportFailed: return "log_export"
        case .embeddingUnavailable: return "embedding"
        case .semanticIndexFailed: return "semantic_index"
        case .wikiGenerationFailed: return "wiki_generation"
        case .wikiGenerationDeferred: return "wiki_generation_deferred"
        case .wikiUnavailable: return "wiki_unavailable"
        case .titleGenerationFailed: return "title_generation"
        case .summaryTranslationFailed: return "summary_translation"
        case .onDeviceModelUnavailable: return "on_device_model_unavailable"
        case .transcriptIntegrityFailed: return "transcript_integrity"
        case .keychainAccessFailed: return "keychain_access"
        case .summarizationUnsupported: return "summarization_unsupported"
        case .speechSynthesisFailed: return "speech_synthesis"
        case .attachmentImportFailed: return "attachment_import"
        }
    }

    public var errorDescription: String? {
        switch self {
        case .noAPIKey(let provider):
            return String(
                format: NSLocalizedString("error.no_api_key", comment: "Missing API key"),
                provider
            )
        case .networkError(let urlError):
            return String(
                format: NSLocalizedString("error.network", comment: "Network failure"),
                urlError.localizedDescription
            )
        case .apiError(let statusCode, let message):
            return String(
                format: NSLocalizedString("error.api", comment: "API failure"),
                statusCode, message
            )
        case .invalidProviderURL:
            return NSLocalizedString(
                "error.invalid_provider_url",
                comment: "Provider URL is not allowed"
            )
        case .providerResponseTooLarge:
            return NSLocalizedString(
                "error.provider_response_too_large",
                comment: "Provider response exceeded the safe size limit"
            )
        case .ambiguousProviderResult:
            return NSLocalizedString(
                "error.ambiguous_provider_result",
                comment: "Provider result could not be confirmed without risking a duplicate"
            )
        case .networkPolicyRestricted:
            return NSLocalizedString(
                "error.network_policy_restricted",
                comment: "Large transfer blocked by the selected network policy"
            )
        case .transcriptionFailed(let detail):
            return String(
                format: NSLocalizedString("error.transcription", comment: "Transcription failure"),
                detail
            )
        case .transcriptionLanguageUnsupported(let language, let engine):
            return String(
                format: NSLocalizedString("error.transcription_language_unsupported", comment: "Transcription language unsupported"),
                language.displayName,
                engine.displayName
            )
        case .audioError(let detail):
            return String(
                format: NSLocalizedString("error.audio", comment: "Audio failure"),
                detail
            )
        case .decodingError(let detail):
            return String(
                format: NSLocalizedString("error.decoding", comment: "Decoding failure"),
                detail
            )
        case .permissionDenied(let detail):
            return String(
                format: NSLocalizedString("error.permission", comment: "Permission denied"),
                detail
            )
        case .speechRecognitionDenied:
            return String(
                format: NSLocalizedString("error.permission", comment: "Permission denied"),
                NSLocalizedString("error.speech_permission", comment: "Speech permission")
            )
        case .persistenceFailed(let detail):
            return String(
                format: NSLocalizedString("error.persistence", comment: "Save failure"),
                detail
            )
        case .protectedStorageUnavailable(let detail):
            return String(
                format: NSLocalizedString("error.protected_storage", comment: "Protected storage unavailable"),
                detail
            )
        case .modelDownloadRequired(let detail):
            return String(
                format: NSLocalizedString("error.model_download_required", comment: "Model download required"),
                detail
            )
        case .modelDownloadFailed(let detail):
            return String(
                format: NSLocalizedString("error.model_download_failed", comment: "Model download failed"),
                detail
            )
        case .resourceUnavailable(let detail), .resourcePressure(let detail):
            return String(
                format: NSLocalizedString("error.resource_unavailable", comment: "Resource unavailable"),
                detail
            )
        case .authenticationRequired:
            return NSLocalizedString(
                "error.authentication_required",
                comment: "Authentication required to access recordings"
            )
        case .authenticationFailed(let detail):
            return String(
                format: NSLocalizedString("error.authentication_failed", comment: "Authentication failed"),
                detail
            )
        case .authenticationNotAvailable:
            return NSLocalizedString(
                "error.authentication_not_available",
                comment: "Device has no passcode or biometrics configured"
            )
        case .autoTaggingFailed(let detail):
            return String(
                format: NSLocalizedString("error.auto_tagging", comment: "Auto-tagging failed"),
                detail
            )
        case .summaryTruncated:
            return NSLocalizedString(
                "error.summary_truncated",
                comment: "Summary generation hit the model's output limit"
            )
        case .generationTruncated:
            return NSLocalizedString(
                "error.generation_truncated",
                comment: "Text generation hit the model's output limit"
            )
        case .logExportFailed(let detail):
            return String(
                format: NSLocalizedString("error.log_export", comment: "Log export failure"),
                detail
            )
        case .embeddingUnavailable(let detail):
            return String(
                format: NSLocalizedString("error.embedding_unavailable", comment: "Embedding model unavailable"),
                detail
            )
        case .semanticIndexFailed(let detail):
            return String(
                format: NSLocalizedString("error.semantic_index", comment: "Semantic indexing failed"),
                detail
            )
        case .wikiGenerationFailed(let detail):
            return String(
                format: NSLocalizedString("error.wiki_generation", comment: "Wiki generation failed"),
                detail
            )
        case .wikiUnavailable:
            return NSLocalizedString(
                "error.wiki_unavailable",
                comment: "Meeting wiki is not ready yet"
            )
        case .wikiGenerationDeferred(let reason):
            let key: String
            switch reason {
            case "feature_disabled": key = "error.wiki_deferred.feature_disabled"
            case "provider_unavailable": key = "error.wiki_deferred.provider_unavailable"
            case "provider_blocked": key = "error.wiki_deferred.provider_blocked"
            case "policy_denied": key = "error.wiki_deferred.policy_denied"
            case "cloud_review_required": key = "error.wiki_deferred.cloud_review_required"
            case "knowledge_paused": key = "error.wiki_deferred.knowledge_paused"
            case "knowledge_automatic_disabled": key = "error.wiki_deferred.automatic_disabled"
            case "background": key = "error.wiki_deferred.background"
            case "recording": key = "error.wiki_deferred.recording"
            case "no_transcript": key = "error.wiki_deferred.no_transcript"
            case "last_attempt_failed": key = "error.wiki_deferred.last_attempt_failed"
            default: return KnowledgeFailureReason.message(forCode: reason)
            }
            return NSLocalizedString(key, comment: "Wiki generation deferred reason")
        case .titleGenerationFailed(let detail):
            return String(
                format: NSLocalizedString("error.title_generation", comment: "AI title generation failed"),
                detail
            )
        case .summaryTranslationFailed(let detail):
            return String(
                format: NSLocalizedString("error.summary_translation", comment: "Summary translation failed"),
                detail
            )
        case .onDeviceModelUnavailable(let detail):
            return String(
                format: NSLocalizedString("error.on_device_model_unavailable", comment: "On-device model unavailable"),
                detail
            )
        case .transcriptIntegrityFailed(let reason):
            return String(
                format: NSLocalizedString("error.transcript_integrity_failed", comment: "Transcript failed its integrity check"),
                reason
            )
        case .keychainAccessFailed(let reason):
            return String(
                format: NSLocalizedString("error.keychain_access_failed", comment: "Keychain access failed"),
                reason
            )
        case .summarizationUnsupported(let provider):
            return String(
                format: NSLocalizedString("error.summarization_unsupported", comment: "Provider does not support summarization"),
                provider
            )
        case .speechSynthesisFailed(let detail):
            return String(
                format: NSLocalizedString("error.speech_synthesis", comment: "Read aloud failed"),
                detail
            )
        case .attachmentImportFailed(let detail):
            return String(
                format: NSLocalizedString("error.attachment_import", comment: "Attaching a file to a meeting failed"),
                detail
            )
        }
    }
}
