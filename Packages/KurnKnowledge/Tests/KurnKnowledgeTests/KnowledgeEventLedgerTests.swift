import Foundation
import Testing
@testable import KurnKnowledge

/// K7.2: the stored events equal a fresh derivation after reconciliation.
struct KnowledgeEventLedgerTests {
    private static func date(_ text: String) -> Date { KnowledgeFixtureTimeline.date(text) }
    private static let later = date("2026-12-31")

    private func derive(_ line: KnowledgeFixtureTimeline, claims: [KnowledgeTemporalClaim]? = nil, knownAt: Date = later)
        throws -> [KnowledgeEventDerivation.Event] {
        let action = try #require(line.entities["e1"])
        return KnowledgeEventDerivation.derive(entityID: action, lifecycle: .action, knownAt: knownAt, claims: claims ?? line.claims)
    }

    @Test func theStableIDIsAPureFunctionOfTheKeyAndAVersion5ShapedUUID() throws {
        let line = try KnowledgeFixtureTimeline.load("en-moved-deadline")
        let events = try derive(line)
        #expect(events.map(\.stableID) == events.map { KnowledgeEventLedger.stableID(for: $0.key) })
        #expect(Set(events.map(\.stableID)).count == events.count)
        let bytes = events[0].stableID.uuid
        #expect(bytes.6 >> 4 == 5 && bytes.8 >> 6 == 0b10)
        #expect(KnowledgeEventLedger.stableID(for: "a") != KnowledgeEventLedger.stableID(for: "b"))
    }

    @Test func aFirstReconciliationInsertsEverythingAndARepeatChangesNothing() throws {
        let events = try derive(KnowledgeFixtureTimeline.load("en-moved-deadline"))
        let first = KnowledgeEventLedger.plan(stored: [], derived: events)
        #expect(first.insert == events && first.delete.isEmpty)
        let again = KnowledgeEventLedger.plan(stored: Set(events.map(\.stableID)), derived: events)
        #expect(again.isEmpty)
    }

    @Test func aRetractionDeletesItsEventsAndKeepsTheRest() throws {
        let line = try KnowledgeFixtureTimeline.load("en-moved-deadline")
        let before = try derive(line)
        let retracted = try #require(line.assertions["a5"])
        let claims = line.claims.map { claim in
            claim.id == retracted
                ? KnowledgeTemporalClaim(id: claim.id, subjectID: claim.subjectID, predicate: claim.predicate,
                                         objectID: claim.objectID, value: claim.value, polarity: claim.polarity,
                                         modality: claim.modality, validFrom: claim.validFrom, recordedAt: claim.recordedAt,
                                         retractedAt: Self.date("2026-11-25"), observedAt: claim.observedAt)
                : claim
        }
        let after = try derive(line, claims: claims)
        let plan = KnowledgeEventLedger.plan(stored: Set(before.map(\.stableID)), derived: after)
        #expect(plan.insert.isEmpty)
        let gone = before.filter { $0.claimIDs.contains(retracted) }
        #expect(!gone.isEmpty && Set(plan.delete) == Set(gone.map(\.stableID)))
    }

    @Test func aConfirmationThatJoinsAChangeReplacesItsRowAndAnUnrelatedRowSurvives() throws {
        let line = try KnowledgeFixtureTimeline.load("en-moved-deadline")
        let before = try derive(line)
        let a3 = try #require(line.assertions["a3"])
        let confirmation = KnowledgeTemporalClaim(
            id: UUID(), subjectID: try #require(line.entities["e1"]), predicate: .dueOn,
            value: .date(KnowledgeFixtureTimeline.day("2026-10-16")), modality: .agreed,
            validFrom: KnowledgeFixtureTimeline.day("2026-10-08"), recordedAt: Self.date("2026-12-01"))
        let after = try derive(line, claims: line.claims + [confirmation])
        let plan = KnowledgeEventLedger.plan(stored: Set(before.map(\.stableID)), derived: after)
        // The change names its claims, so a new claim for the same change is a new identity for it.
        #expect(plan.insert.count == 1 && plan.insert[0].claimIDs.contains(confirmation.id))
        #expect(plan.delete == before.filter { $0.claimIDs == [a3] }.map(\.stableID))
    }

    @Test func derivedDuplicatesAreInsertedOnce() throws {
        let event = try #require(derive(KnowledgeFixtureTimeline.load("en-moved-deadline")).first)
        #expect(KnowledgeEventLedger.plan(stored: [], derived: [event, event]).insert == [event])
    }

    @Test func anEventWhoseShownContentChangesWithUnchangedClaimsIsReplacedNotKept() throws {
        let line = try KnowledgeFixtureTimeline.load("en-moved-deadline")
        let before = try derive(line)
        let a3 = try #require(line.assertions["a3"]), a5 = try #require(line.assertions["a5"])
        // Without the intermediate date the last due date replaces October 9, not October 16.
        let after = try derive(line, claims: line.claims.filter { $0.id != a3 })
        let plan = KnowledgeEventLedger.plan(stored: Set(before.map(\.stableID)), derived: after)
        let oldLast = try #require(before.first { $0.claimIDs == [a5] })
        let newLast = try #require(after.first { $0.claimIDs == [a5] })
        #expect(oldLast.previous == "2026-10-16" && newLast.previous == "2026-10-09")
        #expect(oldLast.stableID != newLast.stableID)
        #expect(plan.insert == [newLast])
        #expect(Set(plan.delete) == Set(before.filter { $0.claimIDs == [a3] || $0.claimIDs == [a5] }.map(\.stableID)))
    }
}
