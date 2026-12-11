import Foundation

/// The small per-scope record of which entity pages are stored and under which digest (K8.3). It holds IDs and digests
/// only, never page text, so its size is proportional to the number of entities and it is refused past `entityLimit`
/// instead of being truncated. A cache of the canonical rows: the pages it lists are rebuildable and are dropped when
/// their digest stops matching. Pure and Foundation-only.
public struct KnowledgePageIndex: Equatable, Sendable {
    public static let version = 1
    public static let entityLimit = KnowledgeWikiProjector.entityLimit

    public enum Failure: Error, Equatable, Sendable {
        case tooManyEntities, invalidDigest, unsupportedVersion, invalidScope
    }

    /// What publication has to do to bring the stored pages to the projected ones.
    public struct Plan: Equatable, Sendable {
        /// Pages to write: new, or stored under a digest that moved. Sorted by ID.
        public let upserts: [UUID]
        /// Pages to remove: the entity no longer has a visible claim. Sorted by ID.
        public let deletes: [UUID]
        /// Pages already stored under the digest they project to now. Sorted by ID.
        public let unchanged: [UUID]
        public var isEmpty: Bool { upserts.isEmpty && deletes.isEmpty }
    }

    public let scopeKey: String
    /// The canonical revision the pages were last brought to. Informational: a page is valid by its digest.
    public let canonicalRevision: Int
    public let digests: [UUID: String]

    public init(scopeKey: String, canonicalRevision: Int, digests: [UUID: String] = [:]) throws {
        guard !scopeKey.isEmpty else { throw Failure.invalidScope }
        guard digests.count <= Self.entityLimit else { throw Failure.tooManyEntities }
        guard digests.values.allSatisfy(KnowledgePageDigest.isWellFormed) else { throw Failure.invalidDigest }
        self.scopeKey = scopeKey
        self.canonicalRevision = canonicalRevision
        self.digests = digests
    }

    /// The work that brings the stored pages to `projected`, the digests of the pages the dirty entities project to now
    /// (an entity with no visible claim has no entry). For a dirty set that names entities only those are considered;
    /// for `everything`, `projected` is the whole library and a stored page it does not name is deleted.
    public func plan(dirty: KnowledgeDirtySet, projected: [UUID: String]) -> Plan {
        let considered: Set<UUID>
        if let named = dirty.entityIDs {
            considered = named
        } else {
            considered = Set(digests.keys).union(projected.keys)
        }
        var upserts: [UUID] = []
        var deletes: [UUID] = []
        var unchanged: [UUID] = []
        for id in considered {
            switch (digests[id], projected[id]) {
            case let (stored?, now?) where stored == now: unchanged.append(id)
            case (_, _?): upserts.append(id)
            case (_?, nil): deletes.append(id)
            case (nil, nil): break
            }
        }
        func ordered(_ ids: [UUID]) -> [UUID] { ids.sorted { $0.uuidString < $1.uuidString } }
        return Plan(upserts: ordered(upserts), deletes: ordered(deletes), unchanged: ordered(unchanged))
    }

    /// The index after `plan` is applied with `projected`'s digests, at `canonicalRevision`. Refused past the limit,
    /// leaving this index as it was.
    public func applying(_ plan: Plan, projected: [UUID: String], canonicalRevision: Int) throws -> KnowledgePageIndex {
        var next = digests
        for id in plan.deletes { next[id] = nil }
        for id in plan.upserts {
            guard let digest = projected[id] else { throw Failure.invalidDigest }
            next[id] = digest
        }
        return try KnowledgePageIndex(scopeKey: scopeKey, canonicalRevision: canonicalRevision, digests: next)
    }
}

extension KnowledgePageIndex: Codable {
    private struct Entry: Codable {
        let entity: String
        let digest: String
    }

    private struct Payload: Codable {
        let version: Int
        let scopeKey: String
        let canonicalRevision: Int
        let pages: [Entry]
    }

    public init(from decoder: Decoder) throws {
        let payload = try Payload(from: decoder)
        guard payload.version == Self.version else { throw Failure.unsupportedVersion }
        guard payload.pages.count <= Self.entityLimit else { throw Failure.tooManyEntities }
        var digests: [UUID: String] = [:]
        for entry in payload.pages {
            guard let id = UUID(uuidString: entry.entity), entry.entity == id.uuidString.lowercased(),
                  digests[id] == nil else { throw Failure.invalidDigest }
            digests[id] = entry.digest
        }
        try self.init(scopeKey: payload.scopeKey, canonicalRevision: payload.canonicalRevision, digests: digests)
    }

    public func encode(to encoder: Encoder) throws {
        let pages = digests.map { Entry(entity: $0.key.uuidString.lowercased(), digest: $0.value) }.sorted { $0.entity < $1.entity }
        try Payload(version: Self.version, scopeKey: scopeKey, canonicalRevision: canonicalRevision, pages: pages).encode(to: encoder)
    }

    /// Canonical bytes: pages sorted by entity ID, so equal indexes encode identically.
    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }
}
