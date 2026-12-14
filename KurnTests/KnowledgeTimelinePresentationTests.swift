import Foundation
import KurnCore
import KurnKnowledge
import Testing
@testable import Kurn

struct KnowledgeTimelinePresentationTests {
    private static let english = Locale(identifier: "en_US")
    private static let utc = TimeZone(identifier: "UTC")!

    private static func entry(status: String, modality: KnowledgeModality = .reported, stated: KnowledgeTemporalValue?,
                              recordedAt: Date, observedAt: Date? = nil, meetingID: UUID, entityKind: KnowledgeEntityKind = .actionItem,
                              extra: [KnowledgeWikiSnapshot.Fact] = []) throws -> (KnowledgeTimeline, KnowledgeWikiSnapshot.Fact) {
        let entityID = UUID()
        let fact = KnowledgeWikiSnapshot.Fact(id: UUID(), subjectID: entityID, predicate: .hasStatus, value: .enumeration(status),
            qualifiers: .init(modality: modality, polarity: .positive, claimKind: .internalStatusReport, authority: .attributed,
                              confidence: .medium, review: .machineExtracted, validFrom: stated),
            source: .init(meetingID: meetingID, recordedAt: recordedAt, observedAt: observedAt, evidence: [
                .init(id: UUID(), recordingID: UUID(), segmentIDs: ["s1"], quote: "quoted", startMs: 0, endMs: 500,
                      attributedSpeaker: "Speaker 1"),
            ]))
        let wiki = KnowledgeWikiSnapshot(revision: 1, entities: [.init(id: entityID, kind: entityKind, name: "Example runbook")],
                                         facts: [fact])
        return (KnowledgeTimeline.build(pages: try KnowledgeWikiProjector.project(wiki)), fact)
    }

    @Test func aRowKeepsTheStatedPrecisionAndNamesItsMeeting() throws {
        let meetingID = UUID()
        let recorded = try #require(ISO8601DateFormatter().date(from: "2026-10-20T12:00:00Z"))
        let stated = try #require(KnowledgeTemporalValue(text: "2026-11", precision: .month))
        let (timeline, fact) = try Self.entry(status: "completed", stated: stated, recordedAt: recorded, meetingID: meetingID)
        let entry = try #require(timeline.periods.first?.entries.first)
        let row = KnowledgeTimelinePresentation.row(entry, meetingTitles: [meetingID: "Example review"], locale: Self.english,
                                                    timeZone: Self.utc)
        #expect(row.stated == String(format: KnowledgeTimelinePresentation.text("stated"), "2026-11"))
        #expect(row.source == String(format: KnowledgeTimelinePresentation.text("recorded_in"), "Example review", "Oct 20, 2026"))
        #expect(row.badges == [KnowledgeTimelinePresentation.text("ahead")])
        #expect(row.evidence == .evidence(assertionID: fact.id, evidenceID: fact.source.evidence[0].id))
        #expect(row.claim == MeetingKnowledgeClaimPresentation.text(entry.item))
        let month = try #require(timeline.periods.first).month
        #expect(KnowledgeTimelinePresentation.monthTitle(month, locale: Self.english) == "November 2026")
    }

    @Test func aRowLearnedAfterTheDayItStatesIsMarkedLate() throws {
        let meetingID = UUID()
        let recorded = try #require(ISO8601DateFormatter().date(from: "2026-10-20T12:00:00Z"))
        let stated = try #require(KnowledgeTemporalValue(text: "2026-10-01", precision: .day))
        let (timeline, _) = try Self.entry(status: "committed", stated: stated, recordedAt: recorded, meetingID: meetingID)
        let entry = try #require(timeline.periods.first?.entries.first)
        let row = KnowledgeTimelinePresentation.row(entry, meetingTitles: [meetingID: "Example review"], locale: Self.english,
                                                    timeZone: Self.utc)
        #expect(row.badges == [KnowledgeTimelinePresentation.text("late")])
    }

    @Test func aRowSaysWhenItWasSaidOnlyWhenThatDiffersFromWhenItWasRecorded() throws {
        let meetingID = UUID()
        let formatter = ISO8601DateFormatter()
        let recorded = try #require(formatter.date(from: "2026-11-14T10:00:00Z"))
        let said = try #require(formatter.date(from: "2026-10-20T13:00:00Z"))
        let stated = try #require(KnowledgeTemporalValue(text: "2026-10", precision: .month))
        let (late, _) = try Self.entry(status: "blocked", stated: stated, recordedAt: recorded, observedAt: said, meetingID: meetingID)
        let lateEntry = try #require(late.periods.first?.entries.first)
        let titled = KnowledgeTimelinePresentation.row(lateEntry, meetingTitles: [meetingID: "Example review"], locale: Self.english,
                                                       timeZone: Self.utc)
        #expect(titled.source == String(format: KnowledgeTimelinePresentation.text("said_in"), "Example review", "Oct 20, 2026", "Nov 14, 2026"))
        let untitled = KnowledgeTimelinePresentation.row(lateEntry, meetingTitles: [:], locale: Self.english, timeZone: Self.utc)
        #expect(untitled.source == String(format: KnowledgeTimelinePresentation.text("said"), "Oct 20, 2026", "Nov 14, 2026"))
        // Said and recorded on one day, at different times: the date is printed once, as before (the days are compared,
        // not the instants).
        let earlierThatDay = try #require(formatter.date(from: "2026-11-14T08:30:00Z"))
        let (sameDay, _) = try Self.entry(status: "blocked", stated: stated, recordedAt: recorded, observedAt: earlierThatDay,
                                          meetingID: meetingID)
        let sameEntry = try #require(sameDay.periods.first?.entries.first)
        let same = KnowledgeTimelinePresentation.row(sameEntry, meetingTitles: [:], locale: Self.english, timeZone: Self.utc)
        #expect(same.source == String(format: KnowledgeTimelinePresentation.text("recorded"), "Nov 14, 2026"))
        for key in ["said", "said_in"] { #expect(KnowledgeTimelinePresentation.text(key) != "knowledge.timeline." + key) }
    }

    @Test func undatedTentativeRowsSayWhatTheyAre() throws {
        let recorded = try #require(ISO8601DateFormatter().date(from: "2026-10-20T12:00:00Z"))
        let (timeline, _) = try Self.entry(status: "committed", modality: .hypothetical, stated: nil, recordedAt: recorded,
                                           meetingID: UUID())
        let entry = try #require(timeline.undated.first)
        let row = KnowledgeTimelinePresentation.row(entry, meetingTitles: [:], locale: Self.english, timeZone: Self.utc)
        #expect(row.stated == nil)
        #expect(row.source == String(format: KnowledgeTimelinePresentation.text("recorded"), "Oct 20, 2026"))
        #expect(row.badges == [KnowledgeTimelinePresentation.text("tentative")])
    }

    @Test func lifecycleFindingsAndKindsAreLocalized() throws {
        for kind in KnowledgeTimeline.EntryKind.allCases {
            #expect(KnowledgeTimelinePresentation.kindName(kind) != "knowledge.timeline.kind." + kind.rawValue)
        }
        let codes: [KnowledgeLifecycleProjection.AnomalyCode] = [.invalidTransition, .ambiguousOrder, .unresolvedOrder, .outOfVocabulary]
        for code in codes {
            #expect(KnowledgeTimelinePresentation.text("anomaly." + code.rawValue) != "knowledge.timeline.anomaly." + code.rawValue)
        }
        let month = try #require(KnowledgeTemporalValue(text: "2026-09", precision: .month))
        #expect(KnowledgeTimelinePresentation.monthTitle(month, locale: Locale(identifier: "pt_BR")).contains("2026"))
    }

    /// K3 as-of: the bound is the end of the picked meeting's day in the calendar's zone.
    @Test func asOfIsTheEndOfTheMeetingsDay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Self.utc
        let date = try #require(ISO8601DateFormatter().date(from: "2026-11-10T14:00:00Z"))
        let meeting = KnowledgeComparePresentation.MeetingChoice(id: UUID(), title: "Example sync", date: date)
        let asOf = try #require(KnowledgeTimelinePresentation.asOf(meeting: meeting, calendar: calendar))
        #expect(asOf.meetingID == meeting.id)
        #expect(asOf.title == KnowledgeComparePresentation.menuTitle(meeting))
        let next = try #require(KnowledgeTemporalValue(text: "2026-11-11", precision: .day))
        #expect(asOf.upper == next.bounds?.lower)
    }

    /// K3 as-of: a meeting's day ends at the calendar zone's midnight, not UTC's —
    /// a late-evening meeting in a negative-offset zone keeps what it said.
    @Test func asOfFollowsTheCalendarsZoneNotUTC() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/Sao_Paulo"))
        let date = try #require(ISO8601DateFormatter().date(from: "2026-11-11T01:30:00Z")) // Nov 10, 22:30 in São Paulo
        let meeting = KnowledgeComparePresentation.MeetingChoice(id: UUID(), title: "Example sync", date: date)
        let asOf = try #require(KnowledgeTimelinePresentation.asOf(meeting: meeting, calendar: calendar))
        #expect(asOf.upper == ISO8601DateFormatter().date(from: "2026-11-11T03:00:00Z")) // local midnight Nov 11
        #expect(date < asOf.upper)
    }

    @Test func restrictWithoutAsOfKeepsEveryPageAndAddsNoNote() throws {
        let read = try KnowledgeAskEvalFiles.fixture("en-moved-deadline").read(selection: nil)
        let restricted = KnowledgeTimelinePresentation.restrict(pages: read.pages, asOf: nil)
        #expect(restricted.pages == read.pages)
        #expect(restricted.note == nil)
    }

    /// en-moved-deadline spans several meeting days: said by the first, the rest is hidden.
    @Test func restrictAsSaidByTheFirstMeetingHidesWhatLaterMeetingsSaid() throws {
        let read = try KnowledgeAskEvalFiles.fixture("en-moved-deadline").read(selection: nil)
        let choices = KnowledgeComparePresentation.meetingChoices(pages: read.pages, titles: read.meetingTitles)
        #expect(choices.count > 1)
        let first = try #require(choices.first)
        let asOf = try #require(KnowledgeTimelinePresentation.asOf(meeting: first))
        let expected = KnowledgeObservedTime.restricting(read.pages, saidBefore: asOf.upper)
        #expect(expected.hiddenLater > 0)
        let restricted = KnowledgeTimelinePresentation.restrict(pages: read.pages, asOf: asOf)
        #expect(restricted.pages == expected.pages)
        let note = try #require(restricted.note)
        let hidden = expected.hiddenLater + expected.hiddenUnplaced
        #expect(note.contains(KnowledgeComparePresentation.menuTitle(first)))
        #expect(note.contains(KnowledgeGraphPresentation.count("knowledge.count.claim", hidden)))
        let unplaced = String(format: KnowledgeTimelinePresentation.text("as_of.unplaced"),
                              KnowledgeGraphPresentation.count("knowledge.count.claim", expected.hiddenUnplaced))
        #expect(note.contains(unplaced) == (expected.hiddenUnplaced > 0))
    }

    /// The "without a meeting day" tail is added only when a claim cannot be placed.
    @Test func theNoteNamesUnplacedClaimsOnlyWhenSomeExist() throws {
        let entityID = UUID(), otherID = UUID(), meetingID = UUID()
        func fact(_ subject: UUID, observedAt: Date?) -> KnowledgeWikiSnapshot.Fact {
            .init(id: UUID(), subjectID: subject, predicate: .hasStatus, value: .enumeration("open"),
                  qualifiers: .init(modality: .reported, polarity: .positive, claimKind: .internalStatusReport,
                                    authority: .attributed, confidence: .medium, review: .machineExtracted),
                  source: .init(meetingID: meetingID,
                                recordedAt: Date(timeIntervalSince1970: 1_790_000_000), observedAt: observedAt,
                                evidence: [.init(id: UUID(), recordingID: UUID(), segmentIDs: ["s1"], quote: "q",
                                                 startMs: 0, endMs: 1, attributedSpeaker: "S")]))
        }
        let said = try #require(ISO8601DateFormatter().date(from: "2026-11-10T13:00:00Z"))
        let placed = try KnowledgeWikiProjector.project(KnowledgeWikiSnapshot(
            revision: 1, entities: [.init(id: entityID, kind: .project, name: "Example portal")],
            facts: [fact(entityID, observedAt: said)]))
        let both = try KnowledgeWikiProjector.project(KnowledgeWikiSnapshot(
            revision: 1,
            entities: [.init(id: entityID, kind: .project, name: "Example portal"),
                       .init(id: otherID, kind: .project, name: "Example app")],
            facts: [fact(entityID, observedAt: said), fact(otherID, observedAt: nil)]))
        let asOf = KnowledgeTimelinePresentation.AsOf(meetingID: meetingID, title: "Example sync",
                                                      upper: Date(timeIntervalSince1970: 1_790_100_000))
        let tail = String(format: KnowledgeTimelinePresentation.text("as_of.unplaced"),
                          KnowledgeGraphPresentation.count("knowledge.count.claim", 1))
        let placedNote = try #require(KnowledgeTimelinePresentation.restrict(pages: placed, asOf: asOf).note)
        #expect(!placedNote.contains(tail))
        let bothNote = try #require(KnowledgeTimelinePresentation.restrict(pages: both, asOf: asOf).note)
        #expect(bothNote.contains(tail))
        for key in ["as_of", "as_of.all", "as_of.note", "as_of.unplaced", "empty_as_of"] {
            #expect(KnowledgeTimelinePresentation.text(key) != "knowledge.timeline." + key)
        }
    }
}
