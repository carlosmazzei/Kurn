import Testing
@testable import AgentHarness

struct AgentReasoningFragmentTests {
    private func run(_ format: AgentWireFormat, _ payloads: [String]) throws -> (AgentContentMessage, [String]) {
        let accumulator = AgentWireAccumulator(format: format)
        var trace = AgentRunTrace()
        for payload in payloads {
            for case .content(let content) in try accumulator.consume(payload) { trace.apply(.modelContent(content)) }
        }
        let message = try #require(try accumulator.response().message)
        trace.apply(.modelContent(.messageFinished(message)))
        return (message, trace.steps.filter { $0.kind == .thinking }.map { $0.text ?? "" })
    }

    /// OpenRouter sends `content: ""` beside each reasoning delta.
    @Test func emptyContentBesideReasoningKeepsOneReasoningBlock() throws {
        let (message, thinking) = try run(.openAI, [
            #"{"choices":[{"delta":{"content":"","reasoning":"Let "}}]}"#,
            #"{"choices":[{"delta":{"content":"","reasoning":"me "}}]}"#,
            #"{"choices":[{"delta":{"content":"","reasoning":"check."}}]}"#,
            #"{"choices":[{"delta":{"content":"Answer"},"finish_reason":"stop"}]}"#
        ])
        #expect(thinking == ["Let me check."])
        #expect(message.blocks.count == 2 && message.text == "Answer")
    }

    @Test func emptyReasoningBesideContentKeepsOneTextBlock() throws {
        let (message, thinking) = try run(.openAI, [
            #"{"choices":[{"delta":{"reasoning_content":"","content":"The "}}]}"#,
            #"{"choices":[{"delta":{"reasoning":"","content":"answer"},"finish_reason":"stop"}]}"#
        ])
        #expect(thinking.isEmpty && message.blocks.count == 1 && message.text == "The answer")
    }

    @Test func responsesSummaryPartsStaySeparateParagraphs() throws {
        let item = #"{"type":"reasoning","id":"rs_1","summary":[{"type":"summary_text","text":"One."},{"type":"summary_text","text":"Two."}]}"#
        let answer = #"{"type":"message","id":"m_1","content":[{"type":"output_text","text":"Answer"}]}"#
        let (_, thinking) = try run(.openAIResponses, [
            #"{"type":"response.reasoning_summary_text.delta","output_index":0,"item_id":"rs_1","summary_index":0,"delta":"One."}"#,
            #"{"type":"response.reasoning_summary_text.delta","output_index":0,"item_id":"rs_1","summary_index":1,"delta":"Two."}"#,
            #"{"type":"response.completed","response":{"output":["# + item + "," + answer + "]}}"
        ])
        #expect(thinking == ["One.\n\nTwo."])
    }

    @Test func chatReplayDropsUnreplayableReasoningWithoutAMarker() throws {
        let (message, _) = try run(.openAI, [
            #"{"choices":[{"delta":{"reasoning_content":"private"}}]}"#,
            #"{"choices":[{"delta":{"content":"Answer"},"finish_reason":"stop"}]}"#
        ])
        let request = AgentTurnRequest(systemPrompt: "", messages: [.content(message)], tools: [], maxOutputTokens: 16)
        let projection = AgentWireFormat.openAI.requestProjection(request, model: "model")
        let body = try projection.body.encodedString()
        #expect(body.contains("Answer") && !body.contains("private") && !body.contains("Thinking omitted"))
        #expect(projection.adjustment.omittedThinkingBlocks == 1)
    }
}
