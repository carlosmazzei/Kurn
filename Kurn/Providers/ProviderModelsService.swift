//
//  ProviderModelsService.swift
//  Kurn
//
//  Lists usable summary models from each configured provider's own API, and
//  ElevenLabs' speech models for Read Aloud.
//

import AgentHarness
import Foundation
import KurnCore
import KurnProviders

struct ProviderModelsService: Sendable {
    private let session: URLSession
    private let requestTimeout: TimeInterval
    private let apiKey: String?
    private let contextWindows: ModelContextWindowStore
    private let keychain: any KeychainAccessing
    private let anthropicVersion = "2023-06-01"

    /// - Parameters:
    ///   - session: URLSession used for the `/models` request.
    ///   - apiKey: Optional override for the provider's API key. When `nil`,
    ///     the key is read from the Keychain as usual. This is mainly for tests
    ///     so they can avoid racing on the process-wide Keychain.
    ///   - contextWindows: where context windows the listing reports are
    ///     remembered for `ContextBudget.resolve`.
    init(
        session: URLSession = .shared,
        apiKey: String? = nil,
        contextWindows: ModelContextWindowStore = .shared,
        requestTimeout: TimeInterval = 60,
        keychain: any KeychainAccessing = KeychainManager.shared
    ) {
        self.keychain = keychain
        self.session = session
        self.apiKey = apiKey
        self.contextWindows = contextWindows
        self.requestTimeout = requestTimeout
    }

    func models(for provider: AIProvider) async throws -> [String] {
        // There is exactly one on-device model and no `/models` endpoint to ask.
        guard provider.kind != .appleOnDevice else { return [provider.defaultModel] }
        // ElevenLabs' `/v1/models` lists only text-to-speech models, never
        // the Scribe speech-to-text ones, so its known fallback list is the
        // whole answer.
        guard provider.kind != .elevenLabs else { return provider.fallbackModels }

        let apiKey = apiKey ?? keychain.value(for: provider.keychainAccount) ?? ""
        do {
            try LLMHTTP.requireAPIKey(apiKey, provider: provider)
        } catch {
            let code = (error as? AppError)?.logCode ?? "unexpected"
            AppLog.transcription.atError.error("ProviderModelsService: cannot load models for \(provider.displayName, privacy: .public) code=\(code, privacy: .public)")
            throw error
        }

        switch provider.kind {
        case .openAICompatible:
            let vendor = provider.compatibleVendor
            let fetched: [String]
            var facts: [String: ListedModelFacts] = [:]
            do {
                fetched = try await fetchModels(provider: provider, as: OpenAIModelListResponse.self) { request in
                    request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
                    if !vendor.modelListQuery.isEmpty { request.url?.append(queryItems: vendor.modelListQuery) }
                } extract: { decoded in
                    let active = decoded.data.filter { $0.active != false && vendor.isRequestable(model: $0.id) }
                    recordLimits(active.map { ($0.id, $0.limits) }, provider: provider)
                    for model in active { facts[model.id] = model.facts }
                    return active.map(\.id)
                }
                contextWindows.recordListing(facts, provider: provider)
            } catch let AppError.apiError(status, _) where status == 403 && !provider.fallbackModels.isEmpty {
                // Some vendors' /models endpoints (e.g. Groq's) sometimes reject an
                // otherwise-valid key with 403. Fall back to a known model list so
                // the user can still pick a model, rather than surfacing a
                // confusing auth error for a key that actually works.
                AppLog.transcription.atInfo.info("ProviderModelsService: \(provider.displayName, privacy: .public) /models returned 403, falling back to known model list")
                return provider.fallbackModels
            } catch {
                let code = (error as? AppError)?.logCode ?? "unexpected"
                AppLog.transcription.atError.error("ProviderModelsService: failed to load models from \(provider.displayName, privacy: .public) code=\(code, privacy: .public)")
                throw error
            }
            if fetched.isEmpty, !provider.fallbackModels.isEmpty {
                AppLog.transcription.atInfo.info("ProviderModelsService: \(provider.displayName, privacy: .public) returned no models, falling back to known model list")
                return provider.fallbackModels
            }
            AppLog.transcription.atInfo.info("ProviderModelsService: loaded \(fetched.count, privacy: .public) model(s) from \(provider.displayName, privacy: .public)")
            return fetched
        case .anthropic:
            let models = try await fetchModels(provider: provider, as: AnthropicModelListResponse.self) { request in
                request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
                request.setValue(anthropicVersion, forHTTPHeaderField: "anthropic-version")
            } extract: { decoded in
                recordLimits(decoded.data.map { ($0.id, $0.limits) }, provider: provider)
                return decoded.data.map(\.id)
            }
            AppLog.transcription.atInfo.info("ProviderModelsService: loaded \(models.count, privacy: .public) model(s) from \(provider.displayName, privacy: .public)")
            return models
        case .googleGemini:
            let models = try await fetchModels(provider: provider, as: GoogleModelListResponse.self) { request in
                request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
            } extract: { decoded in
                let generative = decoded.models
                    .filter { $0.supportedGenerationMethods.contains("generateContent") }
                    .map { ($0.requestID, $0.limits) }
                recordLimits(generative, provider: provider)
                return generative.map { $0.0 }
            }
            AppLog.transcription.atInfo.info("ProviderModelsService: loaded \(models.count, privacy: .public) model(s) from \(provider.displayName, privacy: .public)")
            return models
        case .elevenLabs:
            preconditionFailure("handled above")
        case .appleOnDevice:
            preconditionFailure("handled above")
        }
    }

    /// Models that can read text aloud for `provider`. Only ElevenLabs is
    /// asked: its `/models` is a speech catalog, narrowed here to the models
    /// marked `can_do_text_to_speech`, kept in the order ElevenLabs lists them
    /// (newest first). Every other vendor's listing is a chat catalog, so they
    /// keep `suggestedSpeechModels`. Never throws: a failed or empty listing
    /// falls back to the suggestions, since the Read Aloud picker is better
    /// off with a known list than with an error row.
    func speechModels(for provider: AIProvider) async -> [String] {
        let suggested = provider.suggestedSpeechModels
        guard provider.speechSynthesisAPI == .elevenLabs else { return suggested }
        let apiKey = apiKey ?? keychain.value(for: provider.keychainAccount) ?? ""
        do {
            try LLMHTTP.requireAPIKey(apiKey, provider: provider)
            var request = URLRequest(url: try LLMHTTP.requireEndpoint(provider: provider, path: "models"))
            request.httpMethod = "GET"
            request.setValue(apiKey, forHTTPHeaderField: "xi-api-key")
            let (data, _) = try await LLMHTTP.sendValidated(request, session: session)
            var seen = Set<String>()
            let speaking = try JSONDecoder().decode([ElevenLabsModel].self, from: data)
                .filter { $0.canDoTextToSpeech == true && !$0.modelID.isEmpty }
                .map(\.modelID)
                .filter { seen.insert($0).inserted }
            guard !speaking.isEmpty else {
                AppLog.transcription.atInfo.info("ProviderModelsService: \(provider.displayName, privacy: .public) listed no speech models, using suggestions")
                return suggested
            }
            AppLog.transcription.atInfo.info("ProviderModelsService: loaded \(speaking.count, privacy: .public) speech model(s) from \(provider.displayName, privacy: .public)")
            return speaking
        } catch {
            let code = (error as? AppError)?.logCode ?? "unexpected"
            AppLog.transcription.atError.error("ProviderModelsService: failed to load speech models from \(provider.displayName, privacy: .public) code=\(code, privacy: .public)")
            return suggested
        }
    }

    /// Shared GET-and-decode flow for a provider's `/models` listing: build the
    /// endpoint, apply provider-specific auth via `configure`, send, decode, and
    /// reduce to a unique sorted list via `extract`.
    private func fetchModels<T: ProviderModelPage>(
        provider: AIProvider,
        as type: T.Type,
        configure: (inout URLRequest) -> Void,
        extract: (T) -> [String]
    ) async throws -> [String] {
        var request = URLRequest(url: try LLMHTTP.requireEndpoint(provider: provider, path: "models"))
        request.httpMethod = "GET"
        request.timeoutInterval = requestTimeout
        configure(&request)

        var results: [String] = []
        var cursors = Set<String>()
        for _ in 0..<100 {
            try Task.checkCancellation()
            let (data, _) = try await LLMHTTP.sendValidated(request, session: session)
            let page = try JSONDecoder().decode(type, from: data)
            results += extract(page)
            guard let next = page.nextPageItem else { return uniqueSorted(results) }
            guard let value = next.value, !value.isEmpty, cursors.insert(value).inserted,
                  var url = URLComponents(url: try LLMHTTP.requireEndpoint(provider: provider, path: "models"),
                                          resolvingAgainstBaseURL: false) else {
                throw AppError.decodingError("Invalid model-list pagination.")
            }
            url.queryItems = [next]
            request.url = url.url
        }
        throw AppError.decodingError("Model-list page limit exceeded.")
    }

    private func recordLimits(_ models: [(String, AgentModelLimits)], provider: AIProvider) {
        var values: [String: AgentModelLimits] = [:]
        for (id, limits) in models { values[id] = limits }
        contextWindows.recordLimits(values, provider: provider)
    }

    private func uniqueSorted(_ values: [String]) -> [String] {
        Array(Set(values.filter { !$0.isEmpty })).sorted()
    }
}

/// One entry of ElevenLabs' `/models` array. Only the two fields the speech
/// picker needs; `canDoTextToSpeech` is optional so an entry shaped
/// differently is skipped rather than failing the whole listing.
private struct ElevenLabsModel: Decodable {
    let modelID: String
    let canDoTextToSpeech: Bool?

    enum CodingKeys: String, CodingKey {
        case modelID = "model_id"
        case canDoTextToSpeech = "can_do_text_to_speech"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        modelID = (try? container.decode(String.self, forKey: .modelID)) ?? ""
        canDoTextToSpeech = try? container.decodeIfPresent(Bool.self, forKey: .canDoTextToSpeech)
    }
}
