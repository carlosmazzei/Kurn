//
//  GlossaryShortcutTests.swift
//  KurnCoreTests
//

import Testing
@testable import KurnCore

struct GlossaryShortcutTests {
    @Test(arguments: [
        ("Abre o curn, agora.", ["Abre", "o", "curn", "agora"]),
        ("(Kern) — Curn's plan...", ["Kern", "Curn's", "plan"]),
        ("e-mail 3,5 v2.0", ["e-mail", "3", "5", "v2.0"]),
        ("用 Curn 开会。", ["用", "Curn", "开", "会"]),
        (" … ", [])
    ])
    func splitsALineIntoItsWords(line: String, expected: [String]) {
        #expect(GlossaryWords(line).words.map(\.text) == expected)
    }

    @Test func tappingGrowsAndShrinksOneStretch() {
        let line = GlossaryWords("falei com o que erre hoje")
        var selection = line.selection(nil, tapping: 3)
        #expect(selection == 3...3)
        selection = line.selection(selection, tapping: 2)
        selection = line.selection(selection, tapping: 4)
        #expect(line.form(selection) == "o que erre")
        #expect(line.selection(selection, tapping: 4) == 2...3)
        #expect(line.selection(selection, tapping: 2) == 3...4)
        #expect(line.selection(selection, tapping: 3) == 3...3, "A word in the middle starts over")
        #expect(line.selection(selection, tapping: 0) == 0...0, "So does one that is not next to it")
        #expect(line.selection(0...0, tapping: 0) == nil)
        #expect(line.selection(0...0, tapping: 99) == 0...0)
        #expect(line.form(nil).isEmpty)
        #expect(line.form(0...99).isEmpty)
    }

    /// A form is matched as it is written, so one across a comma would never be found again.
    @Test(arguments: ["Carlos, Matsei", "Carlos (Matsei)", "Carlos — Matsei", "Carlos. Matsei"])
    func aStretchDoesNotCrossPunctuation(line: String) {
        let words = GlossaryWords(line)
        #expect(words.selection(0...0, tapping: 1) == 1...1)
        #expect(words.selection(1...1, tapping: 0) == 0...0)
    }

    @Test(arguments: [
        ("我们用科文开会", 3...4, "科文"),
        ("the curn  app", 1...2, "curn app"),
        ("use 科文 now", 1...2, "科文")
    ])
    func theFormIsFoundInTheLineItCameFrom(line: String, selection: ClosedRange<Int>, expected: String) {
        let form = GlossaryWords(line).form(selection)
        #expect(form == expected)
        #expect(TranscriptGlossary(terms: [GlossaryTerm(term: "X", variants: [form])]).applied(to: line).contains("X"))
    }

    @Test func offersTheNamesThatResembleWhatWasHeard() {
        let names = ["Priya", "Carlos Mazzei", "Kurn", "Mazzei"]
        #expect(GlossarySuggestions.spellings(for: "Matsei", from: names) == ["Mazzei"])
        #expect(GlossarySuggestions.spellings(for: "Carlos Matsei", from: names).first == "Carlos Mazzei")
        #expect(GlossarySuggestions.spellings(for: "curn", from: names).first == "Kurn")
        #expect(GlossarySuggestions.spellings(for: "Kurn", from: ["Kurn"]).isEmpty, "Already right")
        #expect(GlossarySuggestions.spellings(for: "", from: names).isEmpty)
        #expect(GlossarySuggestions.spellings(for: "ana", from: ["Anna", "Ana", "Hana", "Ann", "Lana"], limit: 2) == ["Ana", "Anna"])
    }

    @Test func correctingAddsToTheEntryAlreadyListed() {
        let listed = GlossaryTerm(term: "Kurn", variants: ["Curn"])
        let glossary = TranscriptGlossary(terms: [listed, GlossaryTerm(term: "OKR", variants: ["o que erre"])])

        let merged = glossary.entry(correcting: "Kern, curn", to: " kurn ")
        #expect(merged.id == listed.id)
        #expect(merged.term == "Kurn", "The listed spelling wins over how it was typed")
        #expect(merged.variants == ["Curn", "Kern"])
        #expect(glossary.conflict(adding: merged) == nil)

        let new = glossary.entry(correcting: "Matsei", to: "Mazzei")
        #expect(new.id != listed.id)
        #expect(new.variants == ["Matsei"])
        #expect(glossary.conflict(adding: glossary.entry(correcting: "o que erre", to: "Kurn"))
            == .formInUse(form: "o que erre", term: "OKR"))
    }
}
