import Foundation

/// The per-page bound of the stored library pages (K8.3, CLAUDE.md "Whole-library reader"): one entity with thousands of
/// claims must not stop every other page from being published, so a stored page keeps its first `limit` claims and
/// says how many it left out. Nothing is hidden silently: `omittedClaims` is shown by every reader, and the claims
/// themselves stay in the canonical store (a scoped read of the entity's meetings shows all of them).
extension KnowledgeWikiPage {
    /// The most claims a stored page keeps before it is bounded.
    public static let storedEntryLimit = 400

    /// This page with at most `limit` claims, in section order and each section's own order; sections left with none
    /// are dropped. A generated narrative is dropped when it cites a claim that was left out (a citation to nothing
    /// would be unverifiable). A page within the limit is returned as it is.
    public func bounded(entries limit: Int) -> KnowledgeWikiPage {
        let total = sections.reduce(0) { $0 + $1.entries.count }
        let allowed = max(0, limit)
        guard total > allowed else { return self }
        var left = allowed
        var kept: [Section] = []
        for section in sections where left > 0 {
            let entries = Array(section.entries.prefix(left))
            left -= entries.count
            kept.append(Section(kind: section.kind, entries: entries))
        }
        let keptIDs = Set(kept.flatMap(\.entries).map(\.fact.id))
        let cited = narrative?.paragraphs.flatMap(\.assertionIDs) ?? []
        var page = KnowledgeWikiPage(entity: entity, revision: revision, sections: kept,
                                     narrative: cited.allSatisfy(keptIDs.contains) ? narrative : nil)
        page.omittedClaims = total - allowed + (omittedClaims ?? 0)
        return page
    }

    /// Every claim the page stands for: the ones it shows and the ones a bounded copy left out.
    public var claimCount: Int { sections.reduce(0) { $0 + $1.entries.count } + (omittedClaims ?? 0) }
}
