import Foundation

public enum KnowledgeEntityResolutionError: String, Error, Sendable {
    case invalidProfile = "invalid_resolution_profile"
    case duplicateEntity = "duplicate_resolution_entity"
    case missingEntity = "missing_resolution_entity"
    case kindMismatch = "resolution_kind_mismatch"
    case redirectCycle = "entity_redirect_cycle"
    case redirectLimit = "entity_redirect_limit"
}

/// Heuristics for REVIEW ordering, never calibrated identity probabilities.
/// The external specification's numeric profile was not available; this named
/// starting profile must be benchmarked before any automatic linking ships.
public struct KnowledgeEntityResolutionProfile: Codable, Equatable, Sendable {
    public let identifier: String
    public let exactNameWeight: Double
    public let aliasWeight: Double
    public let tokenWeight: Double
    public let minimumScore: Double
    public let maximumCandidates: Int

    public init(identifier: String, exactNameWeight: Double, aliasWeight: Double, tokenWeight: Double,
                minimumScore: Double, maximumCandidates: Int) throws {
        self.identifier = identifier
        self.exactNameWeight = exactNameWeight
        self.aliasWeight = aliasWeight
        self.tokenWeight = tokenWeight
        self.minimumScore = minimumScore
        self.maximumCandidates = maximumCandidates
        try validate()
    }

    public func validate() throws {
        let weights = [exactNameWeight, aliasWeight, tokenWeight]
        guard !identifier.isEmpty, identifier.utf8.count <= 80,
              identifier.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || [45, 46, 95].contains($0) }),
              weights.allSatisfy({ $0.isFinite && (0...1).contains($0) }),
              abs(weights.reduce(0, +) - 1) < 0.000_001,
              minimumScore.isFinite, (0...1).contains(minimumScore), (1...20).contains(maximumCandidates) else {
            throw KnowledgeEntityResolutionError.invalidProfile
        }
    }

    public static var experimental: Self {
        get throws {
            try Self(identifier: "experimental-v1", exactNameWeight: 0.60, aliasWeight: 0.15,
                     tokenWeight: 0.25, minimumScore: 0.15, maximumCandidates: 5)
        }
    }
}

public struct KnowledgeEntityResolutionValue: Sendable, Equatable {
    public let id: UUID
    public let kind: KnowledgeEntityKind
    public let name: String
    public let aliases: [String]
    public init(id: UUID, kind: KnowledgeEntityKind, name: String, aliases: [String] = []) {
        self.id = id
        self.kind = kind
        self.name = name
        self.aliases = aliases
    }
}

public struct KnowledgeEntityResolutionMatch: Codable, Equatable, Sendable {
    public let entityID: UUID
    public let score: Double
    public let exactName: Bool
    public let aliasMatch: Bool
    public let tokenSimilarity: Double
    /// Letter-by-letter similarity of the two names (`spellingSimilarity`) when it reaches
    /// `spellingCandidateThreshold`, otherwise nil. Optional so review payloads saved before it existed still decode.
    public let characterSimilarity: Double?
    /// G2: true when the extraction model named this entity as the one the transcript refers to (`knownEntity`).
    /// Optional so earlier review payloads decode; it orders the review, it never links anything.
    public let knownReference: Bool?
    /// All candidates, including people, require an explicit host/user decision.
    public var requiresHumanReview: Bool { true }
}

public enum KnowledgeEntityResolver {
    public static func normalizedName(_ name: String) -> String {
        name.precomposedStringWithCanonicalMapping
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    public static func rank(_ query: KnowledgeEntityResolutionValue, candidates: [KnowledgeEntityResolutionValue],
                            profile: KnowledgeEntityResolutionProfile) throws -> [KnowledgeEntityResolutionMatch] {
        let matches = try eligibleMatches(query, candidates: candidates, profile: profile)
        return Array(matches.sorted { lhs, rhs in
            lhs.score == rhs.score ? lhs.entityID.uuidString < rhs.entityID.uuidString : lhs.score > rhs.score
        }.prefix(profile.maximumCandidates))
    }

    /// Every candidate that clears the profile's rules and floor, unsorted and not cut to
    /// `maximumCandidates`: `rank` limits one identity's review list, while a caller selecting among
    /// many identities needs the whole eligible set to know whether it cut anything.
    static func eligibleMatches(_ query: KnowledgeEntityResolutionValue, candidates: [KnowledgeEntityResolutionValue],
                                profile: KnowledgeEntityResolutionProfile) throws -> [KnowledgeEntityResolutionMatch] {
        try profile.validate() // Before the candidates, so a bad profile is reported whatever the candidates hold.
        return try eligibleMatches(query, prepared: prepare(candidates), profile: profile)
    }

    /// A candidate with its normalized name, aliases and words computed once, so a scan of every identity against
    /// every other does not normalize each name once per query (quadratic in the library).
    struct PreparedCandidate: Sendable {
        fileprivate let value: KnowledgeEntityResolutionValue
        fileprivate let name: String
        fileprivate let aliases: Set<String>
        fileprivate let tokens: Set<String>
        fileprivate let spellingKey: [Character]?
    }

    /// Prepares `candidates` for `eligibleMatches(_:prepared:profile:)`; duplicate IDs are refused here, once.
    static func prepare(_ candidates: [KnowledgeEntityResolutionValue]) throws -> [PreparedCandidate] {
        guard Set(candidates.map(\.id)).count == candidates.count else { throw KnowledgeEntityResolutionError.duplicateEntity }
        return candidates.map { candidate in
            let name = normalizedName(candidate.name)
            return PreparedCandidate(value: candidate, name: name,
                                     aliases: Set(candidate.aliases.map(normalizedName).filter { !$0.isEmpty }),
                                     tokens: tokens(name), spellingKey: comparableSpellingKey(name))
        }
    }

    static func eligibleMatches(_ query: KnowledgeEntityResolutionValue, prepared candidates: [PreparedCandidate],
                                profile: KnowledgeEntityResolutionProfile) throws -> [KnowledgeEntityResolutionMatch] {
        try profile.validate() // Synthesized Codable must not bypass validation.
        let name = normalizedName(query.name)
        guard !name.isEmpty else { return [] }
        let queryAliases = Set(query.aliases.map(normalizedName).filter { !$0.isEmpty })
        let queryTokens = tokens(name)
        let querySpelling = comparableSpellingKey(name)
        let matches = candidates.compactMap { prepared -> KnowledgeEntityResolutionMatch? in
            let candidate = prepared.value
            guard candidate.id != query.id, candidate.kind == query.kind else { return nil }
            let candidateName = prepared.name
            guard !candidateName.isEmpty else { return nil }
            let candidateAliases = prepared.aliases
            let exact = candidateName == name
            let alias = !queryAliases.intersection(candidateAliases.union([candidateName])).isEmpty || candidateAliases.contains(name)
            let otherTokens = prepared.tokens
            let shared = queryTokens.intersection(otherTokens).count
            let union = queryTokens.union(otherTokens).count
            let similarity = union == 0 ? 0 : Double(shared) / Double(union)
            // Only a spelling at or above the threshold is returned, so it both explains and scores the pair.
            let spelling: Double?
            if !exact, let first = querySpelling, let second = prepared.spellingKey {
                spelling = spellingSimilarity(keys: first, second)
            } else {
                spelling = nil
            }
            // A generic shared word alone is not a candidate signal; a near-identical spelling is.
            guard exact || alias || (shared >= 2 && similarity >= 0.5) || spelling != nil else { return nil }
            // The name-similarity share takes the stronger of the word and spelling signals.
            let nameSimilarity = max(similarity, spelling ?? 0)
            let score = (exact ? profile.exactNameWeight : 0) + (alias ? profile.aliasWeight : 0) + nameSimilarity * profile.tokenWeight
            guard score >= profile.minimumScore else { return nil }
            return KnowledgeEntityResolutionMatch(entityID: candidate.id, score: score, exactName: exact,
                aliasMatch: alias, tokenSimilarity: similarity, characterSimilarity: spelling, knownReference: nil)
        }
        return matches
    }

    /// G2: the review candidate for an entity the extraction model said is `target`. It always becomes a candidate
    /// (kinds and identities permitting), with the lexical features measured as usual and a score of at least the
    /// profile's exact-name weight, so it is listed with the strongest lexical matches. Still review-only.
    public static func knownReference(_ query: KnowledgeEntityResolutionValue, target: KnowledgeEntityResolutionValue,
                                      profile: KnowledgeEntityResolutionProfile) throws -> KnowledgeEntityResolutionMatch? {
        try profile.validate()
        guard query.id != target.id, query.kind == target.kind else { return nil }
        let name = normalizedName(query.name), targetName = normalizedName(target.name)
        let queryAliases = Set(query.aliases.map(normalizedName).filter { !$0.isEmpty })
        let targetAliases = Set(target.aliases.map(normalizedName).filter { !$0.isEmpty })
        let exact = !name.isEmpty && name == targetName
        let alias = !queryAliases.intersection(targetAliases.union([targetName])).isEmpty || targetAliases.contains(name)
        let queryTokens = tokens(name), targetTokens = tokens(targetName)
        let union = queryTokens.union(targetTokens).count
        let similarity = union == 0 ? 0 : Double(queryTokens.intersection(targetTokens).count) / Double(union)
        let spelling = exact ? nil : spellingSimilarity(name, targetName)
        let lexical = (exact ? profile.exactNameWeight : 0) + (alias ? profile.aliasWeight : 0)
            + max(similarity, spelling ?? 0) * profile.tokenWeight
        return KnowledgeEntityResolutionMatch(entityID: target.id, score: min(1, max(lexical, profile.exactNameWeight)),
            exactName: exact, aliasMatch: alias, tokenSimilarity: similarity, characterSimilarity: spelling, knownReference: true)
    }

    private static func tokens(_ name: String) -> Set<String> {
        Set(name.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init))
    }
}
