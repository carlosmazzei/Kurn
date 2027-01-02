//
//  GlossaryShortcut.swift
//  KurnCore
//
//  Adding to the glossary from a line of the transcript: the words of the line
//  to choose from, the stretch chosen, and the spellings worth offering for it.
//

import Foundation

/// The words of one transcript line, each of which can be marked as wrong.
public struct GlossaryWords: Equatable, Sendable {
    public struct Word: Equatable, Identifiable, Sendable {
        public let id: Int
        public let text: String
        /// Only blanks stand between this word and the one before, so a
        /// misheard form may run across both. Punctuation breaks it: a form is
        /// matched as it is written.
        let followsPrevious: Bool
        /// In a script written without spaces, the form is rejoined without one.
        let isSpaced: Bool
    }

    public let words: [Word]

    public init(_ text: String) {
        var words: [Word] = []
        var run = ""
        var isClean = false
        var sawBlank = false

        func append(_ text: String) {
            words.append(Word(id: words.count, text: text, followsPrevious: isClean && !words.isEmpty, isSpaced: sawBlank))
            isClean = true
            sawBlank = false
        }
        /// Ends the current run; punctuation at its end closes the stretch.
        func flush() {
            guard let end = run.lastIndex(where: GlossaryText.isWord) else {
                if !run.isEmpty { isClean = false }
                run = ""
                return
            }
            let word = String(run[...end])
            let hasTail = run.index(after: end) < run.endIndex
            run = ""
            append(word)
            if hasTail { isClean = false }
        }

        for character in text {
            if character.isWhitespace {
                flush()
                sawBlank = true
            } else if GlossaryText.isWord(character), GlossaryText.isUnspaced(character) {
                flush()
                append(String(character))
            } else if GlossaryTerm.separators.contains(character) {
                flush()
                isClean = false
            } else if run.isEmpty, !GlossaryText.isWord(character) {
                isClean = false
            } else {
                run.append(character)
            }
        }
        flush()
        self.words = words
    }

    /// The stretch after tapping `index`: a neighbour extends it, an end of it
    /// is dropped, and any other word starts a new one.
    public func selection(_ current: ClosedRange<Int>?, tapping index: Int) -> ClosedRange<Int>? {
        guard words.indices.contains(index) else { return current }
        guard let current else { return index...index }
        if current == index...index { return nil }
        if index == current.lowerBound { return (index + 1)...current.upperBound }
        if index == current.upperBound { return current.lowerBound...(index - 1) }
        if index == current.lowerBound - 1, words[current.lowerBound].followsPrevious { return index...current.upperBound }
        if index == current.upperBound + 1, words[index].followsPrevious { return current.lowerBound...index }
        return index...index
    }

    /// The chosen stretch as a misheard form.
    public func form(_ selection: ClosedRange<Int>?) -> String {
        guard let selection, selection.upperBound < words.count, selection.lowerBound >= 0 else { return "" }
        return words[selection].enumerated().reduce(into: "") { form, item in
            if item.offset > 0, item.element.isSpaced { form += " " }
            form += item.element.text
        }
    }
}

public enum GlossarySuggestions {
    /// How different a name may be from what was heard and still be offered,
    /// as a share of the longer one's length.
    static let maxRelativeDistance = 0.6

    /// The `names` that resemble `form`, the closest first. A name of several
    /// words is offered whole and word by word, since people are often called
    /// by one of them.
    public static func spellings(for form: String, from names: [String], limit: Int = 4) -> [String] {
        let heard = Array(GlossaryText.key(form))
        guard !heard.isEmpty else { return [] }
        var seen: Set<String> = []
        var ranked: [(name: String, distance: Double)] = []
        for name in names {
            let parts = name.split(whereSeparator: \.isWhitespace).map(String.init)
            for candidate in [parts.joined(separator: " ")] + parts {
                let key = Array(GlossaryText.key(candidate))
                guard !key.isEmpty, candidate != form, seen.insert(candidate).inserted else { continue }
                let longest = max(heard.count, key.count)
                let budget = Int(Double(longest) * maxRelativeDistance)
                let distance = CorrectionFaithfulness.editDistance(heard, key, limit: budget)
                if distance <= budget { ranked.append((candidate, Double(distance) / Double(longest))) }
            }
        }
        return ranked.enumerated()
            .sorted { ($0.element.distance, $0.offset) < ($1.element.distance, $1.offset) }
            .prefix(limit)
            .map(\.element.name)
    }
}
