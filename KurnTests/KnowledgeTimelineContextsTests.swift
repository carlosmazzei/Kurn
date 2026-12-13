import Foundation
import KurnCore
import Testing
@testable import Kurn

struct KnowledgeTimelineContextsTests {
    private static func fact(_ entity: UUID, status: String, month: String, meeting: UUID) throws -> KnowledgeWikiSnapshot.Fact {
        let validFrom = month.isEmpty ? nil : try #require(KnowledgeTemporalValue(text: month, precision: .month))
        return KnowledgeWikiSnapshot.Fact(
            id: UUID(), subjectID: entity, predicate: .hasStatus, value: .enumeration(status),
            qualifiers: .init(modality: .reported, polarity: .positive, claimKind: .internalStatusReport, authority: .attributed,
                              confidence: .medium, review: .machineExtracted,
                              validFrom: validFrom),
            source: .init(meetingID: meeting, recordedAt: Date(timeIntervalSince1970: 1_700_000_000), evidence: [
                .init(id: UUID(), recordingID: UUID(), segmentIDs: ["s1"], quote: "quoted", startMs: 0, endMs: 500,
                      attributedSpeaker: "Speaker 1"),
            ]))
    }

    @Test func claimsAreRegroupedByTheirMeetingsContextWithoutMovingInTime() throws {
        let entity = UUID(), internalMeeting = UUID(), vendorMeeting = UUID(), orphanMeeting = UUID()
        let facts = [
            try Self.fact(entity, status: "open", month: "2026-10", meeting: internalMeeting),
            try Self.fact(entity, status: "blocked", month: "2026-10", meeting: vendorMeeting),
            try Self.fact(entity, status: "completed", month: "2026-11", meeting: vendorMeeting),
            try Self.fact(entity, status: "reopened", month: "", meeting: orphanMeeting),
        ]
        let wiki = KnowledgeWikiSnapshot(revision: 1, entities: [.init(id: entity, kind: .actionItem, name: "Example runbook")],
                                         facts: facts)
        let timeline = KnowledgeTimeline.build(pages: try KnowledgeWikiProjector.project(wiki))
        let vendor = KnowledgeBrowserContext(id: UUID(), kind: .vendorDiscussion, name: "Example vendor")
        let team = KnowledgeBrowserContext(id: UUID(), kind: .internalMeeting, name: "")
        let groups = KnowledgeTimelinePresentation.grouped(
            timeline, contexts: [internalMeeting: team, vendorMeeting: vendor])
        // Lanes follow the Graph Explorer's order: by kind, the unknown context last.
        let kinds = KnowledgeContextKind.allCases
        let expected = [team, vendor].sorted { (kinds.firstIndex(of: $0.kind) ?? 0) < (kinds.firstIndex(of: $1.kind) ?? 0) }
        #expect(groups.map(\.lane.id) == expected.compactMap { $0.id?.uuidString } + ["unknown"])
        let vendorGroup = try #require(groups.first { $0.lane.id == vendor.id?.uuidString })
        #expect(vendorGroup.lane.title == "Example vendor" && vendorGroup.lane.detail != nil)
        #expect(vendorGroup.months.map(\.month.text) == ["2026-10", "2026-11"])
        #expect(vendorGroup.months.map { $0.entries.count } == [1, 1])
        let unknown = try #require(groups.last)
        #expect(unknown.months.isEmpty && unknown.undated.count == 1)
        // Every claim is shown exactly once.
        let shown = groups.flatMap { $0.months.flatMap(\.entries) + $0.undated }.map(\.factID)
        #expect(Set(shown) == Set(facts.map(\.id)) && shown.count == facts.count)
    }

    @Test func aSingleContextYieldsOneGroup() throws {
        let entity = UUID(), meeting = UUID()
        let wiki = KnowledgeWikiSnapshot(
            revision: 1, entities: [.init(id: entity, kind: .actionItem, name: "Example runbook")],
            facts: [try Self.fact(entity, status: "open", month: "2026-10", meeting: meeting)])
        let timeline = KnowledgeTimeline.build(pages: try KnowledgeWikiProjector.project(wiki))
        #expect(KnowledgeTimelinePresentation.grouped(timeline, contexts: [:]).map(\.lane.id) == ["unknown"])
    }
}
