import Foundation

public enum ChatSourcePart: String, Codable, Sendable, CaseIterable {
    case transcript, summary, attachments
    /// The meeting's compiled knowledge, read through the Ask knowledge tools (K5.3).
    case knowledge
}

public struct ChatSourceScope: Codable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable { case meetings, tags, folders, library }
    public static let defaultParts: Set<ChatSourcePart> = [.transcript, .summary, .attachments, .knowledge]

    public var kind: Kind
    public var selectedIDs: Set<UUID>
    public var parts: Set<ChatSourcePart>
    public var partOverrides: [UUID: Set<ChatSourcePart>]

    public init(kind: Kind, selectedIDs: Set<UUID> = [], parts: Set<ChatSourcePart> = Self.defaultParts,
                partOverrides: [UUID: Set<ChatSourcePart>] = [:]) {
        self.kind = kind
        self.selectedIDs = selectedIDs
        self.parts = parts
        self.partOverrides = partOverrides
    }

    public func parts(for meetingID: UUID) -> Set<ChatSourcePart> {
        partOverrides[meetingID] ?? parts
    }

    private enum CodingKeys: String, CodingKey {
        case kind, selectedIDs, parts, partOverrides, includeWikis, knowledgeSelectable
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        kind = try values.decode(Kind.self, forKey: .kind)
        selectedIDs = try values.decodeIfPresent(Set<UUID>.self, forKey: .selectedIDs) ?? []
        // `includeWikis` (before parts existed) is still type-checked, then ignored: the per-meeting
        // article it selected was removed.
        _ = try values.decodeIfPresent(Bool.self, forKey: .includeWikis)
        if let selection = try values.decodeIfPresent(Set<StoredPart>.self, forKey: .parts) {
            parts = Self.current(selection, orDefaults: true)
        } else {
            parts = Self.defaultParts
        }
        let overrides = try values.decodeIfPresent([UUID: Set<StoredPart>].self, forKey: .partOverrides) ?? [:]
        partOverrides = overrides.compactMapValues { selection in
            // An override that chose only the removed article falls back to the global parts.
            let current = Self.current(selection, orDefaults: false)
            return current.isEmpty && !selection.isEmpty ? nil : current
        }
        // Scopes saved before knowledge was a part offered knowledge wherever it was authorized;
        // an empty selection (an excluded meeting, or no parts) stays empty.
        if try values.decodeIfPresent(Bool.self, forKey: .knowledgeSelectable) != true {
            if !parts.isEmpty { parts.insert(.knowledge) }
            partOverrides = partOverrides.mapValues { $0.isEmpty ? $0 : $0.union([.knowledge]) }
        }
    }

    /// What a saved scope may name: the current parts and `wiki`, the per-meeting article
    /// that was removed. Anything else is refused.
    private enum StoredPart: String, Decodable {
        case transcript, summary, wiki, attachments, knowledge
    }

    /// The current parts of a saved selection. A global selection that named only the removed
    /// article gets the defaults back rather than reading as "nothing".
    private static func current(_ selection: Set<StoredPart>, orDefaults: Bool) -> Set<ChatSourcePart> {
        let current = Set(selection.compactMap { ChatSourcePart(rawValue: $0.rawValue) })
        return orDefaults && current.isEmpty && !selection.isEmpty ? defaultParts : current
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(kind, forKey: .kind)
        try values.encode(selectedIDs, forKey: .selectedIDs)
        try values.encode(parts, forKey: .parts)
        try values.encode(partOverrides, forKey: .partOverrides)
        try values.encode(true, forKey: .knowledgeSelectable)
    }
}
