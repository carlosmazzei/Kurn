//
//  TranscriptReader.swift
//  Kurn
//
//  Keeps one recording's transcript as reading paragraphs, so drawing the
//  Transcript tab again does not read the whole text again.
//

import Foundation
import KurnCore

@MainActor
final class TranscriptReader {
    private var source: [TranscriptSegment] = []
    private var language: MeetingLanguage?
    private var paragraphs: [TranscriptSegment] = []

    /// `segments` in reading mode. The language comes from the text itself, as
    /// it does for an export; `language` decides when the text is too short.
    func paragraphs(of segments: [TranscriptSegment], language: MeetingLanguage) -> [TranscriptSegment] {
        if segments != source || language != self.language {
            source = segments
            self.language = language
            paragraphs = TranscriptReading.paragraphs(
                from: segments,
                languageCode: ExportLanguage.code(for: Self.sample(of: segments), fallback: language)
            )
        }
        return paragraphs
    }

    private static func sample(of segments: [TranscriptSegment]) -> String {
        var sample = ""
        for segment in segments where sample.count < ExportLanguage.sampleLimit {
            sample += segment.text + " "
        }
        return sample
    }
}
