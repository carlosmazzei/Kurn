import Foundation
import Testing
@testable import AgentHarness

@Suite struct AgentChatReasoningTests {
    private let model = "google/gemini-4-hydrogen"

    private func response(callID: String = "tool_search_1") throws -> AgentContentMessage {
        let accumulator = AgentWireAccumulator(format: .openAI, requestedModel: model)
        _ = try accumulator.consume(#"{"model":"google/gemini-4-hydrogen-20261112","choices":[{"index":0,"delta":{"reasoning_details":[{"type":"reasoning.text","index":0,"text":"Loo"}]}}]}"#)
        _ = try accumulator.consume(#"{"choices":[{"index":0,"delta":{"reasoning_details":[{"type":"reasoning.text","index":0,"text":"k","signature":"s1"}]}}]}"#)
        _ = try accumulator.consume(#"{"choices":[{"index":0,"delta":{"reasoning_details":[{"type":"reasoning.encrypted","index":1,"id":"\#(callID)","data":"opaque"}],"tool_calls":[{"index":0,"id":"\#(callID)","function":{"name":"search","arguments":"{}"}}]},"finish_reason":"tool_calls"}]}"#)
        return try #require(try accumulator.response().message)
    }

    private func sent(_ message: AgentContentMessage, model: String) -> JSONValue {
        let request = AgentTurnRequest(systemPrompt: "s", messages: [.content(message)], tools: [], maxOutputTokens: 100)
        return AgentWireFormat.openAI.requestBody(request, model: model)["messages"].array[1]
    }

    @Test func reasoningGoesBackMergedAndInOrderToTheModelThatProducedIt() throws {
        let assistant = sent(try response(), model: model)
        let details = assistant["reasoning_details"].array
        #expect(details.count == 2)
        #expect(details.first?["text"].string == "Look")
        #expect(details.first?["signature"].string == "s1")
        #expect(details.last?["data"].string == "opaque")
        #expect(assistant["content"].array.isEmpty)
    }

    @Test func anotherModelNeverGetsIt() throws {
        #expect(sent(try response(), model: "openai/gpt-6.1-terra")["reasoning_details"] == .null)
    }

    @Test func aRenamedCallIsRenamedInItsReasoningToo() throws {
        let assistant = sent(try response(callID: "call.with.dots"), model: model)
        let callID = try #require(assistant["tool_calls"].array.first?["id"].string)
        #expect(callID != "call.with.dots")
        #expect(assistant["reasoning_details"].array.last?["id"].string == callID)
    }
}
