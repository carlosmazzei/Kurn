//
//  KnowledgeEntityResolution+Spelling.swift
//  KurnCore
//
//  G1 (roadmap, "K7 follow-ups from the Graphiti review"): spelling similarity for the
//  review-only entity resolver. Whole-word matching never pairs an ASR misspelling with the
//  name it stands for ("Kubernets" / "Kubernetes", "Moreyra" / "Moreira", "cuber netes" /
//  "Kubernetes"), so names are also compared letter by letter: the normalized edit distance
//  between their letters and digits, spaces and punctuation removed. Short or repetitive
//  names ("Alex", "API", "aaaaaa") are left to exact and alias matching, because one letter
//  of difference there names someone else. Like every resolver signal it orders a review
//  list and never links anything. The idea (a character signal gated by length and
//  entropy) comes from Graphiti's deduplication helpers; no code was copied.
//

import Foundation

extension KnowledgeEntityResolver {
    /// Fewest letters and digits a name needs before its spelling is compared.
    static let spellingMinimumLength = 6
    /// Most letters and digits compared; a longer name is left to word matching (the comparison is quadratic).
    static let spellingMaximumLength = 64
    /// Least Shannon entropy, in bits per character, a name needs before its spelling is compared.
    static let spellingMinimumEntropy = 2.0
    /// Least spelling similarity that makes a pair a candidate on its own.
    public static let spellingCandidateThreshold = 0.8

    /// One minus the edit distance between the two names' letters and digits over the longer one's length,
    /// or nil when either name is too short, too long or too repetitive to compare this way, or when their
    /// lengths alone keep them under `spellingCandidateThreshold` (the edit distance is at least the
    /// difference in length, so such a pair is not measured). Both names are expected already normalized
    /// (`normalizedName`). Symmetric.
    static func spellingSimilarity(_ first: String, _ second: String) -> Double? {
        let lhs = spellingKey(first), rhs = spellingKey(second)
        guard comparable(lhs), comparable(rhs) else { return nil }
        let longer = max(lhs.count, rhs.count)
        guard Double(min(lhs.count, rhs.count)) / Double(longer) >= spellingCandidateThreshold else { return nil }
        return 1 - Double(editDistance(lhs, rhs)) / Double(longer)
    }

    private static func spellingKey(_ name: String) -> [Character] {
        name.filter { $0.isLetter || $0.isNumber }.map { $0 }
    }

    private static func comparable(_ key: [Character]) -> Bool {
        guard (spellingMinimumLength...spellingMaximumLength).contains(key.count) else { return false }
        var counts: [Character: Int] = [:]
        for character in key { counts[character, default: 0] += 1 }
        let total = Double(key.count)
        let entropy = counts.values.reduce(0.0) { sum, count in
            let share = Double(count) / total
            return sum - share * log2(share)
        }
        return entropy >= spellingMinimumEntropy
    }

    /// Levenshtein distance (insertions, deletions and substitutions of one character each), two rows.
    private static func editDistance(_ lhs: [Character], _ rhs: [Character]) -> Int {
        var previous = Array(0...rhs.count)
        var current = [Int](repeating: 0, count: rhs.count + 1)
        for (row, left) in lhs.enumerated() {
            current[0] = row + 1
            for (column, right) in rhs.enumerated() {
                current[column + 1] = min(previous[column + 1] + 1, current[column] + 1,
                                          previous[column] + (left == right ? 0 : 1))
            }
            swap(&previous, &current)
        }
        return previous[rhs.count]
    }
}
