import Foundation
import KurnCore
import KurnKnowledge

/// Words and links for the K3.3 timeline (CLAUDE.md "Knowledge timeline (K3.3)").
/// A month is named from the stated month in UTC, the date a claim states is shown
/// at its own precision (never given a day it did not state), and the meeting it
/// came from and the date it was recorded are shown beside it, never used to place it.
enum KnowledgeTimelinePresentation {
    struct Row: Equatable {
        let claim: String
        /// "Stated for …" or nil for an undated claim.
        let stated: String?
        let source: String
        let badges: [String]
        /// The claim's first cited passage; every projected claim has one.
        let evidence: KnowledgeBrowserRoute?
    }

    static func row(_ entry: KnowledgeTimeline.Entry, meetingTitles: [UUID: String], locale: Locale = .current,
                    timeZone: TimeZone = .current) -> Row {
        Row(claim: MeetingKnowledgeClaimPresentation.text(entry.item),
            stated: entry.stated.map { String(format: text("stated"), $0.text) },
            source: source(entry, meetingTitles: meetingTitles, locale: locale, timeZone: timeZone),
            badges: badges(entry),
            evidence: entry.item.fact.source.evidence.first.map {
                .evidence(assertionID: entry.factID, evidenceID: $0.id)
            })
    }

    /// The month's name in `locale`, read in UTC like the stated month itself.
    static func monthTitle(_ month: KnowledgeTemporalValue, locale: Locale = .current) -> String {
        guard let lower = month.bounds?.lower else { return month.text }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.setLocalizedDateFormatFromTemplate("yMMMM")
        return formatter.string(from: lower)
    }

    static func source(_ entry: KnowledgeTimeline.Entry, meetingTitles: [UUID: String], locale: Locale = .current,
                       timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        let date = formatter.string(from: entry.recordedAt)
        // The day it was said is added only when it differs from the day it was recorded into knowledge (a meeting
        // imported late); otherwise one date would be printed twice.
        let said = entry.observedAt.map { formatter.string(from: $0) }.flatMap { $0 == date ? nil : $0 }
        guard let title = meetingTitles[entry.item.fact.source.meetingID] else {
            return said.map { String(format: text("said"), $0, date) } ?? String(format: text("recorded"), date)
        }
        return said.map { String(format: text("said_in"), title, $0, date) } ?? String(format: text("recorded_in"), title, date)
    }

    /// Tentative, planned-ahead, learned-late and lifecycle findings, in that order.
    static func badges(_ entry: KnowledgeTimeline.Entry) -> [String] {
        var badges: [String] = []
        if entry.isTentative { badges.append(text("tentative")) }
        if entry.isAhead { badges.append(text("ahead")) }
        if entry.isLate { badges.append(text("late")) }
        badges += entry.lifecycleAnomalies.map { text("anomaly." + $0.rawValue) }
        return badges
    }

    static func kindName(_ kind: KnowledgeTimeline.EntryKind) -> String { text("kind." + kind.rawValue) }

    /// A "said by" bound (K3 as-of): the claims said in meetings held by the end of the picked
    /// meeting's day — the source-time clock of K7.1, not what the store had recorded.
    struct AsOf: Equatable {
        let meetingID: UUID
        /// The meeting menu's wording, so the note names what was picked.
        let title: String
        let upper: Date
    }

    /// The bound for `meeting`'s day in `calendar`'s zone. A meeting is held on a local
    /// date, so its day ends at the zone's midnight — unlike a stated day, whose
    /// `KnowledgeTemporalValue.bounds` is read in UTC.
    static func asOf(meeting: KnowledgeComparePresentation.MeetingChoice, calendar: Calendar = .current) -> AsOf? {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let start = gregorian.startOfDay(for: meeting.date)
        guard let upper = gregorian.date(byAdding: .day, value: 1, to: start) else { return nil }
        return AsOf(meetingID: meeting.id, title: KnowledgeComparePresentation.menuTitle(meeting), upper: upper)
    }

    /// `pages` as said by `asOf`, and the line saying what was left out; everything and no note
    /// without one.
    static func restrict(pages: [KnowledgeWikiPage], asOf: AsOf?) -> (pages: [KnowledgeWikiPage], note: String?) {
        guard let asOf else { return (pages, nil) }
        let restriction = KnowledgeObservedTime.restricting(pages, saidBefore: asOf.upper)
        var note = String(format: text("as_of.note"), asOf.title,
                          KnowledgeGraphPresentation.count("knowledge.count.claim",
                                                         restriction.hiddenLater + restriction.hiddenUnplaced))
        if restriction.hiddenUnplaced > 0 {
            note += String(format: text("as_of.unplaced"),
                           KnowledgeGraphPresentation.count("knowledge.count.claim", restriction.hiddenUnplaced))
        }
        return (restriction.pages, note)
    }

    static func text(_ key: String) -> String {
        NSLocalizedString("knowledge.timeline." + key, comment: "Knowledge timeline")
    }
}
