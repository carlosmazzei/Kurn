//
//  KnowledgeAutomaticLinking.swift
//  KurnCore
//
//  The K7.6 automatic, reversible link rules: entities a fresh commit
//  introduces may be linked to exactly one existing entity of the same kind
//  whose normalized name is identical, or — when no name matches — whose
//  aliases carry the new entity's name (or the other way around). People are
//  never linked and ambiguity is left to review. Whether any link is applied
//  is the host's setting-gated decision; this rule only proposes them.
//

import Foundation

public enum KnowledgeAutomaticLinking {
    /// Which rule proposed a link: the exact normalized name, or an alias one
    /// side already carried. The audit records it as the merge's origin.
    public enum Rule: String, Codable, Sendable {
        case exactName, exactAlias
    }

    /// One proposed redirect: `sourceID` (the newly introduced entity) folds
    /// into `targetID` (the already-existing one).
    public struct Link: Equatable, Sendable {
        public let sourceID: UUID
        public let targetID: UUID
        public let rule: Rule
        public init(sourceID: UUID, targetID: UUID, rule: Rule = .exactName) {
            self.sourceID = sourceID
            self.targetID = targetID
            self.rule = rule
        }
    }

    /// The smallest normalized-name token count a rule will link. The holdout's
    /// names are distinctive two-word names and a real library's generic
    /// single-word names ("Budget", "Platform") were never measured, so a name
    /// (or a matching alias) shorter than this stays in review — the guard
    /// bounds the unmeasured risk at no measured cost. Tokens are the
    /// resolver's own: runs of letters/digits of the normalized name.
    public static let minimumNameTokens = 2

    /// Whether `name` is too generic for an automatic link: fewer than
    /// `minimumNameTokens` tokens after `normalizedName`.
    public static func isGuarded(_ name: String) -> Bool {
        let tokens = KnowledgeEntityResolver.normalizedName(name)
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        return tokens.count < minimumNameTokens
    }

    /// The alias relation `KnowledgeEntityResolver`'s `alias` match uses: the
    /// query's name lands in the candidate's aliases, or a query alias lands
    /// in the candidate's name-or-aliases. Mirrored here so the rule can score
    /// a whole pool without the resolver's ranking; a test pins they agree. A
    /// matching alias under `minimumNameTokens` tokens does not count: the
    /// matched surfaces normalize equal, so guarding the query side guards
    /// both.
    private static func aliasMatches(query: KnowledgeEntityResolutionValue,
                                     candidate: KnowledgeEntityResolutionValue) -> Bool {
        let name = KnowledgeEntityResolver.normalizedName(query.name)
        let candidateName = KnowledgeEntityResolver.normalizedName(candidate.name)
        let queryAliases = Set(query.aliases.map(KnowledgeEntityResolver.normalizedName)
            .filter { !$0.isEmpty && !isGuarded($0) })
        let candidateAliases = Set(candidate.aliases.map(KnowledgeEntityResolver.normalizedName).filter { !$0.isEmpty })
        return !queryAliases.isDisjoint(with: candidateAliases.union([candidateName]))
            || candidateAliases.contains(name)
    }

    /// One link per `new` non-person entity: first the exact-name rule — exactly
    /// one `existing` entity of the same kind with the same normalized name
    /// (case, diacritics and whitespace folded) links as `.exactName`; more
    /// than one means ambiguity left to review. When the name matches nothing,
    /// the alias rule — exactly one existing entity of the same kind the
    /// `aliasMatches` relation reaches links as `.exactAlias`; zero or several
    /// means no link. Deterministic: sorted by source then target ID.
    public static func links(new: [KnowledgeEntityResolutionValue],
                             existing: [KnowledgeEntityResolutionValue]) -> [Link] {
        let pool = existing.sorted { $0.id.uuidString < $1.id.uuidString }
        var links: [Link] = []
        for entity in new.sorted(by: { $0.id.uuidString < $1.id.uuidString }) where entity.kind != .person {
            let name = KnowledgeEntityResolver.normalizedName(entity.name)
            guard !name.isEmpty, !isGuarded(entity.name) else { continue }
            let candidates = pool.filter { $0.kind == entity.kind && $0.id != entity.id }
            let named = candidates.filter { KnowledgeEntityResolver.normalizedName($0.name) == name }
            switch named.count {
            case 1:
                links.append(Link(sourceID: entity.id, targetID: named[0].id, rule: .exactName))
            case 0:
                let aliases = candidates.filter { aliasMatches(query: entity, candidate: $0) }
                if aliases.count == 1, let target = aliases.first {
                    links.append(Link(sourceID: entity.id, targetID: target.id, rule: .exactAlias))
                }
            default:
                break
            }
        }
        return links
    }

    /// Only the exact-name links `links` proposes — the pre-alias behaviour
    /// kept for callers that never want an alias match.
    public static func exactNameLinks(new: [KnowledgeEntityResolutionValue],
                                      existing: [KnowledgeEntityResolutionValue]) -> [Link] {
        links(new: new, existing: existing).filter { $0.rule == .exactName }
    }
}
