//
//  KnowledgeSearchReranking.swift
//  KurnCore
//
//  G3: deterministic reranking of knowledge search results, offline and with no
//  model. Three signals on top of the lexical/semantic rank: closeness in the
//  graph to a focal entity (the page open, or the entity a context pack was read
//  for), how many meetings mention a result's entity (a prior and tie-break),
//  and diversity, so one entity's many claims do not fill the page (maximal
//  marginal relevance with the same entity as the only similarity).
//

import Foundation

public enum KnowledgeSearchReranking {
    /// The RRF constant, as `HybridSearchRanking.reciprocalRankFusion` uses: a result at search rank r scores
    /// `rankWeight / (k + r + 1)`.
    public static let k = 60.0
    public static let rankWeight = 2.0
    /// A result whose entity is the focus gains `focusWeight / (k + 1)`, halved at one hop and a third at two:
    /// an explicit focus outweighs a few places of search rank.
    public static let focusWeight = 1.0
    /// A result gains up to `priorWeight / (k + 1)` by how many meetings mention its entity (n / (n + 1) of it),
    /// so among close results the more corroborated entity comes first.
    public static let priorWeight = 0.5
    /// Each claim already taken from the same entity multiplies the next one's score by this. Pages and aliases
    /// are not claims: they neither count nor are lowered.
    public static let diversityDecay = 0.5
    /// The farthest a result's entity may be from the focus and still be lifted by it.
    public static let focusDepth = 2

    /// `results` in their search order, reranked. The same results, pages and focus always give the same order,
    /// whatever the order of the pages. With no usable focus only the prior and diversity apply.
    public static func rerank(_ results: [KnowledgeSearchDocument], pages: [KnowledgeWikiPage],
                              focus: UUID? = nil) -> [KnowledgeSearchDocument] {
        guard results.count > 1 else { return results }
        let distances = focus.map { distances(from: $0, pages: pages) } ?? [:]
        let meetings = meetingCounts(pages)
        let score = results.enumerated().map { rank, document in
            var value = rankWeight / (k + Double(rank) + 1)
            if let distance = distances[document.entityID] { value += focusWeight / (k + 1) / Double(distance + 1) }
            let count = Double(meetings[document.entityID] ?? 0)
            return value + priorWeight / (k + 1) * count / (count + 1)
        }
        // Greedy maximal marginal relevance: an entity's next claim counts less for each claim of it already taken.
        var remaining = Array(results.indices)
        var taken: [UUID: Int] = [:]
        var order: [KnowledgeSearchDocument] = []
        while !remaining.isEmpty {
            var best = 0
            var bestScore = -Double.infinity
            for (slot, position) in remaining.enumerated() {
                let document = results[position]
                let repeats = document.kind == .assertion ? taken[document.entityID] ?? 0 : 0
                let adjusted = score[position] * pow(diversityDecay, Double(repeats))
                if adjusted > bestScore || (adjusted == bestScore && document.id < results[remaining[best]].id) {
                    best = slot
                    bestScore = adjusted
                }
            }
            let position = remaining.remove(at: best)
            if results[position].kind == .assertion { taken[results[position].entityID, default: 0] += 1 }
            order.append(results[position])
        }
        return order
    }

    /// Hops from `focus` to each identity within `focusDepth`, over every claim of the pages.
    static func distances(from focus: UUID, pages: [KnowledgeWikiPage]) -> [UUID: Int] {
        let query = KnowledgeGraph.Query(rootID: focus, depth: focusDepth, maxNodes: KnowledgeGraph.Query.maximumNodes,
                                         maxEdges: KnowledgeGraph.Query.maximumEdges)
        guard let graph = KnowledgeGraphIndex(pages: pages).query(query) else { return [:] }
        return Dictionary(graph.nodes.map { ($0.id, $0.depth) }, uniquingKeysWith: min)
    }

    /// How many meetings each page's claims come from.
    static func meetingCounts(_ pages: [KnowledgeWikiPage]) -> [UUID: Int] {
        var counts: [UUID: Set<UUID>] = [:]
        for page in pages {
            counts[page.entity.id, default: []].formUnion(page.sections.flatMap(\.entries).map(\.fact.source.meetingID))
        }
        return counts.mapValues(\.count)
    }
}
