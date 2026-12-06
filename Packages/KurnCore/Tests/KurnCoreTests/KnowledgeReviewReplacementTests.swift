import Foundation
import Testing
@testable import KurnCore

/// "Possible replacement" review hints (roadmap G4): listed for a person, never resolved.
struct KnowledgeReviewReplacementTests {
    let action = UUID(), sam = UUID(), priya = UUID(), project = UUID()

    private static func day(_ text: String) -> KnowledgeTemporalValue { KnowledgeTemporalValue(text: text, precision: .day)! }

    private func fact(_ predicate: KnowledgePredicate, subject: UUID? = nil, object: UUID? = nil, value: KnowledgeTypedValue? = nil,
                      from: String?, to: String? = nil, polarity: KnowledgePolarity = .positive,
                      modality: KnowledgeModality = .agreed) -> KnowledgeWikiSnapshot.Fact {
        .init(id: UUID(), subjectID: subject ?? action, predicate: predicate, objectID: object, value: value,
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
