//
//  ScribeTranscriptTests.swift
//  KurnProvidersTests
//
//  ElevenLabs Scribe decoding: word spans, the whole-blob fallback and the
//  grouping of `speaker_id` into turns. The app's `ElevenLabsProviderTests`
//  covers the same shapes through `ElevenLabsProvider.transcript(from:provider:)`.
//

import Foundation
import KurnCore
import KurnProviders
import Testing

struct ScribeTranscriptTests {
    @Test func wordEntriesBecomeSpansAndSpeakerIDsBecomeNumberedTurns() throws {
        let json = """
        {
          "text": "hello there general kenobi",
          "language_code": "eng",
          "audio_duration_secs": 2.0,
          "words": [
            {"text": "hello", "start": 0.0, "end": 0.4, "type": "word", "speaker_id": "speaker_7"},
            {"text": "there", "start": 0.4, "end": 0.8, "type": "word", "speaker_id": "speaker_7"},
            {"text": " ", "start": 0.8, "end": 0.9, "type": "spacing", "speaker_id": "speaker_7"},
            {"text": "general", "start": 0.9, "end": 1.3, "type": "word", "speaker_id": "speaker_2"},
            {"text": "kenobi", "start": 1.3, "end": 1.8, "type": "word", "speaker_id": "speaker_7"}
          ]
        }
        """
        let transcript = try ScribeTranscript.decode(Data(json.utf8))
        #expect(transcript.spans.map(\.text) == ["hello", "there", "general", "kenobi"])
        #expect(transcript.language == "eng")
        let turns = try #require(transcript.speakerTurns)
        #expect(turns.map(\.speakerLabel) == ["Speaker 1", "Speaker 2", "Speaker 1"])
        #expect(turns[0].start == 0.0)
        #expect(turns[0].end == 0.8)
        #expect(turns[2].end == 1.8)
    }

    @Test func noSpeakerIDLeavesTurnsNilAndNoWordsFallsBackToOneSpan() throws {
        let transcript = try ScribeTranscript.decode(Data(#"{"text":"primeiro ponto"}"#.utf8))
        #expect(transcript.spans.map(\.text) == ["primeiro ponto"])
        #expect(transcript.speakerTurns == nil)
        #expect(transcript.language == "")
    }

    @Test func aBodyThatIsNotATranscriptionThrows() {
        #expect(throws: (any Error).self) { try ScribeTranscript.decode(Data("{ not json".utf8)) }
    }
}
