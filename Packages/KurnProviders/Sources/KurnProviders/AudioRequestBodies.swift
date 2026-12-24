//
//  AudioRequestBodies.swift
//  KurnProviders
//
//  The bodies of the audio routes: the multipart upload of cloud
//  transcription (OpenAI-compatible Whisper and ElevenLabs Scribe) and the
//  JSON of speech synthesis (OpenAI-compatible `/audio/speech`, ElevenLabs
//  text-to-speech, Gemini's AUDIO modality). The clients in the app add the
//  endpoint, credentials, timeouts and the large-transfer policy around them.
//

import Foundation
import KurnCore

/// One file part of a `multipart/form-data` body.
public struct MultipartFile: Sendable, Equatable {
    public let field: String
    public let name: String
    public let data: Data
    public let mimeType: String

    public init(field: String, name: String, data: Data, mimeType: String) {
        self.field = field
        self.name = name
        self.data = data
        self.mimeType = mimeType
    }
}

/// A `multipart/form-data` body: the text fields in order, then one file.
public enum MultipartFormBody {
    public typealias Field = (name: String, value: String)

    /// The `Content-Type` header value for `boundary`.
    public static func contentType(boundary: String) -> String {
        "multipart/form-data; boundary=\(boundary)"
    }

    public static func encode(boundary: String, fields: [Field], file: MultipartFile) -> Data {
        var body = Data()
        for field in fields {
            body.append(Data("--\(boundary)\r\n".utf8))
            body.append(Data("Content-Disposition: form-data; name=\"\(field.name)\"\r\n\r\n".utf8))
            body.append(Data("\(field.value)\r\n".utf8))
        }
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"\(file.field)\"; filename=\"\(file.name)\"\r\n".utf8))
        body.append(Data("Content-Type: \(file.mimeType)\r\n\r\n".utf8))
        body.append(file.data)
        body.append(Data("\r\n".utf8))
        body.append(Data("--\(boundary)--\r\n".utf8))
        return body
    }
}

/// The form fields of a cloud transcription upload.
public enum TranscriptionRequestFields {
    /// `verbose_json` is a Whisper-specific response format; every other
    /// OpenAI transcription model (`gpt-4o-transcribe`, `gpt-4o-mini-transcribe`,
    /// and whatever OpenAI names the next one — `gpt-transcribe-api-ev3` was
    /// the one that surfaced this as a live API error, since it doesn't start
    /// with `gpt-4o` either) rejects it outright. Allowlisting the `whisper`
    /// family instead of denylisting `gpt-4o*` keeps a model name never seen
    /// before on the plain `json` format.
    public static func supportsVerboseJSON(_ model: String) -> Bool {
        // The name may carry a vendor prefix (OpenRouter's `openai/whisper-1`).
        (model.split(separator: "/").last ?? "").lowercased().hasPrefix("whisper")
    }

    /// An OpenAI-compatible `/audio/transcriptions` upload. Word timestamps are
    /// asked for only when the model returns `verbose_json`; `segment` is named
    /// explicitly, since naming any granularity replaces the default rather than
    /// adding to it, and the segment objects carry the quality signals.
    public static func whisper(model: String, language: MeetingLanguage, wordTimestamps: Bool) -> [MultipartFormBody.Field] {
        let verbose = supportsVerboseJSON(model)
        var fields: [MultipartFormBody.Field] = [
            ("model", model),
            ("response_format", verbose ? "verbose_json" : "json")
        ]
        if let code = language.whisperCode {
            fields.append(("language", code))
        }
        if wordTimestamps && verbose {
            // A repeated field name is how a multipart array is expressed.
            fields.append(("timestamp_granularities[]", "segment"))
            fields.append(("timestamp_granularities[]", "word"))
        }
        return fields
    }

    /// An ElevenLabs Scribe `/speech-to-text` upload. Diarization is always
    /// requested: it costs nothing extra, and whether the app uses it is decided
    /// by the diarization engine, not here.
    public static func scribe(model: String, language: MeetingLanguage) -> [MultipartFormBody.Field] {
        var fields: [MultipartFormBody.Field] = [
            ("model_id", model),
            ("diarize", "true")
        ]
        if let code = language.whisperCode {
            fields.append(("language_code", code))
        }
        return fields
    }
}

/// The JSON bodies of speech synthesis.
public enum SpeechRequestBody {
    /// OpenAI-compatible `/audio/speech`. `wavOnly` is Groq's route, which only
    /// emits WAV; everyone else gets MP3, a tenth of the size for the same speech.
    public static func openAI(model: String, voice: String, text: String, wavOnly: Bool) -> [String: Any] {
        [
            "model": model,
            "voice": voice,
            "input": text,
            "response_format": wavOnly ? "wav" : "mp3"
        ]
    }

    /// ElevenLabs `/text-to-speech/{voice_id}`. Only the v2.5 models accept a
    /// language hint; the others reject a request that carries one.
    public static func elevenLabs(model: String, text: String, languageCode: String?) -> [String: Any] {
        var body: [String: Any] = ["text": text, "model_id": model]
        if let languageCode, model.contains("v2_5") {
            body["language_code"] = languageCode
        }
        return body
    }

    /// Gemini `generateContent` with an AUDIO response modality and a prebuilt voice.
    public static func gemini(voice: String, text: String) -> [String: Any] {
        [
            "contents": [["role": "user", "parts": [["text": text]]]],
            "generationConfig": [
                "responseModalities": ["AUDIO"],
                "speechConfig": [
                    "voiceConfig": ["prebuiltVoiceConfig": ["voiceName": voice]]
                ]
            ]
        ]
    }
}
