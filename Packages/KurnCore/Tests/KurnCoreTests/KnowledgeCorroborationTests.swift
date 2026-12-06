import Foundation
import Testing
@testable import KurnCore

/// G5: a statement said in several meetings is one relationship listing every claim.
struct KnowledgeCorroborationTests {
    private typealias Edge = KnowledgeGraph.Edge

    private static func edge(_ source: UUID, _ predicate: KnowledgePredicate, _ target: UUID, modality: KnowledgeModality = .reported,
                             polarity: KnowledgePolarity = .positive, id: UUID = UUID()) -> Edge {
        Edge(factID: id, sourceID: source, targetID: target, predicate: predicate, polarity: polarity, modality: modality,
             evidenceID: UUID())
    }

    @Test func theOwnershipRestatedInALaterMeetingIsOneRelationshipWithBothClaims() throws {
        let line = try KnowledgeFixtureTimeline.load("en-ownership-handover")
        let index = KnowledgeGraphIndex(pages: try KnowledgeWikiProjector.project(line.snapshot))
        let dana = try #require(line.entities["e1"]), portal = try #require(line.entities["e2"])
        let graph = try #require(index.query(KnowledgeGraph.Query(rootID: dana)))
        let groups = KnowledgeCorroboration.fold(graph.edges)
        #expect(graph.edges.count == 2 && groups.count == 1)
        let group = try #require(groups.first)
        #expect(group.isCorroborated && group.edge.targetID == portal && group.edge.predicate == .owns)
        #expect(Set(group.factIDs) == Set([try #require(line.assertions["a1"]), try #require(line.assertions["a4"])]))
        // The count is the reducer's: the claims it folds into Dana's ownership holding.
        let state = KnowledgeTemporalReducer.state(of: dana, validAt: KnowledgeFixtureTimeline.date("2026-12-31"),
                                                   knownAt: KnowledgeFixtureTimeline.date("2026-12-31"), claims: line.claims)
        let holding = try #require(state.holdings.first { $0.predicate == .owns })
        #expect(Set(holding.claimIDs) == Set(group.factIDs))
        // A handover to someone else is two relationships, never one.
        let draft = try #require(line.entities["e5"])
        let handover = try #require(index.query(KnowledgeGraph.Query(rootID: draft)))
        #expect(KnowledgeCorroboration.fold(handover.edges).count == 2)
    }

    @Test func onlyTheSameStatementFolds() {
        let first = UUID(), second = UUID()
        let stated = Self.edge(first, .blocks, second), restated = Self.edge(first, .blocks, second)
        let proposed = Self.edge(first, .blocks, second, modality: .proposed)
        let denied = Self.edge(first, .blocks, second, polarity: .negative)
        let inferred = Self.edge(first, .blocks, second, modality: .inferred)
        let reversed = Self.edge(second, .blocks, first)
        let groups = KnowledgeCorroboration.fold([stated, proposed, restated, denied, inferred, reversed])
        #expect(groups.count == 5)
        #expect(groups.first?.edge == stated && groups.first?.factIDs == [stated.factID, restated.factID].sorted { $0.uuidString < $1.uuidString })
        #expect(groups.dropFirst().allSatisfy { !$0.isCorroborated })
        // A symmetric predicate states the same thing either way round.
        let related = KnowledgeCorroboration.fold([Self.edge(first, .relatesTo, second), Self.edge(second, .relatesTo, first)])
        #expect(related.count == 1 && related.first?.factIDs.count == 2)
        #expect(KnowledgeCorroboration.fold([]).isEmpty)
    }

    @Test func theClaimsOfAGroupDoNotDependOnOrder() {
        let first = UUID(), second = UUID()
        let edges = (0..<4).map { _ in Self.edge(first, .dependsOn, second) }
        let forward = KnowledgeCorroboration.fold(edges), backward = KnowledgeCorroboration.fold(edges.reversed())
        #expect(forward.map(\.factIDs) == backward.map(\.factIDs))
        #expect(forward.first?.edge == edges.first && backward.first?.edge == edges.last)
    }
}
