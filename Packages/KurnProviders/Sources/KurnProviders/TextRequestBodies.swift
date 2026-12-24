//
//  TextRequestBodies.swift
//  KurnProviders
//
//  The JSON bodies the app's text-generation clients send to each vendor
//  (Anthropic Messages, OpenAI Chat Completions, Gemini generateContent) for
//  a summary or a buffered chat/document/extraction request. Pure functions of
//  plain values, so every field a vendor receives is tested on Linux; the
//  clients in the app (`Kurn/Providers/`) add the endpoint, the credentials,
//  the transport, logging and error mapping around them.
//
//  What they take instead of the app's types: the token budget and whether a
//  complete JSON document is required (the two fields of
//  `TextGenerationOptions` that reach a body) and, for OpenAI-compatible
//  endpoints, two booleans saying what the endpoint is (official OpenAI, a
//  documented JSON mode), which the app reads from its `AIProvider`.
//

import Foundation

/// One turn of a buffered text conversation, as a vendor body needs it.
public struct TextTurn: Sendable, Equatable {
    public enum Role: String, Sendable { case system, user, assistant }

    public let role: Role
    public let content: String

    public init(role: Role, content: String) {
        self.role = role
        self.content = content
    }
}

/// Anthropic Messages API bodies.
public enum AnthropicTextRequest {
    /// Anthropic rejects a non-streaming request whose output could take more
    /// than ten minutes (a 400 at `max_tokens` above about 21,333 for a
    /// 128k-output model), so buffered calls are clamped here; streaming calls
    /// are not.
    public static let nonStreamingMaxOutputTokens = 16_384

    /// `max_tokens` for a non-streaming request, clamped to the vendor's
    /// ten-minute-operation ceiling.
    public static func nonStreamingMaxTokens(_ requested: Int) -> Int {
        min(requested, nonStreamingMaxOutputTokens)
    }

    /// A summary: the system prompt as the top-level field and one user turn.
    /// A buffered summary is clamped like any buffered call; a streamed one asks
    /// for the full budget.
    public static func summary(
        model: String,
        maxOutputTokens: Int,
        systemPrompt: String,
        userPrompt: String,
        stream: Bool
    ) -> [String: Any] {
        var body: [String: Any] = [
            "model": model,
            "max_tokens": stream ? maxOutputTokens : nonStreamingMaxTokens(maxOutputTokens),
            "system": systemPrompt,
            "messages": [["role": "user", "content": userPrompt]]
        ]
        if stream { body["stream"] = true }
        return body
    }

    /// A chat, document or extraction request. Anthropic takes the system prompt
    /// as a top-level field, so system turns are left out of the message list.
    /// Like a summary, only the buffered form is clamped.
    public static func chat(
        model: String,
        maxOutputTokens: Int,
        requiresCompleteJSON: Bool,
        systemPrompt: String,
        turns: [TextTurn],
        stream: Bool
    ) -> [String: Any] {
        var body: [String: Any] = [
            "model": model,
            "max_tokens": stream ? maxOutputTokens : nonStreamingMaxTokens(maxOutputTokens),
            "system": systemField(systemPrompt, requiresCompleteJSON: requiresCompleteJSON),
            "messages": turns
                .filter { $0.role != .system }
                .map { ["role": $0.role.rawValue, "content": $0.content] }
        ]
        if stream { body["stream"] = true }
        return body
    }

    /// Structured extraction repeats one long system prompt for every block of
    /// a meeting; marking it `cache_control: ephemeral` lets the second and
    /// later passes read it from Anthropic's prompt cache. Other calls keep the
    /// plain string they always sent.
    public static func systemField(_ systemPrompt: String, requiresCompleteJSON: Bool) -> Any {
        guard requiresCompleteJSON else { return systemPrompt }
        return [["type": "text", "text": systemPrompt, "cache_control": ["type": "ephemeral"]]]
    }
}

/// OpenAI Chat Completions bodies, shared by OpenAI and every compatible
/// endpoint (the official endpoint's Responses form is derived from them by
/// KurnCore's `OpenAIResponsesText.requestBody`).
public enum OpenAIChatRequest {
    /// One cache key per extraction prompt version: every block of every
    /// meeting shares the same long system prompt, so OpenAI can route the
    /// passes to the same prompt cache.
    public static let extractionPromptCacheKey = "kurn.knowledge.extraction.v1"

    /// A summary: a system and a user message, no response format (the reply is
    /// Markdown).
    public static func summary(
        model: String,
        maxOutputTokens: Int,
        systemPrompt: String,
        userPrompt: String,
        stream: Bool
    ) -> [String: Any] {
        var body: [String: Any] = [
            "model": model,
            "max_completion_tokens": maxOutputTokens,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": userPrompt]
            ]
        ]
        if stream { body["stream"] = true }
        return body
    }

    /// A buffered chat, document or extraction request.
    ///
    /// - Parameters:
    ///   - isOfficialOpenAI: the built-in OpenAI provider. Only it is sent low
    ///     reasoning effort for GPT-5 and later and the extraction prompt cache
    ///     key: a compatible vendor may reject a parameter it does not implement.
    ///   - supportsJSONMode: the endpoint documents `response_format`
    ///     `json_object` (OpenAI, Groq).
    public static func chat(
        model: String,
        maxOutputTokens: Int,
        requiresCompleteJSON: Bool,
        systemPrompt: String,
        turns: [TextTurn],
        isOfficialOpenAI: Bool,
        supportsJSONMode: Bool
    ) -> [String: Any] {
        var messages: [[String: String]] = [["role": "system", "content": systemPrompt]]
        messages += turns.map { ["role": $0.role.rawValue, "content": $0.content] }
        // No `response_format` for prose: chat replies are prose, like summaries.
        var body: [String: Any] = [
            "model": model,
            "max_completion_tokens": maxOutputTokens,
            "messages": messages
        ]
        // GPT-5's completion budget includes hidden reasoning tokens. For a
        // concise meeting answer, low effort prevents reasoning from consuming
        // the entire budget and leaving `message.content` empty.
        if isOfficialOpenAI, usesLowReasoningEffort(model) {
            body["reasoning_effort"] = "low"
        }
        if let format = jsonResponseFormat(requiresCompleteJSON: requiresCompleteJSON, supportsJSONMode: supportsJSONMode) {
            body["response_format"] = format
            // The Responses API rejects JSON mode unless an *input* message
            // (not the system instructions) mentions JSON.
            body["messages"] = withJSONReminder(messages)
        }
        if requiresCompleteJSON, isOfficialOpenAI {
            body["prompt_cache_key"] = extractionPromptCacheKey
        }
        return body
    }

    /// GPT-5 and later reasoning models count hidden reasoning against the
    /// completion budget; low effort keeps a chat answer or a structured
    /// extraction from spending most of its time and tokens thinking.
    public static func usesLowReasoningEffort(_ model: String) -> Bool {
        let name = model.lowercased()
        return name.hasPrefix("gpt-5") || name.hasPrefix("gpt-6")
    }

    /// JSON mode for structured extraction on the vendors that document it
    /// (OpenAI Chat Completions / Responses via `text.format`, Groq). Other
    /// compatible endpoints are left unchanged — an unknown parameter can be
    /// rejected — and rely on the reply normalisation + strict validation.
    public static func jsonResponseFormat(requiresCompleteJSON: Bool, supportsJSONMode: Bool) -> [String: Any]? {
        guard requiresCompleteJSON, supportsJSONMode else { return nil }
        return ["type": "json_object"]
    }

    /// Appends "Respond with JSON." to the last user message, or adds one.
    public static func withJSONReminder(_ messages: [[String: String]]) -> [[String: String]] {
        guard let index = messages.lastIndex(where: { $0["role"] == "user" }) else {
            return messages + [["role": "user", "content": "Respond with JSON."]]
        }
        var copy = messages
        copy[index]["content", default: ""] += "\n\nRespond with JSON."
        return copy
    }
}

/// Gemini generateContent bodies.
public enum GeminiTextRequest {
    /// A summary. Gemini has no dedicated system role here, so the system
    /// prompt is folded into the user turn. No response schema: the reply is
    /// Markdown, like every other vendor's.
    public static func summary(systemPrompt: String, userPrompt: String, maxOutputTokens: Int) -> [String: Any] {
        [
            "contents": [["role": "user", "parts": [["text": "\(systemPrompt)\n\n\(userPrompt)"]]]],
            "generationConfig": ["maxOutputTokens": maxOutputTokens]
        ]
    }

    /// A buffered chat, document or extraction request: the system prompt is
    /// folded into the first turn when it is the user's (else it is the only
    /// turn), system turns are left out and assistant turns become `model`.
    public static func chat(
        systemPrompt: String,
        turns: [TextTurn],
        maxOutputTokens: Int,
        requiresCompleteJSON: Bool
    ) -> [String: Any] {
        var contents: [[String: Any]] = []
        for (index, turn) in turns.enumerated() where turn.role != .system {
            let role = turn.role == .assistant ? "model" : "user"
            var text = turn.content
            if index == 0 && turn.role == .user {
                text = "\(systemPrompt)\n\n\(text)"
            }
            contents.append(["role": role, "parts": [["text": text]]])
        }
        if contents.isEmpty {
            contents = [["role": "user", "parts": [["text": systemPrompt]]]]
        }
        return [
            "contents": contents,
            "generationConfig": generationConfig(maxOutputTokens: maxOutputTokens, requiresCompleteJSON: requiresCompleteJSON)
        ]
    }

    /// Structured extraction asks Gemini for a JSON body (`responseMimeType`),
    /// so the reply is the object itself rather than prose around it; the
    /// strict host validation is unchanged.
    public static func generationConfig(maxOutputTokens: Int, requiresCompleteJSON: Bool) -> [String: Any] {
        var config: [String: Any] = ["maxOutputTokens": maxOutputTokens]
        if requiresCompleteJSON { config["responseMimeType"] = "application/json" }
        return config
    }
}
