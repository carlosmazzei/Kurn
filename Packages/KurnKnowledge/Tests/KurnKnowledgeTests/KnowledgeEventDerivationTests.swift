import Foundation
import Testing
@testable import KurnKnowledge

/// K7.2: the dated changes of an entity derived from the claims known at a transaction time.
struct KnowledgeEventDerivationTests {
    private typealias Timeline = KnowledgeFixtureTimeline
    private static func date(_ text: String) -> Date { Timeline.date(text) }
    private static func day(_ text: String) -> KnowledgeTemporalValue { Timeline.day(text) }
    private static let later = date("2026-12-31")

    private struct Row: Equatable {
        let kind: KnowledgeEventKind
        let detail: String
        let previous: String?
    }

    private static func rows(_ events: [KnowledgeEventDerivation.Event]) -> [Row] {
        events.map { Row(kind: $0.kind, detail: $0.detail, previous: $0.previous) }
    }

    @Test func aMovedDeadlineAndAHandoverAreDatedChangesInStatedOrder() throws {
        let line = try Timeline.load("en-moved-deadline")
        let action = try #require(line.entities["e1"])
        let maria = try #require(line.entities["e2"]).uuidString, lee = try #require(line.entities["e4"]).uuidString
        let events = KnowledgeEventDerivation.derive(entityID: action, lifecycle: .action, knownAt: Self.later, claims: line.claims)
        #expect(Self.rows(events) == [
            Row(kind: .assigned, detail: maria, previous: nil),
            Row(kind: .dueDateChanged, detail: "2026-10-09", previous: nil),
            Row(kind: .dueDateChanged, detail: "2026-10-16", previous: "2026-10-09"),
            Row(kind: .assigned, detail: lee, previous: maria),
            Row(kind: .dueDateChanged, detail: "2026-11-06", previous: "2026-10-16")
        ])
        #expect(events.map(\.occurredAt) == [Self.day("2026-10-05"), Self.day("2026-10-05"), Self.day("2026-10-08"),
                                              Self.day("2026-10-20"), Self.day("2026-10-20")])
        #expect(events[2].claimIDs == [try #require(line.assertions["a3"])])
        #expect(events.allSatisfy { !$0.isLate })
    }

    @Test func aDecisionsLifecycleBecomesStatusChangesAndASupersession() throws {
        let line = try Timeline.load("pt-provisioning-timeline")
        let thread = try #require(line.entities["e2"])
        let events = KnowledgeEventDerivation.derive(entityID: thread, lifecycle: .decision, knownAt: Self.later, claims: line.claims)
        #expect(Self.rows(events) == [
            Row(kind: .statusChanged, detail: "proposed", previous: nil),
            Row(kind: .statusChanged, detail: "approved", previous: "proposed"),
            Row(kind: .statusChanged, detail: "revised", previous: "approved"),
            Row(kind: .superseded, detail: "superseded", previous: "revised")
        ])
        #expect(events.last?.claimIDs == [try #require(line.assertions["a8"])])
        // Known before the superseding meeting was imported, the last event does not exist yet.
        let earlier = KnowledgeEventDerivation.derive(entityID: thread, lifecycle: .decision,
                                                      knownAt: Self.date("2026-11-10T13:00:00Z"), claims: line.claims)
        #expect(earlier.count == 3 && earlier.allSatisfy { $0.kind == .statusChanged })
    }

    @Test func aRetractedClaimDropsItsEventsOnTheNextDerivation() throws {
        let line = try Timeline.load("en-moved-deadline")
        let action = try #require(line.entities["e1"])
        let retracted = try #require(line.assertions["a5"])
        let claims = line.claims.map { claim in
            claim.id == retracted
                ? KnowledgeTemporalClaim(id: claim.id, subjectID: claim.subjectID, predicate: claim.predicate,
                                         objectID: claim.objectID, value: claim.value, polarity: claim.polarity,
                                         modality: claim.modality, validFrom: claim.validFrom, recordedAt: claim.recordedAt,
                                         retractedAt: Self.date("2026-11-25"), observedAt: claim.observedAt)
                : claim
        }
        let before = KnowledgeEventDerivation.derive(entityID: action, lifecycle: .action, knownAt: Self.date("2026-11-21"), claims: claims)
        let after = KnowledgeEventDerivation.derive(entityID: action, lifecycle: .action, knownAt: Self.later, claims: claims)
        #expect(before.contains { $0.detail == "2026-11-06" })
        #expect(!after.contains { $0.detail == "2026-11-06" })
        #expect(after.count == before.count - 1)
    }

    @Test func theOutputDoesNotDependOnTheOrderOfTheClaims() throws {
        let line = try Timeline.load("en-moved-deadline")
        let action = try #require(line.entities["e1"])
        let forward = KnowledgeEventDerivation.derive(entityID: action, lifecycle: .action, knownAt: Self.later, claims: line.claims)
        let backward = KnowledgeEventDerivation.derive(entityID: action, lifecycle: .action, knownAt: Self.later,
                                                       claims: Array(line.claims.reversed()))
        #expect(forward == backward)
        #expect(Set(forward.map(\.key)).count == forward.count)
    }

    @Test func tentativeNegatedAndUndatedClaimsStateNoChange() {
        let action = UUID(), person = UUID(), recorded = Self.date("2026-01-01")
        func due(_ text: String, modality: KnowledgeModality = .agreed, polarity: KnowledgePolarity = .positive,
                 from: KnowledgeTemporalValue? = Self.day("2026-02-01")) -> KnowledgeTemporalClaim {
            KnowledgeTemporalClaim(id: UUID(), subjectID: action, predicate: .dueOn,
                                   value: .date(Self.day(text)), polarity: polarity, modality: modality,
                                   validFrom: from, recordedAt: recorded)
        }
        let claims = [
            due("2026-03-01", modality: .proposed), due("2026-03-02", modality: .hypothetical),
            due("2026-03-03", polarity: .negative), due("2026-03-04", from: nil),
            KnowledgeTemporalClaim(id: UUID(), subjectID: action, predicate: .assignedTo, objectID: person, modality: .disputed,
                                   validFrom: Self.day("2026-02-01"), recordedAt: recorded)
        ]
        #expect(KnowledgeEventDerivation.derive(entityID: action, lifecycle: .action, knownAt: Self.later, claims: claims).isEmpty)
    }

    @Test func ownershipStatedFromEitherSideOfOneAssigneeIsOneChange() {
        let action = UUID(), person = UUID(), recorded = Self.date("2026-01-01"), start = Self.day("2026-02-01")
        let assigned = KnowledgeTemporalClaim(id: UUID(), subjectID: action, predicate: .assignedTo, objectID: person,
                                              modality: .agreed, validFrom: start, recordedAt: recorded)
        let owns = KnowledgeTemporalClaim(id: UUID(), subjectID: person, predicate: .owns, objectID: action,
                                          modality: .agreed, validFrom: start, recordedAt: recorded)
        let events = KnowledgeEventDerivation.derive(entityID: action, lifecycle: .action, knownAt: Self.later, claims: [owns, assigned])
        #expect(events.count == 1)
        #expect(events.first?.claimIDs == [assigned.id, owns.id].sorted { $0.uuidString < $1.uuidString })
        #expect(events.first?.detail == person.uuidString)
    }

    @Test func aChangeStatedForAnEarlierDayThanItsRecordingIsLate() {
        let action = UUID()
        func completed(recordedOn recorded: String) -> [KnowledgeEventDerivation.Event] {
            let claim = KnowledgeTemporalClaim(id: UUID(), subjectID: action, predicate: .hasStatus,
                                               value: .enumeration("completed"), modality: .agreed,
                                               validFrom: Self.day("2026-10-01"), recordedAt: Self.date(recorded))
            return KnowledgeEventDerivation.derive(entityID: action, lifecycle: .action, knownAt: Self.later, claims: [claim])
        }
        #expect(completed(recordedOn: "2026-11-14T10:00:00Z").first?.isLate == true)
        #expect(completed(recordedOn: "2026-10-01T10:00:00Z").first?.isLate == false)
    }

    @Test func anEntityWithoutALifecycleHasNoStatusEvents() throws {
        let line = try Timeline.load("pt-provisioning-timeline")
        let project = try #require(line.entities["e1"])
        let events = KnowledgeEventDerivation.derive(entityID: project, lifecycle: nil, knownAt: Self.later, claims: line.claims)
        #expect(Self.rows(events) == [Row(kind: .dueDateChanged, detail: "2026-10", previous: nil)])
    }

    @Test func lifecycleOrderSurvivesAMonthStatedCompletionAfterADayStatedCommitment() throws {
        let item = UUID(), recorded = Self.date("2026-01-01")
        func status(_ raw: String, _ stated: KnowledgeTemporalValue) -> KnowledgeTemporalClaim {
            KnowledgeTemporalClaim(id: UUID(), subjectID: item, predicate: .hasStatus, value: .enumeration(raw),
                                   modality: .agreed, validFrom: stated, recordedAt: recorded)
        }
        let november = try #require(KnowledgeTemporalValue(text: "2026-11", precision: .month))
        let claims = [status("completed", november), status("committed", Self.day("2026-11-03"))]
        let events = KnowledgeEventDerivation.derive(entityID: item, lifecycle: .action, knownAt: Self.later, claims: claims)
        #expect(Self.rows(events) == [Row(kind: .statusChanged, detail: "committed", previous: nil),
                                      Row(kind: .statusChanged, detail: "completed", previous: "committed")])
    }

    @Test func aLaterConfirmationDoesNotMakeTheOriginalChangeLate() {
        let action = UUID(), due = Self.day("2026-10-09")
        func claim(recorded: String) -> KnowledgeTemporalClaim {
            KnowledgeTemporalClaim(id: UUID(), subjectID: action, predicate: .dueOn, value: .date(due), modality: .agreed,
                                   validFrom: Self.day("2026-10-01"), recordedAt: Self.date(recorded))
        }
        let events = KnowledgeEventDerivation.derive(
            entityID: action, lifecycle: .action, knownAt: Self.later,
            claims: [claim(recorded: "2026-10-01T10:00:00Z"), claim(recorded: "2026-10-02T10:00:00Z")])
        #expect(events.count == 1)
        #expect(events.first?.recordedAt == Self.date("2026-10-01T10:00:00Z"))
        #expect(events.first?.isLate == false)
    }

    @Test func ownersStatedForTheSameDayAreNotAHandoverAndACoverStatesNoChange() {
        let action = UUID(), first = UUID(), second = UUID(), cover = UUID(), recorded = Self.date("2026-01-01")
        func assigned(_ owner: UUID, from: String, until: String? = nil) -> KnowledgeTemporalClaim {
            KnowledgeTemporalClaim(id: UUID(), subjectID: action, predicate: .assignedTo, objectID: owner, modality: .agreed,
                                   validFrom: Self.day(from), validTo: until.map(Self.day), recordedAt: recorded)
        }
        let events = KnowledgeEventDerivation.derive(
            entityID: action, lifecycle: .action, knownAt: Self.later,
            claims: [assigned(first, from: "2026-02-01"), assigned(second, from: "2026-02-01"),
                     assigned(cover, from: "2026-03-01", until: "2026-03-08")])
        #expect(events.count == 2)
        #expect(Set(events.map(\.detail)) == [first.uuidString, second.uuidString])
        #expect(events.allSatisfy { $0.previous == nil })
    }

    @Test func anEarlierStartLearnedLaterMakesTheChangeLate() {
        let action = UUID(), due = Self.day("2026-10-09")
        func claim(from: String, recorded: String) -> KnowledgeTemporalClaim {
            KnowledgeTemporalClaim(id: UUID(), subjectID: action, predicate: .dueOn, value: .date(due), modality: .agreed,
                                   validFrom: Self.day(from), recordedAt: Self.date(recorded))
        }
        let events = KnowledgeEventDerivation.derive(
            entityID: action, lifecycle: .action, knownAt: Self.later,
            claims: [claim(from: "2026-10-05", recorded: "2026-09-28T10:00:00Z"),
                     claim(from: "2026-10-01", recorded: "2026-10-03T10:00:00Z")])
        #expect(events.count == 1)
        #expect(events.first?.occurredAt == Self.day("2026-10-01"))
        #expect(events.first?.recordedAt == Self.date("2026-10-03T10:00:00Z"))
        #expect(events.first?.isLate == true)
    }

    @Test func theSameStartAtTwoPrecisionsIsSettledByTheFinerStatementNotByTheID() throws {
        let action = UUID(), recorded = Self.date("2026-01-01")
        let october = try #require(KnowledgeTemporalValue(text: "2026-10", precision: .month))
        func due(_ text: String, from stated: KnowledgeTemporalValue) -> KnowledgeTemporalClaim {
            KnowledgeTemporalClaim(id: UUID(), subjectID: action, predicate: .dueOn, value: .date(Self.day(text)),
                                   modality: .agreed, validFrom: stated, recordedAt: recorded)
        }
        let month = due("2026-11-01", from: october), exactDay = due("2026-11-01", from: Self.day("2026-10-01"))
        for claims in [[month, exactDay], [exactDay, month]] {
            let events = KnowledgeEventDerivation.derive(entityID: action, lifecycle: .action, knownAt: Self.later, claims: claims)
            #expect(events.count == 1)
            #expect(events.first?.occurredAt == Self.day("2026-10-01"))
        }
    }

    @Test func aStatusEventIsFirstKnownWhenAClaimStatingItsShownStartWasRecorded() {
        let item = UUID()
        func status(from: String, recorded: String) -> KnowledgeTemporalClaim {
            KnowledgeTemporalClaim(id: UUID(), subjectID: item, predicate: .hasStatus, value: .enumeration("completed"),
                                   modality: .agreed, validFrom: Self.day(from), recordedAt: Self.date(recorded))
        }
        // Confirmed early for a later day, then restated for an earlier day that was learned only in November.
        let claims = [status(from: "2026-10-05", recorded: "2026-09-28T10:00:00Z"),
                      status(from: "2026-10-01", recorded: "2026-11-03T10:00:00Z")]
        let events = KnowledgeEventDerivation.derive(entityID: item, lifecycle: .action, knownAt: Self.later, claims: claims)
        #expect(events.count == 1)
        #expect(events.first?.occurredAt == Self.day("2026-10-01"))
        #expect(events.first?.recordedAt == Self.date("2026-11-03T10:00:00Z"))
        #expect(events.first?.isLate == true)
    }
}

extension KnowledgeEventDerivationTests {
    @Test func aStatusStatedForAPeriodIsATemporaryHoldingAndStatesNoTransition() {
        let item = UUID()
        let claim = KnowledgeTemporalClaim(id: UUID(), subjectID: item, predicate: .hasStatus, value: .enumeration("completed"),
                                           modality: .agreed, validFrom: Self.dayValue("2026-11-01"),
                                           validTo: Self.dayValue("2026-11-08"), recordedAt: Self.dateValue("2026-01-01"))
        #expect(KnowledgeEventDerivation.derive(entityID: item, lifecycle: .action, knownAt: Self.dateValue("2026-12-31"),
                                                claims: [claim]).isEmpty)
    }

    @Test func aNewDateReplacesTheOldOneOnlyWhenItStartsAfterEveryConfirmationOfIt() throws {
        let action = UUID(), recorded = Self.dateValue("2026-01-01")
        func due(_ text: String, from stated: KnowledgeTemporalValue) -> KnowledgeTemporalClaim {
            KnowledgeTemporalClaim(id: UUID(), subjectID: action, predicate: .dueOn, value: .date(Self.dayValue(text)),
                                   modality: .agreed, validFrom: stated, recordedAt: recorded)
        }
        let october = try #require(KnowledgeTemporalValue(text: "2026-10", precision: .month))
        let first = due("2026-10-09", from: Self.dayValue("2026-10-01")), later = due("2026-10-16", from: Self.dayValue("2026-10-10"))
        let everything = Self.dateValue("2026-12-31")
        // With only the day-stated confirmation the new date replaces the old one...
        let clean = KnowledgeEventDerivation.derive(entityID: action, lifecycle: .action, knownAt: everything, claims: [first, later])
        #expect(clean.map(\.previous) == [nil, "2026-10-09"])
        // ...but a second confirmation stated only "in October" may start after October 10, which the reducer
        // keeps as unordered, so the history does not claim a replacement.
        let overlapping = KnowledgeEventDerivation.derive(
            entityID: action, lifecycle: .action, knownAt: everything, claims: [first, due("2026-10-09", from: october), later])
        #expect(overlapping.map(\.previous) == [nil, nil])
        #expect(overlapping.map(\.detail) == ["2026-10-09", "2026-10-16"])
    }

    private static func dateValue(_ text: String) -> Date { KnowledgeFixtureTimeline.date(text) }
    private static func dayValue(_ text: String) -> KnowledgeTemporalValue { KnowledgeFixtureTimeline.day(text) }
}

/// K7.2: the events a projection carries are derived from its pages alone.
struct KnowledgeEventsFromPagesTests {
    private struct Row: Equatable {
        let kind: KnowledgeEventKind
        let detail: String
        let previous: String?
    }

    @Test func pagesYieldEachEntitysChangesInStatedOrderAndNothingForPlainEntities() throws {
        let line = try KnowledgeFixtureTimeline.load("en-moved-deadline")
        let pages = try KnowledgeWikiProjector.project(line.snapshot)
        let events = KnowledgeEventDerivation.events(from: pages)
        let action = try #require(line.entities["e1"])
        let maria = try #require(line.entities["e2"]).uuidString, lee = try #require(line.entities["e4"]).uuidString
        #expect(events.filter { $0.entityID == action }.map { Row(kind: $0.kind, detail: $0.detail, previous: $0.previous) } == [
            Row(kind: .assigned, detail: maria, previous: nil),
            Row(kind: .dueDateChanged, detail: "2026-10-09", previous: nil),
            Row(kind: .dueDateChanged, detail: "2026-10-16", previous: "2026-10-09"),
            Row(kind: .assigned, detail: lee, previous: maria),
            Row(kind: .dueDateChanged, detail: "2026-11-06", previous: "2026-10-16")
        ])
        // The people, the team and the blocker relation state no dated change of their own.
        #expect(Set(events.map(\.entityID)) == [action])
        #expect(Set(events.map(\.stableID)).count == events.count)
    }

    @Test func theResultDoesNotDependOnTheOrderOfThePages() throws {
        let line = try KnowledgeFixtureTimeline.load("pt-provisioning-timeline")
        let pages = try KnowledgeWikiProjector.project(line.snapshot)
        let forward = KnowledgeEventDerivation.events(from: pages)
        #expect(!forward.isEmpty)
        #expect(forward == KnowledgeEventDerivation.events(from: Array(pages.reversed())))
        // The decision thread's lifecycle (proposed, approved, revised, superseded) comes through its page.
        let thread = try #require(line.entities["e2"])
        #expect(forward.filter { $0.entityID == thread }.map(\.detail) == ["proposed", "approved", "revised", "superseded"])
    }

    @Test func oneEntitysEventsEqualThoseOfTheWholeRead() throws {
        let line = try KnowledgeFixtureTimeline.load("en-moved-deadline")
        let pages = try KnowledgeWikiProjector.project(line.snapshot)
        let all = KnowledgeEventDerivation.events(from: pages)
        for page in pages {
            #expect(KnowledgeEventDerivation.events(of: page.entity.id, from: pages) == all.filter { $0.entityID == page.entity.id })
        }
        #expect(KnowledgeEventDerivation.events(of: UUID(), from: pages).isEmpty)
    }

    @Test func oneEntitysEventsKnownAtAMomentIgnoreClaimsRecordedAfterIt() throws {
        let line = try KnowledgeFixtureTimeline.load("en-moved-deadline")
        let pages = try KnowledgeWikiProjector.project(line.snapshot)
        let all = KnowledgeEventDerivation.events(from: pages)
        let entity = try #require(all.first?.entityID)
        #expect(KnowledgeEventDerivation.events(of: entity, from: pages, knownAt: .distantFuture)
            == KnowledgeEventDerivation.events(of: entity, from: pages))
        #expect(KnowledgeEventDerivation.events(of: entity, from: pages, knownAt: .distantPast).isEmpty)
    }

    @Test func aWindowKeepsOnlyDatedChangesStartingInsideItAndKnownByThen() throws {
        let line = try KnowledgeFixtureTimeline.load("en-moved-deadline")
        let pages = try KnowledgeWikiProjector.project(line.snapshot)
        let all = KnowledgeEventDerivation.events(from: pages)
        let dated = all.compactMap { event in event.occurredAt?.bounds.map { (event, $0.lower) } }
        let (first, start) = try #require(dated.min { $0.1 < $1.1 })
        let wide = Date.distantPast...Date.distantFuture
        // Everything dated is inside an unbounded window, and an undated change never is.
        #expect(KnowledgeEventDerivation.within(all, after: wide.lowerBound, through: wide.upperBound, knownAt: .distantFuture).count == dated.count)
        // The start is exclusive on the earlier side and inclusive on the later one.
        #expect(!KnowledgeEventDerivation.within(all, after: start, through: start, knownAt: .distantFuture).contains(first))
        #expect(KnowledgeEventDerivation.within(all, after: start.addingTimeInterval(-1), through: start, knownAt: .distantFuture).contains(first))
        // A change recorded after the known-at moment is not known yet.
        #expect(!KnowledgeEventDerivation.within(all, after: .distantPast, through: .distantFuture,
                                                 knownAt: first.recordedAt.addingTimeInterval(-1)).contains(first))
    }

    @Test func noPagesYieldNoEvents() {
        #expect(KnowledgeEventDerivation.events(from: []).isEmpty)
    }
}
