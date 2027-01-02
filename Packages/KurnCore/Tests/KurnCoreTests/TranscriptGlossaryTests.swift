//
//  TranscriptGlossaryTests.swift
//  KurnCoreTests
//

import Foundation
import Testing
@testable import KurnCore

struct TranscriptGlossaryTests {
    private let glossary = TranscriptGlossary(terms: [
        GlossaryTerm(term: "Kurn", variants: ["Curn", "Kern"]),
        GlossaryTerm(term: "OKR", variants: ["o que erre", "okr"]),
        GlossaryTerm(term: "Carlos Mazzei", variants: ["Mazzei", "Carlos Matsei"])
    ])

    @Test(arguments: [
        ("Abre o curn agora.", "Abre o Kurn agora."),
        ("CURN, Kern e Kurn", "Kurn, Kurn e Kurn"),
        ("O o que  erre do trimestre", "O OKR do trimestre"),
        ("nossos okr", "nossos OKR"),
        ("Curn's plan (kern)", "Kurn's plan (Kurn)"),
        // Whole words only.
        ("kernel, currency, Curns", "kernel, currency, Curns"),
        // A term that is already right is not rewritten from the inside.
        ("Carlos Mazzei falou", "Carlos Mazzei falou"),
        ("Mazzei e carlos matsei", "Carlos Mazzei e Carlos Mazzei"),
        ("", "")
    ])
    func replacesRegisteredForms(input: String, expected: String) {
        #expect(glossary.applied(to: input) == expected)
        #expect(glossary.applied(to: expected) == expected, "Applying twice must change nothing more")
    }

    @Test func accentsAreDifferentLettersAndCurlyApostrophesAreNot() {
        let glossary = TranscriptGlossary(terms: [
            GlossaryTerm(term: "Zé", variants: ["Ze"]),
            GlossaryTerm(term: "O'Neil", variants: ["o'nil"])
        ])
        #expect(glossary.applied(to: "ze e zê") == "Zé e zê")
        #expect(glossary.applied(to: "O\u{2019}Nil") == "O'Neil")
    }

    @Test func scriptsWithoutSpacesMatchInsideARun() {
        let glossary = TranscriptGlossary(terms: [GlossaryTerm(term: "科恩", variants: ["科文"])])
        #expect(glossary.applied(to: "我们用科文开会") == "我们用科恩开会")
    }

    @Test func onlyTheTextOfASegmentChanges() {
        let segments = [
            TranscriptSegment(speakerLabel: "Speaker 1", startTime: 0, endTime: 2, text: "the curn app", confidence: 0.9),
            TranscriptSegment(speakerLabel: "Speaker 2", startTime: 2, endTime: 3, text: "yes")
        ]
        let result = glossary.applied(to: segments)
        #expect(result.map(\.text) == ["the Kurn app", "yes"])
        #expect(TranscriptIntegrityGate.correctionPreservedIdentity(original: segments, corrected: result))
        #expect(result[0].confidence == 0.9)
        #expect(result[1] == segments[1])
    }

    @Test func termsWithoutFormsReplaceNothing() {
        #expect(TranscriptGlossary(terms: [GlossaryTerm(term: "Apple")]).applied(to: "an apple") == "an apple")
        #expect(TranscriptGlossary().isEmpty)
        #expect(TranscriptGlossary().applied(to: "x") == "x")
    }

    @Test func anEntryIsCleanedAsItIsWritten() {
        let entry = GlossaryTerm(term: "  Acme   Corp ", variantsText: "Akme corp, akme  CORP，;Acme Corp\n-, acme corp")
        #expect(entry.term == "Acme Corp")
        #expect(entry.variants == ["Akme corp", "acme corp"])
        #expect(entry.variantsText == "Akme corp, acme corp")
        #expect(entry.isValid)
        #expect(!GlossaryTerm(term: " - ").isValid)
    }

    @Test func conflictsNameTheEntryThatOwnsTheForm() {
        #expect(glossary.conflict(adding: GlossaryTerm(term: "kurn")) == .duplicateTerm("Kurn"))
        #expect(glossary.conflict(adding: GlossaryTerm(term: "Kern")) == .formInUse(form: "Kern", term: "Kurn"))
        #expect(glossary.conflict(adding: GlossaryTerm(term: "Corn", variants: ["CURN"])) == .formInUse(form: "Curn", term: "Kurn"))
        #expect(glossary.conflict(adding: GlossaryTerm(term: "Corn", variants: ["okr"])) == .formInUse(form: "OKR", term: "OKR"))
        #expect(glossary.conflict(adding: GlossaryTerm(term: "Ana", variants: ["Anna"])) == nil)
        // Editing an entry does not conflict with itself.
        #expect(glossary.conflict(adding: glossary.terms[0]) == nil)
    }

    @Test func glossaryTermsLeadTheCorrectionVocabulary() {
        let merged = CorrectionVocabulary.merge(
            glossary: ["Kurn"], meetingTerms: ["kurn", "Ana"], profile: nil
        )
        #expect(merged == ["Kurn", "Ana"])
        let long = CorrectionVocabulary.merge(
            glossary: (0..<150).map { "g\($0)" }, meetingTerms: (0..<80).map { "m\($0)" }, profile: nil
        )
        #expect(long.count == CorrectionVocabulary.maxGlossaryTerms + CorrectionVocabulary.maxTerms)
        #expect(long.contains("m0"))
    }
}
