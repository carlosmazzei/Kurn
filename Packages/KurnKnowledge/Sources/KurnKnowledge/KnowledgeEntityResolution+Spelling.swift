//
//  KnowledgeEntityResolution+Spelling.swift
//  KurnCore
//
//  Spelling similarity for the review-only entity resolver (CLAUDE.md, "Review-only entity
//  resolution and reversible redirects (K1.7)"). Whole-word matching never pairs an ASR
//  misspelling with the name it stands for ("Kubernets" / "Kubernetes", "Moreyra" /
//  "Moreira", "cuber netes" / "Kubernetes"), so names are also compared letter by letter:
//  the normalized edit distance between their letters and digits, spaces and punctuation
//  removed. Short or repetitive names ("Alex", "API", "aaaaaa") are left to exact and alias
//  matching, because one letter of difference there names someone else. Like every
//  resolver signal it orders a review list and never links anything. The idea (a character
//  signal gated by length and entropy) comes from Graphiti's deduplication helpers; no code
//  was copied.
//

import Foundation

extension KnowledgeEntityResolver {
    /// Fewest letters and digits a name needs before its spelling is compared.
    static let spellingMinimumLength = 6
    /// Most letters and digits compared; a longer name is left to word matching.
    static let spellingMaximumLength = 64
    /// Least Shannon entropy, in bits per character, a name needs before its spelling is compared.
    static let spellingMinimumEntropy = 2.0
    /// Least spelling similarity that counts at all: it makes a pair a candidate on its own and is the only
    /// spelling that enters a score.
    public static let spellingCandidateThreshold = 0.8

    /// One minus the edit distance between the two names' letters and digits over the longer one's length,
    /// when that reaches `spellingCandidateThreshold`; nil otherwise, and when either name is too short, too
    /// long or too repetitive to compare this way. Both names are expected already normalized
    /// (`normalizedName`). Symmetric. The distance is computed in a band of the largest distance that could
    /// still reach the threshold and stops as soon as it is exceeded, so a pair of unlike names costs a few
    /// rows, not a full table.
    static func spellingSimilarity(_ first: String, _ second: String) -> Double? {
        guard let lhs = comparableSpellingKey(first), let rhs = comparableSpellingKey(second) else { return nil }
        return spellingSimilarity(keys: lhs, rhs)
    }

    /// The letters and digits of a normalized name when its spelling may be compared at all (length and entropy
    /// gates), nil otherwise. A scan computes it once per name and compares keys with `spellingSimilarity(keys:_:)`.
    static func comparableSpellingKey(_ name: String) -> [Character]? {
        let key = spellingKey(name)
        return comparable(key) ? key : nil
    }

    /// `spellingSimilarity` over two keys `comparableSpellingKey` returned.
    static func spellingSimilarity(keys lhs: [Character], _ rhs: [Character]) -> Double? {
        let longer = max(lhs.count, rhs.count)
        // The largest distance that still reaches the threshold; the tolerance keeps 3 of 15 from rounding to 2.
        let allowed = Int((Double(longer) * (1 - spellingCandidateThreshold) + 1e-9).rounded(.down))
        guard let distance = boundedEditDistance(lhs, rhs, limit: allowed) else { return nil }
        let similarity = 1 - Double(distance) / Double(longer)
        return similarity >= spellingCandidateThreshold - 1e-9 ? similarity : nil
    }

    private static func spellingKey(_ name: String) -> [Character] {
        name.filter { $0.isLetter || $0.isNumber }.map { $0 }
    }

    private static func comparable(_ key: [Character]) -> Bool {
        guard (spellingMinimumLength...spellingMaximumLength).contains(key.count) else { return false }
        var counts: [Character: Int] = [:]
        for character in key { counts[character, default: 0] += 1 }
        let total = Double(key.count)
        // Summed in a fixed order (a dictionary's is not), with a small tolerance, so a name exactly at the
        // floor is compared on every run.
        let entropy = counts.values.sorted().reduce(0.0) { sum, count in
            let share = Double(count) / total
            return sum - share * log2(share)
        }
        return entropy >= spellingMinimumEntropy - 1e-9
    }

    /// Levenshtein distance (insertions, deletions and substitutions of one character each), or nil once it
    /// must exceed `limit`. Only cells within `limit` of the diagonal are computed.
    private static func boundedEditDistance(_ lhs: [Character], _ rhs: [Character], limit: Int) -> Int? {
        guard abs(lhs.count - rhs.count) <= limit else { return nil }
        let outside = limit + 1
        var previous = (0...rhs.count).map { $0 <= limit ? $0 : outside }
        var current = [Int](repeating: outside, count: rhs.count + 1)
        for row in 1...lhs.count {
            let low = max(1, row - limit), high = min(rhs.count, row + limit)
            current[0] = row <= limit ? row : outside
            if low > 1 { current[low - 1] = outside }
            var rowMinimum = current[0]
            for column in low...high {
                let substitution = previous[column - 1] + (lhs[row - 1] == rhs[column - 1] ? 0 : 1)
                let value = min(previous[column] + 1, current[column - 1] + 1, substitution)
                current[column] = min(value, outside)
                rowMinimum = min(rowMinimum, current[column])
            }
            if high < rhs.count { current[high + 1] = outside }
            if rowMinimum > limit { return nil }
            swap(&previous, &current)
        }
        return previous[rhs.count] <= limit ? previous[rhs.count] : nil
    }
}
