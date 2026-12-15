import Foundation
import KurnCore
import KurnKnowledge
import Testing
@testable import Kurn

/// K8.5: the meetings a library page was said in, bounded to the scoped reader's set.
struct KnowledgeLibraryExploreTests {
    private let entityID = UUID()

    private func fact(meeting: UUID, recorded: Date) -> KnowledgeWikiSnapshot.Fact {
        .init(id: UUID(), subjectID: entityID, predicate: .hasStatus, value: .enumeration("open"),
              qualifiers: .init(modality: .reported, polarity: .positive, claimKind: .internalStatusReport,
                                authority: .attributed, confidence: .medium, review: .machineExtracted),
              source: .init(meetingID: meeting, recordedAt: recorded, observedAt: recorded,
                            evidence: [.init(id: UUID(), recordingID: UUID(), segmentIDs: ["s1"], quote: "q",
                                             startMs: 0, endMs: 1, attributedSpeaker: "S")]))
    }

    private func page(facts: [KnowledgeWikiSnapshot.Fact]) throws -> KnowledgeWikiPage {
        try #require(KnowledgeWikiProjector.project(KnowledgeWikiSnapshot(
            revision: 1, entities: [.init(id: entityID, kind: .project, name: "Example portal")],
            facts: facts)).first)
    }

    @Test func anEmptyPageHasNoScope() throws {
        let json = """
            {"entity":{"id":"\(entityID.uuidString)","kind":"project","name":"Example portal","aliases":[]},
             "revision":1,"sections":[],"narrative":null}
            """
        let page = try JSONDecoder().decode(KnowledgeWikiPage.self, from: Data(json.utf8))
        let scope = KnowledgeLibraryExplore.scope(for: page)
        #expect(scope.meetingIDs.isEmpty && scope.omitted == 0)
    }

    @Test func theScopeKeepsTheNewestRecordedMeetings() throws {
        let older = UUID(), newer = UUID(), uncited = UUID()
        let page = try page(facts: [fact(meeting: older, recorded: Date(timeIntervalSince1970: 1_790_000_000)),
                                    fact(meeting: newer, recorded: Date(timeIntervalSince1970: 1_790_100_000))])
        let scope = KnowledgeLibraryExplore.scope(for: page, limit: 1)
        #expect(scope.meetingIDs == [newer])
        #expect(scope.omitted == 1)
        #expect(!scope.meetingIDs.contains(uncited))
    }

    @Test func equalDatesKeepADeterministicOrder() throws {
        let recorded = Date(timeIntervalSince1970: 1_790_000_000)
        let first = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let second = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
        let page = try page(facts: [fact(meeting: second, recorded: recorded),
                                    fact(meeting: first, recorded: recorded)])
        let scope = KnowledgeLibraryExplore.scope(for: page, limit: 1)
        #expect(scope.meetingIDs == [first])
        #expect(scope.omitted == 1)
    }

    @Test func aPageSpanningMoreMeetingsThanTheLimitKeepsTheNewestAndCountsTheRest() throws {
        var meetings: [UUID] = []
        var facts: [KnowledgeWikiSnapshot.Fact] = []
        for index in 0..<18 {
            let meeting = UUID()
            meetings.append(meeting)
            facts.append(fact(meeting: meeting, recorded: Date(timeIntervalSince1970: 1_790_000_000 + Double(index) * 86_400)))
        }
        let page = try page(facts: facts)
        let scope = KnowledgeLibraryExplore.scope(for: page)
        #expect(scope.meetingIDs == Set(meetings.suffix(KnowledgeSourceSet.maximumMeetings)))
        #expect(scope.omitted == 18 - KnowledgeSourceSet.maximumMeetings)
        #expect(scope.meetingIDs.isSubset(of: Set(meetings)))
    }
}
