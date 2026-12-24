import Foundation
import KurnCore
import Testing
@testable import KurnProviders

private func names(_ fields: [MultipartFormBody.Field]) -> [String] { fields.map { $0.name } }
private func values(_ fields: [MultipartFormBody.Field]) -> [String] { fields.map { $0.value } }

struct AudioRequestBodiesTests {
    @Test func multipartBodyListsTheFieldsThenTheFile() throws {
        let body = MultipartFormBody.encode(
            boundary: "B",
            fields: [("model", "whisper-1"), ("language", "pt")],
            file: MultipartFile(field: "file", name: "a.m4a", data: Data("AUDIO".utf8), mimeType: "audio/m4a")
        )
        let text = try #require(String(data: body, encoding: .utf8))
        let expected = "--B\r\nContent-Disposition: form-data; name=\"model\"\r\n\r\nwhisper-1\r\n"
            + "--B\r\nContent-Disposition: form-data; name=\"language\"\r\n\r\npt\r\n"
            + "--B\r\nContent-Disposition: form-data; name=\"file\"; filename=\"a.m4a\"\r\n"
            + "Content-Type: audio/m4a\r\n\r\nAUDIO\r\n--B--\r\n"
        #expect(text == expected)
        #expect(MultipartFormBody.contentType(boundary: "B") == "multipart/form-data; boundary=B")
    }

    @Test func whisperAsksForWordTimingsOnlyFromVerboseModels() {
        let whisper = TranscriptionRequestFields.whisper(model: "whisper-1", language: .portuguese, wordTimestamps: true)
        #expect(names(whisper) == ["model", "response_format", "language",
                                        "timestamp_granularities[]", "timestamp_granularities[]"])
        #expect(values(whisper) == ["whisper-1", "verbose_json", "pt", "segment", "word"])

        let plain = TranscriptionRequestFields.whisper(model: "gpt-4o-transcribe", language: .autoDetect, wordTimestamps: true)
        #expect(names(plain) == ["model", "response_format"])
        #expect(values(plain) == ["gpt-4o-transcribe", "json"])

        let retried = TranscriptionRequestFields.whisper(model: "whisper-1", language: .autoDetect, wordTimestamps: false)
        #expect(names(retried) == ["model", "response_format"])
    }

    @Test func onlyTheWhisperFamilySupportsVerboseJSON() {
        #expect(TranscriptionRequestFields.supportsVerboseJSON("WHISPER-large-v3"))
        #expect(TranscriptionRequestFields.supportsVerboseJSON("openai/whisper-1"))
        #expect(!TranscriptionRequestFields.supportsVerboseJSON("openai/gpt-4o-transcribe"))
        #expect(!TranscriptionRequestFields.supportsVerboseJSON("gpt-transcribe-api-ev3"))
    }

    @Test func scribeAlwaysAsksForDiarization() {
        let fields = TranscriptionRequestFields.scribe(model: "scribe_v1", language: .portuguese)
        #expect(names(fields) == ["model_id", "diarize", "language_code"])
        #expect(values(fields) == ["scribe_v1", "true", "pt"])
        #expect(TranscriptionRequestFields.scribe(model: "scribe_v1", language: .autoDetect).count == 2)
    }

    @Test func openAISpeechIsMP3UnlessTheRouteIsWAVOnly() {
        let mp3 = SpeechRequestBody.openAI(model: "tts", voice: "alloy", text: "hi", wavOnly: false)
        #expect(mp3["response_format"] as? String == "mp3")
        #expect(mp3["input"] as? String == "hi")
        #expect(mp3["voice"] as? String == "alloy")
        #expect(SpeechRequestBody.openAI(model: "tts", voice: "a", text: "t", wavOnly: true)["response_format"] as? String == "wav")
    }

    @Test func elevenLabsSendsALanguageHintOnlyToV25Models() {
        let v25 = SpeechRequestBody.elevenLabs(model: "eleven_flash_v2_5", text: "hi", languageCode: "pt")
        #expect(v25["language_code"] as? String == "pt")
        #expect(v25["model_id"] as? String == "eleven_flash_v2_5")
        #expect(SpeechRequestBody.elevenLabs(model: "eleven_multilingual_v2", text: "hi", languageCode: "pt")["language_code"] == nil)
        #expect(SpeechRequestBody.elevenLabs(model: "eleven_flash_v2_5", text: "hi", languageCode: nil)["language_code"] == nil)
    }

    @Test func geminiSpeechAsksForAudioWithThePrebuiltVoice() throws {
        let body = SpeechRequestBody.gemini(voice: "Kore", text: "hi")
        let config = try #require(body["generationConfig"] as? [String: Any])
        #expect(config["responseModalities"] as? [String] == ["AUDIO"])
        let speech = config["speechConfig"] as? [String: [String: [String: String]]]
        #expect(speech?["voiceConfig"]?["prebuiltVoiceConfig"]?["voiceName"] == "Kore")
    }
}
