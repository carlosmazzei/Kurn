//
//  TranscriptReadingTests.swift
//  KurnCoreTests
//

import Foundation
import Testing
@testable import KurnCore

struct TranscriptReadingTests {
    private func line(_ text: String, _ start: Double, _ end: Double, _ speaker: String = "Speaker 1") -> TranscriptSegment {
        TranscriptSegment(speakerLabel: speaker, startTime: start, endTime: end, text: text)
    }

    private func read(_ text: String, _ language: String?) -> String {
        TranscriptReading.paragraphs(from: [line(text, 0, 1)], languageCode: language).map(\.text).joined(separator: "|")
    }

    // MARK: - Paragraphs

    @Test func linesOfOnePersonBecomeAParagraph() {
        let lines = [
            line("We agreed", 0, 2), line(" on the date.", 2.5, 4),
            line("Yes.", 4, 5, "Speaker 2"),
            line("Good.", 5, 6), line("", 6, 7), line("Later.", 8, 9)
        ]
        let paragraphs = TranscriptReading.paragraphs(from: lines, languageCode: nil)

        #expect(paragraphs.map(\.text) == ["We agreed on the date.", "Yes.", "Good.", "Later."])
        #expect(paragraphs.map(\.speakerLabel) == ["Speaker 1", "Speaker 2", "Speaker 1", "Speaker 1"])
        #expect(paragraphs[0].id == lines[0].id)
        #expect(paragraphs[0].startTime == 0)
        #expect(paragraphs[0].endTime == 4)
        #expect(TranscriptReading.paragraphs(from: [], languageCode: "en").isEmpty)
    }

    @Test func aLongParagraphEndsWithItsSentence() {
        let long = String(repeating: "word ", count: 110)
        let lines = [line(long + "and", 0, 30), line("it ends here.", 30, 32), line("Next one.", 32, 34)]
        let paragraphs = TranscriptReading.paragraphs(from: lines, languageCode: nil)
        #expect(paragraphs.count == 2)
        #expect(paragraphs[1].text == "Next one.")
    }

    /// Some engines write no punctuation at all.
    @Test func aParagraphWithoutPunctuationStillEnds() {
        let lines = (0..<40).map { line(String(repeating: "word ", count: 20), Double($0), Double($0) + 1) }
        let paragraphs = TranscriptReading.paragraphs(from: lines, languageCode: "en")
        #expect(paragraphs.count == 4)
        #expect(paragraphs.allSatisfy { $0.text.count <= 1_100 })
    }

    @Test func chineseLinesJoinWithoutABlank() {
        let lines = [line("我们开会。", 0, 1), line("今天讨论", 1, 2), line("Kurn 的计划", 2, 3)]
        #expect(TranscriptReading.paragraphs(from: lines, languageCode: "zh-Hans").map(\.text) == ["我们开会。今天讨论 Kurn 的计划"])
    }

    // MARK: - Hesitations

    @Test(arguments: [
        ("Hum, a gente, a gente fechou o prazo.", "pt", "A gente fechou o prazo."),
        ("O prazo, ahn, fechou.", "pt-BR", "O prazo, fechou."),
        ("Foi isso, hum.", "pt", "Foi isso."),
        ("Um, the um plan is... uh, ready.", "en", "The plan is... ready."),
        ("um uh so we start", "en", "so we start"),
        ("Done. Um, next topic.", "en", "Done. Next topic."),
        ("Eh, el plan, eh, sigue.", "es", "El plan, sigue."),
        ("Euh, je, je pense que oui.", "fr", "Je pense que oui."),
        ("Ehm, il progetto è pronto.", "it", "Il progetto è pronto."),
        ("Ähm, ich, ich glaube schon.", "de", "Ich glaube schon."),
        ("嗯，我们，呃，开始吧。", "zh", "我们，开始吧。"),
        ("so, um", "en", "so")
    ])
    func hesitationsAndFalseStartsGo(text: String, language: String, expected: String) {
        #expect(read(text, language) == expected)
    }

    @Test(arguments: [
        ("Um projeto humano, um.", "pt"),
        ("Hã?", "pt"),
        ("Você vem, hm?", "pt"),
        ("Hm.", "en"),
        ("嗯。", "zh"),
        ("嗯，", "zh"),
        ("He said “um” twice.", "en"),
        ("Uhum, pode ser.", "pt"),
        ("The umbrella and the hum of it.", "en"),
        ("Um, the plan", "ja")
    ])
    func wordsSaidOnPurposeStay(text: String, language: String) {
        #expect(read(text, language) == text)
    }

    @Test(arguments: [
        ("I, I, I think the the plan works.", "en", "I think the plan works."),
        ("I think I think we should go.", "en", "I think we should go."),
        ("E eu acho que, eu acho que sim.", "pt", "E eu acho que sim.")
    ])
    func aFalseStartIsSaidOnce(text: String, language: String, expected: String) {
        #expect(read(text, language) == expected)
    }

    @Test(arguments: [
        ("Não, não, muito, muito bom.", "pt"),
        ("De novo, de novo.", "pt"),
        ("Dois, dois, três, a 10 a 10 e.", "pt"),
        ("I know that that works, step by step by step.", "en"),
        ("Plan A, a, b and c.", "en"),
        ("It is what it is.", "en"),
        ("We can. We can do it.", "en"),
        ("Nous nous sommes vus.", "fr"),
        ("Leute, die die Arbeit machen.", "de")
    ])
    func aRepetitionThatMeansSomethingStays(text: String, language: String) {
        #expect(read(text, language) == text)
    }

    @Test func withoutALanguageTheWordsAreNotTouched() {
        #expect(read("Um, um, the the plan", nil) == "Um, um, the the plan")
    }

    /// Reading what was already cleaned changes nothing more.
    @Test func cleaningIsStable() {
        let once = read("Um, I, uh, I think, um, I think we, we can. Uh. Fine.", "en")
        #expect(once == "I think we can. Fine.")
        #expect(read(once, "en") == once)
    }
}
