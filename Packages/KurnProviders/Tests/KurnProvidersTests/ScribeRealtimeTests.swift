import Foundation
import KurnCore
import Testing
@testable import KurnProviders

struct ScribeRealtimeTests {
    private static func audio(seconds: Double, level: Int16 = 8_000) -> Data {
        var data = Data()
        for index in 0..<Int(seconds * 16_000) {
            withUnsafeBytes(of: (index.isMultiple(of: 2) ? level : -level).littleEndian) { data.append(contentsOf: $0) }
        }
        return data
    }

    @Test func theQueryNamesTheModelAndAKnownLanguage() {
        let items = ScribeRealtime.queryItems(model: .scribeV2Realtime, language: .portuguese)
        #expect(items.map(\.name) == ["model_id", "commit_strategy", "audio_format", "language_code"])
        #expect(items.map(\.value) == ["scribe_v2_realtime", "manual", "pcm_16000", "pt"])
        #expect(!ScribeRealtime.queryItems(model: .scribeV3Live, language: .autoDetect).contains { $0.name == "language_code" })
    }

    @Test func anAudioMessageHasTheDocumentedShape() throws {
        let message = ScribeRealtime.Message(audio: Data([1, 2]), commit: true)
        let body = try #require(try JSONSerialization.jsonObject(with: Data(message.encoded().utf8)) as? [String: Any])
        #expect(body["message_type"] as? String == "input_audio_chunk")
        #expect(body["audio_base_64"] as? String == "AQI=")
        #expect(body["commit"] as? Bool == true)
        #expect(body["sample_rate"] as? Int == 16_000)
    }

    @Test(arguments: [
        (#"{"message_type":"session_started","session_id":"x","config":{}}"#, ScribeRealtime.Event.started),
        (#"{"message_type":"partial_transcript","text":"Oi"}"#, .partial("Oi")),
        (#"{"message_type":"committed_transcript","text":"Oi."}"#, .committed("Oi.")),
        (#"{"message_type":"committed_transcript"}"#, .committed("")),
        (#"{"message_type":"auth_error","error":"no"}"#, .failed(code: "auth_error", isPermanent: true)),
        (#"{"message_type":"queue_overflow","error":"no"}"#, .failed(code: "queue_overflow", isPermanent: false)),
        (#"{"message_type":"something_new"}"#, .other),
        ("not json", .other)
    ])
    func eventsAreRead(message: String, event: ScribeRealtime.Event) {
        #expect(ScribeRealtime.Event(message) == event)
    }

    @Test func commitsFallInAPauseOrAtTheLimit() {
        var session = ScribeRealtimeSession()
        for _ in 0..<15 { #expect(!session.append(Self.audio(seconds: 1)).commit) }
        #expect(session.append(Self.audio(seconds: 1, level: 200)).commit)
        #expect(!session.isSettled)
        for _ in 0..<44 { #expect(!session.append(Self.audio(seconds: 1)).commit) }
        #expect(session.append(Self.audio(seconds: 1)).commit)
    }

    @Test func textGrowsAcrossCommitsAndConfirmedAudioIsReleased() {
        var session = ScribeRealtimeSession()
        _ = session.append(Self.audio(seconds: 45))
        #expect(session.receive(.partial("Good")) == "Good")
        #expect(session.receive(.committed("Good morning.")) == "Good morning.")
        #expect(session.isSettled)
        #expect(session.heldDuration == 0)
        #expect(session.receive(.partial("Next")) == "Good morning. Next")
        #expect(session.receive(.started) == nil)
    }

    @Test func aNewConnectionHearsOnlyUnconfirmedAudioAgain() {
        var session = ScribeRealtimeSession()
        _ = session.append(Self.audio(seconds: 45))
        _ = session.receive(.committed("One."))
        _ = session.append(Self.audio(seconds: 45))
        _ = session.append(Self.audio(seconds: 1))
        _ = session.receive(.partial("Two is long"))

        let messages = session.replay()

        #expect(messages.reduce(0) { $0 + $1.duration } == 46)
        #expect(messages.filter(\.commit).count == 1)
        #expect(messages.allSatisfy { $0.duration <= 0.5 })
        #expect(session.text == "One.")
        #expect(session.receive(.partial("Two")) == nil)
        #expect(session.receive(.committed("Two is longer.")) == "One. Two is longer.")
        #expect(session.heldDuration == 1)
    }

    @Test func closingCommitsWhatIsLeftWithEnoughAudio() {
        var session = ScribeRealtimeSession()
        #expect(session.close() == nil)
        _ = session.append(Self.audio(seconds: 0.1))
        let closing = session.close()
        #expect(closing?.commit == true)
        #expect(closing?.duration == 0.5)
        #expect(!session.isSettled)
        _ = session.receive(.committed("Bye."))
        #expect(session.isSettled)
        #expect(session.close() == nil)
    }

    @Test func aCommitTheServerMadeItselfSettlesTheOpenAudio() {
        var session = ScribeRealtimeSession()
        _ = session.append(Self.audio(seconds: 2))
        #expect(session.receive(.committed("Hi.")) == "Hi.")
        #expect(session.heldDuration == 0)
    }

    @Test func unspacedLanguagesAreJoinedWithoutSpaces() {
        var session = ScribeRealtimeSession()
        _ = session.receive(.committed("今日は。"))
        #expect(session.receive(.committed("予算です。")) == "今日は。予算です。")
        #expect(session.receive(.committed(" ")) == "今日は。予算です。")
    }
}
