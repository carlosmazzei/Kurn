import Foundation
import KurnCore
import Testing
@testable import KurnProviders

struct OpenAILiveWireTests {
    private static let wire = OpenAILiveWire(model: .gptLiveTranscribe, language: .portuguese)

    private static func object(_ text: String) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
    }

    @Test func theModelIsSpokenToAsATranscriptionSession() {
        let wire = CloudLiveModel.gptLiveTranscribe.wire(language: .portuguese)
        #expect(wire is OpenAILiveWire)
        #expect(wire.path == "realtime")
        #expect(wire.queryItems == [URLQueryItem(name: "intent", value: "transcription")])
        #expect(wire.headers(apiKey: "k") == ["Authorization": "Bearer k"])
        #expect(wire.approximateBytesPerHour == 230_400_000)
    }

    @Test func theSessionIsConfiguredWithoutServerCommits() throws {
        let update = try Self.object(try #require(try Self.wire.opening().first))
        #expect(update["type"] as? String == "session.update")
        let session = try #require(update["session"] as? [String: Any])
        #expect(session["type"] as? String == "transcription")
        let input = try #require((session["audio"] as? [String: Any])?["input"] as? [String: Any])
        #expect(input["turn_detection"] is NSNull)
        let format = try #require(input["format"] as? [String: Any])
        #expect(format["type"] as? String == "audio/pcm")
        #expect(format["rate"] as? Int == 24_000)
        let transcription = try #require(input["transcription"] as? [String: Any])
        #expect(transcription["model"] as? String == "gpt-live-transcribe")
        #expect(transcription["languages"] as? [String] == ["pt"])
    }

    @Test func automaticLanguageSendsNoHint() throws {
        let wire = OpenAILiveWire(model: .gptLiveTranscribe, language: .autoDetect)
        #expect(try wire.opening().first?.contains("languages") == false)
    }

    @Test func aCommitFollowsItsAudio() throws {
        let messages = try Self.wire.encode(LiveSpeechMessage(audio: Data([1, 2]), duration: 0, commit: true))
        #expect(messages.count == 2)
        let append = try Self.object(messages[0])
        #expect(append["type"] as? String == "input_audio_buffer.append")
        #expect(append["audio"] as? String == "AQI=")
        #expect(try Self.object(messages[1])["type"] as? String == "input_audio_buffer.commit")
        #expect(try Self.wire.encode(LiveSpeechMessage(audio: Data([1, 2]), duration: 0, commit: false)).count == 1)
    }

    @Test(arguments: [
        (#"{"type":"session.created","session":{}}"#, LiveSpeechEvent.started),
        (#"{"type":"input_audio_buffer.committed","item_id":"a","previous_item_id":null}"#, .opened(item: "a")),
        (#"{"type":"conversation.item.input_audio_transcription.delta","item_id":"a","delta":"Oi"}"#, .addition("Oi", item: "a")),
        (#"{"type":"conversation.item.input_audio_transcription.completed","item_id":"a","transcript":"Oi."}"#, .committed("Oi.", item: "a")),
        (#"{"type":"conversation.item.input_audio_transcription.failed","item_id":"a","error":{"code":"audio_unintelligible"}}"#,
         .failed(code: "audio_unintelligible", isPermanent: false)),
        (#"{"type":"error","error":{"type":"invalid_request_error","code":"invalid_api_key","message":"no"}}"#,
         .failed(code: "invalid_api_key", isPermanent: true)),
        (#"{"type":"error","error":{"type":"invalid_request_error","code":"session_expired"}}"#,
         .failed(code: "session_expired", isPermanent: false)),
        (#"{"type":"error","error":{"type":"server_error","code":null}}"#, .failed(code: "server_error", isPermanent: false)),
        (#"{"type":"error","error":{"code":"Something Said"}}"#, .failed(code: "error", isPermanent: false)),
        (#"{"type":"session.updated","session":{}}"#, .other),
        ("not json", .other)
    ])
    func eventsAreRead(message: String, event: LiveSpeechEvent) {
        #expect(Self.wire.event(from: message) == event)
    }
}
