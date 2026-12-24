//
//  ProviderHTTPTests+StreamingExtraction.swift
//  KurnTests
//
//  Structured extraction on Anthropic is streamed, so its reply is not held to
//  the limit of a buffered request. An extension of `ProviderHTTPTests` for the
//  reason `ProviderHTTPTests+StreamingSummary.swift` gives.
//

import Foundation
import KurnCore
import Testing
@testable import Kurn

extension ProviderHTTPTests {

    private static let extraction = TextGenerationOptions(maxOutputTokens: 32_768, timeout: 600, requiresCompleteJSON: true)

    private func extract(_ events: [String], into sink: TokenUsageSink = TokenUsageSink()) async throws -> String {
        MockURLProtocol.enqueue([.success(status: 200, body: sseBody(events), headers: [:])])
        let provider = AnthropicProvider(apiKey: "ak", session: MockURLProtocol.session())
        return try await TokenUsageRecording.$sink.withValue(sink) {
            try await provider.chat(systemPrompt: "sys", messages: [ChatMessage(role: .user, content: "u")], options: Self.extraction)
        }
    }

    @Test func anthropicExtractionStreamsWithItsWholeBudgetAndReportsUsage() async throws {
        let sink = TokenUsageSink()
        let text = try await extract([
            #"{"type":"message_start","message":{"usage":{"input_tokens":70,"output_tokens":1}}}"#,
            #"{"type":"content_block_delta","delta":{"type":"thinking_delta","thinking":"hidden"}}"#,
            #"{"type":"ping"}"#,
            #"{"type":"content_block_delta","delta":{"type":"text_delta","text":"{\"a\":"}}"#,
            #"{"type":"content_block_delta","delta":{"type":"text_delta","text":"1}\n"}}"#,
            #"{"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{"output_tokens":20000}}"#,
            #"{"type":"message_stop"}"#
        ], into: sink)

        #expect(text == #"{"a":1}"#)
        #expect(sink.total == TokenUsage(promptTokens: 70, completionTokens: 20_000))
        let request = try #require(MockURLProtocol.lastRequest)
        #expect(request.timeoutInterval == HTTPPolicy.streamingSummary.idleTimeout)
        let body = try JSONSerialization.jsonObject(with: MockURLProtocol.body(of: request)) as? [String: Any]
        #expect(body?["stream"] as? Bool == true)
        #expect(body?["max_tokens"] as? Int == 32_768)
    }

    @Test func anthropicExtractionStoppedAtMaxTokensIsTruncationAndStillCounted() async {
        let sink = TokenUsageSink()
        do {
            _ = try await extract([
                #"{"type":"message_start","message":{"usage":{"input_tokens":5}}}"#,
                #"{"type":"content_block_delta","delta":{"type":"text_delta","text":"{\"a"}}"#,
                #"{"type":"message_delta","delta":{"stop_reason":"max_tokens"},"usage":{"output_tokens":32768}}"#
            ], into: sink)
            Issue.record("expected truncation")
        } catch AppError.generationTruncated {
            // expected: the service splits the pass on this case
        } catch {
            Issue.record("unexpected error: \(error)")
        }
        #expect(sink.total == TokenUsage(promptTokens: 5, completionTokens: 32_768))
    }

    @Test func anthropicExtractionThatEndsWithoutAStopReasonIsALostConnection() async {
        do {
            _ = try await extract([#"{"type":"content_block_delta","delta":{"type":"text_delta","text":"{\"a\":1}"}}"#])
            Issue.record("expected a lost connection")
        } catch AppError.networkError {
            // expected: a reply cut in transit is never taken as complete
        } catch {
            Issue.record("unexpected error: \(error)")
        }
    }

    @Test func anAnthropicExtractionReplyWithoutTextIsAnError() async {
        await #expect(throws: AppError.self) {
            _ = try await extract([#"{"type":"message_delta","delta":{"stop_reason":"end_turn"}}"#])
        }
    }
}
