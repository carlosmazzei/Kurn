import Foundation

/// The third clock (K7.1). A claim has a stated valid time, a transaction time (when the store learned it, set when
/// its meeting is compiled into knowledge) and a source time (`observedAt`, when it was said: the date of the meeting
/// its evidence quotes). A meeting imported long after it happened therefore changes what was *known* only from its
/// import, yet "what had been said by then" must still include it. The three are never mixed: this filter reads only
/// `observedAt`, the reducer only the other two.
public enum KnowledgeObservedTime {
    /// The claims said in a meeting held before `upper` (exclusive: a recording keeps fractions of a second, so a day
    /// ends at the midnight that starts the next one). A claim whose source time is unknown is left out: nothing says
    /// it had been said by then.
    public static func saidBefore(_ upper: Date, in claims: [KnowledgeTemporalClaim]) -> [KnowledgeTemporalClaim] {
        claims.filter { claim in claim.observedAt.map { $0 < upper } ?? false }
    }

    /// The claims whose source time is unknown, which `saidBefore` cannot place and a reader should say so about.
    public static func unplaced(in claims: [KnowledgeTemporalClaim]) -> [KnowledgeTemporalClaim] {
        claims.filter { $0.observedAt == nil }
    }
}

extension KnowledgeObservedTime {
    /// A meeting the pages' claims were said in, with the day it was held (the earliest recording its claims quote).
    public struct Meeting: Equatable, Sendable {
        public let id: UUID
        public let date: Date
    }

    /// The meetings with a known date among `pages`' claims, oldest first (ties by ID): the choices for "as said
    /// by meeting X". A meeting none of whose claims has a source time cannot be placed and is not listed.
    public static func meetings(in pages: [KnowledgeWikiPage]) -> [Meeting] {
        var dates: [UUID: Date] = [:]
        for entry in pages.flatMap({ $0.sections.flatMap(\.entries) }) {
            guard let observed = entry.fact.source.observedAt else { continue }
            let id = entry.fact.source.meetingID
            dates[id] = min(dates[id] ?? observed, observed)
        }
        return dates.map { Meeting(id: $0.key, date: $0.value) }
            .sorted { ($0.date, $0.id.uuidString) < ($1.date, $1.id.uuidString) }
    }
}

extension KnowledgeObservedTime {
    /// Pages restricted to what had been said by a date (K7.1 `as_of`).
    public struct Restriction: Equatable, Sendable {
        /// Only the claims said by the cutoff, without generated narratives (they summarize every meeting, so
        /// none can be trusted to describe an earlier state). A page left with no claim is dropped.
        public let pages: [KnowledgeWikiPage]
        /// Distinct claims kept, said in a later meeting, and with no known meeting date.
        public let shown: Int
        public let hiddenLater: Int
        public let hiddenUnplaced: Int
    }

    /// The exclusive end of a stated UTC day: midnight starting the next one. A recording keeps fractions of a second,
    /// so a day is "everything before this instant", never "up to its last whole second".
    public static func dayEnd(_ day: KnowledgeTemporalValue) -> Date? {
        guard day.precision == .day else { return nil }
        return day.bounds?.upper
    }

    /// Restricts `pages` to the claims whose meeting was held before `upper` (exclusive, as `dayEnd` gives it). A claim
    /// shown on two pages (as subject and as object) is counted once; a claim with an unknown source time is left out
    /// and counted.
    public static func restricting(_ pages: [KnowledgeWikiPage], saidBefore upper: Date) -> Restriction {
        var kept = Set<UUID>(), later = Set<UUID>(), unplaced = Set<UUID>()
        var result: [KnowledgeWikiPage] = []
        for page in pages {
            var sections: [KnowledgeWikiPage.Section] = []
            for section in page.sections {
                var entries: [KnowledgeWikiPage.Entry] = []
                for entry in section.entries {
                    let id = entry.fact.id
                    guard let observed = entry.fact.source.observedAt else {
                        unplaced.insert(id)
                        continue
                    }
                    if observed < upper {
                        kept.insert(id)
                        entries.append(entry)
                    } else {
                        later.insert(id)
                    }
                }
                if !entries.isEmpty { sections.append(KnowledgeWikiPage.Section(kind: section.kind, entries: entries)) }
            }
            if !sections.isEmpty {
                result.append(KnowledgeWikiPage(entity: page.entity, revision: page.revision, sections: sections, narrative: nil))
            }
        }
        return Restriction(pages: result, shown: kept.count, hiddenLater: later.count, hiddenUnplaced: unplaced.count)
    }
}
