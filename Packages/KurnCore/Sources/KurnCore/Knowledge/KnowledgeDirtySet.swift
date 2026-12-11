import Foundation

/// The entities one canonical change touched (K8.3), recorded with the revision it belongs to so publication rebuilds
/// only those pages. Unknown is never read as empty: a missing, unreadable or over-large set means `everything`, the
/// full rebuild a library has always had. Pure and Foundation-only.
public struct KnowledgeDirtySet: Equatable, Sendable {
    /// The most entities a set names. A change touching more reads as `everything` instead of being truncated.
    public static let limit = KnowledgeWikiProjector.entityLimit
    public static let version = 1

    /// Every page. Absorbs anything it is combined with.
    public static let everything = KnowledgeDirtySet(storage: nil)
    /// Nothing changed. Only a change that names its entities and found none produces it.
    public static let none = KnowledgeDirtySet(storage: [])

    private let storage: Set<UUID>?

    private init(storage: Set<UUID>?) { self.storage = storage }

    /// The named entities, or `everything` past `limit`.
    public init(entities: Set<UUID>) {
        self.storage = entities.count > Self.limit ? nil : entities
    }

    /// The subjects and objects of the assertions a change adds or retracts.
    public init(touching claims: [(subject: UUID, object: UUID?)]) {
        var ids = Set<UUID>()
        for claim in claims {
            ids.insert(claim.subject)
            if let object = claim.object { ids.insert(object) }
        }
        self.init(entities: ids)
    }

    public var isEverything: Bool { storage == nil }
    public var isEmpty: Bool { storage?.isEmpty == true }
    /// The named entities; nil when the whole library is dirty.
    public var entityIDs: Set<UUID>? { storage }

    public func union(_ other: KnowledgeDirtySet) -> KnowledgeDirtySet {
        guard let mine = storage, let theirs = other.storage else { return .everything }
        return KnowledgeDirtySet(entities: mine.union(theirs))
    }

    /// Adds, for every dirty entity, the whole merge group it belongs to (the redirect root and every identity merged
    /// into it), so a merge or its undo reaches both pages. `groups` maps an entity to its group; an entity it does not
    /// name stands alone.
    public func closing(over groups: [UUID: Set<UUID>]) -> KnowledgeDirtySet {
        guard let ids = storage else { return .everything }
        var closed = ids
        for id in ids { closed.formUnion(groups[id] ?? []) }
        return KnowledgeDirtySet(entities: closed)
    }

    /// Whether the page of `entityID` has to be looked at again.
    public func contains(_ entityID: UUID) -> Bool { storage?.contains(entityID) ?? true }
}

extension KnowledgeDirtySet: Codable {
    private struct Payload: Codable {
        let version: Int
        let everything: Bool
        let entities: [String]
    }

    public init(from decoder: Decoder) throws {
        let payload = try Payload(from: decoder)
        guard payload.version == Self.version else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "unsupported_version"))
        }
        guard payload.everything == false || payload.entities.isEmpty else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "everything_names_entities"))
        }
        guard payload.entities.count <= Self.limit else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "too_many_entities"))
        }
        var ids = Set<UUID>()
        for text in payload.entities {
            guard let id = UUID(uuidString: text), text == id.uuidString.lowercased() else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "invalid_entity"))
            }
            ids.insert(id)
        }
        guard ids.count == payload.entities.count else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "repeated_entity"))
        }
        self.init(storage: payload.everything ? nil : ids)
    }

    public func encode(to encoder: Encoder) throws {
        let names = storage.map { $0.map { $0.uuidString.lowercased() }.sorted() } ?? []
        try Payload(version: Self.version, everything: storage == nil, entities: names).encode(to: encoder)
    }

    /// The set stored in `data`. A missing or unreadable payload is `everything`, never empty.
    public static func decoding(_ data: Data?) -> KnowledgeDirtySet {
        guard let data, let set = try? JSONDecoder().decode(KnowledgeDirtySet.self, from: data) else { return .everything }
        return set
    }

    /// Canonical bytes: sorted entity IDs, so equal sets encode identically.
    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }
}
