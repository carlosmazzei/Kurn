import AgentHarness
import Foundation
import KurnCore
import KurnKnowledge

/// `get_context_pack` (K7.3): everything the model usually asks for about one entity, in one call.
/// A question about a person, project or decision used to cost a page read, a graph read, a state
/// comparison and a trace; the pack answers with the entity's state on a day, its neighbourhood,
/// its latest stated changes and the evidence IDs to cite, in that order. Every section is a
/// projection of the same authorized, evidence-checked read as the single-purpose tools (the same
/// KurnCore reducers and renderers), computed on read and never stored, so a retracted claim drops
/// out on the next call and nothing here is evidence by itself.
extension ChatKnowledgeTools {
    /// One call returns all sections, so its page is larger than the other tools' (20).
    static let contextPackLimit = 60
    static let contextPackDefaultLimit = 40
    /// How many of the entity's newest claims and changes the pack lists.
    static let contextPackRecent = 8
    /// The neighbours and relationships listed, so state, neighbours, changes and evidence fit one page.
    static let contextPackNeighbours = 10
    static let contextPackEdges = 16

    static func contextPack(_ params: Parameters, read: KnowledgeBrowserRead, now: Date) throws -> AgentToolOutput {
        let id = try params.uuid("entityID")
        guard let page = read.pages.first(where: { $0.entity.id == id }) else { throw Invalid("Unknown entityID.") }
        let point: KnowledgeStateComparison.Point
        let dayText: String
        if params.values["at"] == nil {
            point = KnowledgeStateComparison.Point(validAt: now, knownAt: now)
            dayText = "now"
        } else {
            let day = try params.day("at")
            guard let end = KnowledgeStateComparison.Point.endOfDay(day, knownAt: now) else { throw Invalid("Invalid at.") }
            point = end
            dayText = "the end of \(day.text)"
        }
        let names = ChatKnowledgeToolText.names(read.pages)
        var lines: [ChatKnowledgeToolText.Rendered] = []

        // State on the day: what held, with its certainty; tentative claims are marked, never settled.
        let state = KnowledgeTemporalReducer.state(of: id, validAt: point.validAt, knownAt: point.knownAt,
                                                   claims: KnowledgeStateComparison.claims(from: read.pages))
        for holding in state.holdings {
            let text = ChatSourceToolText.renderedField(ChatKnowledgeToolText.holding(holding, entity: page.entity, names: names), limit: 400)
            let claims = holding.claimIDs.prefix(4).map(\.uuidString).joined(separator: ", ")
            let modalities = holding.modalities.map(\.rawValue).joined(separator: ", ")
            lines.append(.init(text: "- state | \(text.text) | certainty: \(holding.certainty.rawValue) | modality: \(modalities)"
                + (holding.isTentative ? " | tentative" : "") + " | claims \(claims)", omittedScalars: text.omittedScalars))
        }
        lines += state.conflicts.map { ChatKnowledgeToolText.conflict($0, side: "state") }

        // The neighbourhood, depth 1. Smaller than the graph tool's bounds, so the state, changes and evidence still fit
        // one page; the query keeps every relationship so each listed neighbour can keep one, and a cut says so.
        let query = KnowledgeGraph.Query(rootID: id, depth: 1, maxNodes: contextPackNeighbours + 1,
                                         includesTentative: true, includesNegated: true, includesInferred: false)
        var neighboursCut = false
        if let graph = KnowledgeGraphIndex(pages: read.pages).query(query) {
            let neighbours = graph.nodes.filter { $0.id != id }
            let edges = connected(graph.edges, root: id, to: neighbours.map(\.id), limit: contextPackEdges)
            lines += neighbours.map(ChatKnowledgeToolText.node)
            lines += edges.map { ChatKnowledgeToolText.edge($0, names: names) }
            neighboursCut = graph.isTruncated || edges.count < graph.edges.count
        }

        // The newest stated changes (status, due date, owner), derived on read like `trace_influence`'s.
        // In the derivation's own (stated) order: re-sorting by when each was compiled would let an old change compiled
        // late take the place of a newer one.
        let events = KnowledgeEventDerivation.events(of: id, from: read.pages, knownAt: point.knownAt).suffix(contextPackRecent)
        lines += events.map { ChatKnowledgeToolText.event($0, names: names) }

        // The evidence to cite: each of the entity's newest claims with the first passage it rests on.
        let steps = KnowledgeInfluenceTrace.trace(entityID: id, pages: read.pages).suffix(contextPackRecent)
        lines += steps.compactMap { step -> ChatKnowledgeToolText.Rendered? in
            guard let evidence = step.entry.fact.source.evidence.first else { return nil }
            let claim = ChatSourceToolText.renderedField(ChatKnowledgeToolText.claimText(step.entry), limit: 200)
            return .init(text: "- cite assertion \(step.entry.fact.id.uuidString) | \(claim.text) | "
                + ChatKnowledgeToolText.qualifiers(step.entry.fact.qualifiers)
                + " | evidence \(evidence.id.uuidString) | meeting \(step.entry.fact.source.meetingID.uuidString)",
                omittedScalars: claim.omittedScalars)
        }

        var header = ChatKnowledgeToolText.entityHeader(page).components(separatedBy: "\n")[0]
            + " | context pack: state holding at \(dayText), from everything recorded so far; neighbours, latest changes and "
            + "evidence are the current ones"
            + "\nsections in order: state (state | claim | certainty | modality | claims), neighbours (node, edge), "
            + "latest changes (change), evidence to cite (cite assertion | claim | qualifiers | evidence | meeting). "
            + "A tentative or proposed claim is never a settled fact. Read an evidence ID with get_evidence; "
            + "read every claim with get_entity."
        if neighboursCut {
            header += "\nneighbours or relationships cut: up to \(contextPackNeighbours) neighbours and \(contextPackEdges) "
                + "relationships are shown; read the rest with get_graph or get_entity"
        }
        return ChatKnowledgeToolText.output(header: header, lines: lines, offset: params.offset, limit: params.limit, read: read)
    }

    /// At most `limit` of `edges`, in their order, keeping first one relationship between `root` and each listed neighbour
    /// (either direction): several claims about one pair, or a link between two neighbours, must not use up the slots another
    /// neighbour's only link to the entity needed.
    static func connected(_ edges: [KnowledgeGraph.Edge], root: UUID, to neighbours: [UUID], limit: Int) -> [KnowledgeGraph.Edge] {
        var kept = Set<UUID>()
        for neighbour in neighbours {
            let direct = edges.first {
                ($0.sourceID == root && $0.targetID == neighbour) || ($0.sourceID == neighbour && $0.targetID == root)
            }
            if let direct { kept.insert(direct.factID) }
        }
        for edge in edges where kept.count < limit { kept.insert(edge.factID) }
        return edges.filter { kept.contains($0.factID) }
    }

    static func contextPackSchema() -> (properties: [String: JSONValue], required: [String], description: String) {
        (["entityID": .object(["type": .string("string"), "format": .string("uuid")]),
          "at": .object(["type": .string("string"), "minLength": .number(10), "maxLength": .number(10),
                         "description": .string("Calendar day yyyy-MM-dd the state is read at (the end of that day, UTC). "
                             + "Without it, the state now.")])],
         ["entityID"],
         "Read one entity's context in a single call: what held for it on a day (default now) with its certainty, "
             + "its direct relationships, its latest stated changes and the evidence IDs of its newest claims. "
             + "Use it first for a question about one person, project, decision or action; fall back to the single-purpose "
             + "tools only for what it does not show. A page holds up to 60 lines.")
    }
}
