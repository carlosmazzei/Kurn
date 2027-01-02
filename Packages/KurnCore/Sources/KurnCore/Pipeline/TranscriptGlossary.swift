//
//  TranscriptGlossary.swift
//  KurnCore
//
//  The person's own list of names, acronyms and products that speech
//  recognition gets wrong, and the replacement it drives after fusion. It is
//  deterministic on purpose: only the misheard forms someone wrote down are
//  replaced, only as whole words, so an ordinary word is never touched by a
//  guess. Works for every engine, offline.
//

import Foundation

/// One entry: how the term is written, and the ways it has been misheard.
public struct GlossaryTerm: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var term: String
    public var variants: [String]

    public init(id: UUID = UUID(), term: String, variants: [String] = []) {
        self.id = id
        let cleanTerm = Self.collapsed(term)
        self.term = cleanTerm
        var seen: Set<String> = []
        self.variants = variants.map(Self.collapsed).filter { variant in
            // A form without a letter or digit would rewrite punctuation, and
            // one written exactly as the term would change nothing.
            variant.contains(where: GlossaryText.isWord)
                && variant != cleanTerm
                && seen.insert(GlossaryText.key(variant)).inserted
        }
    }

    /// The misheard forms as one editable line, and back.
    public init(id: UUID = UUID(), term: String, variantsText: String) {
        self.init(id: id, term: term, variants: variantsText.split { Self.separators.contains($0) }.map(String.init))
    }

    /// What separates two forms in the editable line.
    static let separators: Set<Character> = [",", "，", "、", ";", "；", "\n"]

    public var variantsText: String { variants.joined(separator: ", ") }
    public var isValid: Bool { term.contains(where: GlossaryText.isWord) }

    private static func collapsed(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

/// Why an entry cannot be added next to the others.
public enum GlossaryConflict: Equatable, Sendable {
    case duplicateTerm(String)
    /// `form` already belongs to `term`, so which one wins would be arbitrary.
    case formInUse(form: String, term: String)
}

public struct TranscriptGlossary: Equatable, Sendable {
    public var terms: [GlossaryTerm]

    public init(terms: [GlossaryTerm] = []) {
        self.terms = terms
    }

    public var isEmpty: Bool { terms.isEmpty }

    /// Checked when an entry is saved, which is what keeps a replacement from
    /// depending on list order or feeding another one.
    public func conflict(adding candidate: GlossaryTerm) -> GlossaryConflict? {
        let termKey = GlossaryText.key(candidate.term)
        let variantKeys = Set(candidate.variants.map(GlossaryText.key))
        for other in terms where other.id != candidate.id {
            if GlossaryText.key(other.term) == termKey { return .duplicateTerm(other.term) }
            if let form = other.variants.first(where: { GlossaryText.key($0) == termKey }) {
                return .formInUse(form: form, term: other.term)
            }
            let taken = [other.term] + other.variants
            if let form = taken.first(where: { variantKeys.contains(GlossaryText.key($0)) }) {
                return .formInUse(form: form, term: other.term)
            }
        }
        return nil
    }

    /// The entry that makes `forms` read as `spelling`: the one already listed
    /// with the forms added to it, or a new one.
    public func entry(correcting forms: String, to spelling: String) -> GlossaryTerm {
        let new = GlossaryTerm(term: spelling, variantsText: forms)
        guard let existing = terms.first(where: { GlossaryText.key($0.term) == GlossaryText.key(new.term) }) else { return new }
        return GlossaryTerm(id: existing.id, term: existing.term, variants: existing.variants + new.variants)
    }

    /// The segments with every registered misheard form replaced. Only `.text`
    /// changes: count, order, ids, times, speakers and confidence stay.
    public func applied(to segments: [TranscriptSegment]) -> [TranscriptSegment] {
        guard let matcher = GlossaryMatcher(terms: terms) else { return segments }
        return segments.map { segment in
            var result = segment
            result.text = matcher.replacing(in: segment.text)
            return result
        }
    }

    public func applied(to text: String) -> String {
        GlossaryMatcher(terms: terms)?.replacing(in: text) ?? text
    }
}

/// Replaces registered forms in one pass, the longest match first, so the
/// output of a replacement is never read again.
private struct GlossaryMatcher {
    private struct Pattern {
        let characters: [String]
        /// `nil` for a term that is already right: matching it keeps a shorter
        /// form inside it ("Mazzei" in "Carlos Mazzei") from being replaced.
        let replacement: String?
    }

    private let patterns: [String: [Pattern]]

    /// `nil` when nothing can be replaced.
    init?(terms: [GlossaryTerm]) {
        var byKey: [String: Pattern] = [:]
        for entry in terms where entry.isValid {
            for variant in entry.variants {
                let key = GlossaryText.key(variant)
                guard byKey[key] == nil else { continue }
                byKey[key] = Pattern(characters: key.map(String.init), replacement: entry.term)
            }
        }
        guard !byKey.isEmpty else { return nil }
        for entry in terms where entry.isValid {
            let key = GlossaryText.key(entry.term)
            guard byKey[key] == nil else { continue }
            byKey[key] = Pattern(characters: key.map(String.init), replacement: nil)
        }
        patterns = Dictionary(grouping: byKey.values.filter { !$0.characters.isEmpty }) { $0.characters[0] }
            .mapValues { $0.sorted { $0.characters.count > $1.characters.count } }
    }

    func replacing(in text: String) -> String {
        let characters = Array(text)
        let folded = characters.map(GlossaryText.fold)
        var output = ""
        var index = 0
        while index < characters.count {
            if let (pattern, end) = match(at: index, characters: characters, folded: folded) {
                output += pattern.replacement ?? String(characters[index..<end])
                index = end
            } else {
                output.append(characters[index])
                index += 1
            }
        }
        return output
    }

    private func match(at start: Int, characters: [Character], folded: [String]) -> (Pattern, Int)? {
        guard let candidates = patterns[folded[start]], GlossaryText.isBoundary(start, in: characters) else { return nil }
        for pattern in candidates {
            if let matchEnd = end(of: pattern, from: start, folded: folded), GlossaryText.isBoundary(matchEnd, in: characters) {
                return (pattern, matchEnd)
            }
        }
        return nil
    }

    private func end(of pattern: Pattern, from start: Int, folded: [String]) -> Int? {
        var index = start
        for expected in pattern.characters {
            guard index < folded.count, folded[index] == expected else { return nil }
            index += 1
            guard expected == " " else { continue }
            // One space in the form stands for any run of whitespace.
            while index < folded.count, folded[index] == " " { index += 1 }
        }
        return index
    }
}

enum GlossaryText {
    static func key(_ text: String) -> String {
        text.map(fold).joined()
    }

    /// Case is ignored and accents are not: "é" and "e" are different words.
    static func fold(_ character: Character) -> String {
        if character.isWhitespace { return " " }
        return character == "\u{2019}" ? "'" : String(character).lowercased()
    }

    static func isWord(_ character: Character) -> Bool {
        character.isLetter || character.isNumber
    }

    /// Whether a word can start or end between `index - 1` and `index`. Scripts
    /// written without spaces have no such mark, so any position will do there.
    static func isBoundary(_ index: Int, in characters: [Character]) -> Bool {
        guard index > 0, index < characters.count else { return true }
        let before = characters[index - 1], after = characters[index]
        return !(isWord(before) && isWord(after)) || isUnspaced(before) || isUnspaced(after)
    }

    static func isUnspaced(_ character: Character) -> Bool {
        guard let scalar = character.unicodeScalars.first else { return false }
        switch scalar.value {
        case 0x0E00...0x0EFF, 0x1000...0x109F, 0x1780...0x17FF, // Thai, Lao, Burmese, Khmer
             0x3040...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, // kana and Han
             0xF900...0xFAFF, 0x20000...0x3FFFF:
            return true
        default:
            return false
        }
    }
}
