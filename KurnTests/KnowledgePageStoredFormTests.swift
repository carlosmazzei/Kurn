import Foundation
import KurnCore
import KurnKnowledge
import Testing
@testable import Kurn

/// K8.3: a stored page is bounded instead of blocking the publication of every other page.
struct KnowledgePageStoredFormTests {
    private static func page(claims count: Int, quoteBytes: Int = 20) throws -> KnowledgeWikiPage {
        let entity = UUID()
        let quote = String(repeating: "q", count: quoteBytes)
        let facts = (0..<count).map { _ in
            KnowledgeWikiSnapshot.Fact(
                id: UUID(), subjectID: entity, predicate: .hasStatus, value: .enumeration("open"),
                qualifiers: .init(modality: .reported, polarity: .positive, claimKind: .internalStatusReport, authority: .attributed,
                                  confidence: .medium, review: .machineExtracted),
                source: .init(meetingID: UUID(), recordedAt: Date(timeIntervalSince1970: 1_790_000_000), evidence: [
                    .init(id: UUID(), recordingID: UUID(), segmentIDs: ["s1"], quote: quote, startMs: 0, endMs: 500,
                          attributedSpeaker: "Speaker 1"),
                ]))
        }
        let wiki = KnowledgeWikiSnapshot(revision: 2, entities: [.init(id: entity, kind: .project, name: "Example portal")], facts: facts)
        return try #require(try KnowledgeWikiProjector.project(wiki).first)
    }

    @Test func aPageWithinTheLimitsIsStoredWhole() throws {
        let page = try Self.page(claims: 3)
        let form = try KnowledgePageRows.storedForm(page)
        #expect(form.page == page && form.page.omittedClaims == nil)
        #expect(try KnowledgePageDigest.of(form.page) == KnowledgePageDigest.of(page))
        let decoded = try #require(JSONStorage.decodeAuthoritative(KnowledgeWikiPage.self, from: form.data).decodedValue)
        #expect(decoded == page)
    }

    @Test func aPageWithMoreClaimsThanTheLimitKeepsTheFirstOnesAndCountsTheRest() throws {
        let page = try Self.page(claims: KnowledgeWikiPage.storedEntryLimit + 25)
        let form = try KnowledgePageRows.storedForm(page)
        #expect(form.page.sections.flatMap(\.entries).count == KnowledgeWikiPage.storedEntryLimit)
        #expect(form.page.omittedClaims == 25 && form.page.claimCount == page.claimCount)
        // The bounded form is deterministic and its digest says it is bounded, so the read path can tell it is current.
        #expect(try KnowledgePageDigest.of(try KnowledgePageRows.storedForm(page).page) == KnowledgePageDigest.of(form.page))
        #expect(try KnowledgePageDigest.of(form.page) != KnowledgePageDigest.of(page))
        let decoded = try #require(JSONStorage.decodeAuthoritative(KnowledgeWikiPage.self, from: form.data).decodedValue)
        #expect(try KnowledgePageDigest.of(decoded) == KnowledgePageDigest.of(form.page))
    }

    @Test func aPageTooBigInBytesIsHalvedUntilItFitsAndRefusedOnlyWhenOneClaimDoesNot() throws {
        let megabyte = 1_024 * 1_024
        let big = try Self.page(claims: 3, quoteBytes: 5 * megabyte)
        let form = try KnowledgePageRows.storedForm(big)
        #expect(form.data.count <= KnowledgePageRows.pageByteLimit)
        #expect(form.page.sections.flatMap(\.entries).count == 1 && form.page.omittedClaims == 2)
        let huge = try Self.page(claims: 1, quoteBytes: 9 * megabyte)
        #expect(throws: KnowledgeWikiProjectionError.self) { try KnowledgePageRows.storedForm(huge) }
    }
}
