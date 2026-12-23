import AgentHarness
import Foundation
import LineModel
import Testing

/// The other end of the channel: replies in order, requests kept.
private final class Channel: @unchecked Sendable {
    var replies: [String], requests: [[String: JSONValue]] = []
    init(_ replies: [String]) { self.replies = replies }

    var model: LineModel {
        LineModel(send: { if case .object(let line) = $0 { self.requests.append(line) } },
                  receive: { self.replies.isEmpty ? nil : self.replies.removeFirst() })
    }
}

struct LineModelTests {
    private let echo = AgentTool(spec: AgentToolSpec(name: "echo", description: "Echo", inputSchema: .object([
        "type": .string("object"), "properties": .object(["a": .object(["type": .string("integer")])]),
        "additionalProperties": .bool(false)
    ]))) {
        AgentToolOutput(content: try $0.encodedString(), summary: "echoed")
    }

    private func run(_ channel: Channel, limits: AgentLimits = AgentLimits()) async throws -> AgentRunOutcome? {
        var outcome: AgentRunOutcome?
        for try await event in NativeHarness(model: channel.model, limits: limits).run(
            systemPrompt: "S", history: [], prompt: "Q", tools: [echo]) {
            if case .runFinished(let finished) = event { outcome = finished }
        }
        return outcome
    }

    @Test func theHarnessRunsTheToolAndSendsOnlyWhatIsNew() async throws {
        let channel = Channel([#"{"text":"","calls":[{"id":"c1","name":"echo","input":{"a":1}}],"stop":"tool_use","input":10,"output":2}"#,
                               #"{"text":"Done","calls":[],"stop":"end_turn","input":20,"output":3}"#])
        let outcome = try await run(channel)
        #expect(outcome?.finalText == "Done" && outcome?.totalUsage.inputTokens == 30 && outcome?.stopReason == .completed)
        #expect(channel.requests[0]["system"] != nil && channel.requests[0]["user"] == .array([.string("Q")]))
        #expect(channel.requests[1]["system"] == nil && channel.requests[1]["user"] == .array([]))
        #expect(channel.requests[1]["results"]
            == .array([.object(["id": .string("c1"), "content": .string(#"{"a":1}"#), "failed": .bool(false)])]))
    }

    @Test func aClosedChannelAndAReportedErrorFailTheRun() async {
        await #expect(throws: LineModel.Failure(description: "the channel closed")) { try await run(Channel([])) }
        await #expect(throws: LineModel.Failure(description: "limit")) { try await run(Channel([#"{"error":"limit"}"#])) }
    }

    @Test func theLimitIsTheHarnesss() async throws {
        let call = #"{"text":"","calls":[{"id":"c","name":"echo","input":{}}],"stop":"tool_use"}"#
        let channel = Channel([call, #"{"text":"From what I have","calls":[],"stop":"end_turn"}"#])
        let outcome = try await run(channel, limits: AgentLimits(maxTurns: 1, maxToolCalls: 5, wrapUpOnLimit: true))
        #expect(outcome?.stopReason == .turnLimit && outcome?.finalText == "From what I have")
        guard case .string(let system)? = channel.requests.last?["system"] else { Issue.record("no wrap-up instruction"); return }
        #expect(system.hasPrefix("S") && system.contains(NativeHarness.wrapUpInstruction))
    }
}
