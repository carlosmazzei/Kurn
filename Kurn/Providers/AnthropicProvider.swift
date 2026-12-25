//
//  AnthropicProvider.swift
//  Kurn
//
//  Anthropic implementation of summary generation via the Messages API
//  (POST /v1/messages). Anthropic has no speech endpoint, so transcription is
//  unsupported and cloud transcription always routes through OpenAI Whisper.
//

import AgentHarness
import Foundation
import KurnCore
import KurnProviders
import os

struct AnthropicProvider: LLMProvider {
    let provider: AIProvider
    /// The chat's chosen reasoning level for agent turns (`ChatReasoningPreference`); nil keeps the default.
    var reasoning: AgentReasoningLevel?


    private let apiKey: String
    private let session: URLSession
    private let modelFacts: ModelContextWindowStore
    private let model: String
    private let apiVersion = "2023-06-01"

    init(provider: AIProvider = .anthropic, apiKey: String, model: String = AIProvider.anthropic.defaultModel, session: URLSession = .shared,
         modelFacts: ModelContextWindowStore = .shared) {
        self.modelFacts = modelFacts
        self.provider = provider
        self.apiKey = apiKey
        self.model = model
        self.session = session
    }

    // MARK: - Summary (Messages API)

    /// Read per request: the provider's report may have arrived since the client was made.
    private var profile: TextModelProfile { .resolve(provider: provider, model: model, facts: modelFacts) }

    func summarize(systemPrompt: String, userPrompt: String) async throws -> SummaryResult {
        try LLMHTTP.requireAPIKey(apiKey, provider: provider)

        let request = try makeRequest(
            timeout: LLMHTTP.summaryTimeout,
            body: AnthropicTextRequest.summary(model: model, maxOutputTokens: profile.summaryOutputTokens,
                                               systemPrompt: systemPrompt, userPrompt: userPrompt, stream: false)
        )

        let (data, _) = try await LLMHTTP.sendValidated(request, session: session)

        return try LLMHTTP.summaryResult(
            from: data,
            as: MessagesResponse.self,
            emptyMessage: "empty Anthropic response",
            isTruncated: { $0.stopReason == "max_tokens" },
            extractContent: { Self.text(from: $0) }
        )
    }

    /// Streamed `summarize`: the same Messages request with `"stream": true`.
    func streamSummary(
        systemPrompt: String,
        userPrompt: String,
        onDelta: @escaping @Sendable (String) -> Void
    ) async throws -> SummaryResult {
        try LLMHTTP.requireAPIKey(apiKey, provider: provider)

        let request = try makeRequest(
            timeout: LLMHTTP.summaryTimeout,
            body: AnthropicTextRequest.summary(model: model, maxOutputTokens: profile.summaryOutputTokens,
                                               systemPrompt: systemPrompt, userPrompt: userPrompt, stream: true)
        )

        let reply = try await stream(request, onDelta: onDelta)
        return try LLMHTTP.summaryResult(
            streamedText: reply.text,
            truncated: reply.stopReason == "max_tokens",
            emptyMessage: "empty Anthropic response"
        )
    }

    // MARK: - Chat (Messages API, plain text)

    func chat(
        systemPrompt: String,
        messages: [ChatMessage],
        options: TextGenerationOptions
    ) async throws -> String {
        try LLMHTTP.requireAPIKey(apiKey, provider: provider)
        let options = options.resolved(for: profile)
        // Structured extraction streams: a buffered request is clamped below the
        // budget the extraction plans its blocks with, and the model's thinking
        // counts toward that limit, so long replies came back cut.
        let streams = options.requiresCompleteJSON

        let request = try makeRequest(
            timeout: options.timeout,
            body: AnthropicTextRequest.chat(model: model, maxOutputTokens: options.maxOutputTokens,
                                            requiresCompleteJSON: options.requiresCompleteJSON,
                                            systemPrompt: systemPrompt, turns: messages.map(\.textTurn), stream: streams)
        )
        if streams { return try await streamedText(request) }

        let (data, _) = try await LLMHTTP.sendValidated(request, session: session)
        TokenUsageRecording.record(responseBody: data)

        return try LLMHTTP.textResult(
            from: data,
            as: MessagesResponse.self,
            emptyMessage: "empty Anthropic response",
            isTruncated: { $0.stopReason == "max_tokens" },
            extractContent: { Self.text(from: $0) }
        )
    }

    /// The whole text of a streamed reply. A stream that ends without saying why
    /// was cut in transit: its text is not handed on as if it were complete.
    private func streamedText(_ request: URLRequest) async throws -> String {
        let reply = try await stream(request) { _ in }
        if let usage = reply.usage { TokenUsageRecording.sink?.add(usage) }
        guard let stopReason = reply.stopReason else {
            throw AppError.networkError(URLError(.networkConnectionLost))
        }
        guard stopReason != "max_tokens" else { throw AppError.generationTruncated }
        let text = reply.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw AppError.decodingError("empty Anthropic response") }
        return text
    }

    /// Receives one streamed reply, bounded by silence rather than by length.
    private func stream(
        _ request: URLRequest,
        onDelta: @escaping @Sendable (String) -> Void
    ) async throws -> StreamedReply {
        let reply = OSAllocatedUnfairLock(initialState: StreamedReply())
        try await LLMHTTP.streamSSE(
            request,
            session: session,
            policy: .streamingSummary,
            retriesBeforeFirstPayload: true
        ) { payload in
            guard let event = try Self.decodeEvent(from: payload) else { return }
            reply.withLock { $0.apply(event) }
            if let text = event.textDelta { onDelta(text) }
        }
        return reply.withLock { $0 }
    }

    /// One decoded SSE event. Anthropic's stream carries several event types
    /// (`message_start`, `content_block_delta`, `message_delta`,
    /// `message_stop`, `ping`, …); callers pick out the fields they need. A
    /// mid-stream `error` event is surfaced by throwing rather than
    /// returning it for the caller to notice, so it fails the answer instead
    /// of being silently dropped.
    private static func decodeEvent(from payload: String) throws -> StreamEvent? {
        guard let data = payload.data(using: .utf8),
              let event = try? JSONDecoder().decode(StreamEvent.self, from: data) else { return nil }
        if event.type == "error" {
            throw AppError.apiError(statusCode: 0, message: event.error?.message ?? "stream error")
        }
        return event
    }

    // MARK: - Helpers

    /// A Messages API request with Anthropic's auth + version headers.
    private func makeRequest(timeout: TimeInterval, body: [String: Any]) throws -> URLRequest {
        try LLMHTTP.jsonRequest(
            provider: provider,
            path: "messages",
            timeout: timeout,
            headers: ["x-api-key": apiKey, "anthropic-version": apiVersion],
            body: body
        )
    }

    /// Concatenate all text blocks (there is normally one).
    private static func text(from response: MessagesResponse) -> String {
        response.content
            .filter { $0.type == "text" }
            .compactMap { $0.text }
            .joined()
    }
}

extension AnthropicProvider: AgentModel {
    var descriptor: AgentModelDescriptor? { AgentModelDescriptor(api: "anthropic", model: model) }
    func streamTurn(
        _ request: AgentTurnRequest,
        onEvent: @escaping @Sendable (AgentModelEvent) -> Void
    ) async throws -> AgentTurnResponse {
        try await AgentModelBoundary.perform(onEvent: onEvent, classifyFailure: { LLMHTTP.agentStreamFailure($0) }, prepare: {
            try LLMHTTP.requireAPIKey(apiKey, provider: provider)
            var httpRequest = try makeRequest(timeout: LLMHTTP.chatTimeout, body: [:])
            let projection = AgentWireFormat.anthropic.requestProjection(request, model: model, reasoning: reasoning)
            if projection.adjustment.hasChanges { onEvent(.replayAdjusted(projection.adjustment)) }
            httpRequest.httpBody = Data(try projection.body.encodedString().utf8)
            return httpRequest
        }, stream: { prepared in
            try await LLMHTTP.streamAgent(prepared, session: session, format: .anthropic, identity: request.identity, onEvent: onEvent)
        })
    }
}

// MARK: - Response shapes

private struct MessagesResponse: Decodable {
    struct Block: Decodable {
        let type: String
        let text: String?
    }
    let content: [Block]
    let stopReason: String?

    enum CodingKeys: String, CodingKey {
        case content
        case stopReason = "stop_reason"
    }
}

/// One SSE event from a streaming Messages API response (`"stream": true`).
/// Only the fields streaming needs — `delta.text` for `content_block_delta`,
/// `error.message` for a mid-stream `error` event, and `usage` at both the
/// top level (`message_delta`) and nested under `message`
/// (`message_start`), Anthropic's two different places token counts arrive.
private struct StreamEvent: Decodable {
    struct Delta: Decodable {
        let type: String?
        let text: String?
        /// Present on `message_delta`: why generation stopped.
        let stopReason: String?

        enum CodingKeys: String, CodingKey {
            case type, text
            case stopReason = "stop_reason"
        }
    }
    struct ErrorInfo: Decodable {
        let message: String
    }
    struct Usage: Decodable {
        let inputTokens: Int?
        let outputTokens: Int?

        enum CodingKeys: String, CodingKey {
            case inputTokens = "input_tokens"
            case outputTokens = "output_tokens"
        }
    }
    struct Message: Decodable {
        let usage: Usage?
    }
    let type: String
    let delta: Delta?
    let error: ErrorInfo?
    let usage: Usage?
    let message: Message?

    /// A non-empty piece of the reply's text; nil for thinking and every other event.
    var textDelta: String? {
        guard type == "content_block_delta", delta?.type == "text_delta", let text = delta?.text, !text.isEmpty else { return nil }
        return text
    }
}

/// What a stream has said so far. `message_start` counts the input and
/// `message_delta` the output so far, thinking included.
private struct StreamedReply: Sendable {
    private(set) var text = ""
    private(set) var stopReason: String?
    private var inputTokens: Int?
    private var outputTokens: Int?

    var usage: TokenUsage? {
        guard let inputTokens, let outputTokens else { return nil }
        return TokenUsage(promptTokens: inputTokens, completionTokens: outputTokens)
    }

    mutating func apply(_ event: StreamEvent) {
        if let delta = event.textDelta { text += delta }
        stopReason = event.delta?.stopReason ?? stopReason
        inputTokens = event.message?.usage?.inputTokens ?? inputTokens
        outputTokens = event.usage?.outputTokens ?? outputTokens
    }
}
