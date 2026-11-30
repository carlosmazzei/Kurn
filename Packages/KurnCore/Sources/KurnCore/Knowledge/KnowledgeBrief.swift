import Foundation

/// K7.3 `knowledge_brief`: a map of what an authorized read of canonical knowledge holds, small enough to sit in a
/// system prompt — the busiest entities, the action items not yet closed and the latest stated changes. It is a
/// projection of the pages only (the same ones the knowledge tools answer from), computed on read and never stored,
/// and it reads **no clock**: the same pages always give the same brief, so a prompt that carries it changes only
/// when the knowledge does and the vendor's prompt cache holds. It is orientation, never evidence: every line names
/// an ID to query, and nothing in it is a claim to cite.
public struct KnowledgeBrief: Equatable, Sendable {
    public struct Limits: Equatable, Sendable {
        public var entities: Int
        public var actions: Int
        public var changes: Int

        public init(entities: Int = 8, actions: Int = 5, changes: Int = 5) {
            self.entities = max(0, entities)
            self.actions = max(0, actions)
            self.changes = max(0, changes)
        }

        public static let standard = Limits()
    }

    public struct Entity: Equatable, Sendable {
        public let id: UUID
        public let name: String
        public let kind: KnowledgeEntityKind
        /// Claims on the entity's page, each counted once.
        public let claims: Int
    }

    public struct Action: Equatable, Sendable {
        public let id: UUID
        public let name: String
        /// The latest status the action's claims state; never `completed` or `cancelled`.
        public let status: KnowledgeStatus
    }

    public struct Change: Equatable, Sendable {
        public let entityID: UUID
        public let entityName: String
        public let kind: KnowledgeEventKind
        /// What it became: a status raw value, a due date's text or the new owner's name.
        public let detail: String
        public let stated: KnowledgeTemporalValue?
        /// Learned after the day it changed (K3.5's rule).
        public let isLate: Bool
    }

    /// Distinct entities, claims and meetings the pages show, before any limit.
    public let entityCount: Int
    public let claimCount: Int
    public let meetingCount: Int
    public let entities: [Entity]
    public let openActions: [Action]
    public let changes: [Change]

    /// Action statuses after which nothing is left to do, unless reopened.
    static let closedStatuses: Set<KnowledgeStatus> = [.completed, .cancelled]

    public var isEmpty: Bool { entities.isEmpty && openActions.isEmpty && changes.isEmpty }

    public static func build(pages: [KnowledgeWikiPage], limits: Limits = .standard) -> KnowledgeBrief {
        var names: [UUID: String] = [:]
        var facts = Set<UUID>(), meetings = Set<UUID>()
        for page in pages {
            names[page.entity.id] = page.entity.name
            for entry in page.sections.flatMap(\.entries) {
                names[entry.subject.id] = names[entry.subject.id] ?? entry.subject.name
                if let object = entry.object { names[object.id] = names[object.id] ?? object.name }
                if facts.insert(entry.fact.id).inserted { meetings.insert(entry.fact.source.meetingID) }
            }
        }
        let sized = pages.map { page in
            (page: page, claims: Set(page.sections.flatMap(\.entries).map(\.fact.id)).count)
        }.sorted(by: busier)
        let entities = sized.prefix(limits.entities).map {
            Entity(id: $0.page.entity.id, name: $0.page.entity.name, kind: $0.page.entity.kind, claims: $0.claims)
        }
        return KnowledgeBrief(entityCount: pages.count, claimCount: facts.count, meetingCount: meetings.count,
                              entities: entities, openActions: openActions(sized, pages: pages, limit: limits.actions),
                              changes: changes(pages, names: names, limit: limits.changes))
    }

    /// Most claims first, then by folded name and ID, so ties never depend on page order.
    private static func busier(_ lhs: (page: KnowledgeWikiPage, claims: Int), _ rhs: (page: KnowledgeWikiPage, claims: Int)) -> Bool {
        if lhs.claims != rhs.claims { return lhs.claims > rhs.claims }
        let left = KnowledgeEntityResolver.normalizedName(lhs.page.entity.name)
        let right = KnowledgeEntityResolver.normalizedName(rhs.page.entity.name)
        if left != right { return left < right }
        return lhs.page.entity.id.uuidString < rhs.page.entity.id.uuidString
    }

    /// Actions whose latest stated status is not a closure. An action no claim gives a status is not listed: nothing
    /// says whether it is open. The status is the last transition, not the one in force on a day, so no clock is read.
    private static func openActions(_ sized: [(page: KnowledgeWikiPage, claims: Int)], pages: [KnowledgeWikiPage],
                                    limit: Int) -> [Action] {
        guard limit > 0 else { return [] }
        // A status stated for a period (it has an end) is a temporary holding, not a durable transition: like the event
        // derivation, leave it out, so a cancellation that only lasted a week never hides an action that is still open.
        let claims = KnowledgeStateComparison.claims(from: pages).filter { $0.validTo == nil }
        var open: [Action] = []
        for item in sized where item.page.entity.kind == .actionItem {
            let projection = KnowledgeLifecycle.action.project(entityID: item.page.entity.id, knownAt: .distantFuture, claims: claims)
            guard let status = projection.transitions.last?.status, !closedStatuses.contains(status) else { continue }
            open.append(Action(id: item.page.entity.id, name: item.page.entity.name, status: status))
            if open.count == limit { break }
        }
        return open
    }

    /// The changes with the latest stated start first; one with no stated date is the oldest, and ties follow the
    /// event key.
    private static func changes(_ pages: [KnowledgeWikiPage], names: [UUID: String], limit: Int) -> [Change] {
        let events = KnowledgeEventDerivation.events(from: pages).sorted { lhs, rhs in
            let left = lhs.occurredAt?.bounds?.lower ?? .distantPast, right = rhs.occurredAt?.bounds?.lower ?? .distantPast
            return left != right ? left > right : lhs.key < rhs.key
        }
        return events.prefix(limit).map { event in
            let detail = event.kind == .assigned ? (UUID(uuidString: event.detail).flatMap { names[$0] } ?? event.detail) : event.detail
            return Change(entityID: event.entityID, entityName: names[event.entityID] ?? "", kind: event.kind,
                          detail: detail, stated: event.occurredAt, isLate: event.isLate)
        }
    }
}
