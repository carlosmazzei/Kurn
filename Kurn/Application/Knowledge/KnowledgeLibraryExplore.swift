import Foundation
import KurnCore
import KurnKnowledge

/// The meetings a library page was said in, bounded to the scoped reader's set (K8.5): the newest `limit` by each
/// meeting's latest claim time, so graph, timeline, compare and evidence can open from a library page.
enum KnowledgeLibraryExplore {
    struct EntityScope: Equatable {
        let meetingIDs: Set<UUID>
        /// How many of the page's meetings did not fit the bound.
        let omitted: Int
    }

    static func scope(for page: KnowledgeWikiPage, limit: Int = KnowledgeSourceSet.maximumMeetings) -> EntityScope {
        var newest: [UUID: Date] = [:]
        for entry in page.sections.flatMap(\.entries) {
            let meeting = entry.fact.source.meetingID
            let recorded = entry.fact.source.recordedAt
            if recorded > newest[meeting] ?? .distantPast { newest[meeting] = recorded }
        }
        let ordered = newest.sorted { lhs, rhs in
            lhs.value == rhs.value ? lhs.key.uuidString < rhs.key.uuidString : lhs.value > rhs.value
        }.map(\.key)
        return EntityScope(meetingIDs: Set(ordered.prefix(max(0, limit))), omitted: max(0, ordered.count - limit))
    }
}
