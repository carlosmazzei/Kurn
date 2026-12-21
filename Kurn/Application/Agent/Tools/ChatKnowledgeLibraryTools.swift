import AgentHarness
import Foundation
import KurnCore
import KurnKnowledge

/// What a chat run reads of a whole library's knowledge (K8.4, CLAUDE.md "Knowledge source set (K8.1)"): the stored
/// entity pages of K8.3, which the Whole-library reader shows, never a snapshot of every claim. The closures are the
/// reader's own `KnowledgeLibraryCoordinator` calls, so each one authorizes the meeting set under the live Knowledge
/// controls before it reads a row.
struct ChatKnowledgeLibrary: Sendable {
    /// The stored entities of `meetings`, `limit` from `offset`, how many match in all.
    let entities: @Sendable (Set<UUID>, _ offset: Int, _ limit: Int, _ query: String?, KnowledgePageRows.LibraryOrder) async throws
        -> (entities: [KnowledgePageRows.LibraryEntity], total: Int)
    /// One entity's current page, nil when none is stored for it.
    let page: @Sendable (Set<UUID>, UUID) async throws -> KnowledgeWikiPage?

    init(entities: @escaping @Sendable (Set<UUID>, Int, Int, String?, KnowledgePageRows.LibraryOrder) async throws
            -> (entities: [KnowledgePageRows.LibraryEntity], total: Int),
         page: @escaping @Sendable (Set<UUID>, UUID) async throws -> KnowledgeWikiPage?) {
        self.entities = entities
        self.page = page
    }

    @MainActor
    init(coordinator: KnowledgeLibraryCoordinator) {
        entities = { meetings, offset, limit, query, order in
            try await coordinator.entities(meetingIDs: meetings, offset: offset, limit: limit, query: query, order: order)
        }
        page = { meetings, entity in try await coordinator.page(entityID: entity, meetingIDs: meetings) }
    }
}

extension ChatKnowledgeGate {
    /// The newest `limit` of `ids` by meeting date (the reader's own choice for a whole-library scope), ties by ID.
    static func newest(_ ids: Set<UUID>, in sources: [ChatSource], limit: Int = KnowledgeSourceSet.libraryMaximumMeetings) -> Set<UUID> {
        let dated = sources.filter { ids.contains($0.id) }
            .sorted { $0.date == $1.date ? $0.id.uuidString < $1.id.uuidString : $0.date > $1.date }
        return Set(dated.prefix(limit).map(\.id))
    }

    /// The meetings a run may read the library's stored pages from: more than `meetingLimit` of them, up to
    /// `libraryMaximumMeetings`, under the same `answerSynthesis` decision, consent and live controls as the scoped
    /// tools. nil when the source offers no library reads or the decision refuses.
    @MainActor
    static func libraryMeetings(_ ids: Set<UUID>, source: ChatKnowledgeSource, provider: AIProvider) -> Set<UUID>? {
        guard source.library != nil, ids.count > meetingLimit else { return nil }
        return meetings(ids, source: source, provider: provider, limit: KnowledgeSourceSet.libraryMaximumMeetings)
    }
}

/// Read-only tools over a library's stored entity pages (K8.4): `search_library` lists the entities of the library, the
/// busiest first or those a query names, and `get_library_entity` reads one entity's page. They answer in the knowledge
/// tools' compact text and re-authorize on every call. A page shows each claim with its first cited passage (meeting,
/// time and quote); relationships, timeline, comparison and `get_evidence` need a scoped read of at most
/// `ChatKnowledgeGate.meetingLimit` meetings.
enum ChatKnowledgeLibraryTools {
    static let names = ["search_library", "get_library_entity"]
    static let pageLimit = 20

    static func make(source: ChatKnowledgeSource, meetings: Set<UUID>, provider: AIProvider) -> [AgentTool] {
        names.map { name in
            AgentTool(spec: spec(name), scheduling: .parallelRead) { arguments in
                do {
                    return try await execute(name, arguments: arguments, source: source, meetings: meetings, provider: provider)
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    try Task.checkCancellation()
                    let message = (error as? ChatKnowledgeTools.Invalid)?.errorDescription ?? "The library knowledge is unavailable."
                    return AgentToolOutput(content: "Knowledge tool error: \(message)",
                                           summary: "Library knowledge unavailable or invalid arguments", isError: true)
                }
            }
        }
    }

    private static func authorize(_ meetings: Set<UUID>, source: ChatKnowledgeSource, provider: AIProvider) async throws -> ChatKnowledgeLibrary {
        guard let library = source.library,
              await ChatKnowledgeGate.meetings(meetings, source: source, provider: provider,
                                               limit: KnowledgeSourceSet.libraryMaximumMeetings) == meetings else {
            throw ChatKnowledgeTools.Invalid("Knowledge is not authorized for these sources.")
        }
        return library
    }

    private static func execute(_ name: String, arguments: JSONValue, source: ChatKnowledgeSource, meetings: Set<UUID>,
                                provider: AIProvider) async throws -> AgentToolOutput {
        guard case .object(let values) = arguments else { throw ChatKnowledgeTools.Invalid("Expected an object.") }
        let permitted: Set<String> = name == "search_library" ? ["query", "offset", "limit"] : ["entityID", "offset", "limit"]
        guard Set(values.keys).isSubset(of: permitted) else {
            throw ChatKnowledgeTools.Invalid(ChatSourceToolText.unknownArguments(values, allowed: permitted))
        }
        let offset = try ChatKnowledgeTools.Parameters.integer(values["offset"], fallback: 0, range: 0...100_000)
        let limit = try ChatKnowledgeTools.Parameters.integer(values["limit"], fallback: 10, range: 1...pageLimit)
        let library = try await authorize(meetings, source: source, provider: provider)
        if name == "search_library" {
            var query: String?
            if values["query"] != nil {
                guard case .string(let text) = values["query"], text.count <= KnowledgeSearchIndex.queryLimit else {
                    throw ChatKnowledgeTools.Invalid("Invalid query.")
                }
                query = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text
            }
            let result = try await library.entities(meetings, offset, limit, query, query == nil ? .claims : .name)
            try Task.checkCancellation()
            // Authorized again after the read: consent withdrawn while it ran sends nothing.
            _ = try await authorize(meetings, source: source, provider: provider)
            return entityList(result.entities, total: result.total, offset: offset, meetings: meetings.count, query: query)
        }
        let id = try ChatKnowledgeTools.Parameters.uuid(values["entityID"], key: "entityID")
        guard let page = try await library.page(meetings, id) else {
            throw ChatKnowledgeTools.Invalid("Unknown entityID, or no page is stored for it yet (Settings, Knowledge, Whole library).")
        }
        try Task.checkCancellation()
        _ = try await authorize(meetings, source: source, provider: provider)
        return ChatKnowledgeToolText.output(
            header: ChatKnowledgeToolText.entityHeader(page) + omittedNote(page), lines: page.sections.flatMap(\.entries).map { ChatKnowledgeToolText.claim($0) },
            offset: offset, limit: limit, scope: (revision: 0, meetings: meetings.count), footer: footer(meetings.count))
    }

    /// A stored page keeps its first claims only (K8.3); the model is told how many it does not see.
    private static func omittedNote(_ page: KnowledgeWikiPage) -> String {
        guard let omitted = page.omittedClaims, omitted > 0 else { return "" }
        return "\nnot shown: \(omitted) more claims are not stored on this page; narrow the sources to at most "
            + "\(ChatKnowledgeGate.meetingLimit) meetings to read all of them"
    }

    private static func footer(_ meetings: Int) -> String { "library: \(meetings) meetings, from stored entity pages" }

    private static func entityList(_ entities: [KnowledgePageRows.LibraryEntity], total: Int, offset: Int, meetings: Int,
                                   query: String?) -> AgentToolOutput {
        let header = query == nil ? "library entities (busiest first; entity | name | kind | claims):"
            : "library entities matching the query, by name (entity | name | kind | claims):"
        let lines = entities.map {
            "- \($0.id.uuidString) | \(ChatSourceToolText.field($0.name, limit: 120)) | \($0.kind.rawValue) | \($0.claimCount)"
        }
        let content = ([header] + lines + [ChatSourceToolText.pageLine(offset: offset, count: entities.count, total: total), footer(meetings)])
            .joined(separator: "\n")
        return AgentToolOutput(content: content, summary: "Read \(entities.count) library entities", metrics: [
            .returnedItems: entities.count, .deferredItems: max(0, total - offset - entities.count),
            .hasMore: offset + entities.count < total ? 1 : 0,
        ])
    }

    private static func spec(_ name: String) -> AgentToolSpec {
        var properties: [String: JSONValue] = [
            "offset": .object(["type": .string("integer"), "minimum": .number(0)]),
            "limit": .object(["type": .string("integer"), "minimum": .number(1), "maximum": .number(Double(pageLimit))]),
        ]
        var required: [JSONValue] = []
        let description: String
        if name == "search_library" {
            properties["query"] = .object(["type": .string("string"), "maxLength": .number(Double(KnowledgeSearchIndex.queryLimit)),
                                           "description": .string("Words of an entity's name or alias, in any order; each is a prefix. "
                                               + "Omit it to list the busiest entities.")])
            description = "List the entities of the selected library's compiled knowledge: the busiest first, "
                + "or those whose name or alias a query names."
        } else {
            properties["entityID"] = .object(["type": .string("string"), "format": .string("uuid")])
            required = [.string("entityID")]
            description = "Read one library entity's page: its attributed claims with modality, polarity, stated dates, "
                + "the meeting and the first cited passage."
        }
        return AgentToolSpec(name: name, description: description + """
             Results are plain text and end with a "page:" line (pass its next offset to continue). Claims are what was said, \
            by whom and how (reported, proposed, negated); never present a proposed or negated claim as a fact. \
            Cite the meeting and [m:ss] of the passage.
            """,
            inputSchema: .object(["type": .string("object"), "properties": .object(properties),
                                  "required": .array(required), "additionalProperties": .bool(false)]))
    }
}

/// The `knowledge_brief` of a library: how many entity pages are stored and the busiest of them, read from the stored
/// rows with no claim loaded (K8.4). Orientation for choosing what to query, never evidence.
enum ChatKnowledgeLibraryBrief {
    static let entityLimit = 8

    static func text(source: ChatKnowledgeSource, meetings: Set<UUID>, provider: AIProvider) async -> String? {
        guard let library = source.library,
              await ChatKnowledgeGate.meetings(meetings, source: source, provider: provider,
                                               limit: KnowledgeSourceSet.libraryMaximumMeetings) == meetings,
              let result = try? await library.entities(meetings, 0, entityLimit, nil, .claims) else { return nil }
        return text(entities: result.entities, total: result.total, meetings: meetings.count)
    }

    static func text(entities: [KnowledgePageRows.LibraryEntity], total: Int, meetings: Int) -> String? {
        guard total > 0 else { return nil }
        var lines = ["Library knowledge brief: the compiled knowledge of the \(meetings) newest selected meetings holds \(total) stored "
            + "entity pages. It is a map for choosing what to query, never evidence: read an entity with get_library_entity before "
            + "stating a fact from it."]
        lines.append("busiest entities (entity | name | kind | claims):")
        lines += entities.map {
            "- \($0.id.uuidString) | \(ChatSourceToolText.field($0.name, limit: 80)) | \($0.kind.rawValue) | \($0.claimCount)"
        }
        return lines.joined(separator: "\n")
    }
}
