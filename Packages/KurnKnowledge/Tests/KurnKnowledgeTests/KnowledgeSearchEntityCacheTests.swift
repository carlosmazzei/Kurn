import Foundation
import Testing
@testable import KurnKnowledge

struct KnowledgeSearchEntityCacheTests {
    /// One entity with one claim, every ID fixed so the same call twice states the same thing.
    struct Fixture {
        let meeting = UUID()
        let entity = UUID()
        let fact = UUID()
        let evidence = UUID()

        func pages(revision: Int = 1, quote: String = "The budget was approved.") throws -> [KnowledgeWikiPage] {
            let claim = KnowledgeWikiSnapshot.Fact(id: fact, subjectID: entity, predicate: .hasStatus, value: .enumeration("open"),
                qualifiers: .init(modality: .proposed, polarity: .negative, claimKind: .internalProposal,
                    authority: .unverified, confidence: .low, review: .machineExtracted),
                source: .init(meetingID: meeting, recordedAt: Date(timeIntervalSince1970: 1), evidence: [
                    .init(id: evidence, recordingID: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, segmentIDs: ["s1"],
                        quote: quote, startMs: 0, endMs: 1_000, attributedSpeaker: "Example speaker")]))
            return try KnowledgeWikiProjector.project(.init(revision: revision, entities: [
                .init(id: entity, kind: .project, name: "Example portal", aliases: ["Orion workspace"])], facts: [claim]))
        }
    }

    let helper = Fixture()

    @Test func aNewRevisionReusesUnchangedEntitiesAndRestampsThem() throws {
        var cache = KnowledgeSearchEntityCache()
        let first = try cache.index(pages: helper.pages(revision: 1), meetingIDs: [helper.meeting])
        #expect(first.update.rebuilt == [helper.entity] && first.update.reused.isEmpty)
        let second = try cache.index(pages: helper.pages(revision: 9), meetingIDs: [helper.meeting])
        #expect(second.update.reused == [helper.entity] && second.update.rebuilt.isEmpty)
        #expect(second.index.documents.allSatisfy { $0.revision == 9 })
        let fresh = try KnowledgeSearchIndex(pages: helper.pages(revision: 9), meetingIDs: [helper.meeting])
        #expect(second.index.documents == fresh.documents)
    }

    @Test func aChangedClaimRebuildsOnlyItsEntity() throws {
        var cache = KnowledgeSearchEntityCache()
        _ = try cache.index(pages: helper.pages(quote: "Original wording."), meetingIDs: [helper.meeting])
        let changed = try cache.index(pages: helper.pages(revision: 2, quote: "Corrected wording."), meetingIDs: [helper.meeting])
        #expect(changed.update.rebuilt == [helper.entity])
        #expect(try changed.index.search(query: "Corrected").contains { $0.kind == .assertion })
        #expect(try changed.index.search(query: "Original").isEmpty)
    }

    @Test func anEntityThatDisappearsIsRemoved() throws {
        var cache = KnowledgeSearchEntityCache()
        _ = try cache.index(pages: helper.pages(), meetingIDs: [helper.meeting])
        let other = Fixture()
        let result = try cache.index(pages: other.pages(), meetingIDs: [other.meeting])
        #expect(result.update.removed == [helper.entity] && result.update.rebuilt == [other.entity])
    }

    @Test func reusedDocumentsAreCheckedAgainstTheCurrentMeetingSet() throws {
        var cache = KnowledgeSearchEntityCache()
        _ = try cache.index(pages: helper.pages(), meetingIDs: [helper.meeting])
        #expect(throws: KnowledgeSearchError.invalidScope) {
            try cache.index(pages: helper.pages(), meetingIDs: [UUID()])
        }
        // The refusal left the cache as it was.
        let again = try cache.index(pages: helper.pages(), meetingIDs: [helper.meeting])
        #expect(again.update.reused == [helper.entity])
    }

    @Test func keepsTheIndexBoundsAndRefusals() throws {
        var cache = KnowledgeSearchEntityCache()
        let pages = try helper.pages()
        #expect(throws: KnowledgeSearchError.invalidScope) { try cache.index(pages: pages, meetingIDs: []) }
        #expect(throws: KnowledgeSearchError.invalidScope) { try cache.index(pages: pages + pages, meetingIDs: [helper.meeting]) }
        #expect(throws: KnowledgeSearchError.invalidScope) {
            try cache.index(pages: pages, meetingIDs: Set((0..<17).map { _ in UUID() }))
        }
    }
}

extension KnowledgeSearchEntityCacheTests {
    /// The byte budget counts the name of the page that built a document, as before the cache existed: a claim
    /// reached from two pages is charged once, to the first page in ID order.
    @Test func theCacheAndTheIndexChargeTheSameBytes() throws {
        var cache = KnowledgeSearchEntityCache()
        let pages = try helper.pages()
        let cached = try cache.index(pages: pages, meetingIDs: [helper.meeting]).index
        let direct = try KnowledgeSearchIndex(pages: pages, meetingIDs: [helper.meeting])
        #expect(cached.documents == direct.documents)
    }
}
