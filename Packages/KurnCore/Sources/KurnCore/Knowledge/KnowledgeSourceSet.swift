import Foundation

/// The meetings one Knowledge read may draw from (K8.1): the explicit IDs a person picked, or the
/// library as `KnowledgeControls` scope it, evaluated against the meetings that exist at read time.
/// Pure and Foundation-only. It decides membership and names what changed; authorization, policy
/// and consent are still checked by the host on every read. A scope string is never an ACL.
public struct KnowledgeSourceSet: Sendable, Equatable {
    public enum Rule: Sendable, Equatable {
        case explicit(Set<UUID>)
        case library(KnowledgeControls)
    }

    /// One existing meeting and its source token (the host's digest of what a read of it would see).
    public struct Candidate: Sendable, Equatable {
        public let id: UUID
        public let token: String
        public init(id: UUID, token: String) { self.id = id; self.token = token }
    }

    public enum Failure: Error, Sendable, Equatable {
        case empty
        case tooMany(limit: Int)
        case conflictingTokens(UUID)
    }

    /// The fixed ceiling on one scoped read. Above it a set is refused, never truncated.
    public static let maximumMeetings = 16
    /// The ceiling for a library-scale read (K8.5), which only the stored entity pages serve: a read there loads one
    /// entity at a time, never every claim, so the 16-meeting bound of the whole-snapshot readers does not apply. Above
    /// it a set is refused, never truncated. Prompts, search and the blob projection keep `maximumMeetings`.
    public static let libraryMaximumMeetings = 256

    public let rule: Rule
    /// The bound in force: never above `maximumMeetings`, since every reader refuses more.
    public let limit: Int

    public init(rule: Rule, limit: Int = KnowledgeSourceSet.maximumMeetings) {
        self.rule = rule
        self.limit = min(max(1, limit), Self.maximumMeetings)
    }

    public func allows(_ id: UUID) -> Bool {
        switch rule {
        case .explicit(let ids): ids.contains(id)
        case .library(let controls): controls.allows(id)
        }
    }

    /// A set resolved against the store: the allowed meetings in UUID-string order, their tokens
    /// and a root digest over both.
    public struct Resolved: Sendable, Equatable {
        public let meetingIDs: [UUID]
        public let tokens: [UUID: String]
        public let rootDigest: String
        public var idSet: Set<UUID> { Set(meetingIDs) }

        /// The meetings whose membership or token differs from `other`, in UUID-string order.
        public func changedMeetings(from other: Resolved) -> [UUID] {
            Set(meetingIDs).union(other.meetingIDs)
                .filter { tokens[$0] != other.tokens[$0] }
                .sorted { $0.uuidString < $1.uuidString }
        }
    }

    /// Keeps the candidates the rule allows. An explicit ID with no existing meeting is dropped (a
    /// deleted meeting is not a source); an empty result or one above the limit is refused, as is one meeting offered with two different tokens.
    public func resolve(_ candidates: [Candidate]) throws -> Resolved {
        var tokens: [UUID: String] = [:]
        for candidate in candidates where allows(candidate.id) {
            if let known = tokens[candidate.id], known != candidate.token { throw Failure.conflictingTokens(candidate.id) }
            tokens[candidate.id] = candidate.token
        }
        guard !tokens.isEmpty else { throw Failure.empty }
        guard tokens.count <= limit else { throw Failure.tooMany(limit: limit) }
        let ids = tokens.keys.sorted { $0.uuidString < $1.uuidString }
        return Resolved(meetingIDs: ids, tokens: tokens, rootDigest: Self.digest(ids.map { "\($0.uuidString.lowercased()):\(tokens[$0] ?? "")" }))
    }

    /// FNV-1a over length-prefixed lines, as 16 hex digits: a change detector, not a security hash.
    static func digest(_ lines: [String]) -> String {
        var hash: UInt64 = 0xcbf29ce484222325
        for line in lines {
            for byte in "\(line.utf8.count)|\(line)\n".utf8 { hash = (hash ^ UInt64(byte)) &* 0x100000001b3 }
        }
        let hex = String(hash, radix: 16)
        return String(repeating: "0", count: 16 - hex.count) + hex
    }
}
