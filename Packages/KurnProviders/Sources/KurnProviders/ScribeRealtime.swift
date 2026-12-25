//
//  ScribeRealtime.swift
//  KurnProviders
//
//  ElevenLabs' realtime speech-to-text over a WebSocket: the connection's query,
//  the messages, and the session's state. The session holds the audio the server
//  has not confirmed, so a dropped connection is continued on a new one without
//  losing or repeating speech. The socket itself is the app's.
//

import Foundation
import KurnCore

public enum ScribeRealtime {
    public static let path = "speech-to-text/realtime"
    public static let sampleRate = 16_000
    public static let bytesPerSecond = sampleRate * 2

    /// The client decides when to commit (`manual`), so it always knows which
    /// audio a committed text covers.
    public static func queryItems(model: CloudLiveModel, language: MeetingLanguage) -> [URLQueryItem] {
        var items = [
            URLQueryItem(name: "model_id", value: model.rawValue),
            URLQueryItem(name: "commit_strategy", value: "manual"),
            URLQueryItem(name: "audio_format", value: "pcm_16000")
        ]
        if let code = language.whisperCode {
            items.append(URLQueryItem(name: "language_code", value: code))
        }
        return items
    }

    /// 16 kHz mono signed 16-bit audio, and whether the text up to its end is
    /// to be settled.
    public struct Message: Equatable, Sendable {
        public let audio: Data
        public let commit: Bool

        public var duration: TimeInterval { Double(audio.count) / Double(ScribeRealtime.bytesPerSecond) }

        public func encoded() throws -> String {
            let body = Body(audio: audio.base64EncodedString(), commit: commit)
            return String(bytes: try JSONEncoder().encode(body), encoding: .utf8) ?? ""
        }

        private struct Body: Encodable {
            var messageType = "input_audio_chunk"
            let audio: String
            let commit: Bool
            var sampleRate = ScribeRealtime.sampleRate

            enum CodingKeys: String, CodingKey {
                case messageType = "message_type"
                case audio = "audio_base_64"
                case commit
                case sampleRate = "sample_rate"
            }
        }
    }

    public enum Event: Equatable, Sendable {
        case started
        /// The text so far of the audio since the last commit.
        case partial(String)
        case committed(String)
        /// The server is ending the session. `code` is one of its fixed names.
        case failed(code: String, isPermanent: Bool)
        case other

        private struct Body: Decodable {
            let messageType: String
            let text: String?

            enum CodingKeys: String, CodingKey {
                case messageType = "message_type"
                case text
            }
        }

        /// Failures a new connection would meet again.
        private static let permanentFailures: Set<String> = [
            "auth_error", "quota_exceeded", "unaccepted_terms", "invalid_request", "input_error"
        ]
        private static let passingFailures: Set<String> = [
            "error", "commit_throttled", "transcriber_error", "rate_limited", "queue_overflow",
            "resource_exhausted", "session_time_limit_exceeded", "chunk_size_exceeded",
            "insufficient_audio_activity"
        ]

        public init(_ message: String) {
            guard let body = try? JSONDecoder().decode(Body.self, from: Data(message.utf8)) else {
                self = .other
                return
            }
            switch body.messageType {
            case "session_started": self = .started
            case "partial_transcript": self = .partial(body.text ?? "")
            case "committed_transcript": self = .committed(body.text ?? "")
            case let code where Self.permanentFailures.contains(code): self = .failed(code: code, isPermanent: true)
            case let code where Self.passingFailures.contains(code): self = .failed(code: code, isPermanent: false)
            default: self = .other
            }
        }
    }
}

/// One recording's realtime transcription across however many connections it takes.
public struct ScribeRealtimeSession: Sendable {
    /// Commits fall in a pause once this much audio is uncommitted, and wherever
    /// the audio stands at `maximumSegment`: the server commits by itself at a
    /// minute, which would leave it unclear what audio its text covers.
    static let preferredSegment: TimeInterval = 15
    static let maximumSegment: TimeInterval = 45
    /// Loudness, relative to the segment so far, that counts as a pause.
    static let pauseLevel = 0.35
    /// Silence added before the last commit: the server refuses to commit less
    /// than 0.3 s of audio.
    static let closingSilence: TimeInterval = 0.5
    static let replayChunk: TimeInterval = 0.5

    private struct Segment {
        var audio = Data()
        var energy = 0.0
        var isCommitted = false
    }

    /// Audio not yet confirmed. The last segment is open.
    private var segments = [Segment()]
    private var committed = ""
    private var partial = ""
    /// After a reconnection the server hears the held audio again; until its text
    /// is as long as what was already shown, it is not news.
    private var shownLength = 0

    public init() {}

    /// Everything transcribed so far.
    public var text: String { Self.joining(committed, partial) }

    /// Whether every commit was answered.
    public var isSettled: Bool { !segments.contains(where: \.isCommitted) }

    /// Unconfirmed audio, all of which a new connection has to hear again.
    public var heldDuration: TimeInterval {
        Double(segments.reduce(0) { $0 + $1.audio.count }) / Double(ScribeRealtime.bytesPerSecond)
    }

    /// Adds audio and returns the message that sends it.
    public mutating func append(_ audio: Data) -> ScribeRealtime.Message {
        let last = segments.count - 1
        let energy = Self.energy(of: audio)
        let previous = segments[last]
        segments[last].audio.append(audio)
        segments[last].energy += energy
        let duration = Double(segments[last].audio.count) / Double(ScribeRealtime.bytesPerSecond)
        let isPause = Self.level(energy, audio.count) <= Self.pauseLevel * Self.level(previous.energy, previous.audio.count)
        let commits = duration >= Self.maximumSegment || (duration >= Self.preferredSegment && isPause)
        if commits { closeSegment() }
        return ScribeRealtime.Message(audio: audio, commit: commits)
    }

    /// Commits what is left at the end of the recording, or nil when nothing is.
    public mutating func close() -> ScribeRealtime.Message? {
        guard !segments[segments.count - 1].audio.isEmpty else { return nil }
        let silence = Data(count: Int(Self.closingSilence * Double(ScribeRealtime.sampleRate)) * 2)
        segments[segments.count - 1].audio.append(silence)
        closeSegment()
        return ScribeRealtime.Message(audio: silence, commit: true)
    }

    /// Starts over on a new connection: the messages that send the unconfirmed
    /// audio again, with its commits.
    public mutating func replay() -> [ScribeRealtime.Message] {
        shownLength = max(shownLength, text.count)
        partial = ""
        let size = Int(Self.replayChunk * Double(ScribeRealtime.bytesPerSecond))
        return segments.flatMap { segment -> [ScribeRealtime.Message] in
            let bytes = [UInt8](segment.audio)
            return stride(from: 0, to: bytes.count, by: size).map { start in
                let end = min(start + size, bytes.count)
                return ScribeRealtime.Message(
                    audio: Data(bytes[start..<end]), commit: segment.isCommitted && end == bytes.count
                )
            }
        }
    }

    /// Applies a server event and returns the whole text when there is more of it to show.
    public mutating func receive(_ event: ScribeRealtime.Event) -> String? {
        switch event {
        case .partial(let text):
            partial = text
        case .committed(let text):
            committed = Self.joining(committed, text)
            partial = ""
            if segments[0].isCommitted {
                segments.removeFirst()
            } else {
                // The server committed on its own: what it heard is settled.
                segments[0] = Segment()
            }
        case .started, .failed, .other:
            return nil
        }
        guard text.count >= shownLength else { return nil }
        shownLength = 0
        return text
    }

    private mutating func closeSegment() {
        segments[segments.count - 1].isCommitted = true
        segments.append(Segment())
    }

    private static func joining(_ first: String, _ second: String) -> String {
        let next = second.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let last = first.last, let start = next.first else { return first.isEmpty ? next : first }
        // Chinese and Japanese are not spaced.
        return isIdeographic(last) || isIdeographic(start) ? first + next : first + " " + next
    }

    private static func isIdeographic(_ character: Character) -> Bool {
        character.unicodeScalars.contains { (0x3000...0x9FFF).contains($0.value) || (0xFF00...0xFFEF).contains($0.value) }
    }

    private static func energy(of audio: Data) -> Double {
        audio.withUnsafeBytes { bytes in
            stride(from: 0, to: bytes.count - 1, by: 2).reduce(0.0) { sum, offset in
                let sample = Double(Int16(littleEndian: bytes.loadUnaligned(fromByteOffset: offset, as: Int16.self)))
                return sum + sample * sample
            }
        }
    }

    private static func level(_ energy: Double, _ byteCount: Int) -> Double {
        byteCount > 0 ? (energy / Double(byteCount / 2)).squareRoot() : 0
    }
}
