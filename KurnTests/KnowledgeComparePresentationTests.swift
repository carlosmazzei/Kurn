import Foundation
import KurnCore
import KurnKnowledge
import Testing
@testable import Kurn

struct KnowledgeComparePresentationTests {
    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private static func date(_ text: String) throws -> Date {
        try #require(ISO8601DateFormatter().date(from: text + "T12:00:00Z"))
    }

    private static func day(_ text: String) throws -> KnowledgeTemporalValue {
        try #require(KnowledgeTemporalValue(text: text, precision: .day))
    }

    /// A decision approved on March 1 and revised on May 1, blocked by a team
    /// from April 1, and no longer blocked from June 1.
    private struct Fixture {
        let pages: [KnowledgeWikiPage]
        let decision: UUID, team: UUID
        let approved: KnowledgeWikiSnapshot.Fact, revised: KnowledgeWikiSnapshot.Fact
        let blocks: KnowledgeWikiSnapshot.Fact, unblocked: KnowledgeWikiSnapshot.Fact
    }

    private static func fixture() throws -> Fixture {
        let decision = UUID(), team = UUID()
        func fact(_ subject: UUID, _ predicate: KnowledgePredicate, object: UUID? = nil, value: KnowledgeTypedValue? = nil,
                  from: String, polarity: KnowledgePolarity = .positive) throws -> KnowledgeWikiSnapshot.Fact {
            KnowledgeWikiSnapshot.Fact(
                id: UUID(), subjectID: subject, predicate: predicate, objectID: object, value: value,
                qualifiers: .init(modality: .reported, polarity: polarity, claimKind: .internalStatusReport, authority: .attributed,
                                  confidence: .medium, review: .machineExtracted, validFrom: try day(from)),
                source: .init(meetingID: UUID(), recordedAt: try date(from), evidence: [
                    .init(id: UUID(), recordingID: UUID(), segmentIDs: ["s1"], quote: "quoted", startMs: 0, endMs: 500,
                          attributedSpeaker: "Speaker 1"),
                ]))
        }
        let approved = try fact(decision, .hasStatus, value: .enumeration("approved"), from: "2026-03-01")
        let revised = try fact(decision, .hasStatus, value: .enumeration("revised"), from: "2026-05-01")
        let blocks = try fact(team, .blocks, object: decision, from: "2026-04-01")
        let unblocked = try fact(team, .blocks, object: decision, from: "2026-06-01", polarity: .negative)
        let snapshot = KnowledgeWikiSnapshot(revision: 1, entities: [
            .init(id: decision, kind: .decisionThread, name: "Rollout"), .init(id: team, kind: .team, name: "Security"),
        ], facts: [approved, revised, blocks, unblocked])
        return Fixture(pages: try KnowledgeWikiProjector.project(snapshot), decision: decision, team: team,
                       approved: approved, revised: revised, blocks: blocks, unblocked: unblocked)
    }

    @Test func daysAreReadInThePersonsCalendar() throws {
        var tokyo = Calendar(identifier: .gregorian)
        tokyo.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
        let lateEvening = try #require(ISO8601DateFormatter().date(from: "2026-03-01T20:00:00Z"))
        #expect(KnowledgeComparePresentation.day(lateEvening, calendar: Self.utc)?.text == "2026-03-01")
        #expect(KnowledgeComparePresentation.day(lateEvening, calendar: tokyo)?.text == "2026-03-02")
        var buddhist = Calendar(identifier: .buddhist)
        buddhist.timeZone = Self.utc.timeZone
        #expect(KnowledgeComparePresentation.day(lateEvening, calendar: buddhist)?.text == "2026-03-01")
    }

    @Test func aChangeShowsWhatItWasAndLinksToItsEvidence() throws {
        let fixture = try Self.fixture()
        let comparison = try #require(KnowledgeComparePresentation.compare(
            entityID: fixture.decision, from: try Self.date("2026-04-15"), to: try Self.date("2026-05-15"),
            basis: .recordedNow, pages: fixture.pages, calendar: Self.utc))
        let sections = KnowledgeComparePresentation.sections(comparison, pages: fixture.pages)
        #expect(sections.map(\.kind) == [.changed, .unchanged])
        let change = try #require(sections.first?.rows.first)
        let format = NSLocalizedString("detail.knowledge.claim", comment: "")
        let revised = String(format: format, "Rollout", NSLocalizedString("knowledge.predicate.hasStatus", comment: ""),
                             NSLocalizedString("knowledge.status.revised", comment: ""))
        let approved = String(format: format, "Rollout", NSLocalizedString("knowledge.predicate.hasStatus", comment: ""),
                              NSLocalizedString("knowledge.status.approved", comment: ""))
        #expect(change.text == revised)
        #expect(change.before == String(format: KnowledgeComparePresentation.copy("before"), approved))
        #expect(change.evidence == .evidence(assertionID: fixture.revised.id, evidenceID: fixture.revised.source.evidence[0].id))
        // The blocker is named from the other side, in its own direction.
        let blocker = try #require(sections.last?.rows.first)
        #expect(blocker.text == String(format: format, "Security", NSLocalizedString("knowledge.predicate.blocks", comment: ""), "Rollout"))
        #expect(blocker.before == nil && blocker.notes.isEmpty)
    }

    @Test func twoRecordingTimesCompareWhatWasKnownAboutOneDay() throws {
        let fixture = try Self.fixture()
        // About May 15: by April 15 only the approval and the block had been recorded; the revision came on May 1.
        let comparison = try #require(KnowledgeComparePresentation.compareRecordings(
            entityID: fixture.decision, on: try Self.date("2026-05-15"), knownBy: try Self.date("2026-04-15"),
            and: try Self.date("2026-05-20"), pages: fixture.pages, calendar: Self.utc))
        #expect(comparison.earlier.validAt == comparison.later.validAt)
        #expect(comparison.earlier.knownAt < comparison.later.knownAt)
        let changed = try #require(comparison.changes.first { $0.kind == .changed })
        #expect(changed.before?.claimIDs == [fixture.approved.id] && changed.after?.claimIDs == [fixture.revised.id])
        #expect(comparison.changes.contains { $0.kind == .unchanged && $0.after?.claimIDs == [fixture.blocks.id] })
        // The two times may come in either order, and a later day knows no less about the same day.
        let reversed = try #require(KnowledgeComparePresentation.compareRecordings(
            entityID: fixture.decision, on: try Self.date("2026-05-15"), knownBy: try Self.date("2026-05-20"),
            and: try Self.date("2026-04-15"), pages: fixture.pages, calendar: Self.utc))
        #expect(reversed == comparison)
        // Before anything about that day was recorded, nothing is known yet.
        let early = try #require(KnowledgeComparePresentation.compareRecordings(
            entityID: fixture.decision, on: try Self.date("2026-05-15"), knownBy: try Self.date("2026-01-01"),
            and: try Self.date("2026-02-01"), pages: fixture.pages, calendar: Self.utc))
        #expect(early.changes.isEmpty)
    }

    @Test func aNegationReadsAsOneAndTheDaysMayComeInEitherOrder() throws {
        let fixture = try Self.fixture()
        let comparison = try #require(KnowledgeComparePresentation.compare(
            entityID: fixture.decision, from: try Self.date("2026-06-15"), to: try Self.date("2026-05-15"),
            basis: .recordedNow, pages: fixture.pages, calendar: Self.utc))
        #expect(comparison.earlier.validAt < comparison.later.validAt)
        let sections = KnowledgeComparePresentation.sections(comparison, pages: fixture.pages)
        let change = try #require(sections.first { $0.kind == .changed }?.rows.first)
        let claim = String(format: NSLocalizedString("detail.knowledge.claim", comment: ""), "Security",
                           NSLocalizedString("knowledge.predicate.blocks", comment: ""), "Rollout")
        #expect(change.text == String(format: NSLocalizedString("detail.knowledge.negative_claim", comment: ""), claim))
    }

    @Test func asKnownThenHidesWhatWasRecordedLater() throws {
        let fixture = try Self.fixture()
        let now = try #require(KnowledgeComparePresentation.compare(
            entityID: fixture.decision, from: try Self.date("2026-03-15"), to: try Self.date("2026-05-15"),
            basis: .recordedNow, pages: fixture.pages, calendar: Self.utc))
        let then = try #require(KnowledgeComparePresentation.compare(
            entityID: fixture.decision, from: try Self.date("2026-03-15"), to: try Self.date("2026-05-15"),
            basis: .recordedThen, pages: fixture.pages, calendar: Self.utc))
        #expect(now.earlier.knownAt == .distantFuture)
        #expect(then.earlier.knownAt == then.earlier.validAt && then.later.knownAt == then.later.validAt)
        // Every claim here was recorded on the day it states, so both readings agree.
        #expect(then.later.holdings.count == now.later.holdings.count)
    }

    @Test func notesNameTentativeUncertainAndShiftingClaims() throws {
        let item = UUID()
        func fact(_ status: String, from: KnowledgeTemporalValue, modality: KnowledgeModality) throws -> KnowledgeWikiSnapshot.Fact {
            KnowledgeWikiSnapshot.Fact(
                id: UUID(), subjectID: item, predicate: .hasStatus, value: .enumeration(status),
                qualifiers: .init(modality: modality, polarity: .positive, claimKind: .internalStatusReport, authority: .attributed,
                                  confidence: .medium, review: .machineExtracted, validFrom: from),
                source: .init(meetingID: UUID(), recordedAt: try Self.date("2026-01-01"), evidence: [
                    .init(id: UUID(), recordingID: UUID(), segmentIDs: ["s1"], quote: "quoted", startMs: 0, endMs: 500,
                          attributedSpeaker: "Speaker 1"),
                ]))
        }
        let march = try #require(KnowledgeTemporalValue(text: "2026-03", precision: .month))
        let august = try #require(KnowledgeTemporalValue(text: "2026-08", precision: .month))
        let snapshot = KnowledgeWikiSnapshot(revision: 1, entities: [.init(id: item, kind: .actionItem, name: "Runbook")], facts: [
            try fact("committed", from: march, modality: .reported), try fact("completed", from: august, modality: .proposed),
        ])
        let pages = try KnowledgeWikiProjector.project(snapshot)
        let shifted = try #require(KnowledgeComparePresentation.compare(
            entityID: item, from: try Self.date("2026-03-15"), to: try Self.date("2026-04-15"), basis: .recordedNow,
            pages: pages, calendar: Self.utc))
        let unchanged = try #require(KnowledgeComparePresentation.sections(shifted, pages: pages).first?.rows.first)
        #expect(unchanged.notes == [KnowledgeComparePresentation.copy("certainty_changed")])
        let proposed = try #require(KnowledgeComparePresentation.compare(
            entityID: item, from: try Self.date("2026-07-01"), to: try Self.date("2026-08-15"), basis: .recordedNow,
            pages: pages, calendar: Self.utc))
        let started = try #require(KnowledgeComparePresentation.sections(proposed, pages: pages).first { $0.kind == .started }?.rows.first)
        #expect(started.notes == [KnowledgeTimelinePresentation.text("tentative"), KnowledgeComparePresentation.copy("possible")])
    }

    /// A status approved on March 1 and revised on May 1, said in meetings held on those days, the second imported in
    /// August: known late, said early.
    private static func lateImport() throws -> (pages: [KnowledgeWikiPage], item: UUID, meetings: [UUID]) {
        let item = UUID(), first = UUID(), second = UUID()
        func fact(_ status: String, from: String, meeting: UUID, recorded: String) throws -> KnowledgeWikiSnapshot.Fact {
            KnowledgeWikiSnapshot.Fact(
                id: UUID(), subjectID: item, predicate: .hasStatus, value: .enumeration(status),
                qualifiers: .init(modality: .reported, polarity: .positive, claimKind: .internalStatusReport, authority: .attributed,
                                  confidence: .medium, review: .machineExtracted, validFrom: try day(from)),
                source: .init(meetingID: meeting, recordedAt: try date(recorded), observedAt: try date(from), evidence: [
                    .init(id: UUID(), recordingID: UUID(), segmentIDs: ["s1"], quote: "quoted", startMs: 0, endMs: 500,
                          attributedSpeaker: "Speaker 1"),
                ]))
        }
        let snapshot = KnowledgeWikiSnapshot(revision: 1, entities: [.init(id: item, kind: .decisionThread, name: "Rollout")], facts: [
            try fact("approved", from: "2026-03-01", meeting: first, recorded: "2026-03-01"),
            try fact("revised", from: "2026-05-01", meeting: second, recorded: "2026-08-01"),
        ])
        return (try KnowledgeWikiProjector.project(snapshot), item, [first, second])
    }

    @Test func aMeetingImportedLateIsKnownLateButWasSaidEarly() throws {
        let line = try Self.lateImport()
        func kinds(_ basis: KnowledgeComparePresentation.Basis) throws -> [KnowledgeStateComparison.ChangeKind] {
            let comparison = try #require(KnowledgeComparePresentation.compare(
                entityID: line.item, from: try Self.date("2026-03-15"), to: try Self.date("2026-05-15"),
                basis: basis, pages: line.pages, calendar: Self.utc))
            return comparison.changes.map(\.kind)
        }
        #expect(try kinds(.recordedNow) == [.changed])
        // Recorded by May 15 the revision was not in the store yet; said by then it already was.
        #expect(try kinds(.recordedThen) == [.unchanged])
        #expect(try kinds(.saidThen) == [.changed])
    }

    @Test func theSaidByCutFollowsThePersonsCalendarDay() throws {
        // A meeting at 02:00 UTC on the 11th is 18:00 on the 10th in Los Angeles: picking that day must include it.
        var la = Calendar(identifier: .gregorian)
        la.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        let item = UUID(), meeting = UUID()
        let said = try #require(ISO8601DateFormatter().date(from: "2026-11-11T02:00:00Z"))
        let fact = KnowledgeWikiSnapshot.Fact(
            id: UUID(), subjectID: item, predicate: .hasStatus, value: .enumeration("approved"),
            qualifiers: .init(modality: .reported, polarity: .positive, claimKind: .internalStatusReport, authority: .attributed,
                              confidence: .medium, review: .machineExtracted, validFrom: try Self.day("2026-11-10")),
            source: .init(meetingID: meeting, recordedAt: said, observedAt: said, evidence: [
                .init(id: UUID(), recordingID: UUID(), segmentIDs: ["s1"], quote: "q", startMs: 0, endMs: 500, attributedSpeaker: "S"),
            ]))
        let pages = try KnowledgeWikiProjector.project(.init(
            revision: 1, entities: [.init(id: item, kind: .decisionThread, name: "Plan")], facts: [fact]))
        // The 10th in Los Angeles is 2026-11-10T08:00Z…11-11T08:00Z, which contains 02:00Z on the 11th.
        let picked = try #require(la.date(from: DateComponents(year: 2026, month: 11, day: 10, hour: 18)))
        let pickedComparison = try #require(KnowledgeComparePresentation.compare(
            entityID: item, from: picked, to: picked, basis: .saidThen, pages: pages, calendar: la))
        #expect(pickedComparison.later.holdings.count == 1)
        // The 9th there ends before the meeting, in any zone.
        let earlier = try #require(la.date(from: DateComponents(year: 2026, month: 11, day: 9, hour: 18)))
        let earlierComparison = try #require(KnowledgeComparePresentation.compare(
            entityID: item, from: earlier, to: earlier, basis: .saidThen, pages: pages, calendar: la))
        #expect(earlierComparison.later.holdings.isEmpty)
    }

    @Test func theSaidByCutEndsWhereTheCalendarDayEndsAcrossADaylightSavingJump() throws {
        // Santiago skips 00:00 on 2026-09-06 (the day starts at 01:00). A meeting at 00:30 on the 7th belongs to the 7th.
        var santiago = Calendar(identifier: .gregorian)
        santiago.timeZone = try #require(TimeZone(identifier: "America/Santiago"))
        let item = UUID()
        let said = try #require(santiago.date(from: DateComponents(year: 2026, month: 9, day: 7, hour: 0, minute: 30)))
        let fact = KnowledgeWikiSnapshot.Fact(
            id: UUID(), subjectID: item, predicate: .hasStatus, value: .enumeration("approved"),
            qualifiers: .init(modality: .reported, polarity: .positive, claimKind: .internalStatusReport, authority: .attributed,
                              confidence: .medium, review: .machineExtracted, validFrom: try Self.day("2026-09-01")),
            source: .init(meetingID: UUID(), recordedAt: said, observedAt: said, evidence: [
                .init(id: UUID(), recordingID: UUID(), segmentIDs: ["s1"], quote: "q", startMs: 0, endMs: 500, attributedSpeaker: "S"),
            ]))
        let pages = try KnowledgeWikiProjector.project(.init(
            revision: 1, entities: [.init(id: item, kind: .decisionThread, name: "Plan")], facts: [fact]))
        func holdings(on day: Int) throws -> Int {
            let picked = try #require(santiago.date(from: DateComponents(year: 2026, month: 9, day: day, hour: 12)))
            return try #require(KnowledgeComparePresentation.compare(
                entityID: item, from: picked, to: picked, basis: .saidThen, pages: pages, calendar: santiago)).later.holdings.count
        }
        #expect(try holdings(on: 6) == 0)
        #expect(try holdings(on: 7) == 1)
    }

    @Test func theMeetingMenuNamesTheDayBesideTheTitle() throws {
        let day = try Self.date("2026-03-01")
        let titled = KnowledgeComparePresentation.MeetingChoice(id: UUID(), title: "Weekly", date: day)
        let untitled = KnowledgeComparePresentation.MeetingChoice(id: UUID(), title: "", date: day)
        let shown = day.formatted(date: .abbreviated, time: .omitted)
        #expect(KnowledgeComparePresentation.menuTitle(titled) == "Weekly · " + shown)
        #expect(KnowledgeComparePresentation.menuTitle(untitled) == shown)
    }

    @Test func meetingChoicesAreTitledOldestFirstAndFallBackToNoTitle() throws {
        let line = try Self.lateImport()
        let choices = KnowledgeComparePresentation.meetingChoices(pages: line.pages, titles: [line.meetings[1]: "Kickoff"])
        #expect(choices.map(\.id) == line.meetings)
        #expect(choices.map(\.title) == ["", "Kickoff"])
        #expect(choices.map(\.date) == [try Self.date("2026-03-01"), try Self.date("2026-05-01")])
    }

    @Test func theEarlierDayDefaultsToTheFirstStatedStart() throws {
        let fixture = try Self.fixture()
        let page = try #require(fixture.pages.first { $0.entity.id == fixture.decision })
        let now = try Self.date("2026-07-01")
        #expect(KnowledgeComparePresentation.defaultEarlierDate(page: page, now: now)
            == ISO8601DateFormatter().date(from: "2026-03-01T00:00:00Z"))
        for kind in KnowledgeStateComparison.ChangeKind.allCases {
            #expect(KnowledgeComparePresentation.copy("kind." + kind.rawValue) != "knowledge.compare.kind." + kind.rawValue)
        }
    }
}
