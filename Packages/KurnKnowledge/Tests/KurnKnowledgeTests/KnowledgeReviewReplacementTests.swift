import Foundation
import Testing
@testable import KurnKnowledge

/// "Possible replacement" review hints (roadmap G4): listed for a person, never resolved.
struct KnowledgeReviewReplacementTests {
    let action = UUID(), sam = UUID(), priya = UUID(), project = UUID()

    private static func day(_ text: String) -> KnowledgeTemporalValue { KnowledgeTemporalValue(text: text, precision: .day)! }

    private func fact(_ predicate: KnowledgePredicate, id: UUID = UUID(), subject: UUID? = nil, object: UUID? = nil, value: KnowledgeTypedValue? = nil,
                      from: String?, to: String? = nil, polarity: KnowledgePolarity = .positive,
                      modality: KnowledgeModality = .agreed) -> KnowledgeWikiSnapshot.Fact {
        .init(id: id, subjectID: subject ?? action, predicate: predicate, objectID: object, value: value,
              qualifiers: .init(modality: modality, polarity: polarity, claimKind: .commitment, authority: .attributed,
                                confidence: .medium, review: .machineExtracted, validFrom: from.map(Self.day), validTo: to.map(Self.day)),
              source: .init(meetingID: UUID(), recordedAt: Date(timeIntervalSince1970: 1), evidence: [
                  .init(id: UUID(), recordingID: UUID(), segmentIDs: ["s1"], quote: "Synthetic passage.", startMs: 0, endMs: 1_000,
                        attributedSpeaker: "Speaker 1")]))
    }

    private func hints(_ facts: [KnowledgeWikiSnapshot.Fact]) throws -> [KnowledgeReviewHint] {
        let entities: [KnowledgeWikiSnapshot.Entity] = [
            .init(id: action, kind: .actionItem, name: "Example retention draft"), .init(id: sam, kind: .person, name: "Sam Example"),
            .init(id: priya, kind: .person, name: "Priya Example"), .init(id: project, kind: .project, name: "Example portal")
        ]
        let pages = try KnowledgeWikiProjector.project(.init(revision: 1, entities: entities, facts: facts))
        return try KnowledgeReviewProjection.hints(pages: pages).filter { $0.kind == .possibleReplacement }
    }

    @Test func aLaterAssignmentToSomeoneElseIsListedEarlierFirst() throws {
        let first = fact(.assignedTo, object: sam, from: "2026-10-05"), second = fact(.assignedTo, object: priya, from: "2026-10-19")
        let result = try hints([second, first])
        #expect(result.map(\.assertionIDs) == [[first.id, second.id]])
        #expect(try hints([first, second]) == result)
    }

    @Test func restatingTheSameAssigneeTentativeNegatedOrInferredClaimsAndUndatedOnesRaiseNothing() throws {
        let first = fact(.assignedTo, object: sam, from: "2026-10-05")
        #expect(try hints([first, fact(.assignedTo, object: sam, from: "2026-10-19")]).isEmpty)
        #expect(try hints([first, fact(.assignedTo, object: priya, from: "2026-10-19", modality: .proposed)]).isEmpty)
        #expect(try hints([first, fact(.assignedTo, object: priya, from: "2026-10-19", polarity: .negative)]).isEmpty)
        #expect(try hints([first, fact(.assignedTo, object: priya, from: "2026-10-19", modality: .inferred)]).isEmpty)
        #expect(try hints([first, fact(.assignedTo, object: priya, from: nil)]).isEmpty)
    }

    @Test func assignmentsStatedOnTheSameDayAreNotOrdered() throws {
        #expect(try hints([fact(.assignedTo, object: sam, from: "2026-10-05"), fact(.assignedTo, object: priya, from: "2026-10-05")]).isEmpty)
    }

    @Test func aSameDayRestatementNeverHidesTheHandoverBesideIt() throws {
        // Two statements on one day have no order between them, whichever ID sorts first.
        let low = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, high = UUID(uuidString: "FFFFFFFF-0000-0000-0000-000000000001")!
        for (restateID, handoverID) in [(low, high), (high, low)] {
            let first = fact(.assignedTo, object: sam, from: "2026-10-05")
            let restated = fact(.assignedTo, id: restateID, object: sam, from: "2026-10-19")
            let handover = fact(.assignedTo, id: handoverID, object: priya, from: "2026-10-19")
            #expect(try hints([first, restated, handover]).map(\.assertionIDs) == [[first.id, handover.id]])
        }
    }

    @Test func aLaterStatementMatchingAnyEarlierSameDayStatementIsARestatement() throws {
        // Sam and Priya were both named on the 5th; naming Priya again on the 19th hands nothing over.
        let sam5 = fact(.assignedTo, object: sam, from: "2026-10-05"), priya5 = fact(.assignedTo, object: priya, from: "2026-10-05")
        #expect(try hints([sam5, priya5, fact(.assignedTo, object: priya, from: "2026-10-19")]).isEmpty)
        // A third person on the 19th is listed once, against the first of the earlier day's statements by ID.
        let third = UUID()
        let later = fact(.assignedTo, object: third, from: "2026-10-19")
        let entities: [KnowledgeWikiSnapshot.Entity] = [
            .init(id: action, kind: .actionItem, name: "Example retention draft"), .init(id: sam, kind: .person, name: "Sam Example"),
            .init(id: priya, kind: .person, name: "Priya Example"), .init(id: third, kind: .person, name: "Lee Example")
        ]
        let pages = try KnowledgeWikiProjector.project(.init(revision: 1, entities: entities, facts: [sam5, priya5, later]))
        let first = [sam5.id, priya5.id].min { $0.uuidString < $1.uuidString }!
        #expect(try KnowledgeReviewProjection.hints(pages: pages).map(\.assertionIDs) == [[first, later.id]])
    }

    @Test func workOnAProjectIsNeverAReplacement() throws {
        // Discussing or relating to a project is activity, not a slot someone can hand over.
        let facts = [fact(.discusses, subject: sam, object: project, from: "2026-10-05"),
                     fact(.discusses, subject: sam, object: action, from: "2026-10-19"),
                     fact(.relatesTo, subject: priya, object: project, from: "2026-10-19")]
        #expect(try hints(facts).isEmpty)
    }

    @Test func aLaterStatusIsListedOnlyWhenItStatesItsOwnEnd() throws {
        let blocked = fact(.hasStatus, subject: project, value: .enumeration("open"), from: "2026-10-05")
        // The reducer orders an open-ended later status itself: nothing to review.
        #expect(try hints([blocked, fact(.hasStatus, subject: project, value: .enumeration("blocked"), from: "2026-10-12")]).isEmpty)
        // With a stated end, whether the earlier status resumes is a person's call.
        let paused = fact(.hasStatus, subject: project, value: .enumeration("blocked"), from: "2026-10-12", to: "2026-10-16")
        #expect(try hints([blocked, paused]).map(\.assertionIDs) == [[blocked.id, paused.id]])
        // An earlier status that had already ended before the later one began leaves nothing to resume.
        let ended = fact(.hasStatus, subject: project, value: .enumeration("open"), from: "2026-10-05", to: "2026-10-07")
        #expect(try hints([ended, paused]).isEmpty)
        let overlapping = fact(.hasStatus, subject: project, value: .enumeration("open"), from: "2026-10-05", to: "2026-10-14")
        #expect(try hints([overlapping, paused]).map(\.assertionIDs) == [[overlapping.id, paused.id]])
    }

    @Test func replacementHintsAreCappedOnTheirOwnAndSaySo() throws {
        // Alternating assignees on consecutive days: one hint per later statement.
        let count = KnowledgeReviewProjection.replacementLimit + 2
        let start = KnowledgeFixtureTimeline.date("2026-01-01")
        let facts = (0..<count).map { index in
            let day = ISO8601DateFormatter.string(from: start.addingTimeInterval(Double(index) * 86_400), timeZone: TimeZone(identifier: "UTC")!,
                                                  formatOptions: [.withFullDate])
            return fact(.assignedTo, object: index.isMultiple(of: 2) ? sam : priya, from: day)
        }
        let pages = try KnowledgeWikiProjector.project(.init(revision: 1, entities: [
            .init(id: action, kind: .actionItem, name: "Example retention draft"), .init(id: sam, kind: .person, name: "Sam Example"),
            .init(id: priya, kind: .person, name: "Priya Example")
        ], facts: facts))
        let review = try KnowledgeReviewProjection.review(pages: pages)
        #expect(review.replacementsTruncated)
        #expect(review.hints.filter { $0.kind == .possibleReplacement }.count == KnowledgeReviewProjection.replacementLimit)
        // The earliest handovers are the ones kept.
        #expect(review.hints.contains { $0.assertionIDs == [facts[0].id, facts[1].id] })
        #expect(!review.hints.contains { $0.assertionIDs.last == facts[count - 1].id })
    }

    @Test func theOwnershipFixtureRaisesExactlyTheHandoverAndNoConflict() throws {
        let timeline = try KnowledgeFixtureTimeline.load("en-ownership-handover")
        let pages = try KnowledgeWikiProjector.project(timeline.snapshot)
        let all = try KnowledgeReviewProjection.hints(pages: pages)
        let handover = [try #require(timeline.assertions["a2"]), try #require(timeline.assertions["a5"])]
        #expect(all.map(\.kind) == [.possibleReplacement])
        #expect(all.first?.assertionIDs == handover)
        // A restated owner folds into one holding, and statuses on different days are ordered, not conflicting.
        let end = KnowledgeFixtureTimeline.date("2026-10-30")
        let dana = try #require(timeline.entities["e1"]), portal = try #require(timeline.entities["e2"])
        let owner = KnowledgeTemporalReducer.state(of: dana, validAt: end, knownAt: end, claims: timeline.claims)
        let restated = Set([try #require(timeline.assertions["a1"]), try #require(timeline.assertions["a4"])])
        #expect(owner.conflicts.isEmpty)
        #expect(owner.holdings.contains { Set($0.claimIDs) == restated })
        let status = KnowledgeTemporalReducer.state(of: portal, validAt: end, knownAt: end, claims: timeline.claims)
        #expect(status.conflicts.isEmpty)
        #expect(status.holdings.contains { $0.predicate == .hasStatus && $0.value == .enumeration("ready") })
        #expect(!status.holdings.contains { $0.predicate == .hasStatus && $0.value == .enumeration("blocked") })
    }
}
