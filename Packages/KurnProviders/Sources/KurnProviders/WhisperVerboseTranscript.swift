//
//  WhisperVerboseTranscript.swift
//  KurnProviders
//
//  Decoding of an OpenAI-compatible `/audio/transcriptions` `verbose_json`
//  body (OpenAI, Groq, a custom endpoint) into spans. Pure and network-free;
//  `OpenAIProvider.transcript(from:provider:)` in the app wraps it with logging
//  and maps a decode failure to `AppError.decodingError`.
//

import Foundation
import KurnCore

public enum WhisperVerboseTranscript {
    /// Decode one `verbose_json` body into spans. Throws the decoder's error
    /// when the body is not a transcription response.
    public static func decode(_ data: Data) throws -> RawTranscript {
        let decoded = try JSONDecoder().decode(WhisperVerboseResponse.self, from: data)
        guard let segments = decoded.segments, !segments.isEmpty else {
            // Fallback: one span for the whole blob.
            return RawTranscript(
                spans: [TranscribedSpan(text: decoded.text, start: 0, end: 0, confidence: nil)],
                language: decoded.language ?? ""
            )
        }
        var assignedWordIndices: Set<Int> = []
        // `verbose_json` carries the decoder's own confidence signals per
        // segment; they are the only way to tell an invented sentence from a
        // real one, since both read as fluent prose.
        //
        // Words arrive in a flat top-level array, not inside the segments, so
        // they are grouped back under the segment they fall in. Going straight
        // from the flat array to spans would be simpler and would quietly
        // bypass the filter — the words of a hallucinated segment are exactly
        // as invented as the segment.
        let spans = TranscriptQualityFilter.keeping(
            segments.map { segment in
                TranscriptQualityFilter.ScoredSpan(
                    span: TranscribedSpan(
                        text: segment.text.trimmingCharacters(in: .whitespaces),
                        start: segment.start,
                        end: segment.end,
                        confidence: nil
                    ),
                    quality: SpanQuality(
                        averageLogProb: segment.avgLogprob,
                        noSpeechProb: segment.noSpeechProb,
                        compressionRatio: segment.compressionRatio
                    ),
                    words: words(decoded.words, within: segment, assignedIndices: &assignedWordIndices)
                )
            },
            engine: "whisperAPI"
        )
        return RawTranscript(spans: spans, language: decoded.language ?? "")
    }

    /// The words belonging to one segment, matched by midpoint so a word
    /// straddling the boundary lands on one side rather than both.
    private static func words(
        _ words: [WhisperVerboseResponse.Word]?,
        within segment: WhisperVerboseResponse.Segment,
        assignedIndices: inout Set<Int>
    ) -> [TimedWord] {
        guard let words, !words.isEmpty else { return [] }
        return words.enumerated().compactMap { index, word in
            guard !assignedIndices.contains(index), word.start.isFinite, word.end.isFinite,
                  word.end >= word.start else { return nil }
            let midpoint = word.start / 2 + word.end / 2
            guard midpoint >= segment.start, midpoint <= segment.end else { return nil }
            assignedIndices.insert(index)
            return TimedWord(text: word.word, start: word.start, end: word.end)
        }
    }
}

struct WhisperVerboseResponse: Decodable {
    struct Word: Decodable {
        let word: String
        let start: TimeInterval
        let end: TimeInterval
    }

    struct Segment: Decodable {
        let start: TimeInterval
        let end: TimeInterval
        let text: String
        /// Quality signals. Optional because OpenAI-compatible vendors are not
        /// obliged to return them, and a missing one must not fail the decode of
        /// an otherwise good response — `TranscriptQualityFilter` treats absence
        /// as "no evidence" rather than as a failure.
        let avgLogprob: Double?
        let noSpeechProb: Double?
        let compressionRatio: Double?

        enum CodingKeys: String, CodingKey {
            case start, end, text
            case avgLogprob = "avg_logprob"
            case noSpeechProb = "no_speech_prob"
            case compressionRatio = "compression_ratio"
        }
    }
    let text: String
    let language: String?
    let segments: [Segment]?
    /// Flat, whole-response list — the API does not nest words inside their
    /// segment. Absent unless `timestamp_granularities[]=word` was accepted.
    let words: [Word]?
}
