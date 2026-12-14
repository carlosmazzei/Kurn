import Foundation
import Testing
@testable import KurnKnowledge

/// K7.4: owner → action → due joins two stated claims and lists both as premises.
struct KnowledgeInferenceCommitmentsTests {
    private static func id(_ n: Int) -> UUID { UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", n))! }

    private static func fact(_ number: Int, _ subject: Int, _ predicate: KnowledgePredicate, object: Int? = nil,
                             due: String? = nil, from start: String? = nil, until end: String? = nil, polarity: KnowledgePolarity = .positive,
                             modality: KnowledgeModality = .agreed) -> KnowledgeWikiSnapshot.Fact {
        let qualifiers = KnowledgeWikiSnapshot.Qualifiers(
            modality: modality, polarity: polarity, claimKind: .commitment, authority: .attributed,
            confidence: .high, review: .machineExtracted,
            validFrom: start.flatMap { KnowledgeTemporalValue(text: $0, precision: .day) },
            validTo: end.flatMap { KnowledgeTemporalValue(text: $0, precision: .day) })
        let value = due.flatMap { KnowledgeTemporalValue(text: $0, precision: .day) }.map(KnowledgeTypedValue.date)
        return KnowledgeWikiSnapshot.Fact(
            id: id(number), subjectID: id(subject), predicate: predicate, objectID: object.map(id), value: value,
            qualifiers: qualifiers, source: .init(meetingID: id(900), recordedAt: Date(timeIntervalSince1970: 0), evidence: []))
    }

    @Test func anAssignedActionWithADueDateNamesItsOwnerAndTheDate() {
        let result = KnowledgeInference.deriveCommitments(from: [
            Self.fact(101, 1, .assignedTo, object: 2), Self.fact(102, 1, .dueOn, due: "2026-12-01")
        ])
        #expect(result.commitments.count == 1)
        let commitment = result.commitments.first
        #expect(commitment?.ownerID == Self.id(2) && commitment?.actionID == Self.id(1))
        #expect(commitment?.due.text == "2026-12-01")
        #expect(commitment?.premiseFactIDs == [Self.id(101), Self.id(102)])
        #expect(commitment?.modality == .inferred)
    }

    @Test func ownsReadsTheOtherWayRound() {
        let result = KnowledgeInference.deriveCommitments(from: [
            Self.fact(101, 2, .owns, object: 1), Self.fact(102, 1, .dueOn, due: "2026-12-01")
        ])
        #expect(result.commitments.first?.ownerID == Self.id(2))
        #expect(result.commitments.first?.actionID == Self.id(1))
    }

    @Test func weakClaimsAreNotPremises() {
        let due = Self.fact(102, 1, .dueOn, due: "2026-12-01")
        let weakOwners: [KnowledgeWikiSnapshot.Fact] = [
            Self.fact(101, 1, .assignedTo, object: 2, polarity: .negative),
            Self.fact(101, 1, .assignedTo, object: 2, modality: .proposed),
            Self.fact(101, 1, .assignedTo, object: 2, modality: .inferred)
        ]
        for owner in weakOwners { #expect(KnowledgeInference.deriveCommitments(from: [owner, due]).commitments.isEmpty) }
        let owner = Self.fact(101, 1, .assignedTo, object: 2)
        let weakDue = Self.fact(102, 1, .dueOn, due: "2026-12-01", modality: .hypothetical)
        #expect(KnowledgeInference.deriveCommitments(from: [owner, weakDue]).commitments.isEmpty)
    }

    @Test func aMovedDeadlineGivesEveryDateNotAChosenOne() {
        let result = KnowledgeInference.deriveCommitments(from: [
            Self.fact(101, 1, .assignedTo, object: 2),
            Self.fact(103, 1, .dueOn, due: "2026-12-15"), Self.fact(102, 1, .dueOn, due: "2026-12-01")
        ])
        #expect(result.commitments.map(\.due.text) == ["2026-12-01", "2026-12-15"])
    }

    @Test func anActionWithoutAnOwnerOrADateDerivesNothing() {
        #expect(KnowledgeInference.deriveCommitments(from: [Self.fact(101, 1, .assignedTo, object: 2)]).commitments.isEmpty)
        #expect(KnowledgeInference.deriveCommitments(from: [Self.fact(102, 1, .dueOn, due: "2026-12-01")]).commitments.isEmpty)
    }

    @Test func theOutputIsTheSameInAnyOrder() {
        let facts = [Self.fact(101, 1, .assignedTo, object: 2), Self.fact(102, 1, .dueOn, due: "2026-12-01"),
                     Self.fact(103, 3, .owns, object: 4), Self.fact(104, 4, .dueOn, due: "2026-11-30")]
        #expect(KnowledgeInference.deriveCommitments(from: facts) == KnowledgeInference.deriveCommitments(from: facts.reversed()))
    }

    @Test func aCrowdedActionIsMarkedTruncatedAtTheBound() {
        var facts: [KnowledgeWikiSnapshot.Fact] = []
        for owner in 0..<21 { facts.append(Self.fact(1000 + owner, 1, .assignedTo, object: 100 + owner)) }
        for day in 1...20 { facts.append(Self.fact(2000 + day, 1, .dueOn, due: String(format: "2026-12-%02d", day))) }
        let result = KnowledgeInference.deriveCommitments(from: facts)
        #expect(result.isTruncated)
        #expect(result.commitments.count == KnowledgeInference.maximumEdges)
    }

    @Test func aClaimRepeatedOnTwoPagesCountsOnce() {
        let owner = Self.fact(101, 1, .assignedTo, object: 2)
        let due = Self.fact(102, 1, .dueOn, due: "2026-12-01")
        let result = KnowledgeInference.deriveCommitments(from: [owner, due, owner, due])
        #expect(result.commitments.count == 1)
    }

    @Test func selfOwnershipAndNonDateDueValuesDeriveNothing() {
        let selfOwned = [Self.fact(101, 1, .assignedTo, object: 1), Self.fact(103, 1, .owns, object: 1),
                         Self.fact(102, 1, .dueOn, due: "2026-12-01")]
        #expect(KnowledgeInference.deriveCommitments(from: selfOwned).commitments.isEmpty)
        // A due claim without a date value is not a date.
        let noDate = [Self.fact(101, 1, .assignedTo, object: 2), Self.fact(102, 1, .dueOn)]
        #expect(KnowledgeInference.deriveCommitments(from: noDate).commitments.isEmpty)
    }

    @Test func aLaterAssignmentAndALaterDateReplaceTheEarlierOnes() {
        let facts = [
            Self.fact(101, 1, .assignedTo, object: 2, from: "2026-10-05"),
            Self.fact(102, 1, .assignedTo, object: 3, from: "2026-10-20"),
            Self.fact(103, 1, .dueOn, due: "2026-10-09", from: "2026-10-05"),
            Self.fact(104, 1, .dueOn, due: "2026-11-06", from: "2026-10-20")
        ]
        #expect(KnowledgeInference.deriveCommitments(from: facts).commitments.count == 4)
        let current = KnowledgeInference.deriveCurrentCommitments(from: facts)
        #expect(current.commitments.count == 1)
        #expect(current.commitments.first?.ownerID == Self.id(3))
        #expect(current.commitments.first?.due.text == "2026-11-06")
        #expect(current.commitments.first?.premiseFactIDs == [Self.id(102), Self.id(104)])
    }

    @Test func undatedClaimsAreNeverNarrowedAway() {
        let facts = [
            Self.fact(101, 1, .assignedTo, object: 2), Self.fact(102, 1, .assignedTo, object: 3, from: "2026-10-20"),
            Self.fact(103, 1, .dueOn, due: "2026-11-06", from: "2026-10-20")
        ]
        let current = KnowledgeInference.deriveCurrentCommitments(from: facts)
        #expect(current.commitments.map(\.ownerID) == [Self.id(2), Self.id(3)])
    }

    @Test func theSameOwnerStatedTwiceOrAtTheSameStartIsNotReplaced() {
        // assignedTo and owns name one person; two different people from the same day stay side by side.
        let same = [
            Self.fact(101, 1, .assignedTo, object: 2, from: "2026-10-05"), Self.fact(102, 2, .owns, object: 1, from: "2026-10-20"),
            Self.fact(103, 1, .dueOn, due: "2026-11-06")
        ]
        #expect(KnowledgeInference.deriveCurrentCommitments(from: same).commitments.count == 2)
        let together = [
            Self.fact(101, 1, .assignedTo, object: 2, from: "2026-10-05"), Self.fact(102, 1, .assignedTo, object: 3, from: "2026-10-05"),
            Self.fact(103, 1, .dueOn, due: "2026-11-06")
        ]
        #expect(KnowledgeInference.deriveCurrentCommitments(from: together).commitments.count == 2)
    }

    @Test func theInputOrderDecidesNothing() {
        let facts = [
            Self.fact(101, 1, .assignedTo, object: 2, from: "2026-10-05"), Self.fact(102, 1, .assignedTo, object: 3, from: "2026-10-20"),
            Self.fact(103, 1, .dueOn, due: "2026-11-06", from: "2026-10-20")
        ]
        #expect(KnowledgeInference.deriveCurrentCommitments(from: facts)
            == KnowledgeInference.deriveCurrentCommitments(from: Array(facts.reversed())))
    }

    @Test func aClaimWithAStatedEndReplacesNothing() {
        // Person 3 covers for a week; the derivation reads no date, so person 2 stays an owner too.
        let facts = [
            Self.fact(101, 1, .assignedTo, object: 2, from: "2026-10-05"),
            Self.fact(102, 1, .assignedTo, object: 3, from: "2026-10-20", until: "2026-10-27"),
            Self.fact(103, 1, .dueOn, due: "2026-11-06")
        ]
        let current = KnowledgeInference.deriveCurrentCommitments(from: facts)
        #expect(current.commitments.map(\.ownerID) == [Self.id(2), Self.id(3)])
    }

    @Test func aClaimWithAStatedEndCanStillBeReplacedByAnOpenOne() {
        let facts = [
            Self.fact(101, 1, .assignedTo, object: 2, from: "2026-10-05", until: "2026-10-12"),
            Self.fact(102, 1, .assignedTo, object: 3, from: "2026-10-20"),
            Self.fact(103, 1, .dueOn, due: "2026-11-06")
        ]
        let current = KnowledgeInference.deriveCurrentCommitments(from: facts)
        #expect(current.commitments.map(\.ownerID) == [Self.id(3)])
    }
}
