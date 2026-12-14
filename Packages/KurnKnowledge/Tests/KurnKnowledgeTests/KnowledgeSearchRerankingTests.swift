import Foundation
import Testing
@testable import KurnKnowledge

/// G3: offline reranking of knowledge search results by focus, meeting count and diversity.
struct KnowledgeSearchRerankingTests {
    private static let focus = UUID(), near = UUID(), far = UUID()
    private static let first = UUID(), second = UUID(), third = UUID()

    private static func fact(_ subject: UUID, _ predicate: KnowledgePredicate, object: UUID? = nil, value: KnowledgeTypedValue? = nil,
                             meeting: UUID) -> KnowledgeWikiSnapshot.Fact {
        .init(id: UUID(), subjectID: subject, predicate: predicate, objectID: object, value: value,
              qualifiers: .init(modality: .reported, polarity: .positive, claimKind: .internalStatusReport, authority: .attributed,
                                confidence: .medium, review: .machineExtracted),
              source: .init(meetingID: meeting, recordedAt: KnowledgeFixtureTimeline.date("2026-03-01"), evidence: [
                  .init(id: UUID(), recordingID: UUID(), segmentIDs: ["s1"], quote: "quoted", startMs: 0, endMs: 500,
                        attributedSpeaker: "Speaker 1"),
              ]))
    }

    /// Near relates to the focus; far is unrelated but mentioned in three meetings.
    private static func pages() throws -> [KnowledgeWikiPage] {
        let snapshot = KnowledgeWikiSnapshot(revision: 1, entities: [
            .init(id: focus, kind: .project, name: "Focus"), .init(id: near, kind: .team, name: "Near"),
            .init(id: far, kind: .project, name: "Far"),
        ], facts: [
            fact(near, .blocks, object: focus, meeting: first),
            fact(far, .hasStatus, value: .enumeration("open"), meeting: first),
            fact(far, .hasStatus, value: .enumeration("open"), meeting: second),
            fact(far, .hasStatus, value: .enumeration("blocked"), meeting: third),
        ])
        return try KnowledgeWikiProjector.project(snapshot)
    }

    private static func document(_ entity: UUID, _ name: String,
                                 kind: KnowledgeSearchDocument.Kind = .assertion) -> KnowledgeSearchDocument {
        KnowledgeSearchDocument(id: kind.rawValue + ":" + UUID().uuidString.lowercased(), kind: kind, entityID: entity,
                                assertionID: kind == .assertion ? UUID() : nil, evidenceID: kind == .assertion ? UUID() : nil,
                                revision: 1, meetingIDs: [first], title: name, text: name, displayText: name)
    }

    @Test func oneEntitysClaimsDoNotCrowdOutAnother() throws {
        let pages = try Self.pages()
        let many = (0..<4).map { _ in Self.document(Self.far, "Far") }
        let other = Self.document(Self.near, "Near")
        let reranked = KnowledgeSearchReranking.rerank(many + [other], pages: pages)
        #expect(reranked.map(\.id) == [many[0].id, other.id, many[1].id, many[2].id, many[3].id])
        // A page is not a claim: it is not lowered for the entity's claim taken before it.
        let page = Self.document(Self.far, "Far", kind: .page)
        #expect(KnowledgeSearchReranking.rerank([many[0], page, other], pages: pages).map(\.id) == [many[0].id, page.id, other.id])
    }

    @Test func aFocusLiftsWhatIsNearItInTheGraph() throws {
        let pages = try Self.pages()
        let unrelated = Self.document(Self.far, "Far"), related = Self.document(Self.near, "Near")
        #expect(KnowledgeSearchReranking.rerank([unrelated, related], pages: pages).map(\.id) == [unrelated.id, related.id])
        #expect(KnowledgeSearchReranking.rerank([unrelated, related], pages: pages, focus: Self.focus).map(\.id)
            == [related.id, unrelated.id])
        // A focus the pages do not show lifts nothing.
        #expect(KnowledgeSearchReranking.rerank([unrelated, related], pages: pages, focus: UUID()).map(\.id)
            == [unrelated.id, related.id])
        #expect(KnowledgeSearchReranking.distances(from: Self.focus, pages: pages) == [Self.focus: 0, Self.near: 1])
    }

    @Test func thePriorCountsMeetingsAndTheOrderDoesNotDependOnThePages() throws {
        let pages = try Self.pages()
        let counts = KnowledgeSearchReranking.meetingCounts(pages)
        #expect(counts[Self.far] == 3 && counts[Self.near] == 1 && counts[Self.focus] == 1)
        let results = [Self.document(Self.near, "Near"), Self.document(Self.far, "Far"), Self.document(Self.far, "Far"),
                       Self.document(Self.focus, "Focus")]
        let forward = KnowledgeSearchReranking.rerank(results, pages: pages, focus: Self.near)
        #expect(forward == KnowledgeSearchReranking.rerank(results, pages: pages.reversed(), focus: Self.near))
        #expect(Set(forward.map(\.id)) == Set(results.map(\.id)) && forward.count == results.count)
        #expect(KnowledgeSearchReranking.rerank([results[0]], pages: pages) == [results[0]])
        #expect(KnowledgeSearchReranking.rerank([], pages: pages).isEmpty)
    }
}
