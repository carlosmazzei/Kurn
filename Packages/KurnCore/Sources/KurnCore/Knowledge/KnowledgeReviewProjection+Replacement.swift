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
        /// The upper bound of the stated end's period, when one is stated.
        let end: Date?
    }

    /// The most replacement hints kept, best first: each later statement names at most one, so a selection's
    /// handovers stay readable and never crowd out the inbox's other hints or its identity decisions.
    public static let replacementLimit = 256

    /// For each subject and predicate, each dated statement that names something else than every statement of
    /// the latest earlier start wholly before it, paired with the first of those (by ID): for a `replaceable`
    /// predicate always, for a single-valued one only when the later statement states its own end and the earlier
    /// one had not stated an end before the later one began. Statements with the same start are not ordered, so a
    /// same-day restatement never hides a handover beside it. Only established, positive, stated (not inferred)
    /// claims count, so work done on an action, a proposal, a denial or a restatement of the same value never
    /// raises one. Returns at most `replacementLimit` hints, earliest later statement first, and whether any
    /// were left out.
    static func replacementHints(_ entries: [KnowledgeWikiPage.Entry]) -> (hints: [KnowledgeReviewHint], truncated: Bool) {
        var slots: [Slot: [Statement]] = [:]
        for entry in entries {
            let fact = entry.fact, qualifiers = fact.qualifiers
            let isReplaceable = replaceable.contains(fact.predicate)
            guard isReplaceable || KnowledgeTemporalReducer.singleValued.contains(fact.predicate),
                  qualifiers.polarity == .positive, qualifiers.modality != .inferred,
                  !KnowledgeTemporalReducer.tentative.contains(qualifiers.modality),
                  let start = qualifiers.validFrom?.bounds else { continue }
            let detail: Detail = entry.object.map { .entity($0.id) } ?? .value(fact.value)
            // A stated end too imprecise to place still counts as stated, never as already over.
            let end = qualifiers.validTo.map { $0.bounds?.upper ?? .distantFuture }
            slots[Slot(subject: entry.subject.id, predicate: fact.predicate), default: []].append(
                Statement(id: fact.id, lower: start.lower, upper: start.upper, detail: detail, end: end))
        }
        var found: [(later: Statement, hint: KnowledgeReviewHint)] = []
        for (slot, statements) in slots {
            // One sweep: later statements in start order, earlier ones joining once their whole start is past.
            let byStart = statements.sorted { ($0.lower, $0.id.uuidString) < ($1.lower, $1.id.uuidString) }
            let byStartEnd = statements.sorted { ($0.upper, $0.id.uuidString) < ($1.upper, $1.id.uuidString) }
            var next = 0, latest: Date?, previous: [Statement] = []
            for later in byStart {
                while next < byStartEnd.count, byStartEnd[next].upper <= later.lower {
                    let joining = byStartEnd[next]
                    if latest.map({ joining.lower > $0 }) ?? true {
                        latest = joining.lower
                        previous = [joining]
                    } else if joining.lower == latest {
                        previous.append(joining)
                    }
                    next += 1
                }
                if !replaceable.contains(slot.predicate), later.end == nil { continue }
                guard !previous.contains(where: { $0.detail == later.detail }),
                      let earlier = previous.sorted(by: { $0.id.uuidString < $1.id.uuidString }).first(where: { earlier in
                          replaceable.contains(slot.predicate) || (earlier.end.map { $0 > later.lower } ?? true)
                      }) else { continue }
                found.append((later, .init(kind: .possibleReplacement, assertionIDs: [earlier.id, later.id])))
            }
        }
        let ordered = found.sorted { ($0.later.lower, $0.later.id.uuidString) < ($1.later.lower, $1.later.id.uuidString) }
        return (ordered.prefix(replacementLimit).map(\.hint), ordered.count > replacementLimit)
    }
}
