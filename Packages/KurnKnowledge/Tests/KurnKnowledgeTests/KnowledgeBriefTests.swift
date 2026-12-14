import Foundation
import Testing
@testable import KurnKnowledge

struct KnowledgeBriefTests {
    private let busy = UUID(), quiet = UUID(), person = UUID(), meetingA = UUID(), meetingB = UUID()
    private let openAction = UUID(), doneAction = UUID(), unknownAction = UUID()

    private func day(_ text: String) -> KnowledgeTemporalValue? { KnowledgeTemporalValue(text: text, precision: .day) }

    private func fact(_ subject: UUID, _ predicate: KnowledgePredicate, object: UUID? = nil, value: KnowledgeTypedValue? = nil,
                      from: KnowledgeTemporalValue? = nil, meeting: UUID? = nil, recorded: TimeInterval = 1_790_000_000)
        -> KnowledgeWikiSnapshot.Fact {
        .init(id: UUID(), subjectID: subject, predicate: predicate, objectID: object, value: value,
              qualifiers: .init(modality: .reported, polarity: .positive, claimKind: .internalStatusReport, authority: .attributed,
                                confidence: .medium, review: .machineExtracted, validFrom: from, validTo: nil),
              source: .init(meetingID: meeting ?? meetingA, recordedAt: Date(timeIntervalSince1970: recorded), evidence: [
                  .init(id: UUID(), recordingID: UUID(), segmentIDs: ["s1"], quote: "Quoted.", startMs: 0, endMs: 1_000,
                        attributedSpeaker: "Speaker 1"),
              ]))
    }

    private func entities() -> [KnowledgeWikiSnapshot.Entity] {
        [.init(id: busy, kind: .project, name: "Busy project"), .init(id: quiet, kind: .project, name: "Quiet project"),
         .init(id: person, kind: .person, name: "Avery Example"),
         .init(id: openAction, kind: .actionItem, name: "Migrate billing"),
         .init(id: doneAction, kind: .actionItem, name: "Write runbook"),
         .init(id: unknownAction, kind: .actionItem, name: "Someday")]
    }

    private func facts() -> [KnowledgeWikiSnapshot.Fact] {
        [fact(busy, .hasStatus, value: .enumeration("open"), from: day("2026-10-05")),
         fact(busy, .hasStatus, value: .enumeration("blocked"), from: day("2026-11-10"), meeting: meetingB),
         fact(busy, .relatesTo, object: quiet),
         fact(openAction, .partOf, object: busy, meeting: meetingB),
         fact(openAction, .assignedTo, object: person, from: day("2026-10-20")),
         fact(openAction, .hasStatus, value: .enumeration("proposed"), from: day("2026-10-10")),
         fact(openAction, .hasStatus, value: .enumeration("committed"), from: day("2026-10-20")),
         fact(openAction, .dueOn, value: day("2026-12-01").map { .date($0) }, from: day("2026-10-20")),
         fact(doneAction, .hasStatus, value: .enumeration("committed"), from: day("2026-10-01")),
         fact(doneAction, .hasStatus, value: .enumeration("completed"), from: day("2026-10-15")),
         fact(unknownAction, .partOf, object: busy)]
    }

    private func pages(_ facts: [KnowledgeWikiSnapshot.Fact]? = nil) throws -> [KnowledgeWikiPage] {
        try KnowledgeWikiProjector.project(.init(revision: 3, entities: entities(), facts: facts ?? self.facts()))
    }

    @Test func entitiesComeBusiestFirstWithTiesBrokenByNameThenID() throws {
        let brief = KnowledgeBrief.build(pages: try pages())
        #expect(brief.entities.first?.id == busy)
        #expect(brief.entities.map(\.claims) == brief.entities.map(\.claims).sorted(by: >))
        #expect(brief.entityCount == 6 && brief.claimCount == 11 && brief.meetingCount == 2)
        let limited = KnowledgeBrief.build(pages: try pages(), limits: .init(entities: 2, actions: 0, changes: 0))
        #expect(limited.entities.count == 2 && limited.openActions.isEmpty && limited.changes.isEmpty)
    }

    @Test func onlyActionsWithAnOpenLatestStatusAreListed() throws {
        let brief = KnowledgeBrief.build(pages: try pages())
        // Completed is closed, and an action no claim gives a status is not known to be open.
        #expect(brief.openActions.map(\.id) == [openAction])
        #expect(brief.openActions.first?.status == .committed)
        #expect(!brief.openActions.contains { $0.id == doneAction || $0.id == unknownAction })
    }

    @Test func aReopenedActionIsOpenAgain() throws {
        var all = facts()
        all.append(fact(doneAction, .hasStatus, value: .enumeration("reopened"), from: day("2026-11-12")))
        let brief = KnowledgeBrief.build(pages: try pages(all))
        #expect(brief.openActions.contains { $0.id == doneAction })
    }

    @Test func aStatusStatedForAPeriodDoesNotCloseAnActionThatIsStillOpen() throws {
        let temporary = KnowledgeWikiSnapshot.Fact(
            id: UUID(), subjectID: openAction, predicate: .hasStatus, objectID: nil, value: .enumeration("cancelled"),
            qualifiers: .init(modality: .reported, polarity: .positive, claimKind: .internalStatusReport, authority: .attributed,
                              confidence: .medium, review: .machineExtracted, validFrom: day("2026-11-10"), validTo: day("2026-11-14")),
            source: .init(meetingID: meetingB, recordedAt: Date(timeIntervalSince1970: 1_790_000_000), evidence: [
                .init(id: UUID(), recordingID: UUID(), segmentIDs: ["s1"], quote: "Quoted.", startMs: 0, endMs: 1_000,
                      attributedSpeaker: "Speaker 1"),
            ]))
        let brief = KnowledgeBrief.build(pages: try pages(facts() + [temporary]))
        #expect(brief.openActions.contains { $0.id == openAction && $0.status == .committed })
    }

    @Test func changesAreTheLatestStatedFirstAndNameTheNewOwner() throws {
        let brief = KnowledgeBrief.build(pages: try pages())
        #expect(!brief.changes.isEmpty)
        let starts = brief.changes.map { $0.stated?.bounds?.lower ?? .distantPast }
        #expect(starts == starts.sorted(by: >))
        let owner = brief.changes.first { $0.kind == .assigned }
        #expect(owner?.detail == "Avery Example" && owner?.entityName == "Migrate billing")
        #expect(KnowledgeBrief.build(pages: try pages(), limits: .init(entities: 8, actions: 5, changes: 1)).changes.count == 1)
    }

    @Test func theBriefDoesNotDependOnPageOrderOrAClock() throws {
        let forward = try pages()
        let reversed = Array(forward.reversed())
        #expect(KnowledgeBrief.build(pages: forward) == KnowledgeBrief.build(pages: reversed))
        // Recorded far in the future or the past, the same claims give the same brief.
        let later = try pages(facts().map { fact in
            KnowledgeWikiSnapshot.Fact(id: fact.id, subjectID: fact.subjectID, predicate: fact.predicate, objectID: fact.objectID,
                                       value: fact.value, qualifiers: fact.qualifiers,
                                       source: .init(meetingID: fact.source.meetingID, recordedAt: Date(timeIntervalSince1970: 4_000_000_000),
                                                     evidence: fact.source.evidence))
        })
        let a = KnowledgeBrief.build(pages: forward), b = KnowledgeBrief.build(pages: later)
        #expect(a.entities.map(\.id) == b.entities.map(\.id) && a.openActions == b.openActions)
    }

    @Test func noPagesGiveAnEmptyBriefAndZeroLimitsListNothing() throws {
        let empty = KnowledgeBrief.build(pages: [])
        #expect(empty.isEmpty && empty.entityCount == 0 && empty.claimCount == 0 && empty.meetingCount == 0)
        let none = KnowledgeBrief.build(pages: try pages(), limits: .init(entities: 0, actions: 0, changes: 0))
        #expect(none.isEmpty && none.entityCount == 6)
        #expect(KnowledgeBrief.Limits(entities: -3, actions: -1, changes: -2) == .init(entities: 0, actions: 0, changes: 0))
    }
}
