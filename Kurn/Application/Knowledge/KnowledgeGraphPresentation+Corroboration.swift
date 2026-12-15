import Foundation
import KurnCore
import KurnKnowledge

/// G5 in the Graph Explorer: a statement said in several meetings is drawn once (`KnowledgeCorroboration`), and
/// its row says where it was said, each place opening its own passage, so no claim or evidence is lost by folding.
extension KnowledgeGraphPresentation {
    /// One meeting's statement of a folded relationship.
    struct Corroboration: Equatable, Identifiable {
        var id: UUID { factID }
        let factID: UUID
        /// The meeting's title.
        let meeting: String
        /// That claim's first cited passage.
        let evidence: KnowledgeBrowserRoute?
    }

    static func factIndex(_ pages: [KnowledgeWikiPage]) -> [UUID: KnowledgeWikiSnapshot.Fact] {
        Dictionary(pages.flatMap { $0.sections.flatMap(\.entries) }.map { ($0.fact.id, $0.fact) }, uniquingKeysWith: { first, _ in first })
    }

    /// Fills a folded edge's sources: one row per claim, by meeting date (then claim), and how many meetings said it.
    static func corroborate(_ edge: inout Edge, facts: [UUID: KnowledgeWikiSnapshot.Fact], meetingTitles: [UUID: String]) {
        let claims = edge.factIDs.compactMap { facts[$0] }.sorted { left, right in
            let leftDate = left.source.observedAt ?? left.source.recordedAt, rightDate = right.source.observedAt ?? right.source.recordedAt
            return leftDate == rightDate ? left.id.uuidString < right.id.uuidString : leftDate < rightDate
        }
        edge.corroboration = claims.map { fact in
            Corroboration(factID: fact.id, meeting: meetingTitles[fact.source.meetingID] ?? copy("unnamed"),
                          evidence: fact.source.evidence.first.map { .evidence(assertionID: fact.id, evidenceID: $0.id) })
        }
        edge.meetingCount = max(Set(claims.map(\.source.meetingID)).count, 1)
    }

    /// "Stated in 3 meetings", or "Stated 2 times" when one meeting said it more than once.
    static func corroborationNotes(_ edge: Edge) -> [String] {
        corroborationNote(claims: edge.factIDs.count, meetings: edge.meetingCount).map { [$0] } ?? []
    }

    /// The same words for any folded statement, a search result included; nil for a single claim.
    static func corroborationNote(claims: Int, meetings: Int) -> String? {
        guard claims > 1 else { return nil }
        return meetings > 1 ? String(format: copy("corroborated"), meetings) : String(format: copy("restated"), claims)
    }

    /// A folded search result's note: how many meetings, or times, its statement was made.
    static func corroborationNote(_ hit: KnowledgeSearchHit) -> String? {
        corroborationNote(claims: hit.assertionIDs.count, meetings: hit.meetingIDs.count)
    }
}
