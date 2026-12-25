import Foundation
import Testing
@testable import KurnProviders

struct TextRequestBodiesTests {
    private let turns = [
        TextTurn(role: .system, content: "ignored"),
        TextTurn(role: .user, content: "question"),
        TextTurn(role: .assistant, content: "answer"),
        TextTurn(role: .user, content: "follow-up")
    ]

    // MARK: Anthropic

    @Test func anthropicSummaryClampsOnlyTheBufferedRequest() {
        let buffered = AnthropicTextRequest.summary(model: "claude", maxOutputTokens: 64_000,
                                                    systemPrompt: "s", userPrompt: "u", stream: false)
        #expect(buffered["max_tokens"] as? Int == AnthropicTextRequest.nonStreamingMaxOutputTokens)
        #expect(buffered["stream"] == nil)
        #expect(buffered["system"] as? String == "s")
        #expect(buffered["messages"] as? [[String: String]] == [["role": "user", "content": "u"]])

        let streamed = AnthropicTextRequest.summary(model: "claude", maxOutputTokens: 64_000,
                                                    systemPrompt: "s", userPrompt: "u", stream: true)
        #expect(streamed["max_tokens"] as? Int == 64_000)
        #expect(streamed["stream"] as? Bool == true)
        #expect(AnthropicTextRequest.nonStreamingMaxTokens(1_000) == 1_000)
    }

    @Test func anthropicChatLeavesSystemTurnsToTheTopLevelField() {
        let body = AnthropicTextRequest.chat(model: "claude", maxOutputTokens: 40_000, requiresCompleteJSON: false,
                                             systemPrompt: "system", turns: turns, stream: false)
        #expect(body["model"] as? String == "claude")
        #expect(body["max_tokens"] as? Int == AnthropicTextRequest.nonStreamingMaxOutputTokens)
        #expect(body["stream"] == nil)
        #expect(body["system"] as? String == "system")
        let roles = (body["messages"] as? [[String: String]] ?? []).map { $0["role"] ?? "" }
        #expect(roles == ["user", "assistant", "user"])
    }

    @Test func aStreamedAnthropicChatKeepsItsWholeBudget() {
        let body = AnthropicTextRequest.chat(model: "claude", maxOutputTokens: 32_768, requiresCompleteJSON: true,
                                             systemPrompt: "system", turns: turns, stream: true)
        #expect(body["max_tokens"] as? Int == 32_768)
        #expect(body["stream"] as? Bool == true)
        #expect((body["system"] as? [[String: Any]])?.first?["text"] as? String == "system")
    }

    @Test func anthropicCachesTheExtractionSystemPromptOnly() {
        let cached = AnthropicTextRequest.systemField("system", requiresCompleteJSON: true) as? [[String: Any]]
        #expect(cached?.first?["cache_control"] as? [String: String] == ["type": "ephemeral"])
        #expect(cached?.first?["text"] as? String == "system")
        #expect(AnthropicTextRequest.systemField("system", requiresCompleteJSON: false) as? String == "system")
    }

    // MARK: OpenAI

    @Test func openAISummaryIsASystemAndAUserMessage() {
        let body = OpenAIChatRequest.summary(model: "gpt", maxOutputTokens: 8_192, systemPrompt: "s", userPrompt: "u", stream: false)
        #expect(body["max_completion_tokens"] as? Int == 8_192)
        #expect(body["messages"] as? [[String: String]] == [["role": "system", "content": "s"], ["role": "user", "content": "u"]])
        #expect(body["stream"] == nil)
        let streamed = OpenAIChatRequest.summary(model: "gpt", maxOutputTokens: 8_192, systemPrompt: "s", userPrompt: "u", stream: true)
        #expect(streamed["stream"] as? Bool == true)
    }

    @Test func openAIChatForProseSendsNoJSONModeOrCacheKey() {
        let body = OpenAIChatRequest.chat(model: "gpt-4o", maxOutputTokens: 4_096, requiresCompleteJSON: false,
                                          systemPrompt: "s", turns: turns, isOfficialOpenAI: true, supportsJSONMode: true, reasoningEffort: nil)
        let messages = body["messages"] as? [[String: String]]
        #expect(messages?.first == ["role": "system", "content": "s"])
        #expect(messages?.count == 5)
        #expect(body["response_format"] == nil)
        #expect(body["prompt_cache_key"] == nil)
        #expect(body["reasoning_effort"] == nil)
    }

    @Test func officialOpenAIExtractionGetsJSONModeLowEffortAndTheCacheKey() {
        let body = OpenAIChatRequest.chat(model: "gpt-5.4", maxOutputTokens: 32_768, requiresCompleteJSON: true,
                                          systemPrompt: "s", turns: [TextTurn(role: .user, content: "segments")],
                                          isOfficialOpenAI: true, supportsJSONMode: true, reasoningEffort: "low")
        #expect((body["response_format"] as? [String: String]) == ["type": "json_object"])
        #expect(body["reasoning_effort"] as? String == "low")
        #expect(body["prompt_cache_key"] as? String == OpenAIChatRequest.extractionPromptCacheKey)
        #expect((body["messages"] as? [[String: String]])?.last?["content"]?.hasSuffix("Respond with JSON.") == true)
    }

    @Test func compatibleEndpointsGetOnlyWhatTheyDocument() {
        let groq = OpenAIChatRequest.chat(model: "gpt-5-oss", maxOutputTokens: 8_192, requiresCompleteJSON: true,
                                          systemPrompt: "s", turns: turns, isOfficialOpenAI: false, supportsJSONMode: true, reasoningEffort: nil)
        #expect(groq["response_format"] != nil)
        #expect(groq["reasoning_effort"] == nil)
        #expect(groq["prompt_cache_key"] == nil)
        let custom = OpenAIChatRequest.chat(model: "gpt-5", maxOutputTokens: 8_192, requiresCompleteJSON: true,
                                            systemPrompt: "s", turns: turns, isOfficialOpenAI: false, supportsJSONMode: false, reasoningEffort: nil)
        #expect(custom["response_format"] == nil)
        #expect((custom["messages"] as? [[String: String]])?.last?["content"] == "follow-up")
    }

    @Test func jsonModeIsOnlyForStructuredExtractionOnEndpointsThatDocumentIt() {
        #expect(OpenAIChatRequest.jsonResponseFormat(requiresCompleteJSON: true, supportsJSONMode: true)?["type"] as? String == "json_object")
        #expect(OpenAIChatRequest.jsonResponseFormat(requiresCompleteJSON: false, supportsJSONMode: true) == nil)
        #expect(OpenAIChatRequest.jsonResponseFormat(requiresCompleteJSON: true, supportsJSONMode: false) == nil)
    }

    @Test func reasoningModelsGetLowEffort() {
        #expect(OpenAIChatRequest.usesLowReasoningEffort("gpt-6.1-terra"))
        #expect(OpenAIChatRequest.usesLowReasoningEffort("GPT-5.4"))
        #expect(!OpenAIChatRequest.usesLowReasoningEffort("gpt-4o-mini"))
    }

    @Test func jsonModeMentionsJSONInTheInputMessage() {
        let wire = [["role": "system", "content": "s"], ["role": "user", "content": "segments"]]
        let reminded = OpenAIChatRequest.withJSONReminder(wire)
        #expect(reminded[0]["content"] == "s")
        #expect(reminded[1]["content"]?.contains("JSON") == true)
        #expect(OpenAIChatRequest.withJSONReminder([["role": "system", "content": "s"]]).last?["role"] == "user")
    }

    // MARK: Gemini

    @Test func geminiSummaryFoldsTheSystemPromptIntoTheUserTurn() {
        let body = GeminiTextRequest.summary(systemPrompt: "s", userPrompt: "u", maxOutputTokens: 8_192)
        let contents = body["contents"] as? [[String: Any]]
        let parts = contents?.first?["parts"] as? [[String: String]]
        #expect(parts == [["text": "s\n\nu"]])
        #expect((body["generationConfig"] as? [String: Int]) == ["maxOutputTokens": 8_192])
    }

    @Test func geminiChatMapsRolesAndFoldsTheSystemPromptIntoTheFirstUserTurn() {
        let turns = [TextTurn(role: .user, content: "q"), TextTurn(role: .system, content: "x"),
                     TextTurn(role: .assistant, content: "a")]
        let body = GeminiTextRequest.chat(systemPrompt: "s", turns: turns, maxOutputTokens: 4_096, requiresCompleteJSON: false)
        let contents = body["contents"] as? [[String: Any]] ?? []
        let roles = contents.map { $0["role"] as? String ?? "" }
        #expect(roles == ["user", "model"])
        #expect((contents.first?["parts"] as? [[String: String]]) == [["text": "s\n\nq"]])
        #expect((body["generationConfig"] as? [String: Any])?["responseMimeType"] == nil)
    }

    @Test func geminiChatWithNoTurnsSendsTheSystemPromptAlone() {
        let body = GeminiTextRequest.chat(systemPrompt: "s", turns: [], maxOutputTokens: 4_096, requiresCompleteJSON: true)
        let contents = body["contents"] as? [[String: Any]]
        #expect((contents?.first?["parts"] as? [[String: String]]) == [["text": "s"]])
        #expect((body["generationConfig"] as? [String: Any])?["responseMimeType"] as? String == "application/json")
    }

    @Test func geminiSetsTheJSONMimeTypeOnlyForStructuredExtraction() {
        #expect(GeminiTextRequest.generationConfig(maxOutputTokens: 8_192, requiresCompleteJSON: true)["responseMimeType"] as? String == "application/json")
        #expect(GeminiTextRequest.generationConfig(maxOutputTokens: 8_192, requiresCompleteJSON: false)["responseMimeType"] == nil)
        #expect(GeminiTextRequest.generationConfig(maxOutputTokens: 8_192, requiresCompleteJSON: false)["maxOutputTokens"] as? Int == 8_192)
    }
}
