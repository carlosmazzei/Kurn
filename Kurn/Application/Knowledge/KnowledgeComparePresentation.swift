import Foundation
import KurnCore
import KurnKnowledge

/// Words, dates and links for comparing an entity between two days (K3.4,
/// CLAUDE.md "Knowledge comparison (K3.4)"). The days the person picks are read
/// in their own calendar and compared at the end of each day; nothing here
/// decides what changed, `KnowledgeStateComparison` does.
enum KnowledgeComparePresentation {
    struct Row: Equatable {
        let text: String
        /// What it was before, for a change.
        let before: String?
        let notes: [String]
        let evidence: KnowledgeBrowserRoute?
    }

    struct Section: Equatable {
        let kind: KnowledgeStateComparison.ChangeKind
        let title: String
        let rows: [Row]
    }

    /// What each compared day is allowed to know. Three clocks, never mixed (K7.1): everything recorded so far, only
    /// what the store had recorded by each day's end (transaction time), or only what had been said in meetings held
    /// by each day's end (source time).
    enum Basis: String, CaseIterable, Sendable {
        case recordedNow, recordedThen, saidThen
    }

    /// A meeting the claims were said in, to pick a comparison day from.
    struct MeetingChoice: Equatable, Identifiable {
        let id: UUID
        let title: String
        let date: Date
    }

    /// The meetings with a known day, oldest first, titled from the read.
    static func meetingChoices(pages: [KnowledgeWikiPage], titles: [UUID: String]) -> [MeetingChoice] {
        KnowledgeObservedTime.meetings(in: pages).map {
            MeetingChoice(id: $0.id, title: titles[$0.id] ?? "", date: $0.date)
        }
    }

    /// What the meeting menu shows: the title with the day, so two meetings with one title stay apart (and read apart).
    static func menuTitle(_ meeting: MeetingChoice) -> String {
        let day = meeting.date.formatted(date: .abbreviated, time: .omitted)
        return meeting.title.isEmpty ? day : "\(meeting.title) · \(day)"
    }

    /// The day `date` falls on in `calendar`'s time zone, as a stated day.
    /// Stated days are Gregorian whatever calendar the person reads in.
    static func day(_ date: Date, calendar: Calendar = .current) -> KnowledgeTemporalValue? {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let parts = gregorian.dateComponents([.year, .month, .day], from: date)
        guard let year = parts.year, let month = parts.month, let day = parts.day else { return nil }
        return KnowledgeTemporalValue(text: String(format: "%04d-%02d-%02d", year, month, day), precision: .day)
    }

    /// The comparison of `entityID` between the ends of two days, read on `basis`.
    static func compare(entityID: UUID, from earlier: Date, to later: Date, basis: Basis, pages: [KnowledgeWikiPage],
                        calendar: Calendar = .current) -> KnowledgeStateComparison? {
        let first = min(earlier, later), second = max(earlier, later)
        guard let firstDay = day(first, calendar: calendar), let secondDay = day(second, calendar: calendar),
              let from = point(firstDay, of: first, basis: basis, calendar: calendar),
              let to = point(secondDay, of: second, basis: basis, calendar: calendar)
        else { return nil }
        return KnowledgeStateComparison.compare(entityID: entityID, earlier: from, later: to,
                                                claims: KnowledgeStateComparison.claims(from: pages))
    }

    /// What the comparison varies: the day asked about (two days, one store) or what the store had recorded by two
    /// days (one day asked about, two recording times).
    enum Axis: String, CaseIterable, Sendable {
        case days, recordings
    }

    /// The comparison of `entityID` on one stated day as the store knew it at the ends of two days (transaction time):
    /// what a meeting imported in between changed about that day. The stated day is read in UTC like every stated date;
    /// each recording day ends where it does in `calendar`.
    static func compareRecordings(entityID: UUID, on day: Date, knownBy earlier: Date, and later: Date,
                                  pages: [KnowledgeWikiPage], calendar: Calendar = .current) -> KnowledgeStateComparison? {
        let first = min(earlier, later), second = max(earlier, later)
        guard let stated = Self.day(day, calendar: calendar),
              let base = KnowledgeStateComparison.Point.endOfDay(stated, knownAt: .distantFuture),
              let from = endOfRecordingDay(first, calendar: calendar), let to = endOfRecordingDay(second, calendar: calendar)
        else { return nil }
        return KnowledgeStateComparison.compare(
            entityID: entityID,
            earlier: KnowledgeStateComparison.Point(validAt: base.validAt, knownAt: from),
            later: KnowledgeStateComparison.Point(validAt: base.validAt, knownAt: to),
            claims: KnowledgeStateComparison.claims(from: pages))
    }

    /// The last second of the day `date` falls on in `calendar`.
    private static func endOfRecordingDay(_ date: Date, calendar: Calendar) -> Date? {
        calendar.dateInterval(of: .day, for: date)?.end.addingTimeInterval(-1)
    }

    /// The point at the end of `day`. Stated dates are UTC days, but "said by" follows the day the person picked in
    /// their own calendar: a meeting held at 18:00 in Los Angeles is on the 10th there although it is the 11th in UTC,
    /// so the source-time bound is the start of the next day in `calendar`, not the UTC midnight.
    private static func point(_ day: KnowledgeTemporalValue, of date: Date, basis: Basis,
                              calendar: Calendar) -> KnowledgeStateComparison.Point? {
        guard let point = KnowledgeStateComparison.Point.endOfDay(day, knownAt: basis == .recordedThen ? nil : .distantFuture)
        else { return nil }
        guard basis == .saidThen else { return point }
        // The calendar's own end of that day: where a zone skips midnight at a daylight-saving change the day
        // starts at 01:00, and the day after it still starts at 00:00.
        guard let next = calendar.dateInterval(of: .day, for: date)?.end else { return nil }
        return point.saying(before: next)
    }

    /// The earliest stated start among the page's claims, else a month before
    /// `now`; the later day is today.
    static func defaultEarlierDate(page: KnowledgeWikiPage, now: Date) -> Date {
        page.sections.flatMap(\.entries).compactMap { $0.fact.qualifiers.validFrom?.bounds?.lower }.min()
            ?? now.addingTimeInterval(-30 * 86_400)
    }

    static func sections(_ comparison: KnowledgeStateComparison, pages: [KnowledgeWikiPage]) -> [Section] {
        let names = Dictionary(pages.flatMap { page in
            [(page.entity.id, page.entity.name)] + page.sections.flatMap(\.entries).flatMap { entry in
                [(entry.subject.id, entry.subject.name)] + (entry.object.map { [($0.id, $0.name)] } ?? [])
            }
        }, uniquingKeysWith: { first, _ in first })
        let evidence = Dictionary(pages.flatMap(\.sections).flatMap(\.entries).compactMap { entry in
            entry.fact.source.evidence.first.map { (entry.fact.id, $0.id) }
        }, uniquingKeysWith: { first, _ in first })
        let entityName = names[comparison.entityID] ?? ""
        return KnowledgeStateComparison.ChangeKind.allCases.compactMap { kind in
            let rows = comparison.changes.filter { $0.kind == kind }.compactMap { change -> Row? in
                guard let shown = change.after ?? change.before else { return nil }
                let claimID = shown.claimIDs.first
                let before = kind == .changed ? change.before.map { text($0, entityName: entityName, names: names) } : nil
                return Row(text: text(shown, entityName: entityName, names: names),
                           before: before.map { String(format: copy("before"), $0) },
                           notes: notes(change),
                           evidence: claimID.flatMap { id in evidence[id].map { .evidence(assertionID: id, evidenceID: $0) } })
            }
            return rows.isEmpty ? nil : Section(kind: kind, title: copy("kind." + kind.rawValue), rows: rows)
        }
    }

    /// A holding in the reader's claim form, in its original direction.
    static func text(_ holding: KnowledgeTemporalState.Holding, entityName: String, names: [UUID: String]) -> String {
        let predicate = NSLocalizedString("knowledge.predicate." + holding.predicate.rawValue, comment: "Claim predicate")
        let other = holding.otherEntityID.map { names[$0] ?? "" }
            ?? holding.value.map(MeetingKnowledgeClaimPresentation.valueText) ?? ""
        let format = NSLocalizedString("detail.knowledge.claim", comment: "Subject, predicate and object in source direction")
        let claim = holding.direction == .outgoing
            ? String(format: format, entityName, predicate, other)
            : String(format: format, other, predicate, entityName)
        guard holding.polarity == .negative else { return claim }
        return String(format: NSLocalizedString("detail.knowledge.negative_claim", comment: "Explicitly negated structured claim"), claim)
    }

    static func notes(_ change: KnowledgeStateComparison.Change) -> [String] {
        var notes: [String] = []
        if let holding = change.after ?? change.before {
            if holding.isTentative { notes.append(KnowledgeTimelinePresentation.text("tentative")) }
            if holding.certainty == .possible { notes.append(copy("possible")) }
        }
        if change.certaintyChanged { notes.append(copy("certainty_changed")) }
        return notes
    }

    static func copy(_ key: String) -> String { NSLocalizedString("knowledge.compare." + key, comment: "Knowledge comparison") }
}
