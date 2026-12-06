//
//  KnowledgeReviewProjection+Replacement.swift
//  KurnCore
//
//  "Possible replacement" review hints (CLAUDE.md, "Knowledge review inbox (K2.6)"; roadmap G4). The
//  temporal reducer keeps two assignments of one action side by side, because nothing says the second
//  one ended the first; and a later status stated with an explicit end displaces an earlier one without
//  saying whether the earlier one resumes. Both are a person's call, so they are listed for review and
//  never resolved: no claim is rewritten, ended or ranked, and the hint never says which one is true.
//  The idea comes from Graphiti's edge-invalidation prompt; here it is a deterministic rule and no
//  model is asked.
//

import Foundation

extension KnowledgeReviewProjection {
    /// Predicates the reducer keeps several values of side by side, where a later statement may still have
    /// handed the slot to someone else.
    public static let replaceable: Set<KnowledgePredicate> = [.assignedTo]

    private struct Slot: Hashable {
        let subject: UUID
        let predicate: KnowledgePredicate
    }

    private enum Detail: Hashable {
        case entity(UUID)
        case value(KnowledgeTypedValue?)
    }

    private struct Statement {
        let id: UUID
        let lower: Date
        let upper: Date
        let detail: Detail
        let statesEnd: Bool
    }

    /// For each subject and predicate, every pair of consecutive dated statements (in stated order) whose
    /// later one names something else and starts wholly after the earlier one's stated start: for a
    /// `replaceable` predicate always, for a single-valued one only when the later statement states its own
    /// end. Only established, positive, stated (not inferred) claims count, so work done on an action, a
    /// proposal, a denial or a restatement of the same value never raises one.
    static func replacementHints(_ entries: [KnowledgeWikiPage.Entry]) -> [KnowledgeReviewHint] {
        var slots: [Slot: [Statement]] = [:]
        for entry in entries {
            let fact = entry.fact, qualifiers = fact.qualifiers
            let isReplaceable = replaceable.contains(fact.predicate)
            guard isReplaceable || KnowledgeTemporalReducer.singleValued.contains(fact.predicate),
                  qualifiers.polarity == .positive, qualifiers.modality != .inferred,
                  !KnowledgeTemporalReducer.tentative.contains(qualifiers.modality),
                  let start = qualifiers.validFrom?.bounds else { continue }
            let detail: Detail = entry.object.map { .entity($0.id) } ?? .value(fact.value)
            slots[Slot(subject: entry.subject.id, predicate: fact.predicate), default: []].append(
                Statement(id: fact.id, lower: start.lower, upper: start.upper, detail: detail,
                          statesEnd: qualifiers.validTo != nil))
        }
        var hints: [KnowledgeReviewHint] = []
        for (slot, statements) in slots {
            let ordered = statements.sorted {
                ($0.lower, $0.upper, $0.id.uuidString) < ($1.lower, $1.upper, $1.id.uuidString)
            }
            for (earlier, later) in zip(ordered, ordered.dropFirst())
            where later.detail != earlier.detail && later.lower >= earlier.upper
                && (replaceable.contains(slot.predicate) || later.statesEnd) {
                hints.append(.init(kind: .possibleReplacement, assertionIDs: [earlier.id, later.id]))
            }
        }
        return hints
    }
}
