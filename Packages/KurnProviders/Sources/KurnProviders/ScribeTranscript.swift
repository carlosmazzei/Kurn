//
//  ScribeTranscript.swift
//  KurnProviders
//
//  Decoding of an ElevenLabs Scribe speech-to-text response into spans and,
//  when diarization was returned, speaker turns. Pure and network-free;
//  `ElevenLabsProvider.transcript(from:provider:)` in the app wraps it with
//  logging and maps a decode failure to `AppError.decodingError`.
//

import Foundation
import KurnCore

public enum ScribeTranscript {
    /// Decode one Scribe response. Throws the decoder's error when the body is
    /// not a transcription response.
    public static func decode(_ data: Data) throws -> RawTranscript {
        let decoded = try JSONDecoder().decode(ScribeResponse.self, from: data)
        let wordEntries = (decoded.words ?? []).filter { $0.type == "word" }
        let words = wordEntries.map { TimedWord(text: $0.text, start: $0.start, end: $0.end) }
        let spans = TimedWordSpanBuilder.spans(
            from: words,
            fallbackText: decoded.text,
            duration: decoded.audioDurationSecs ?? 0
        )
        return RawTranscript(spans: spans, language: decoded.languageCode ?? "",
                             speakerTurns: speakerTurns(from: wordEntries))
    }

    /// Group consecutive same-speaker words into `SpeakerTurn`s, mapping
    /// Scribe's raw `speaker_id` values (e.g. `"speaker_0"`) to the app's own
    /// `"Speaker N"` label convention, numbered by order of first appearance
    /// — the same convention the local diarizers use. Returns `nil` (not an
    /// empty array) when no word carries a `speaker_id`, so callers can tell
    /// "diarization wasn't returned" apart from a genuine zero-turn result.
    static func speakerTurns(from words: [ScribeResponse.Word]) -> [SpeakerTurn]? {
        guard words.contains(where: { $0.speakerId != nil }) else { return nil }

        var labelsByRawID: [String: String] = [:]
        var turns: [SpeakerTurn] = []
        for word in words {
            let rawID = word.speakerId ?? "unknown"
            let label = labelsByRawID[rawID] ?? {
                let assigned = "Speaker \(labelsByRawID.count + 1)"
                labelsByRawID[rawID] = assigned
                return assigned
            }()
            if var last = turns.last, last.speakerLabel == label {
                last.end = word.end
                turns[turns.count - 1] = last
            } else {
                turns.append(SpeakerTurn(speakerLabel: label, start: word.start, end: word.end))
            }
        }
        return turns
    }
}

struct ScribeResponse: Decodable {
    struct Word: Decodable {
        let text: String
        let start: TimeInterval
        let end: TimeInterval
        /// "word", "spacing", or "audio_event" — only "word" entries are kept
        /// for span-building; spacing/event tokens carry no transcript text
        /// worth timestamping on their own.
        let type: String
        /// Present only when diarization was requested and Scribe could
        /// separate speakers (e.g. `"speaker_0"`). `nil` otherwise.
        let speakerId: String?

        enum CodingKeys: String, CodingKey {
            case text, start, end, type
            case speakerId = "speaker_id"
        }
    }

    let text: String
    let languageCode: String?
    let audioDurationSecs: TimeInterval?
    let words: [Word]?

    enum CodingKeys: String, CodingKey {
        case text
        case languageCode = "language_code"
        case audioDurationSecs = "audio_duration_secs"
        case words
    }
}
