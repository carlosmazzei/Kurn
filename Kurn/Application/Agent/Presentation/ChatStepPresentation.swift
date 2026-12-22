import AgentHarness
import Foundation

public struct ChatStepPresentation: Sendable, Equatable {
    public let key: String
    public let parameter: String?
    public let parameterKey: String?
    public let symbol: String

    public init(step: AgentRunStep, meetingTitles: [UUID: String] = [:], documentTitles: [UUID: String] = [:]) {
        switch step.kind {
        case .turn:
            key = "chat.step.turn"
            parameter = String((step.turnIndex ?? 0) + 1)
            parameterKey = nil
            symbol = "sparkles"
        case .thinking:
            key = "chat.activity.reasoning"
            parameter = nil
            parameterKey = nil
            symbol = "sparkle"
        case .narration:
            key = "chat.activity.narration"
            parameter = nil
            parameterKey = nil
            symbol = "text.bubble"
        case .compaction:
            key = "chat.step.compaction"
            parameter = nil
            parameterKey = nil
            symbol = "arrow.down.right.and.arrow.up.left"
        case .stop:
            key = "chat.step.stop.\(step.stopReason?.rawValue ?? "unknown")"
            parameter = nil
            parameterKey = nil
            symbol = "checkmark.circle"
        case .context:
            key = "chat.step.context"
            parameter = nil
            parameterKey = nil
            symbol = "gauge.with.dots.needle.50percent"
        case .diagnostic:
            key = "chat.diagnostic.\(step.diagnostic?.kind.rawValue ?? "unknown")"
            parameter = nil
            parameterKey = nil
            symbol = step.diagnostic?.kind == .limitReached ? "exclamationmark.circle" : "list.bullet.rectangle"
        case .tool:
            let name = step.toolName ?? ""
            key = Self.toolKeys[name] ?? "chat.step.tool"
            symbol = Self.toolSymbols[name] ?? "wrench.and.screwdriver"
            (parameter, parameterKey) = Self.toolParameter(name, step: step, meetingTitles: meetingTitles,
                                                           documentTitles: documentTitles)
        }
    }

    /// What a call is about as the chat can word it, and the word to use when the call does not say.
    private static func toolParameter(_ name: String, step: AgentRunStep, meetingTitles: [UUID: String],
                                      documentTitles: [UUID: String]) -> (String?, String?) {
        let arguments: [String: JSONValue]
        if case .object(let object) = step.arguments { arguments = object } else { arguments = [:] }
        switch name {
        case "list_sources":
            return (nil, nil)
        case "search", "search_knowledge":
            return (string(arguments["query"]), "chat.step.query")
        case "resolve_entity":
            return (string(arguments["name"]), "chat.step.name")
        case "read_transcript", "read_summary", "read_wiki", "read_attachment":
            let meeting = string(arguments["meetingID"]).flatMap(UUID.init(uuidString:)).flatMap { meetingTitles[$0] }
            return (meeting, "chat.step.meeting")
        case _ where documentTools.contains(name):
            let title = string(arguments["title"])
                ?? string(arguments["document_id"]).flatMap(UUID.init(uuidString:)).flatMap { documentTitles[$0] }
            return (title, "chat.step.document")
        case _ where knowledgeTools.contains(name):
            // Knowledge calls name their subject by ID, which the chat cannot word.
            return (nil, nil)
        default:
            return (name.isEmpty ? nil : name, "chat.step.tool.unknown")
        }
    }

    public func title(localize: (String) -> String) -> String {
        let title = localize(key)
        guard let parameter = parameter ?? parameterKey.map(localize) else { return title }
        return String(format: title, parameter)
    }

    public static func preview(_ text: String, limit: Int = 2_000) -> String {
        let scalars = text.unicodeScalars
        let count = max(1, limit)
        return scalars.count > count ? String(String.UnicodeScalarView(scalars.prefix(count))) + "…" : text
    }

    private static func string(_ value: JSONValue?) -> String? {
        guard case .string(let text) = value, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return text
    }

    private static let documentTools: Set<String> = ["create_document", "update_document", "append_to_document", "read_document"]
    /// The knowledge tools a run can offer (`ChatKnowledgeTools`, `ChatKnowledgeLibraryTools`).
    static let knowledgeTools = Set(ChatKnowledgeTools.names + ChatKnowledgeLibraryTools.names)
    private static let toolKeys = Dictionary(uniqueKeysWithValues: ([
        "list_sources", "search", "read_transcript", "read_summary", "read_wiki", "read_attachment",
        "create_document", "update_document", "append_to_document", "read_document"
    ] + Array(knowledgeTools)).map { ($0, "chat.step.\($0)") })
    private static let toolSymbols = [
        "search_knowledge": "magnifyingglass", "search_library": "magnifyingglass",
        "search_communities": "magnifyingglass", "resolve_entity": "magnifyingglass",
        "get_entity": "book", "get_context_pack": "book", "get_wiki_page": "book", "get_library_entity": "book",
        "get_community": "person.3", "get_graph": "point.3.connected.trianglepath.dotted",
        "trace_influence": "point.3.connected.trianglepath.dotted", "get_timeline": "clock",
        "compare_state": "arrow.left.arrow.right", "list_open_actions": "checklist", "list_contexts": "square.stack",
        "get_context": "square.stack", "get_coverage": "chart.bar", "get_evidence": "quote.bubble",
        "list_sources": "list.bullet", "search": "magnifyingglass", "read_transcript": "text.quote",
        "read_summary": "text.alignleft", "read_wiki": "book", "read_attachment": "paperclip",
        "create_document": "doc.badge.plus", "update_document": "pencil", "append_to_document": "text.append",
        "read_document": "doc.text"
    ]
}
