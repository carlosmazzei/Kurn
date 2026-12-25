import Foundation
import KurnCore
import Testing
@testable import KurnProviders

struct ScribeLiveWireTests {
    private static let wire = ScribeLiveWire(model: .scribeV2Realtime, language: .english)

    @Test func theQueryNamesTheModelAndAKnownLanguage() {
        let items = CloudLiveModel.scribeV2Realtime.wire(language: .portuguese).queryItems
        #expect(items.map(\.name) == ["model_id", "commit_strategy", "audio_format", "language_code"])
        #expect(items.map(\.value) == ["scribe_v2_realtime", "manual", "pcm_16000", "pt"])
        #expect(!CloudLiveModel.scribeV3Live.wire(language: .autoDetect).queryItems.contains { $0.name == "language_code" })
    }

    @Test func anAudioMessageHasTheDocumentedShape() throws {
        let message = LiveSpeechMessage(audio: Data([1, 2]), duration: 0, commit: true)
        let text = try #require(try Self.wire.encode(message).first)
        let body = try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        #expect(body["message_type"] as? String == "input_audio_chunk")
        #expect(body["audio_base_64"] as? String == "AQI=")
        #expect(body["commit"] as? Bool == true)
        #expect(body["sample_rate"] as? Int == 16_000)
    }

    @Test(arguments: [
        (#"{"message_type":"session_started","session_id":"x","config":{}}"#, LiveSpeechEvent.started),
        (#"{"message_type":"partial_transcript","text":"Oi"}"#, .partial("Oi")),
        (#"{"message_type":"committed_transcript","text":"Oi."}"#, .committed("Oi.")),
        (#"{"message_type":"committed_transcript"}"#, .committed("")),
        (#"{"message_type":"auth_error","error":"no"}"#, .failed(code: "auth_error", isPermanent: true)),
        (#"{"message_type":"queue_overflow","error":"no"}"#, .failed(code: "queue_overflow", isPermanent: false)),
        (#"{"message_type":"something_new"}"#, .other),
        ("not json", .other)
    ])
    func eventsAreRead(message: String, event: LiveSpeechEvent) {
        #expect(Self.wire.event(from: message) == event)
    }

    @Test func theKeyGoesInItsOwnHeader() throws {
        #expect(Self.wire.headers(apiKey: "k") == ["xi-api-key": "k"])
        #expect(try Self.wire.opening().isEmpty)
        #expect(Self.wire.approximateBytesPerHour == 153_597_600)
        #expect(Self.wire.path == "speech-to-text/realtime")
    }
}
