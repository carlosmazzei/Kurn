//
//  ScribeLiveWire.swift
//  KurnProviders
//
//  ElevenLabs Scribe's realtime speech-to-text, as its own SDK speaks it.
//

import Foundation
import KurnCore

public struct ScribeLiveWire: LiveSpeechWire {
    let model: CloudLiveModel
    let language: MeetingLanguage

    public let path = "speech-to-text/realtime"
    public let sampleRate = 16_000

    public init(model: CloudLiveModel, language: MeetingLanguage) {
        self.model = model
        self.language = language
    }

    public var queryItems: [URLQueryItem] {
        var items = [
            URLQueryItem(name: "model_id", value: model.rawValue),
            URLQueryItem(name: "commit_strategy", value: "manual"),
            URLQueryItem(name: "audio_format", value: "pcm_\(sampleRate)")
        ]
        if let code = language.whisperCode {
            items.append(URLQueryItem(name: "language_code", value: code))
        }
        return items
    }

    public func headers(apiKey: String) -> [String: String] { ["xi-api-key": apiKey] }

    public func encode(_ message: LiveSpeechMessage) throws -> [String] {
        let chunk = Chunk(audio: message.audio.base64EncodedString(), commit: message.commit, sampleRate: sampleRate)
        return [String(bytes: try JSONEncoder().encode(chunk), encoding: .utf8) ?? ""]
    }

    public func event(from message: String) -> LiveSpeechEvent {
        guard let body = try? JSONDecoder().decode(Reply.self, from: Data(message.utf8)) else { return .other }
        switch body.messageType {
        case "session_started": return .started
        case "partial_transcript": return .partial(body.text ?? "")
        case "committed_transcript": return .committed(body.text ?? "")
        case let code where Self.permanentFailures.contains(code): return .failed(code: code, isPermanent: true)
        case let code where Self.passingFailures.contains(code): return .failed(code: code, isPermanent: false)
        default: return .other
        }
    }

    private static let permanentFailures: Set<String> = [
        "auth_error", "quota_exceeded", "unaccepted_terms", "invalid_request", "input_error"
    ]
    private static let passingFailures: Set<String> = [
        "error", "commit_throttled", "transcriber_error", "rate_limited", "queue_overflow",
        "resource_exhausted", "session_time_limit_exceeded", "chunk_size_exceeded",
        "insufficient_audio_activity"
    ]

    private struct Chunk: Encodable {
        var messageType = "input_audio_chunk"
        let audio: String
        let commit: Bool
        let sampleRate: Int

        enum CodingKeys: String, CodingKey {
            case messageType = "message_type"
            case audio = "audio_base_64"
            case commit
            case sampleRate = "sample_rate"
        }
    }

    private struct Reply: Decodable {
        let messageType: String
        let text: String?

        enum CodingKeys: String, CodingKey {
            case messageType = "message_type"
            case text
        }
    }
}
