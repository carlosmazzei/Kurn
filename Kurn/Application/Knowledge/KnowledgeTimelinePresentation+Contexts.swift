import Foundation
import KurnCore
import KurnKnowledge

/// The timeline grouped by context (K3.3): one block per context the shown claims were said in, in the Graph
/// Explorer's lane order (kind, unknown last, then title), each with its own months and undated claims. Nothing is
/// filtered or moved in time; a claim belongs to its meeting's context and is only regrouped.
extension KnowledgeTimelinePresentation {
    struct ContextMonth: Equatable {
        let month: KnowledgeTemporalValue
        let entries: [KnowledgeTimeline.Entry]
    }

    struct ContextGroup: Equatable, Identifiable {
        let lane: KnowledgeGraphPresentation.Lane
        let months: [ContextMonth]
        let undated: [KnowledgeTimeline.Entry]
        var id: String { lane.id }
    }

    /// The contexts the timeline's claims were said in, grouped. A meeting missing from `contexts` is in context
    /// `unknown`. Entry order inside a month and month order are those of `timeline`.
    static func grouped(_ timeline: KnowledgeTimeline, contexts: [UUID: KnowledgeBrowserContext]) -> [ContextGroup] {
        func context(of entry: KnowledgeTimeline.Entry) -> KnowledgeBrowserContext {
            contexts[entry.item.fact.source.meetingID] ?? .unknown
        }
        var found: [String: KnowledgeBrowserContext] = [:]
        var months: [String: [ContextMonth]] = [:]
        var undated: [String: [KnowledgeTimeline.Entry]] = [:]
        for period in timeline.periods {
            for entry in period.entries {
                let owner = context(of: entry)
                let key = KnowledgeGraphPresentation.laneID(owner)
                found[key] = owner
                var list = months[key] ?? []
                if let last = list.last, last.month == period.month {
                    list[list.count - 1] = ContextMonth(month: period.month, entries: last.entries + [entry])
                } else {
                    list.append(ContextMonth(month: period.month, entries: [entry]))
                }
                months[key] = list
            }
        }
        for entry in timeline.undated {
            let owner = context(of: entry)
            let key = KnowledgeGraphPresentation.laneID(owner)
            found[key] = owner
            undated[key, default: []].append(entry)
        }
        return found.values.sorted(by: KnowledgeGraphPresentation.laneOrder).map { owner in
            let key = KnowledgeGraphPresentation.laneID(owner)
            return ContextGroup(lane: KnowledgeGraphPresentation.lane(owner), months: months[key] ?? [], undated: undated[key] ?? [])
        }
    }
}
