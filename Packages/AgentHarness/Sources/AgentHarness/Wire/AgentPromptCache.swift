import Foundation

extension AgentWireFormat {
    static let ephemeralCache: JSONValue = .object(["type": .string("ephemeral")])

    /// Anthropic caches the prefix up to each `cache_control` breakpoint (tools, then system, then
    /// messages). Mark the stable and dynamic system blocks (or the legacy single block), then
    /// the end of the conversation. A trailing wrap-up instruction stays outside the system breakpoints.
    static func markAnthropicCacheBreakpoints(_ body: inout [String: JSONValue]) {
        if let system = body["system"]?.string, !system.isEmpty {
            body["system"] = .array([.object(["type": .string("text"), "text": .string(system),
                                              "cache_control": ephemeralCache])])
        } else if case .array(var system)? = body["system"] {
            for index in system.indices.prefix(2) {
                guard case .object(var block) = system[index], cacheable(system[index]) else { continue }
                block["cache_control"] = ephemeralCache
                system[index] = .object(block)
            }
            body["system"] = .array(system)
        }
        guard case .array(var messages)? = body["messages"], let last = messages.indices.last,
              case .object(var message) = messages[last], case .array(var blocks)? = message["content"],
              let index = blocks.lastIndex(where: cacheable) else { return }
        guard case .object(var block) = blocks[index] else { return }
        block["cache_control"] = ephemeralCache
        blocks[index] = .object(block)
        message["content"] = .array(blocks)
        messages[last] = .object(message)
        body["messages"] = .array(messages)
    }

    /// Thinking blocks and empty text cannot carry a breakpoint.
    private static func cacheable(_ block: JSONValue) -> Bool {
        switch block["type"].string {
        case "text": return !(block["text"].string ?? "").isEmpty
        case "tool_result", "tool_use", "image", "document": return true
        default: return false
        }
    }
}
