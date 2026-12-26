//
//  OpenAILiveWire.swift
//  KurnProviders
//
//  OpenAI's Realtime API in a transcription session, as its own SDK describes it.
//  Each commit becomes an item with an ID, and items may be answered out of order.
//

import Foundation
import KurnCore

public struct OpenAILiveWire: LiveSpeechWire {
    let model: CloudLiveModel
    let language: MeetingLanguage

    public let path = "realtime"
    public let queryItems = [URLQueryItem(name: "intent", value: "transcription")]
    /// The only rate the API takes.
    public let sampleRate = 24_000

    public init(model: CloudLiveModel, language: MeetingLanguage) {
        self.model = model
        self.language = language
    }

    public func headers(apiKey: String) -> [String: String] { ["Authorization": "Bearer \(apiKey)"] }

    public func opening() throws -> [String] {
        let transcription = Update.Transcription(model: model.rawValue, languages: language.whisperCode.map { [$0] })
        let input = Update.Input(format: .init(type: "audio/pcm", rate: sampleRate), transcription: transcription)
        return [try Self.text(Update(session: .init(audio: .init(input: input))))]
    }

    public func encode(_ message: LiveSpeechMessage) throws -> [String] {
        var messages: [String] = []
        if !message.audio.isEmpty {
            messages.append(try Self.text(Append(audio: message.audio.base64EncodedString())))
        }
        if message.commit { messages.append(#"{"type":"input_audio_buffer.commit"}"#) }
        return messages
    }

    public func event(from message: String) -> LiveSpeechEvent {
        guard let body = try? JSONDecoder().decode(Reply.self, from: Data(message.utf8)) else { return .other }
        let item = body.itemID ?? ""
        switch body.type {
        case "session.created": return .started
        case "input_audio_buffer.committed": return .opened(item: item)
        case "conversation.item.input_audio_transcription.delta": return .addition(body.delta ?? "", item: item)
        case "conversation.item.input_audio_transcription.completed": return .committed(body.transcript ?? "", item: item)
        case "conversation.item.input_audio_transcription.failed", "error":
            let code = Self.fixedName(body.error?.code) ?? Self.fixedName(body.error?.type) ?? "error"
            return .failed(code: code, isPermanent: Self.permanentFailures.contains(code))
        default: return .other
        }
    }

    /// Anything else, a session that reached its time limit included, may work on a
    /// new connection.
    private static let permanentFailures: Set<String> = [
        "invalid_api_key", "insufficient_quota", "model_not_found", "unsupported_country_region_territory",
        "invalid_value", "invalid_type", "unknown_parameter", "missing_required_parameter"
    ]

    /// Codes are logged, so text that is not shaped like one never passes for one.
    private static func fixedName(_ code: String?) -> String? {
        guard let code, !code.isEmpty, code.count <= 64,
              code.allSatisfy({ $0.isASCII && ($0.isLowercase || $0.isNumber || $0 == "_") }) else { return nil }
        return code
    }

    private static func text(_ body: some Encodable) throws -> String {
        String(bytes: try JSONEncoder().encode(body), encoding: .utf8) ?? ""
    }

    private struct Append: Encodable {
        var type = "input_audio_buffer.append"
        let audio: String
    }

    private struct Update: Encodable {
        struct Session: Encodable {
            var type = "transcription"
            let audio: Audio
        }
        struct Audio: Encodable { let input: Input }
        struct Format: Encodable {
            let type: String
            let rate: Int
        }
        struct Transcription: Encodable {
            let model: String
            let languages: [String]?
        }
        struct Input: Encodable {
            let format: Format
            let transcription: Transcription

            enum CodingKeys: String, CodingKey {
                case format, transcription
                case turnDetection = "turn_detection"
            }

            func encode(to encoder: any Encoder) throws {
                var container = encoder.container(keyedBy: CodingKeys.self)
                try container.encode(format, forKey: .format)
                try container.encode(transcription, forKey: .transcription)
                // Explicit, since leaving it out keeps the server's own commits.
                try container.encodeNil(forKey: .turnDetection)
            }
        }

        var type = "session.update"
        let session: Session
    }

    private struct Reply: Decodable {
        struct Failure: Decodable {
            let type: String?
            let code: String?
        }

        let type: String
        let itemID: String?
        let delta: String?
        let transcript: String?
        let error: Failure?

        enum CodingKeys: String, CodingKey {
            case type, delta, transcript, error
            case itemID = "item_id"
        }
    }
}
