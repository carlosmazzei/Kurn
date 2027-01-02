//
//  TranscriptReading.swift
//  KurnCore
//
//  Reading mode: a transcript as paragraphs, without hesitations and false
//  starts. It is only a way to show the text. Nothing it produces is stored or
//  sent to a summary, Ask, Knowledge or the search index.
//

import Foundation

public enum TranscriptReading {
    /// A longer silence than this starts a new paragraph.
    static let maxPause: TimeInterval = 2
    /// From this length on, a paragraph ends at the next end of sentence, and
    /// at twice this length wherever it is.
    static let targetLength = 500

    /// The transcript as paragraphs. Each keeps the id of its first line, its
    /// speaker and its time range, so it plays, highlights and filters the way a
    /// line does. `languageCode` decides which words are hesitations; without
    /// one the words stay as they are, since "um" hesitates in English and
    /// counts in Portuguese.
    public static func paragraphs(from segments: [TranscriptSegment], languageCode: String?) -> [TranscriptSegment] {
        let words = languageCode.flatMap { ReadingWords.byLanguage[String($0.lowercased().prefix(2))] }
        var paragraphs: [TranscriptSegment] = []
        for segment in segments {
            let text = segment.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            if let last = paragraphs.last, continues(last, with: segment) {
                paragraphs[paragraphs.count - 1].text = join(last.text, text)
                paragraphs[paragraphs.count - 1].endTime = max(last.endTime, segment.endTime)
            } else {
                var paragraph = segment
                paragraph.text = text
                paragraphs.append(paragraph)
            }
        }
        guard let words else { return paragraphs }
        return paragraphs.map { paragraph in
            var cleaned = paragraph
            cleaned.text = clean(paragraph.text, words: words)
            return cleaned
        }
    }

    private static func continues(_ paragraph: TranscriptSegment, with segment: TranscriptSegment) -> Bool {
        guard paragraph.speakerLabel == segment.speakerLabel,
              segment.startTime - paragraph.endTime < maxPause else { return false }
        if paragraph.text.count < targetLength { return true }
        return paragraph.text.count < targetLength * 2 && !endsSentence(paragraph.text)
    }

    private static func endsSentence(_ text: String) -> Bool {
        text.last { !closers.contains($0) }.map(sentenceEnds.contains) ?? false
    }

    private static func join(_ first: String, _ second: String) -> String {
        let isUnspaced = first.last.map { GlossaryText.isUnspaced($0) || unspacedPunctuation.contains($0) } == true
            && second.first.map(GlossaryText.isUnspaced) == true
        return first + (isUnspaced ? "" : " ") + second
    }

    private static let sentenceEnds: Set<Character> = [".", "!", "?", "…", "。", "！", "？"]
    private static let closers: Set<Character> = ["\"", "'", "”", "’", "»", ")", "」", "』"]
    private static let unspacedPunctuation: Set<Character> = ["。", "，", "、", "！", "？", "；", "："]

    // MARK: - Hesitations and false starts

    /// A word and the punctuation stuck to it.
    private struct Token {
        var lead: String
        let core: String
        var tail: String
        let key: String

        init(_ text: Substring) {
            guard let start = text.firstIndex(where: GlossaryText.isWord),
                  let end = text.lastIndex(where: GlossaryText.isWord) else {
                (lead, core, tail, key) = (String(text), "", "", "")
                return
            }
            lead = String(text[..<start])
            core = String(text[start...end])
            tail = String(text[text.index(after: end)...])
            key = GlossaryText.key(core)
        }

        var text: String { lead + core + tail }
        var endsSentence: Bool { TranscriptReading.endsSentence(text) }
        /// Nothing but a blank or a comma before the next word.
        var runsOn: Bool { tail.isEmpty || tail == "," }
    }

    static func clean(_ text: String, words: ReadingWords) -> String {
        if let interjections = words.unspacedHesitations { return dropClauses(interjections, from: text) }
        let tokens = text.split(whereSeparator: \.isWhitespace).map(Token.init)
        let cleaned = collapseFalseStarts(dropHesitations(tokens, words: words), words: words)
        // Someone who only hesitated still took a turn, and "hm" can be an answer.
        return cleaned.isEmpty ? text : cleaned.map(\.text).joined(separator: " ")
    }

    private static func dropHesitations(_ tokens: [Token], words: ReadingWords) -> [Token] {
        var kept: [Token] = []
        var capitalizesNext = false
        for token in tokens {
            // A question ("Hm?") asks for something; quotes and brackets hold words on purpose.
            let marks = Set(token.tail)
            guard words.hesitations.contains(token.key), token.lead.isEmpty, marks.isSubset(of: [",", ".", "…", "!", "-", "–", "—"]) else {
                kept.append(capitalizesNext ? capitalized(token) : token)
                capitalizesNext = false
                continue
            }
            if kept.last?.endsSentence ?? true {
                capitalizesNext = capitalizesNext || token.core.first?.isUppercase == true
            } else if token.tail.hasPrefix("."), !token.tail.hasPrefix(".."), let last = kept.indices.last, kept[last].runsOn {
                // It closed the sentence, so the word before it does now.
                kept[last].tail = "."
            }
        }
        if let last = kept.indices.last, kept[last].tail == "," { kept[last].tail = tokens.last?.tail == "," ? "," : "" }
        return kept
    }

    private static func capitalized(_ token: Token) -> Token {
        guard let first = token.core.first, first.isLowercase else { return token }
        return Token(Substring(token.lead + first.uppercased() + String(token.core.dropFirst()) + token.tail))
    }

    /// "The, the plan" → "The plan"; "a gente, a gente fechou" → "a gente fechou".
    /// Only a stretch that starts with one of the language's small words and is
    /// followed by more of the sentence: "no, no", "very, very" and numbers read
    /// aloud are repeated on purpose.
    private static func collapseFalseStarts(_ tokens: [Token], words: ReadingWords) -> [Token] {
        var tokens = tokens
        var index = 0
        while index < tokens.count {
            guard words.starters.contains(tokens[index].key) else { index += 1; continue }
            let length = (1...4).reversed().first { isFalseStart(tokens, at: index, length: $0) }
            guard let length else { index += 1; continue }
            tokens[index + length - 1].tail = tokens[index + 2 * length - 1].tail
            tokens.removeSubrange((index + length)..<(index + 2 * length))
        }
        return tokens
    }

    private static func isFalseStart(_ tokens: [Token], at index: Int, length: Int) -> Bool {
        let next = index + 2 * length
        guard next < tokens.count else { return false }
        for offset in 0..<length {
            let first = tokens[index + offset], second = tokens[index + length + offset]
            guard !first.key.isEmpty, first.key == second.key, first.runsOn, second.runsOn, second.lead.isEmpty,
                  offset == 0 || first.lead.isEmpty, !first.key.contains(where: \.isNumber) else { return false }
        }
        // "A por a por a" counts through something, and "a, a, b" spells it.
        let following = tokens[next].key
        if length > 1, following == tokens[index].key { return false }
        return !following.isEmpty && (following.count > 1 || following == tokens[index].key)
    }

    /// Chinese is written without blanks, so a hesitation goes only when commas
    /// or a pause set it apart. On its own ("嗯。") it means yes.
    private static func dropClauses(_ interjections: Set<Character>, from text: String) -> String {
        var result = ""
        var clause = ""
        for character in text {
            clause.append(character)
            guard !GlossaryText.isWord(character), !character.isWhitespace else { continue }
            let isHesitation = ["，", ",", "、", "…"].contains(character) && clause.count > 1
                && clause.dropLast().allSatisfy { interjections.contains($0) || $0.isWhitespace }
            if !isHesitation { result += clause }
            clause = ""
        }
        result += clause
        return result.contains(where: GlossaryText.isWord) ? result : text
    }
}

/// What reading mode may take out in one language. Short on purpose: a word
/// that is ever said on purpose stays.
struct ReadingWords: Sendable {
    /// Sounds that carry no meaning in this language.
    let hesitations: Set<String>
    /// Small words a false start begins with. Those the language doubles
    /// correctly ("that that", "nous nous", "die die") are not here.
    let starters: Set<String>
    /// For a script without blanks, in place of `hesitations`.
    var unspacedHesitations: Set<Character>?

    private init(_ hesitations: String, starters: String) {
        self.hesitations = Set(hesitations.split(separator: " ").map(String.init))
        self.starters = Set(starters.split(separator: " ").map(String.init))
    }

    static let byLanguage: [String: ReadingWords] = {
        var chinese = ReadingWords("", starters: "")
        chinese.unspacedHesitations = ["嗯", "呃", "唔"]
        return [
            "en": ReadingWords("um umm uh uhh uhm er erm hm hmm mm mmm", starters: "i the a an and we to of it he she they but or my our if"),
            "pt": ReadingWords("hum humm hm hmm ahn ahm hã ãh ãhn éé ééé", starters: "a o as os e eu de do da para pra com ele ela em mas se por"),
            "es": ReadingWords("eh ehh ehm em emm mmm hm hmm", starters: "el la los las y yo de del que en con para pero si por"),
            "fr": ReadingWords("euh euhh heu hum hm hmm", starters: "le la les et je de des il elle on à dans pour mais si"),
            "it": ReadingWords("ehm ehmm uhm mh mhm hm hmm", starters: "il lo la i gli e io di che in con per ma se"),
            "de": ReadingWords("äh ähh ähm öh öhm hm hmm", starters: "ich und wir zu in mit aber wenn dass für"),
            "zh": chinese
        ]
    }()
}
