import Foundation
import KurnCore
import KurnKnowledge

/// The derived suggestions the Graph Explorer lists (K7.4, CLAUDE.md "Knowledge derived edges
/// (K7.4)"): relations, current owners with their due date, and identities that may be one. They
/// are inferred from stated claims on this read, never stored and never evidence, so each row says
/// how it was reached and the reader decides; nothing here merges or rewrites a claim.
extension KnowledgeGraphPresentation {
    struct Suggestion: Equatable, Identifiable {
        enum Kind: Equatable { case derivedEdge, commitment, sameAs }

        let id: String
        let kind: Kind
        /// The suggestion as a sentence.
        let text: String
        /// How it was reached and what it needs.
        let detail: String
        /// The first stated claim it follows from, for its cited passage; nil for a name match.
        let evidence: KnowledgeBrowserRoute?
    }

    /// The suggestions for the shown nodes, and whether a derivation bound may have left some out.
    struct Suggestions: Equatable {
        let items: [Suggestion]
        let isTruncated: Bool
        /// The derived relations among `items`, with their ends, for the drawing; every end is a shown node or a
        /// neighbour of one, so the drawing keeps only those whose two ends are shown.
        var derived: [Derived] = []

        static let none = Suggestions(items: [], isTruncated: false)
        var isEmpty: Bool { items.isEmpty && !isTruncated }
    }

    /// Whether the card is offered. The derivations read every claim of the read, so they cannot
    /// honour the cut-offs of a chosen day: the historical modes (a day, a comparison) show none.
    static func offersSuggestions(_ exploration: Exploration) -> Bool {
        exploration.options.includesInferred && (exploration.mode == .relationships || exploration.mode == .lanes)
    }

    /// The suggestions that touch the shown nodes, in the order the derivations return them. Only
    /// computed when the reader asked for inferred relationships; a derivation that cannot run
    /// shows none rather than failing the drawing.
    static func suggestions(pages: [KnowledgeWikiPage], touching nodeIDs: Set<UUID>, now: Date) -> Suggestions {
        guard let found = try? KnowledgeInference.suggestions(from: pages, touching: nodeIDs, at: now) else { return .none }
        let names = entityNames(pages)
        let routes = evidenceRoutes(pages)
        func name(_ id: UUID) -> String { names[id] ?? copy("unnamed") }

        let derived = found.edges.map { edge in
            let predicate = NSLocalizedString("knowledge.predicate." + edge.predicate.rawValue, comment: "Claim predicate")
            return Derived(
                id: "edge:" + edge.premiseFactIDs.map(\.uuidString).joined(separator: ","), sourceID: edge.sourceID, targetID: edge.targetID,
                text: String(format: NSLocalizedString("detail.knowledge.claim", comment: "Subject, predicate and object in source direction"),
                             name(edge.sourceID), predicate, name(edge.targetID)),
                premiseCount: edge.premiseFactIDs.count, evidence: edge.premiseFactIDs.first.flatMap { routes[$0] })
        }
        let edges = derived.map { relation in
            Suggestion(id: relation.id, kind: .derivedEdge, text: relation.text,
                       detail: String(format: copy("suggestion.derived"), relation.premiseCount), evidence: relation.evidence)
        }
        let commitments = found.commitments.map { commitment in
            Suggestion(
                id: "commitment:" + commitment.premiseFactIDs.map(\.uuidString).joined(separator: ","), kind: .commitment,
                text: String(format: copy("suggestion.commitment"), name(commitment.ownerID), name(commitment.actionID), commitment.due.text),
                detail: String(format: copy("suggestion.derived"), commitment.premiseFactIDs.count),
                evidence: commitment.premiseFactIDs.first.flatMap { routes[$0] })
        }
        let sameAs = found.sameAs.map { candidate in
            Suggestion(
                id: "same:\(candidate.firstID.uuidString),\(candidate.secondID.uuidString)", kind: .sameAs,
                text: String(format: copy("suggestion.same_as"), name(candidate.firstID), name(candidate.secondID)),
                detail: String(format: copy("suggestion.same_as_detail"), candidate.score), evidence: nil)
        }
        return Suggestions(items: edges + commitments + sameAs, isTruncated: found.isTruncated, derived: derived)
    }

    /// `scene` with the derived relations among `suggestions` whose two ends are shown nodes, to draw dotted (K7.4).
    /// The caller computes the suggestions once and gives the same value to the card, so the derivation runs once per
    /// body. Nothing is stored: a retracted premise drops its relation on the next read.
    static func drawing(_ scene: Scene, using suggestions: Suggestions) -> Scene {
        let shown = Set(scene.nodes.map(\.id))
        var result = scene
        result.derived = suggestions.derived.filter { shown.contains($0.sourceID) && shown.contains($0.targetID) }
        return result
    }

    /// `drawing(_:using:)` with its own derivation: none unless the suggestions are offered.
    static func drawingDerived(_ scene: Scene, exploration: Exploration, pages: [KnowledgeWikiPage], now: Date) -> Scene {
        guard offersSuggestions(exploration) else { return scene }
        return drawing(scene, using: suggestions(pages: pages, touching: Set(scene.nodes.map(\.id)), now: now))
    }

    private static func entityNames(_ pages: [KnowledgeWikiPage]) -> [UUID: String] {
        Dictionary(
            pages.flatMap { page in
                [(page.entity.id, page.entity.name)] + page.sections.flatMap(\.entries).flatMap { entry in
                    [(entry.subject.id, entry.subject.name)] + (entry.object.map { [($0.id, $0.name)] } ?? [])
                }
            }, uniquingKeysWith: { first, _ in first })
    }

    /// Each stated claim's first cited passage, by claim ID.
    private static func evidenceRoutes(_ pages: [KnowledgeWikiPage]) -> [UUID: KnowledgeBrowserRoute] {
        var routes: [UUID: KnowledgeBrowserRoute] = [:]
        for entry in pages.flatMap({ $0.sections.flatMap(\.entries) }) where routes[entry.fact.id] == nil {
            if let evidence = entry.fact.source.evidence.first {
                routes[entry.fact.id] = .evidence(assertionID: entry.fact.id, evidenceID: evidence.id)
            }
        }
        return routes
    }
}
