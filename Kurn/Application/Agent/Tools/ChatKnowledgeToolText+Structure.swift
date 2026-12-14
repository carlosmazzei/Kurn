import Foundation
import KurnCore
import KurnKnowledge

/// Lines for the structure tools (`ChatKnowledgeTools+Structure`), in the same compact form as
/// the other knowledge tools: IDs the model passes back and vocabulary raw values.
extension ChatKnowledgeToolText {
    static func resolved(_ page: KnowledgeWikiPage, match: ChatKnowledgeTools.NameMatch) -> Rendered {
        let name = ChatSourceToolText.renderedField(page.entity.name, limit: 200)
        var line = "- entity \(page.entity.id.uuidString) | \(name.text) | kind: \(page.entity.kind.rawValue)"
            + " | match: \(match.rawValue) | claims: \(Set(page.sections.flatMap(\.entries).map(\.fact.id)).count)"
        if !page.entity.aliases.isEmpty {
            line += " | aliases: " + page.entity.aliases.prefix(10).map { ChatSourceToolText.field($0, limit: 100) }.joined(separator: ", ")
        }
        return Rendered(text: line, omittedScalars: name.omittedScalars)
    }

    /// `edges` is how many edge lines follow: the same statement said in several meetings is one line (G5).
    static func graphHeader(_ graph: KnowledgeGraph, names: [UUID: String], edges: Int? = nil) -> String {
        let root = graph.query.rootID
        let lines = edges ?? graph.edges.count
        var header = "graph around entity \(root.uuidString) | \(ChatSourceToolText.field(names[root] ?? "", limit: 200))"
            + " | depth: \(graph.query.depth) | nodes: \(graph.nodes.count) | edges: \(lines)"
        if lines != graph.edges.count { header += " (claims: \(graph.edges.count))" }
        if graph.isTruncated { header += " | truncated: a node or edge bound was reached" }
        if !graph.frontier.isEmpty {
            header += "\nmore to explore from: " + graph.frontier.prefix(20).map(\.uuidString).joined(separator: ", ")
        }
        if !graph.supersessionCycles.isEmpty {
            header += "\nsupersedes cycles (not ordered): "
                + graph.supersessionCycles.map { "[" + $0.map(\.uuidString).joined(separator: ", ") + "]" }.joined(separator: "; ")
        }
        return header + "\nnodes (node | name | kind | depth), then edges (edge assertion | claim | modality | from node to node | evidence"
            + " | the same statement from other meetings: also assertion evidence):"
    }

    static func node(_ node: KnowledgeGraph.Node) -> Rendered {
        let name = ChatSourceToolText.renderedField(node.entity.name, limit: 200)
        return Rendered(text: "- node \(node.id.uuidString) | \(name.text) | kind: \(node.entity.kind.rawValue) | depth: \(node.depth)",
                        omittedScalars: name.omittedScalars)
    }

    /// `also` are the other claims stating the same thing (G5), each with its first evidence, and `meetings` how
    /// many meetings said it.
    static func edge(_ edge: KnowledgeGraph.Edge, names: [UUID: String], also: [(factID: UUID, evidenceID: UUID?)] = [],
                     meetings: Int = 1) -> Rendered {
        let claim = [names[edge.sourceID] ?? "", edge.predicate.rawValue, names[edge.targetID] ?? ""].joined(separator: " ")
        let text = ChatSourceToolText.renderedField(edge.polarity == .negative ? "NOT " + claim : claim, limit: 400)
        var line = "- edge \(edge.factID.uuidString) | \(text.text) | modality: \(edge.modality.rawValue)"
        if edge.isTentative { line += " | tentative" }
        line += " | from \(edge.sourceID.uuidString) to \(edge.targetID.uuidString)"
        if let evidence = edge.evidenceID { line += " | evidence \(evidence.uuidString)" }
        if !also.isEmpty {
            line += " | stated in \(meetings) meeting\(meetings == 1 ? "" : "s"), also "
                + also.map { "\($0.factID.uuidString)" + ($0.evidenceID.map { " evidence \($0.uuidString)" } ?? "") }
                    .joined(separator: "; ")
        }
        return Rendered(text: line, omittedScalars: text.omittedScalars)
    }

    /// A derived relation: inferred, review-only, never evidence, with the stated claims it follows from.
    static func derivedEdge(_ edge: KnowledgeInference.DerivedEdge, names: [UUID: String]) -> Rendered {
        let claim = [names[edge.sourceID] ?? "", edge.predicate.rawValue, names[edge.targetID] ?? ""].joined(separator: " ")
        let text = ChatSourceToolText.renderedField(claim, limit: 400)
        return Rendered(text: "- derived \(edge.rule.rawValue) | \(text.text) | modality: inferred | from \(edge.sourceID.uuidString)"
                        + " to \(edge.targetID.uuidString) | premises \(premiseList(edge.premiseFactIDs))",
                        omittedScalars: text.omittedScalars)
    }

    /// An owner and a due date that still stand by stated start; a suggestion, not a statement.
    static func derivedCommitment(_ commitment: KnowledgeInference.DerivedCommitment, names: [UUID: String]) -> Rendered {
        let owner = ChatSourceToolText.renderedField(names[commitment.ownerID] ?? "", limit: 200)
        let action = ChatSourceToolText.renderedField(names[commitment.actionID] ?? "", limit: 200)
        return Rendered(text: "- derived commitment | \(owner.text) owns \(action.text) | due: \(commitment.due.text)"
                        + " | modality: inferred | owner \(commitment.ownerID.uuidString) | action \(commitment.actionID.uuidString)"
                        + " | premises \(premiseList(commitment.premiseFactIDs))",
                        omittedScalars: owner.omittedScalars + action.omittedScalars)
    }

    /// Two identities that may be one; a person for review, never merged by the tool.
    static func sameAsCandidate(_ candidate: KnowledgeInference.SameAsCandidate, names: [UUID: String]) -> Rendered {
        let first = ChatSourceToolText.renderedField(names[candidate.firstID] ?? "", limit: 200)
        let second = ChatSourceToolText.renderedField(names[candidate.secondID] ?? "", limit: 200)
        let score = String(format: "%.2f", candidate.score)
        var signals: [String] = []
        if candidate.exactName { signals.append("same name") }
        if candidate.aliasMatch { signals.append("alias match") }
        if candidate.tokenSimilarity > 0 { signals.append("shared words \(String(format: "%.2f", candidate.tokenSimilarity))") }
        if let spelling = candidate.characterSimilarity {
            signals.append("similar spelling \(String(format: "%.2f", spelling))")
        }
        return Rendered(text: "- possible same_as | \(first.text) / \(second.text) | modality: inferred | needs human review"
                        + " | because: \(signals.joined(separator: ", ")) | score: \(score) (experimental, not a probability) | \(candidate.firstID.uuidString)"
                        + " and \(candidate.secondID.uuidString)",
                        omittedScalars: first.omittedScalars + second.omittedScalars)
    }

    private static func premiseList(_ ids: [UUID]) -> String { ids.map(\.uuidString).joined(separator: ", ") }

    /// Every identity the pages name, by ID.
    static func names(_ pages: [KnowledgeWikiPage]) -> [UUID: String] {
        Dictionary(pages.flatMap { page in
            [(page.entity.id, page.entity.name)] + page.sections.flatMap(\.entries).flatMap { entry in
                [(entry.subject.id, entry.subject.name)] + (entry.object.map { [($0.id, $0.name)] } ?? [])
            }
        }, uniquingKeysWith: { first, _ in first })
    }

    /// A holding in its stated direction, `NOT` first when negated.
    static func holding(_ holding: KnowledgeTemporalState.Holding, entity: KnowledgeWikiSnapshot.Entity,
                        names: [UUID: String]) -> String {
        let other = holding.otherEntityID.map { names[$0] ?? "" } ?? holding.value.map(valueText) ?? ""
        let parts = holding.direction == .outgoing ? [entity.name, holding.predicate.rawValue, other]
            : [other, holding.predicate.rawValue, entity.name]
        let claim = parts.filter { !$0.isEmpty }.joined(separator: " ")
        return holding.polarity == .negative ? "NOT " + claim : claim
    }

    static func change(_ change: KnowledgeStateComparison.Change, entity: KnowledgeWikiSnapshot.Entity,
                       names: [UUID: String]) -> Rendered {
        guard let shown = change.after ?? change.before else { return Rendered(text: "- \(change.kind.rawValue)") }
        let text = ChatSourceToolText.renderedField(holding(shown, entity: entity, names: names), limit: 400)
        var omitted = text.omittedScalars
        var line = "- \(change.kind.rawValue) | \(text.text)"
        if change.kind == .changed, let before = change.before {
            let earlier = ChatSourceToolText.renderedField(holding(before, entity: entity, names: names), limit: 400)
            line += " | before: \(earlier.text)"
            omitted += earlier.omittedScalars
        }
        let certainty = [change.before, change.after].compactMap { $0?.certainty.rawValue }
        line += " | certainty: " + (change.certaintyChanged ? certainty.joined(separator: " → ") : shown.certainty.rawValue)
        if shown.isTentative { line += " | tentative" }
        let claims = Set((change.before?.claimIDs ?? []) + (change.after?.claimIDs ?? [])).sorted { $0.uuidString < $1.uuidString }
        line += " | assertions " + claims.prefix(10).map(\.uuidString).joined(separator: ", ")
        return Rendered(text: line, omittedScalars: omitted)
    }

    static func conflict(_ conflict: KnowledgeTemporalState.Conflict, side: String) -> Rendered {
        Rendered(text: "- conflict at \(side) | \(conflict.predicate.rawValue) | \(conflict.reason.rawValue) | assertions "
            + conflict.claimIDs.prefix(10).map(\.uuidString).joined(separator: ", "))
    }

    struct OpenAction {
        let page: KnowledgeWikiPage
        let projection: KnowledgeLifecycleProjection
        let state: KnowledgeLifecycleProjection.Snapshot?
        /// What holds for the action at the same moment, so former assignees and superseded due
        /// dates are left out and proposals stay marked.
        let holdings: KnowledgeTemporalState
    }

    static func openAction(_ action: OpenAction, names: [UUID: String]) -> Rendered {
        let entity = action.page.entity
        let name = ChatSourceToolText.renderedField(entity.name, limit: 200)
        var line = "- action \(entity.id.uuidString) | \(name.text) | status: "
        if let state = action.state {
            let since = action.projection.transitions[state.transitionIndex].stated.text
            line += "\(state.status.rawValue) (\(state.certainty.rawValue), since \(since))"
        } else {
            line += "unknown"
        }
        let held = action.holdings.holdings.filter { $0.polarity == .positive }
        func shown(_ text: String, _ holding: KnowledgeTemporalState.Holding) -> String {
            holding.isTentative ? text + " (tentative)" : text
        }
        // Each detail is shown once per distinct text; the claims listed are those of exactly the details shown.
        func details(_ text: (KnowledgeTemporalState.Holding) -> String?, limit: Int)
            -> (texts: [String], claims: Set<String>) {
            var claimsByText: [String: Set<String>] = [:]
            for holding in held {
                guard let detail = text(holding) else { continue }
                claimsByText[detail, default: []].formUnion(holding.claimIDs.map(\.uuidString))
            }
            let kept = Array(claimsByText.keys.sorted().prefix(limit))
            return (kept, Set(kept.flatMap { claimsByText[$0] ?? [] }))
        }
        let assigned = details({ holding in
            guard (holding.predicate == .assignedTo && holding.direction == .outgoing)
                    || (holding.predicate == .owns && holding.direction == .incoming),
                  let other = holding.otherEntityID else { return nil }
            return shown(ChatSourceToolText.field(names[other] ?? "", limit: 100), holding)
        }, limit: 5)
        if !assigned.texts.isEmpty { line += " | assigned: " + assigned.texts.joined(separator: ", ") }
        let due = details({ holding in
            guard holding.predicate == .dueOn && holding.direction == .outgoing, let value = holding.value else { return nil }
            return shown(valueText(value), holding)
        }, limit: 3)
        if !due.texts.isEmpty { line += " | due: " + due.texts.joined(separator: ", ") }
        // The claims the assignees and due dates above come from, so a cited detail can be traced to its evidence.
        let detailClaims = assigned.claims.union(due.claims)
        if !detailClaims.isEmpty { line += " | claims: " + detailClaims.sorted().joined(separator: ", ") }
        let anomalies = Set(action.projection.anomalies.map(\.code.rawValue)).sorted()
        if !anomalies.isEmpty { line += " | anomalies: " + anomalies.joined(separator: ", ") }
        return Rendered(text: line, omittedScalars: name.omittedScalars)
    }

    static func context(_ context: KnowledgeBrowserContext, meetings: Int) -> Rendered {
        let name = ChatSourceToolText.renderedField(context.name, limit: 200)
        return Rendered(text: "- context \(context.id?.uuidString ?? "unknown") | kind: \(context.kind.rawValue)"
            + " | \(name.text.isEmpty ? "(no name)" : name.text) | meetings: \(meetings)", omittedScalars: name.omittedScalars)
    }

    static func meeting(_ id: UUID, title: String, claims: Int) -> Rendered {
        let shown = ChatSourceToolText.renderedField(title, limit: 200)
        return Rendered(text: "- meeting \(id.uuidString) | \(shown.text) | claims: \(claims)", omittedScalars: shown.omittedScalars)
    }

    /// A dated change the claims state, after the steps: kind, what it became (an owner by name), what it
    /// replaced, when it happened as stated, when it was recorded (`late` when learned after the day it
    /// changed) and the claims that state it.
    static func event(_ event: KnowledgeEventDerivation.Event, names: [UUID: String]) -> Rendered {
        // The name is clipped well inside the outer limit, so a long one can never cut the ID that follows it.
        // An owner is shown with its ID too: two people can share a name, and the swap between them must stay legible.
        func shown(_ value: String) -> String {
            guard event.kind == .assigned, let id = UUID(uuidString: value) else {
                return UUID(uuidString: value).flatMap { names[$0] } ?? value
            }
            return names[id].map { "\(ChatSourceToolText.field($0, limit: 120)) (\(id.uuidString))" } ?? id.uuidString
        }
        let detail = ChatSourceToolText.renderedField(shown(event.detail), limit: 240)
        let previous = event.previous.map { " | replaced \(ChatSourceToolText.field(shown($0), limit: 240))" } ?? ""
        let when = event.occurredAt?.text ?? "no stated date"
        let line = "- change \(event.kind.rawValue) | \(detail.text)\(previous) | stated \(when)"
            + " | recorded \(ChatSourceToolText.date(event.recordedAt))\(event.isLate ? " (late)" : "")"
            + " | claims \(event.claimIDs.map(\.uuidString).joined(separator: ", "))"
        return Rendered(text: line, omittedScalars: detail.omittedScalars)
    }

    static func influence(_ step: KnowledgeInfluenceTrace.Step) -> Rendered {
        let fact = step.entry.fact
        let text = ChatSourceToolText.renderedField(claimText(step.entry), limit: 400)
        let speakers = step.speakers.map { ChatSourceToolText.field($0, limit: 100) }.joined(separator: ", ")
        // The claim it directly updates; older ones are counted, so a long history stays within the budget.
        let replaces = step.replaces.first.map { $0.uuidString + (step.replaces.count > 1 ? " (+\(step.replaces.count - 1) earlier)" : "") }
            ?? "none"
        let evidence = fact.source.evidence.map { "\($0.id.uuidString) \(timestamp($0.startMs))" }.joined(separator: ", ")
        let line = "- \(fact.id.uuidString) | \(text.text) | \(qualifiers(fact.qualifiers)) | meeting "
            + "\(fact.source.meetingID.uuidString) | speakers \(speakers.isEmpty ? "none" : speakers) | replaces \(replaces)"
            + " | evidence \(evidence.isEmpty ? "none" : evidence)"
        return Rendered(text: line, omittedScalars: text.omittedScalars)
    }
}
