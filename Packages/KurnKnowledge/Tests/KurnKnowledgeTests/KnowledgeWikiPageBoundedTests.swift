import Foundation
import Testing
@testable import KurnKnowledge

/// K8.3: a stored page keeps its first claims and says how many it left out.
struct KnowledgeWikiPageBoundedTests {
    private static func fact(_ subject: UUID, _ index: Int) -> KnowledgeWikiSnapshot.Fact {
        KnowledgeWikiSnapshot.Fact(
            id: UUID(), subjectID: subject, predicate: .hasStatus, value: .enumeration("open"),
            qualifiers: .init(modality: .reported, polarity: .positive, claimKind: .internalStatusReport, authority: .attributed,
                              confidence: .medium, review: .machineExtracted),
            source: .init(meetingID: UUID(), recordedAt: Date(timeIntervalSince1970: 1_790_000_000), evidence: [
                .init(id: UUID(), recordingID: UUID(), segmentIDs: ["s1"], quote: "quote \(index)", startMs: 0, endMs: 500,
                      attributedSpeaker: "Speaker 1"),
            ]))
    }

    private static func page(claims count: Int) throws -> KnowledgeWikiPage {
        let entity = UUID()
        let wiki = KnowledgeWikiSnapshot(revision: 4, entities: [.init(id: entity, kind: .project, name: "Example portal")],
                                         facts: (0..<count).map { fact(entity, $0) })
        return try #require(try KnowledgeWikiProjector.project(wiki).first)
    }

    @Test func aPageWithinTheLimitIsReturnedAsItIs() throws {
        let page = try Self.page(claims: 5)
        #expect(page.bounded(entries: 5) == page && page.bounded(entries: 400) == page)
        #expect(page.omittedClaims == nil && page.claimCount == 5)
    }

    @Test func aLargerPageKeepsItsFirstClaimsAndCountsTheRest() throws {
        let page = try Self.page(claims: 12)
        let bounded = page.bounded(entries: 5)
        let all = page.sections.flatMap(\.entries).map(\.fact.id)
        #expect(bounded.sections.flatMap(\.entries).map(\.fact.id) == Array(all.prefix(5)))
        #expect(bounded.omittedClaims == 7 && bounded.claimCount == 12)
        #expect(bounded.entity == page.entity && bounded.revision == page.revision)
        // Bounding again counts what was already left out.
        let again = bounded.bounded(entries: 2)
        #expect(again.omittedClaims == 10 && again.claimCount == 12)
        #expect(page.bounded(entries: 0).sections.isEmpty && page.bounded(entries: -3).omittedClaims == 12)
        #expect(bounded.markdown.contains("7 more claims are not shown on this page."))
        #expect(!page.markdown.contains("more claims are not shown"))
    }

    @Test func aNarrativeCitingAnOmittedClaimIsDropped() throws {
        let page = try Self.page(claims: 4)
        let ids = page.sections.flatMap(\.entries).map(\.fact.id)
        let citing = KnowledgeWikiNarrative(entityID: page.entity.id, paragraphs: [.init(text: "Summary.", assertionIDs: [ids[0], ids[3]])])
        let withNarrative = KnowledgeWikiPage(entity: page.entity, revision: page.revision, sections: page.sections, narrative: citing)
        #expect(withNarrative.bounded(entries: 2).narrative == nil)
        #expect(withNarrative.bounded(entries: 4).narrative == citing)
        let early = KnowledgeWikiNarrative(entityID: page.entity.id, paragraphs: [.init(text: "Summary.", assertionIDs: [ids[0]])])
        let kept = KnowledgeWikiPage(entity: page.entity, revision: page.revision, sections: page.sections, narrative: early)
        #expect(kept.bounded(entries: 2).narrative == early)
    }

    @Test func aStoredPageWithoutTheFieldReadsAsComplete() throws {
        let page = try Self.page(claims: 3)
        let data = try JSONEncoder().encode(page)
        var object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        object.removeValue(forKey: "omittedClaims")
        let decoded = try JSONDecoder().decode(KnowledgeWikiPage.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(decoded == page && decoded.omittedClaims == nil)
        let bounded = page.bounded(entries: 1)
        #expect(try JSONDecoder().decode(KnowledgeWikiPage.self, from: JSONEncoder().encode(bounded)) == bounded)
    }
}
