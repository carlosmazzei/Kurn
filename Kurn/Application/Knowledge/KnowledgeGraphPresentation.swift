import CoreGraphics
import Foundation
import KurnCore
import KurnKnowledge

/// Words, positions and links for the Graph Explorer (K4.3, CLAUDE.md "Knowledge
/// graph explorer (K4.3)"). The neighbourhood and its positions come from
/// `KnowledgeGraphQueryService`; this turns them into what the canvas draws,
/// the hit-testing overlay and the list read by VoiceOver. Nothing here decides
/// what is shown: that is the query's bounds and filters.
enum KnowledgeGraphPresentation {
    /// What the reader chose to show; per view, never persisted.
    struct Options: Equatable {
        var depth = 1
        var includesTentative = true
        var includesNegated = true
        /// Claims a model inferred are off until the reader asks for them.
        var includesInferred = false

        func query(root: UUID, expanding: Set<UUID> = []) -> KnowledgeGraph.Query {
            KnowledgeGraph.Query(rootID: root, depth: depth, includesTentative: includesTentative, includesNegated: includesNegated,
                                 includesInferred: includesInferred, expanding: expanding)
        }
    }

    /// Where the reader is in one graph opened from an entity: the node it is
    /// centred on, the one selected, the filters and the chosen view. Kept by
    /// `KnowledgeGraphQueryService` so opening a page and coming back finds the
    /// graph as it was left; it holds IDs only, never content.
    struct Exploration: Equatable {
        var root: UUID
        var selected: UUID
        var options = Options()
        /// nil follows VoiceOver: the list while it runs, else the drawing.
        var showsList: Bool?
        var mode = GraphMode.relationships
        /// The days the evolution and compare modes read; nil until chosen.
        var day: Date?
        var from: Date?
        var to: Date?
        /// Read each day with only what had been recorded by its end.
        var asKnownThen = false
        /// Shown nodes whose own relationships were added in place; cleared on recentring.
        var expanded: Set<UUID> = []

        init(root: UUID) {
            self.root = root
            selected = root
        }

        mutating func recentre(on id: UUID) {
            root = id
            selected = id
            expanded = []
        }

        /// Whether `node` can show its own relationships in place: it has more than are shown, is not the centre,
        /// is not expanded yet and the query's expansion bound is not reached.
        func canExpand(_ node: Node) -> Bool {
            node.hasMore && !node.isRoot && !expanded.contains(node.id) && expanded.count < KnowledgeGraph.Query.maximumExpansions
        }

        mutating func expand(_ id: UUID) {
            guard id != root, expanded.count < KnowledgeGraph.Query.maximumExpansions else { return }
            expanded.insert(id)
            selected = id
        }

        mutating func collapse(_ id: UUID) {
            expanded.remove(id)
        }
    }

    struct Node: Equatable, Identifiable {
        let id: UUID
        let name: String
        let depth: Int
        let isRoot: Bool
        /// The graph does not show every claim this node has.
        let hasMore: Bool
        /// Position in the unit square, from the layout.
        let point: KnowledgeGraphLayout.Point
        /// The title of the context lane it sits in; lanes mode only.
        var lane: String?
    }

    struct Edge: Equatable, Identifiable {
        var id: UUID { factID }
        let factID: UUID
        let sourceID: UUID
        let targetID: UUID
        /// The claim as a sentence, in its stated direction.
        let text: String
        let isTentative: Bool
        let isNegated: Bool
        let isInferred: Bool
        let evidence: KnowledgeBrowserRoute?
        /// What the evolution or compare mode says about it; nil otherwise.
        var state: EdgeState?
        /// The title of the context it was said in; lanes mode only.
        var lane: String?
        /// Every claim the relationship stands for, its own first (G5); more than one when the same statement was
        /// said again and the scene was folded.
        var factIDs: [UUID] = []
        /// Where each of those claims was said, oldest meeting first, when there is more than one.
        var corroboration: [Corroboration] = []
        /// How many different meetings said it.
        var meetingCount = 1
    }

    /// A relation derived from stated claims (K7.4), drawn dotted between two shown nodes. It is not a claim:
    /// it has no evidence of its own and lists the stated claims it follows from, the first of which opens.
    struct Derived: Equatable, Identifiable {
        let id: String
        let sourceID: UUID
        let targetID: UUID
        /// The relation as a sentence, in its derived direction.
        let text: String
        /// How many stated claims it follows from.
        let premiseCount: Int
        /// The first premise's cited passage.
        let evidence: KnowledgeBrowserRoute?
    }

    struct Scene: Equatable {
        let rootID: UUID
        /// Root first, then by depth and name.
        let nodes: [Node]
        /// Nearest first.
        let edges: [Edge]
        let isTruncated: Bool
        /// Each supersession cycle among the shown identities, as names.
        let cycles: [[String]]
        /// The context lanes, top to bottom; empty outside lanes mode.
        var lanes: [Lane] = []
        /// Derived relations between shown nodes, only when inferred relationships were asked for.
        var derived: [Derived] = []

        func node(_ id: UUID) -> Node? { nodes.first { $0.id == id } }

        /// The claims that touch `id`, nearest first.
        func edges(touching id: UUID) -> [Edge] { edges.filter { $0.sourceID == id || $0.targetID == id } }

        /// The derived relations that touch `id`.
        func derived(touching id: UUID) -> [Derived] { derived.filter { $0.sourceID == id || $0.targetID == id } }

        /// A one-sentence description of the drawing for VoiceOver.
        var summary: String {
            let base = String(format: copy("summary"), nodes.count, edges.count)
            return derived.isEmpty ? base : base + " " + String(format: copy("summary.derived"), derived.count)
        }
    }

    /// The scene for `graph`. `pages` name what the drawing does not show: a
    /// supersession loop is reported whole, including members beyond the bounds.
    /// With `states` (evolution or compare), only the edges it names are shown.
    /// With `folding` and no states, the same statement said in several meetings is one edge (G5).
    static func scene(_ graph: KnowledgeGraph, layout: KnowledgeGraphLayout, pages: [KnowledgeWikiPage] = [],
                      states: [UUID: EdgeState]? = nil, folding: Bool = false, meetingTitles: [UUID: String] = [:]) -> Scene {
        let names = Dictionary(graph.nodes.map { ($0.id, $0.entity.name) } + pages.map { ($0.entity.id, $0.entity.name) },
                               uniquingKeysWith: { first, _ in first })
        let more = Set(graph.frontier)
        let nodes = graph.nodes.compactMap { node -> Node? in
            guard let point = layout.positions[node.id] else { return nil }
            return Node(id: node.id, name: node.entity.name, depth: node.depth, isRoot: node.id == graph.query.rootID,
                        hasMore: more.contains(node.id), point: point)
        }
        let groups: [KnowledgeCorroboration.Group] = folding && states == nil
            ? KnowledgeCorroboration.fold(graph.edges) : graph.edges.map { KnowledgeCorroboration.Group(edge: $0, factIDs: [$0.factID]) }
        let facts = groups.contains(where: \.isCorroborated) ? factIndex(pages) : [:]
        let edges = groups.compactMap { group -> Edge? in
            let edge = group.edge, ids = group.factIDs
            if let states, states[edge.factID] == nil { return nil }
            var shown = Edge(factID: edge.factID, sourceID: edge.sourceID, targetID: edge.targetID,
                             text: text(edge, names: names), isTentative: edge.isTentative, isNegated: edge.polarity == .negative,
                             isInferred: edge.modality == .inferred,
                             evidence: edge.evidenceID.map { .evidence(assertionID: edge.factID, evidenceID: $0) },
                             state: states?[edge.factID])
            shown.factIDs = [edge.factID] + ids.filter { $0 != edge.factID }
            if ids.count > 1 { corroborate(&shown, facts: facts, meetingTitles: meetingTitles) }
            return shown
        }
        let cycles = graph.supersessionCycles.map { cycle in cycle.map { names[$0] ?? copy("unnamed") } }
        return Scene(rootID: graph.query.rootID, nodes: nodes, edges: edges, isTruncated: graph.isTruncated, cycles: cycles)
    }

    /// The claim an edge shows, worded like the reader's claims.
    static func text(_ edge: KnowledgeGraph.Edge, names: [UUID: String]) -> String {
        let predicate = NSLocalizedString("knowledge.predicate." + edge.predicate.rawValue, comment: "Claim predicate")
        let claim = String(format: NSLocalizedString("detail.knowledge.claim", comment: "Subject, predicate and object in source direction"),
                           names[edge.sourceID] ?? copy("unnamed"), predicate, names[edge.targetID] ?? copy("unnamed"))
        guard edge.polarity == .negative else { return claim }
        return String(format: NSLocalizedString("detail.knowledge.negative_claim", comment: "Explicitly negated structured claim"), claim)
    }

    /// Notes shown beside an edge. The drawing dashes tentative claims and
    /// crosses out negated ones; in words, a negated claim's sentence already
    /// says so and a tentative one is noted here (never colour alone).
    static func notes(_ edge: Edge) -> [String] {
        notes(for: edge.state) + corroborationNotes(edge) + (edge.isTentative ? [KnowledgeTimelinePresentation.text("tentative")] : [])
            + (edge.isInferred ? [copy("inferred")] : []) + (edge.lane.map { [String(format: copy("in_context"), $0)] } ?? [])
    }

    /// How a derived relation is worded beside its row: inferred, and from how many stated claims.
    static func derivedNote(_ relation: Derived) -> String {
        copy("inferred") + " · " + String(format: copy("suggestion.derived"), relation.premiseCount)
    }

    /// Where a unit-square point sits in a canvas of `size`.
    static func point(_ point: KnowledgeGraphLayout.Point, in size: CGSize) -> CGPoint {
        CGPoint(x: point.x * size.width, y: point.y * size.height)
    }

    /// The accessibility label of a node's hit target.
    static func label(_ node: Node, scene: Scene, expanded: Bool = false) -> String {
        var parts = [node.name, String(format: copy("connections"), scene.edges(touching: node.id).count)]
        if let lane = node.lane { parts.append(String(format: copy("in_context"), lane)) }
        if node.isRoot { parts.append(copy("centre")) }
        if expanded { parts.append(copy("expanded")) }
        if node.hasMore { parts.append(copy("has_more")) }
        return parts.joined(separator: ", ")
    }

    /// The nodes in reading order for the list alternative: root first, then
    /// nearest first, each with the claims that touch it.
    static func listSections(_ scene: Scene) -> [ListSection] {
        scene.nodes.map { ListSection(node: $0, edges: scene.edges(touching: $0.id)) }
    }

    struct ListSection: Equatable, Identifiable {
        var id: UUID { node.id }
        let node: Node
        let edges: [Edge]
    }

    static func copy(_ key: String) -> String { NSLocalizedString("knowledge.graph." + key, comment: "Knowledge graph explorer") }
}
