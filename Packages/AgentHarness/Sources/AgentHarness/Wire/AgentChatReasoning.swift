import Foundation

/// OpenRouter's `reasoning_details`: the structured, partly signed or encrypted reasoning behind a
/// Chat Completions turn. A model that called a tool expects its own entries back, unchanged and in
/// order, with the next request (Gemini's thought signatures travel here).
enum AgentChatReasoning {
    static let metadataKey = "openAIChat"
    static let maximumEntries = 4_096

    /// Folds one streamed delta into the entries so far. Readable entries arrive in pieces that
    /// continue the previous one; an encrypted entry is always a whole one.
    static func merge(_ incoming: [JSONValue], into entries: inout [JSONValue]) throws {
        for item in incoming {
            guard case .object(let fields) = item else { continue }
            if let last = entries.last, case .object(var merged) = last, continues(item, last) {
                for (key, value) in fields where value != .null {
                    if ["text", "summary"].contains(key), let piece = value.string {
                        merged[key] = .string((merged[key]?.string ?? "") + piece)
                    } else {
                        merged[key] = value
                    }
                }
                entries[entries.count - 1] = .object(merged)
            } else {
                guard entries.count < maximumEntries else { throw AgentWireError.bufferLimit }
                entries.append(item)
            }
        }
    }

    private static func continues(_ item: JSONValue, _ last: JSONValue) -> Bool {
        item["type"] == last["type"] && item["type"].string != "reasoning.encrypted" && item["index"] == last["index"]
            && (item["id"] == last["id"] || item["id"] == .null || last["id"] == .null)
    }

    static func metadata(requestedModel: String, entries: [JSONValue]) -> JSONValue {
        .object(["requestedModel": .string(requestedModel), "reasoningDetails": .array(entries)])
    }

    /// The entries to send back with `message`, only to the model that produced them. Compared with
    /// the model that was asked for: aggregators answer with a dated or renamed identifier.
    static func replay(_ message: AgentContentMessage, format: AgentWireFormat, model: String) -> [JSONValue] {
        guard format == .openAI, message.identity?.api == "openAI",
              let stored = message.providerMetadata?[metadataKey],
              stored["requestedModel"].string == model else { return [] }
        return stored["reasoningDetails"].array
    }
}

extension AgentContentMessage {
    /// Entries name the tool call they belong to; a request copy whose call IDs were normalized
    /// has to say the same.
    func renamingReasoningCalls(_ renames: [String: String]) -> Self {
        let key = AgentChatReasoning.metadataKey
        guard !renames.isEmpty, case .object(var metadata) = providerMetadata,
              case .object(var stored) = metadata[key] else { return self }
        stored["reasoningDetails"] = .array((stored["reasoningDetails"]?.array ?? []).map { entry in
            guard case .object(var fields) = entry, let id = fields["id"]?.string, let renamed = renames[id] else { return entry }
            fields["id"] = .string(renamed)
            return .object(fields)
        })
        metadata[key] = .object(stored)
        var copy = self
        copy.providerMetadata = .object(metadata)
        return copy
    }
}
