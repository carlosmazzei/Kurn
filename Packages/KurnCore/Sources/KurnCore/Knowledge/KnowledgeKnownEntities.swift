//
//  KnowledgeKnownEntities.swift
//  KurnCore
//
//  G2: which entities already known from other meetings an extraction pass is
//  shown, so the model can say "this is the Portal we already know" instead of
//  minting a new identity per meeting. Only entities whose name, an alias or a
//  distinctive word of the name occurs in the transcript being compiled are
//  offered, so nothing is sent about an entity this meeting never mentions.
//  Pure and deterministic; the host authorizes the meetings the candidates come
//  from before calling it.
//

import Foundation

public enum KnowledgeKnownEntities {
    /// The most entities a cloud pass is shown.
    public static let maximumEntities = 64
    /// The most an on-device pass is shown: its input window is small.
    public static let maximumOnDeviceEntities = 12
    /// The most aliases sent for one entity.
    public static let maximumAliases = 3
    /// A longer name is not offered (never clipped: a clipped name is another name).
    public static let maximumNameLength = 80
    /// A word of a name counts as a mention on its own only from this many characters.
    public static let distinctiveWordLength = 5

    /// The candidates mentioned in `texts`, best first and at most `limit`: a full name ahead of an alias ahead of a
    /// distinctive word of the name, then more mentioned words, then by ID. Aliases are cut to `maximumAliases`,
    /// keeping those mentioned first. Identical for any candidate order.
    public static func select(_ candidates: [KnowledgeEntityResolutionValue], mentionedIn texts: [String],
                              limit: Int = maximumEntities) -> [KnowledgeEntityResolutionValue] {
        guard limit > 0, !candidates.isEmpty else { return [] }
        let words = texts.flatMap { tokens(KnowledgeEntityResolver.normalizedName($0)) }
        guard !words.isEmpty else { return [] }
        let vocabulary = Set(words)
        let padded = " " + words.joined(separator: " ") + " "
        func mentioned(_ phrase: String) -> Bool {
            let parts = tokens(KnowledgeEntityResolver.normalizedName(phrase))
            return !parts.isEmpty && padded.contains(" " + parts.joined(separator: " ") + " ")
        }
        var seen: Set<UUID> = []
        let ordered = candidates.sorted { ($0.id.uuidString, $0.name) < ($1.id.uuidString, $1.name) }
        let scored = ordered.compactMap { candidate -> (rank: Int, words: Int, value: KnowledgeEntityResolutionValue)? in
            let name = candidate.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, name.count <= maximumNameLength, seen.insert(candidate.id).inserted else { return nil }
            let aliases = candidate.aliases.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty && $0.count <= maximumNameLength && $0 != name }
            let mentionedAliases = aliases.filter(mentioned)
            let distinctive = Set(tokens(KnowledgeEntityResolver.normalizedName(name))
                .filter { $0.count >= distinctiveWordLength && vocabulary.contains($0) })
            let rank: Int
            if mentioned(name) { rank = 3 } else if !mentionedAliases.isEmpty { rank = 2 } else if !distinctive.isEmpty { rank = 1 } else { return nil }
            let kept = Array((mentionedAliases + aliases.filter { !mentionedAliases.contains($0) })
                .reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }.prefix(maximumAliases))
            return (rank, distinctive.count, KnowledgeEntityResolutionValue(id: candidate.id, kind: candidate.kind, name: name, aliases: kept))
        }
        return scored.sorted { lhs, rhs in
            if lhs.rank != rhs.rank { return lhs.rank > rhs.rank }
            if lhs.words != rhs.words { return lhs.words > rhs.words }
            return lhs.value.id.uuidString < rhs.value.id.uuidString
        }.prefix(limit).map(\.value)
    }

    private static func tokens(_ text: String) -> [String] {
        text.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
    }
}
