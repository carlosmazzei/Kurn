//
//  OpenAIProvider.swift
//  Kurn
//
//  OpenAI implementation: Whisper for transcription (multipart upload,
//  verbose_json for segment timestamps) and Responses for official OpenAI text
//  generation. Compatible vendors retain Chat Completions.
//

import AgentHarness
import Foundation
import KurnCore
import KurnProviders

struct OpenAIProvider: LLMProvider, TranscriptionProvider {
    let provider: AIProvider

    private var usesResponses: Bool {
        OpenAIResponsesText.isOfficial(providerID: provider.id, baseURL: provider.baseURLString)
    }

    private let apiKey: String
    private let session: URLSession
    private let chatModel: String
    /// Whisper model requested on the transcription route. Configurable because
    /// the model differs per vendor (OpenAI `whisper-1`, Groq `whisper-large-v3`).
    private let transcriptionModel: String
    private let largeTransferPolicy: LargeTransferPolicy
    /// The chat's chosen reasoning level for agent turns (`ChatReasoningPreference`); nil keeps the default.
    var reasoning: AgentReasoningLevel?
    private let modelFacts: ModelContextWindowStore

    init(
        provider: AIProvider = .openAI,
        apiKey: String,
        model: String = "gpt-5.4",
        transcriptionModel: String = "whisper-1",
        session: URLSession = .shared,
        largeTransferPolicy: LargeTransferPolicy = .wifiOnly,
        modelFacts: ModelContextWindowStore = .shared
    ) {
        self.modelFacts = modelFacts
        self.provider = provider
        self.apiKey = apiKey
        self.chatModel = model
        self.transcriptionModel = transcriptionModel
        self.session = session
        self.largeTransferPolicy = largeTransferPolicy
    }

    // MARK: - Transcription (Whisper)

    func transcribe(
        audioData: Data,
        fileName: String,
        language: MeetingLanguage
    ) async throws -> RawTranscript {
        try LLMHTTP.requireAPIKey(apiKey, provider: provider)

        let url = try LLMHTTP.requireEndpoint(provider: provider, path: "audio/transcriptions")
        AppLog.transcription.atInfo.info("OpenAIProvider: transcribing \(audioData.count, privacy: .public) bytes via \(provider.displayName, privacy: .public), model=\(transcriptionModel, privacy: .public)")

        guard Self.supportsVerboseJSON(transcriptionModel) else {
            // Every non-Whisper transcription model (gpt-4o-transcribe,
            // gpt-4o-mini-transcribe, and whatever OpenAI names the next one)
            // only supports the plain `json`/`text` response formats — no
            // `verbose_json`, no `timestamp_granularities[]` — so there is
            // nothing to retry without on a 400/422 the way there is for
            // whisper-1. Go straight to the one request shape these models
            // accept.
            let data = try await send(
                audioData: audioData,
                fileName: fileName,
                language: language,
                url: url,
                wordTimestamps: false
            )
            return try Self.transcript(from: data, provider: provider)
        }

        do {
            let data = try await send(
                audioData: audioData,
                fileName: fileName,
                language: language,
                url: url,
                wordTimestamps: true
            )
            return try Self.transcript(from: data, provider: provider)
        } catch let AppError.apiError(status, _) where status == 400 || status == 422 {
            // `timestamp_granularities[]` is an OpenAI extension, and an
            // OpenAI-*compatible* endpoint is under no obligation to know it.
            // Rejecting the parameter must cost word timings, not the
            // transcription — so drop it and ask once more. Only the two codes a
            // vendor uses for "I don't know that parameter" retry: a 401 is a bad
            // key and retrying it is just a second failure.
            AppLog.transcription.atNotice.notice("OpenAIProvider: \(provider.displayName, privacy: .public) rejected word timestamps (HTTP \(status, privacy: .public)); retrying without them")
            let data = try await send(
                audioData: audioData,
                fileName: fileName,
                language: language,
                url: url,
                wordTimestamps: false
            )
            return try Self.transcript(from: data, provider: provider)
        }
    }

    /// Whether `model` returns `verbose_json` (KurnProviders'
    /// `TranscriptionRequestFields.supportsVerboseJSON`): the Whisper family only.
    static func supportsVerboseJSON(_ model: String) -> Bool {
        TranscriptionRequestFields.supportsVerboseJSON(model)
    }

    private func send(
        audioData: Data,
        fileName: String,
        language: MeetingLanguage,
        url: URL,
        wordTimestamps: Bool
    ) async throws -> Data {
        let boundary = "Boundary-\(UUID().uuidString)"
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        // URLSession.shared's default (60s) is tuned for small JSON calls, not a
        // multi-MB audio upload plus Whisper's server-side processing time —
        // AudioChunker caps chunks at 10 minutes of audio, and transcribing that
        // alone can take longer than 60s under load. 300s leaves comfortable headroom.
        request.timeoutInterval = LLMHTTP.transcriptionTimeout
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue(MultipartFormBody.contentType(boundary: boundary), forHTTPHeaderField: "Content-Type")

        let body = MultipartFormBody.encode(
            boundary: boundary,
            fields: TranscriptionRequestFields.whisper(model: transcriptionModel, language: language,
                                                       wordTimestamps: wordTimestamps),
            file: MultipartFile(field: "file", name: fileName, data: audioData, mimeType: "audio/m4a")
        )

        do {
            request.httpBody = body
            largeTransferPolicy.apply(to: &request)
            return try await LLMHTTP.sendValidated(
                request,
                session: session,
                policy: .automated(totalDeadline: request.timeoutInterval),
                context: httpContext(for: request)
            ).0
        } catch {
            let code = (error as? AppError)?.logCode ?? "unexpected"
            AppLog.transcription.atError.error("OpenAIProvider: transcription request failed for \(provider.displayName, privacy: .public) code=\(code, privacy: .public)")
            throw error
        }
    }

    /// Decode one `verbose_json` body into spans (KurnProviders'
    /// `WhisperVerboseTranscript`). `static` so it is reachable from tests
    /// with a captured response and no network.
    static func transcript(from data: Data, provider: AIProvider) throws -> RawTranscript {
        do {
            let transcript = try WhisperVerboseTranscript.decode(data)
            AppLog.transcription.atInfo.info("OpenAIProvider: transcription succeeded for \(provider.displayName, privacy: .public), spans=\(transcript.spans.count, privacy: .public)")
            return transcript
        } catch {
            AppLog.transcription.atError.error("OpenAIProvider: failed to decode transcription response from \(provider.displayName, privacy: .public) code=decode_failed")
            throw AppError.decodingError(error.localizedDescription)
        }
    }

    // MARK: - Summary (Chat Completions)

    /// Read per request: the provider's report may have arrived since the client was made.
    private var profile: TextModelProfile { .resolve(provider: provider, model: chatModel, facts: modelFacts) }

    func summarize(systemPrompt: String, userPrompt: String) async throws -> SummaryResult {
        try LLMHTTP.requireAPIKey(apiKey, provider: provider)

        let request = try makeRequest(
            timeout: LLMHTTP.summaryTimeout,
            body: OpenAIChatRequest.summary(model: chatModel, maxOutputTokens: profile.summaryOutputTokens,
                                            systemPrompt: systemPrompt, userPrompt: userPrompt, stream: false)
        )

        let (data, _) = try await LLMHTTP.sendValidated(
            request,
            session: session,
            context: httpContext(for: request)
        )

        return try LLMHTTP.summaryResult(
            from: usesResponses ? try LLMHTTP.responsesTextData(data) : data,
            as: ChatResponse.self,
            emptyMessage: "empty chat response",
            isTruncated: { $0.isTruncated },
            extractContent: { $0.choices.first?.message.content }
        )
    }

    /// Streamed `summarize`: the same request with `"stream": true`.
    func streamSummary(
        systemPrompt: String,
        userPrompt: String,
        onDelta: @escaping @Sendable (String) -> Void
    ) async throws -> SummaryResult {
        try LLMHTTP.requireAPIKey(apiKey, provider: provider)

        let request = try makeRequest(
            timeout: LLMHTTP.summaryTimeout,
            body: OpenAIChatRequest.summary(model: chatModel, maxOutputTokens: profile.summaryOutputTokens,
                                            systemPrompt: systemPrompt, userPrompt: userPrompt, stream: true)
        )

        if usesResponses {
            let response = try await LLMHTTP.streamResponsesText(request, session: session,
                policy: .streamingSummary, retriesBeforeFirstPayload: true, onDelta: onDelta)
            return try LLMHTTP.summaryResult(streamedText: response.text, truncated: response.stopReason == .maxTokens,
                                            emptyMessage: "empty chat response")
        }
        let accumulator = StreamingAccumulator()
        let finish = FinishReasonRecorder()
        try await LLMHTTP.streamSSE(
            request,
            session: session,
            policy: .streamingSummary,
            retriesBeforeFirstPayload: true
        ) { payload in
            guard let data = payload.data(using: .utf8),
                  let chunk = try? JSONDecoder().decode(ChatStreamChunk.self, from: data) else { return }
            // A failure after HTTP 200 arrives in the stream; the text so far is
            // only part of a summary.
            if let failure = chunk.failure { throw failure }
            guard let choice = chunk.choices?.first else { return }
            finish.record(choice.finishReason)
            if let delta = choice.delta?.content, !delta.isEmpty {
                accumulator.append(delta)
                onDelta(delta)
            }
        }
        return try LLMHTTP.summaryResult(
            streamedText: accumulator.value,
            truncated: finish.value == "length",
            emptyMessage: "empty chat response"
        )
    }

    // MARK: - Chat (Chat Completions, plain text)

    func chat(
        systemPrompt: String,
        messages: [ChatMessage],
        options: TextGenerationOptions
    ) async throws -> String {
        try LLMHTTP.requireAPIKey(apiKey, provider: provider)
        let profile = profile
        let options = options.resolved(for: profile)

        let body = OpenAIChatRequest.chat(
            model: chatModel,
            maxOutputTokens: options.maxOutputTokens,
            requiresCompleteJSON: options.requiresCompleteJSON,
            systemPrompt: systemPrompt,
            turns: messages.map(\.textTurn),
            isOfficialOpenAI: provider.id == AIProvider.openAI.id,
            supportsJSONMode: provider.compatibleVendor.supportsJSONMode,
            reasoningEffort: profile.reasoningEffort
        )
        let request = try makeRequest(timeout: options.timeout, body: body)

        let (data, _) = try await LLMHTTP.sendValidated(
            request,
            session: session,
            context: httpContext(for: request)
        )

        let chatData = usesResponses ? try LLMHTTP.responsesTextData(data) : data
        TokenUsageRecording.record(responseBody: chatData)
        return try LLMHTTP.textResult(
            from: chatData,
            as: ChatResponse.self,
            emptyMessage: "empty chat response",
            isTruncated: { $0.isTruncated },
            extractContent: {
                let message = $0.choices.first?.message
                return message?.content ?? message?.refusal
            }
        )
    }

    // MARK: - HTTP helpers

    private func httpContext(for request: URLRequest) -> HTTPExecutionContext {
        let inferred = HTTPRequestSemantics.inferred(for: request)
        let supportsCorrelationHeader = provider.id == AIProvider.openAI.id
            && (request.url?.path.hasSuffix("/chat/completions") == true || request.url?.path.hasSuffix("/responses") == true)
        let headerName = supportsCorrelationHeader ? "X-Client-Request-Id" : nil
        return HTTPExecutionContext(
            semantics: HTTPRequestSemantics(
                replaySafety: inferred.replaySafety,
                correlationHeaderName: headerName
            )
        )
    }

    /// A text-generation request with OpenAI's bearer auth. The transcription
    /// route builds its own multipart request and uses the bounded foreground
    /// transport with the long-running operation policy.
    private func makeRequest(timeout: TimeInterval, body: [String: Any]) throws -> URLRequest {
        try LLMHTTP.jsonRequest(
            provider: provider,
            path: usesResponses ? "responses" : "chat/completions",
            timeout: timeout,
            headers: ["Authorization": "Bearer \(apiKey)"],
            body: usesResponses ? OpenAIResponsesText.requestBody(body) : body
        )
    }
}

// MARK: - Response shapes

extension OpenAIProvider: AgentModel {
    /// The reasoning effort agent requests send: low for official OpenAI GPT-5 models, none otherwise.
    /// The run's capability snapshot records the same value (`HarnessChatService`).
    static func agentReasoningEffort(provider: AIProvider, model: String) -> String? {
        provider.id == AIProvider.openAI.id && model.lowercased().hasPrefix("gpt-5") ? "low" : nil
    }

    var descriptor: AgentModelDescriptor? { AgentModelDescriptor(api: usesResponses ? "openAIResponses" : "openAI", model: chatModel) }
    func streamTurn(
        _ request: AgentTurnRequest,
        onEvent: @escaping @Sendable (AgentModelEvent) -> Void
    ) async throws -> AgentTurnResponse {
        try await AgentModelBoundary.perform(onEvent: onEvent, classifyFailure: { LLMHTTP.agentStreamFailure($0) }, prepare: {
            try LLMHTTP.requireAPIKey(apiKey, provider: provider)
            let reasoningEffort = Self.agentReasoningEffort(provider: provider, model: chatModel)
            let official = usesResponses
            let format: AgentWireFormat = official ? .openAIResponses : .openAI
            let projection = format.requestProjection(request, model: chatModel, reasoningEffort: reasoningEffort,
                                                      reasoning: reasoning)
            if projection.adjustment.hasChanges { onEvent(.replayAdjusted(projection.adjustment)) }
            var httpRequest = try LLMHTTP.jsonRequest(provider: provider, path: official ? "responses" : "chat/completions",
                timeout: LLMHTTP.chatTimeout, headers: ["Authorization": "Bearer \(apiKey)"], body: [:])
            httpRequest.httpBody = Data(try projection.body.encodedString().utf8)
            if official, request.maxOutputTokens < AgentWireFormat.responsesMinimumOutputTokens {
                onEvent(.outputBudgetAdjusted(requested: request.maxOutputTokens, sent: AgentWireFormat.responsesMinimumOutputTokens))
            }
            return (httpRequest, format)
        }, stream: { prepared in
            try await LLMHTTP.streamAgent(prepared.0, session: session, format: prepared.1, identity: request.identity,
                                          requestedModel: chatModel, onEvent: onEvent)
        })
    }
}

/// One `data:` chunk of a streamed Chat Completions response
/// (`"stream": true`). Shared by OpenAI and OpenAI-compatible vendors, same as
/// `ChatResponse`.
private struct ChatStreamChunk: Decodable {
    struct Choice: Decodable {
        struct Delta: Decodable { let content: String? }
        let delta: Delta?
        /// Set on the last content chunk; `"length"` means the output-token
        /// cap cut the generation off.
        let finishReason: String?

        enum CodingKeys: String, CodingKey {
            case delta
            case finishReason = "finish_reason"
        }
    }

    /// The `error` object OpenRouter and other aggregators send mid-stream,
    /// beside a choice whose `finish_reason` is `"error"`.
    struct StreamError: Decodable {
        let code: Int?
        let message: String?

        enum CodingKeys: String, CodingKey { case code, message }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            // Some vendors send a string code; it must not hide the error.
            code = try? container.decode(Int.self, forKey: .code)
            message = try? container.decode(String.self, forKey: .message)
        }
    }

    let choices: [Choice]?
    let error: StreamError?

    var failure: AppError? {
        guard error != nil || choices?.first?.finishReason == "error" else { return nil }
        return AppError.apiError(statusCode: error?.code ?? 502, message: error?.message ?? "Stream error")
    }
}
