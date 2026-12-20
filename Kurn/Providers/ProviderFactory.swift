//
//  ProviderFactory.swift
//  Kurn
//
//  Builds the correct `LLMProvider` (text generation) or
//  `TranscriptionProvider` (speech) from settings + keychain. Centralizes the
//  "do we have a key?" check so call sites get a clear `AppError.noAPIKey`.
//

import AgentHarness
import Foundation
import KurnCore

enum ProviderFactory {
    /// How a service turns the chosen provider and model into a text-generation
    /// client. Every LLM-backed service takes one, so a test can hand it a
    /// scripted provider; production passes `liveLLM`.
    typealias LLMResolver = @Sendable (AIProvider, String) throws -> LLMProvider

    /// The production resolver: `summaryProvider(for:model:)`, which reads the
    /// Keychain and builds the vendor's client.
    static let liveLLM: LLMResolver = { try summaryProvider(for: $0, model: $1) }

    /// Nil means callers should keep using the existing chat pipeline.
    /// `reasoning` gives the chat's level for this provider and model (`ChatReasoningPreference`); it
    /// is asked for each request, after the run has refreshed the model's metadata.
    static func agentModel(for provider: AIProvider, model: String,
                           reasoning: @escaping @Sendable () -> AgentReasoningLevel? = { nil }) throws -> (any AgentModel)? {
        guard provider.kind.supportsAgentChat,
              try summaryProvider(for: provider, model: model) is any AgentModel else { return nil }
        // Credentials are resolved for every request, compaction included (NH07).
        return try AgentPerRequestModel {
            guard let client = try summaryProvider(for: provider, model: model) as? any AgentModel else {
                throw AppError.noAPIKey(provider: provider.displayName)
            }
            return applying(reasoning(), to: client)
        }
    }

    /// The client with the chat's reasoning level set; a client that cannot take one is unchanged.
    static func applying(_ reasoning: AgentReasoningLevel?, to client: any AgentModel) -> any AgentModel {
        switch client {
        case var openAI as OpenAIProvider: openAI.reasoning = reasoning; return openAI
        case var anthropic as AnthropicProvider: anthropic.reasoning = reasoning; return anthropic
        case var google as GoogleProvider: google.reasoning = reasoning; return google
        default: return client
        }
    }

    /// Whether a provider can be used right now (a stored key, or the
    /// on-device model available). Coordinators that skip work for an
    /// unusable provider take one, so a test can decide without a Keychain;
    /// production passes `liveUsability`.
    typealias UsabilityCheck = @Sendable (AIProvider) -> Bool

    /// The production check: `AIProvider.isUsable`.
    static let liveUsability: UsabilityCheck = { $0.isUsable }

    /// Build the summary provider chosen in Settings. Throws `.noAPIKey` when a
    /// cloud provider has no stored key, or `.onDeviceModelUnavailable` when the
    /// on-device provider is selected but `SystemLanguageModel` can't run —
    /// both fail the same way a missing dependency fails today, so every
    /// existing call site's error handling covers this with no changes.
    static func summaryProvider(
        for provider: AIProvider,
        model: String,
        keychain: any KeychainAccessing = KeychainManager.shared
    ) throws -> LLMProvider {
        if provider.kind == .appleOnDevice {
            if let reason = OnDeviceModelAvailability.unavailableReason {
                AppLog.transcription.atError.error("ProviderFactory: on-device model unavailable (\(reason, privacy: .public))")
                throw AppError.onDeviceModelUnavailable(reason)
            }
            return FoundationModelsProvider(provider: provider)
        }

        guard LLMHTTP.isValidBaseURL(provider.baseURLString) else {
            throw AppError.invalidProviderURL
        }
        let key = keychain.value(for: provider.keychainAccount) ?? ""
        do {
            try LLMHTTP.requireAPIKey(key, provider: provider)
        } catch {
            AppLog.transcription.atError.error("ProviderFactory: missing API key for summary provider \(provider.displayName, privacy: .public)")
            throw error
        }
        let resolvedModel = model.isEmpty ? provider.defaultModel : model
        guard !resolvedModel.isEmpty else {
            throw AppError.apiError(statusCode: 0, message: NSLocalizedString("error.no_model_selected", comment: "No model selected"))
        }
        switch provider.kind {
        case .openAICompatible:
            return OpenAIProvider(provider: provider, apiKey: key, model: resolvedModel)
        case .anthropic:
            return AnthropicProvider(provider: provider, apiKey: key, model: resolvedModel)
        case .googleGemini:
            return GoogleProvider(provider: provider, apiKey: key, model: resolvedModel)
        case .elevenLabs:
            // Reachable only defensively — `configuredSummaryProviders`
            // already excludes transcription-only providers from the
            // summary-provider picker.
            throw AppError.summarizationUnsupported(provider: provider.displayName)
        case .appleOnDevice:
            preconditionFailure("handled above")
        }
    }

    /// Build the cloud transcription provider chosen in Settings. Any provider
    /// with `supportsTranscription` (OpenAI-compatible vendors via the Whisper
    /// route, or ElevenLabs via its own Scribe route) can serve this, resolved
    /// independently of the summary provider. Throws `.noAPIKey` when the
    /// chosen provider has no stored key.
    static func whisperProvider(
        for provider: AIProvider,
        model: String,
        transferPolicy: LargeTransferPolicy = .wifiOnly,
        keychain: any KeychainAccessing = KeychainManager.shared
    ) throws -> any TranscriptionProvider {
        guard LLMHTTP.isValidBaseURL(provider.baseURLString) else {
            throw AppError.invalidProviderURL
        }
        let key = keychain.value(for: provider.keychainAccount) ?? ""
        do {
            try LLMHTTP.requireAPIKey(key, provider: provider)
        } catch {
            AppLog.transcription.atError.error("ProviderFactory: missing API key for transcription provider \(provider.displayName, privacy: .public)")
            throw error
        }
        let resolvedModel = model.isEmpty ? provider.defaultTranscriptionModel : model
        AppLog.transcription.atInfo.info("ProviderFactory: using \(provider.displayName, privacy: .public) for cloud transcription, model=\(resolvedModel, privacy: .public)")
        switch provider.kind {
        case .elevenLabs:
            return ElevenLabsProvider(
                provider: provider,
                apiKey: key,
                transcriptionModel: resolvedModel,
                largeTransferPolicy: transferPolicy
            )
        case .openAICompatible:
            return OpenAIProvider(
                provider: provider,
                apiKey: key,
                transcriptionModel: resolvedModel,
                largeTransferPolicy: transferPolicy
            )
        case .anthropic, .googleGemini, .appleOnDevice:
            // Reachable only defensively — `configuredTranscriptionProviders`
            // already excludes these via `supportsTranscription`. They have no
            // speech route, so this fails instead of sending the audio to a
            // Whisper-shaped endpoint the vendor does not have.
            throw AppError.transcriptionFailed(
                NSLocalizedString("error.provider_no_transcribe", comment: "Provider has no transcription")
            )
        }
    }
}
