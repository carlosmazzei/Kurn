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

    init(
        provider: AIProvider = .openAI,
        apiKey: String,
        model: String = "gpt-5.4",
        transcriptionModel: String = "whisper-1",
        session: URLSession = .shared,
        largeTransferPolicy: LargeTransferPolicy = .wifiOnly
    ) {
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

    /// `verbose_json` is a Whisper-specific response format; every other
    /// OpenAI transcription model (`gpt-4o-transcribe`, `gpt-4o-mini-transcribe`,
    /// and whatever OpenAI names the next one — `gpt-transcribe-api-ev3` was
    /// the one that surfaced this as a live API error, since it doesn't
    /// start with `gpt-4o` either) rejects it outright. Allowlisting the
    /// `whisper` family instead of denylisting `gpt-4o*` is what makes this
    /// resilient to a transcription model name we've never seen: any name
    /// OpenAI mints for a non-Whisper transcription model is denied
    /// `verbose_json` by default, rather than only the ones already known
    /// about. `static`, like `transcript(from:provider:)`, so it is
    /// reachable from tests.
    static func supportsVerboseJSON(_ model: String) -> Bool {
        model.lowercased().hasPrefix("whisper")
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
        request.setValue(
            "multipart/form-data; boundary=\(boundary)",
            forHTTPHeaderField: "Content-Type"
        )

        let supportsVerboseJSON = Self.supportsVerboseJSON(transcriptionModel)
        var fields: [(name: String, value: String)] = [
            ("model", transcriptionModel),
            ("response_format", supportsVerboseJSON ? "verbose_json" : "json")
        ]
        if let code = language.whisperCode {
            fields.append(("language", code))
        }
        if wordTimestamps && supportsVerboseJSON {
            // A repeated field name is how a multipart array is expressed.
            // `segment` has to be asked for explicitly: naming any granularity
            // replaces the default rather than adding to it, and the segment
            // objects are where the quality signals live.
            fields.append(("timestamp_granularities[]", "segment"))
            fields.append(("timestamp_granularities[]", "word"))
        }

        let body = multipartBody(
            boundary: boundary,
            fields: fields,
            file: MultipartFile(
                field: "file",
                name: fileName,
                data: audioData,
                mimeType: "audio/m4a"
            )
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

    /// Decode one `verbose_json` body into spans. `static` so it is reachable
    /// from tests with a captured response and no network.
    static func transcript(from data: Data, provider: AIProvider) throws -> RawTranscript {
        do {
            let decoded = try JSONDecoder().decode(WhisperVerboseResponse.self, from: data)
            let spans: [TranscribedSpan]
            if let segments = decoded.segments, !segments.isEmpty {
                var assignedWordIndices: Set<Int> = []
                // `verbose_json` carries the decoder's own confidence signals per
                // segment; they are the only way to tell an invented sentence
                // from a real one, since both read as fluent prose.
                //
                // Words arrive in a flat top-level array, not inside the segments,
                // so they are grouped back under the segment they fall in. Going
                // straight from the flat array to spans would be simpler and would
                // quietly bypass the filter — the words of a hallucinated segment
                // are exactly as invented as the segment.
                spans = TranscriptQualityFilter.keeping(
                    segments.map { segment in
                        TranscriptQualityFilter.ScoredSpan(
                            span: TranscribedSpan(
                                text: segment.text.trimmingCharacters(in: .whitespaces),
                                start: segment.start,
                                end: segment.end,
                                confidence: nil
                            ),
                            quality: SpanQuality(
                                averageLogProb: segment.avgLogprob,
                                noSpeechProb: segment.noSpeechProb,
                                compressionRatio: segment.compressionRatio
                            ),
                            words: words(decoded.words, within: segment, assignedIndices: &assignedWordIndices)
                        )
                    },
                    engine: "whisperAPI"
                )
            } else {
                // Fallback: one span for the whole blob.
                spans = [TranscribedSpan(text: decoded.text, start: 0, end: 0, confidence: nil)]
            }
            AppLog.transcription.atInfo.info("OpenAIProvider: transcription succeeded for \(provider.displayName, privacy: .public), spans=\(spans.count, privacy: .public)")
            return RawTranscript(spans: spans, language: decoded.language ?? "")
        } catch {
            AppLog.transcription.atError.error("OpenAIProvider: failed to decode transcription response from \(provider.displayName, privacy: .public) code=decode_failed")
            throw AppError.decodingError(error.localizedDescription)
        }
    }

    /// The words belonging to one segment, matched by midpoint so a word
    /// straddling the boundary lands on one side rather than both.
    private static func words(
        _ words: [WhisperVerboseResponse.Word]?,
        within segment: WhisperVerboseResponse.Segment,
        assignedIndices: inout Set<Int>
    ) -> [TimedWord] {
        guard let words, !words.isEmpty else { return [] }
        return words.enumerated().compactMap { index, word in
            guard !assignedIndices.contains(index), word.start.isFinite, word.end.isFinite,
                  word.end >= word.start else { return nil }
            let midpoint = word.start / 2 + word.end / 2
            guard midpoint >= segment.start, midpoint <= segment.end else { return nil }
            assignedIndices.insert(index)
            return TimedWord(text: word.word, start: word.start, end: word.end)
        }
    }

    // MARK: - Summary (Chat Completions)

    func summarize(systemPrompt: String, userPrompt: String) async throws -> SummaryResult {
        try LLMHTTP.requireAPIKey(apiKey, provider: provider)

        let request = try makeRequest(
            timeout: LLMHTTP.summaryTimeout,
            body: [
                "model": chatModel,
                "max_completion_tokens": LLMHTTP.summaryMaxOutputTokens(forModel: chatModel),
                "messages": [
                    ["role": "system", "content": systemPrompt],
                    ["role": "user", "content": userPrompt]
                ]
            ]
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
            body: [
                "model": chatModel,
                "max_completion_tokens": LLMHTTP.summaryMaxOutputTokens(forModel: chatModel),
                "messages": [
                    ["role": "system", "content": systemPrompt],
                    ["role": "user", "content": userPrompt]
                ],
                "stream": true
            ]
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
                  let chunk = try? JSONDecoder().decode(ChatStreamChunk.self, from: data),
                  let choice = chunk.choices.first else { return }
            finish.record(choice.finishReason)
            if let delta = choice.delta.content, !delta.isEmpty {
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
        let options = options.resolved(forModel: chatModel)

        var wire: [[String: String]] = [["role": "system", "content": systemPrompt]]
        wire += messages.map { ["role": $0.role.rawValue, "content": $0.content] }
        // No `response_format`: chat replies are prose, like summaries.
        var body: [String: Any] = [
            "model": chatModel,
            "max_completion_tokens": options.maxOutputTokens,
            "messages": wire
        ]
        // GPT-5's completion budget includes hidden reasoning tokens. For a
        // concise meeting answer, low effort prevents reasoning from consuming
        // the entire budget and leaving `message.content` empty. Keep this
        // OpenAI/GPT-5-specific so compatible vendors are not sent a parameter
        // they may not implement.
        if provider.id == AIProvider.openAI.id, Self.usesLowReasoningEffort(chatModel) {
            body["reasoning_effort"] = "low"
        }
        if let format = Self.jsonResponseFormat(options, providerID: provider.id) {
            body["response_format"] = format
            // The Responses API rejects JSON mode unless an *input* message
            // (not the system instructions) mentions JSON.
            body["messages"] = Self.withJSONReminder(wire)
        }
        // One cache key per extraction prompt version: every block of every
        // meeting shares the same long system prompt, so OpenAI can route the
        // passes to the same prompt cache (official endpoint only).
        if options.requiresCompleteJSON, provider.id == AIProvider.openAI.id {
            body["prompt_cache_key"] = Self.extractionPromptCacheKey
        }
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

    private func multipartBody(
        boundary: String,
        fields: [(name: String, value: String)],
        file: MultipartFile
    ) -> Data {
        var body = Data()
        let lineBreak = "\r\n"

        for field in fields {
            body.append("--\(boundary)\(lineBreak)")
            body.append("Content-Disposition: form-data; name=\"\(field.name)\"\(lineBreak)\(lineBreak)")
            body.append("\(field.value)\(lineBreak)")
        }

        body.append("--\(boundary)\(lineBreak)")
        body.append(
            "Content-Disposition: form-data; name=\"\(file.field)\"; filename=\"\(file.name)\"\(lineBreak)"
        )
        body.append("Content-Type: \(file.mimeType)\(lineBreak)\(lineBreak)")
        body.append(file.data)
        body.append(lineBreak)
        body.append("--\(boundary)--\(lineBreak)")
        return body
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
            try await LLMHTTP.streamAgent(prepared.0, session: session, format: prepared.1, identity: request.identity, onEvent: onEvent)
        })
    }
}

private struct MultipartFile {
    let field: String
    let name: String
    let data: Data
    let mimeType: String
}

/// One `data:` chunk of a streamed Chat Completions response
/// (`"stream": true`). Shared by OpenAI and OpenAI-compatible vendors, same as
/// `ChatResponse`.
private struct ChatStreamChunk: Decodable {
    struct Choice: Decodable {
        struct Delta: Decodable { let content: String? }
        let delta: Delta
        /// Set on the last content chunk; `"length"` means the output-token
        /// cap cut the generation off.
        let finishReason: String?

        enum CodingKeys: String, CodingKey {
            case delta
            case finishReason = "finish_reason"
        }
    }
    let choices: [Choice]
}

struct WhisperVerboseResponse: Decodable {
    struct Word: Decodable {
        let word: String
        let start: TimeInterval
        let end: TimeInterval
    }

    struct Segment: Decodable {
        let start: TimeInterval
        let end: TimeInterval
        let text: String
        /// Quality signals. Optional because OpenAI-compatible vendors are not
        /// obliged to return them, and a missing one must not fail the decode of
        /// an otherwise good response — `TranscriptQualityFilter` treats absence
        /// as "no evidence" rather than as a failure.
        let avgLogprob: Double?
        let noSpeechProb: Double?
        let compressionRatio: Double?

        enum CodingKeys: String, CodingKey {
            case start, end, text
            case avgLogprob = "avg_logprob"
            case noSpeechProb = "no_speech_prob"
            case compressionRatio = "compression_ratio"
        }
    }
    let text: String
    let language: String?
    let segments: [Segment]?
    /// Flat, whole-response list — the API does not nest words inside their
    /// segment. Absent unless `timestamp_granularities[]=word` was accepted.
    let words: [Word]?
}

private extension Data {
    mutating func append(_ string: String) {
        if let data = string.data(using: .utf8) { append(data) }
    }
}

extension OpenAIProvider {
    static let extractionPromptCacheKey = "kurn.knowledge.extraction.v1"

    /// Appends "Respond with JSON." to the last user message.
    static func withJSONReminder(_ wire: [[String: String]]) -> [[String: String]] {
        guard let index = wire.lastIndex(where: { $0["role"] == "user" }) else {
            return wire + [["role": "user", "content": "Respond with JSON."]]
        }
        var copy = wire
        copy[index]["content", default: ""] += "\n\nRespond with JSON."
        return copy
    }

    /// GPT-5 and later reasoning models count hidden reasoning against the
    /// completion budget; low effort keeps a chat answer or a structured
    /// extraction from spending most of its time and tokens thinking.
    static func usesLowReasoningEffort(_ model: String) -> Bool {
        let name = model.lowercased()
        return name.hasPrefix("gpt-5") || name.hasPrefix("gpt-6")
    }

    /// JSON mode for structured extraction on the vendors that document it
    /// (OpenAI Chat Completions / Responses via `text.format`, Groq). Other
    /// compatible endpoints are left unchanged — an unknown parameter can be
    /// rejected — and rely on the reply normalisation + strict validation.
    static func jsonResponseFormat(_ options: TextGenerationOptions, providerID: String) -> [String: Any]? {
        guard options.requiresCompleteJSON, [AIProvider.openAI.id, AIProvider.groq.id].contains(providerID) else { return nil }
        return ["type": "json_object"]
    }
}
