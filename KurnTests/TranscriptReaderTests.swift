//
//  TranscriptReaderTests.swift
//  KurnTests
//

import Foundation
import KurnCore
import Testing
@testable import Kurn

@MainActor
struct TranscriptReaderTests {
    private func lines(_ texts: String...) -> [TranscriptSegment] {
        texts.enumerated().map { index, text in
            TranscriptSegment(speakerLabel: "Speaker 1", startTime: Double(index), endTime: Double(index) + 1, text: text)
        }
    }

    @Test func theTextDecidesTheLanguage() {
        let portuguese = lines("Hum, a gente fechou o prazo do projeto com o cliente.", "Temos um mês para entregar tudo isso.")
        let read = TranscriptReader().paragraphs(of: portuguese, language: .english)
        #expect(read.map(\.text) == ["A gente fechou o prazo do projeto com o cliente. Temos um mês para entregar tudo isso."])
    }

    @Test func aShortTextIsReadInTheMeetingsLanguage() {
        let short = lines("Um, yes.")
        #expect(TranscriptReader().paragraphs(of: short, language: .english).map(\.text) == ["Yes."])
        #expect(TranscriptReader().paragraphs(of: short, language: .autoDetect).map(\.text) == ["Um, yes."])
    }

    @Test func anEditedTranscriptOrAnotherLanguageIsReadAgain() {
        let reader = TranscriptReader()
        #expect(reader.paragraphs(of: lines("Um, yes."), language: .autoDetect).map(\.text) == ["Um, yes."])
        #expect(reader.paragraphs(of: lines("Um, yes."), language: .english).map(\.text) == ["Yes."])
        #expect(reader.paragraphs(of: lines("Um, no."), language: .english).map(\.text) == ["No."])
    }
}
