import AgentHarness
import Foundation

/// An `AgentModel` whose vendor is on the other end of a line channel: each request goes out as one JSON object and its
/// reply comes back as one. `NativeHarness` keeps every decision (limits, tool execution, confirmation, wrap-up) and the
/// other side only generates, so any generator that speaks these lines can stand behind it.
///
///     request  {"results": [{id, content, failed}], "user": [text]}, with "tools" on the first line and "system" whenever
///              it changed (the harness's wrap-up instruction arrives as the end of the system prompt)
///     reply    {"text", "calls": [{id, name, input}], "stop", "input", "output", "cacheRead", "cacheWrite"}  or  {"error"}
///
/// Only what a request adds is sent: the conversation is kept on the other side. A request that rewrites it (a
/// compaction) cannot be expressed and fails.
public final class LineModel: AgentModel, @unchecked Sendable {
    public struct Failure: Error, Equatable, CustomStringConvertible {
        public let description: String
        public init(description: String) { self.description = description }
    }

    private struct Reply: Decodable {
        struct Call: Decodable { let id: String, name: String, input: JSONValue }
        let text: String?, calls: [Call]?, stop: String?, error: String?
        let input: Int?, output: Int?, cacheRead: Int?, cacheWrite: Int?
    }

    private let send: @Sendable (JSONValue) throws -> Void
    private let receive: @Sendable () -> String?
    /// A harness asks for one turn at a time, so nothing else touches this.
    private var sent: [AgentMessage] = []
    private var system: String?

    public init(send: @escaping @Sendable (JSONValue) throws -> Void, receive: @escaping @Sendable () -> String?) {
        self.send = send
        self.receive = receive
    }

    public func streamTurn(_ request: AgentTurnRequest,
                           onEvent: @escaping @Sendable (AgentModelEvent) -> Void) async throws -> AgentTurnResponse {
        try send(line(for: request))
        sent = request.messages
        system = request.systemPrompt
        guard let raw = receive() else { throw Failure(description: "the channel closed") }
        let reply = try JSONDecoder().decode(Reply.self, from: Data(raw.utf8))
        if let error = reply.error { throw Failure(description: error) }
        let calls = try request.allowsToolCalls ? (reply.calls ?? []).map {
            AgentToolCall(id: $0.id, name: $0.name, arguments: $0.input, rawArguments: try $0.input.encodedString())
        } : []
        let text = reply.text ?? ""
        onEvent(.textDelta(text))
        return AgentTurnResponse(
            text: text, toolCalls: calls,
            usage: AgentUsage(inputTokens: reply.input ?? 0, outputTokens: reply.output ?? 0,
                              cacheReadTokens: reply.cacheRead, cacheWriteTokens: reply.cacheWrite),
            stopReason: reply.stop == "max_tokens" ? .maxTokens : calls.isEmpty ? .endTurn : .toolUse)
    }

    private func line(for request: AgentTurnRequest) throws -> JSONValue {
        guard Array(request.messages.prefix(sent.count)) == sent else {
            throw Failure(description: "the context was rewritten (a compaction), which this channel cannot express")
        }
        var results: [JSONValue] = [], user: [JSONValue] = []
        for message in request.messages.dropFirst(sent.count) {
            switch message.legacyProjection {
            case .toolResult(let id, _, let content, let failed):
                results.append(.object(["id": .string(id), "content": .string(content), "failed": .bool(failed)]))
            case .user(let text): user.append(.string(text))
            default: break // the model's own messages, which the other side has
            }
        }
        var line: [String: JSONValue] = ["results": .array(results), "user": .array(user)]
        if request.systemPrompt != system { line["system"] = .string(request.systemPrompt) }
        if sent.isEmpty {
            line["tools"] = .array(request.tools.map {
                .object(["name": .string($0.name), "description": .string($0.description), "inputSchema": $0.inputSchema])
            })
        }
        return .object(line)
    }
}
