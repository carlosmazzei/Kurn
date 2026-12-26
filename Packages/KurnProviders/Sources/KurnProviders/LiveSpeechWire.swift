//
//  LiveSpeechWire.swift
//  KurnProviders
//
//  What differs between the providers that transcribe audio as it is spoken: the
//  address, the messages and the events. Everything else — when to commit, what to
//  hold, how to continue after a drop — is `LiveSpeechSession`'s and the app's
//  `CloudLiveTranscriber`'s, for all of them.
//
//  A new provider is a type conforming to `LiveSpeechWire`, its models in
//  `CloudLiveModel` and `wire(language:)`, and `AIProvider.liveTranscriptionModels`.
//

import Foundation
import KurnCore

public protocol LiveSpeechWire: Sendable {
    /// Under the provider's base URL, opened as a WebSocket.
    var path: String { get }
    var queryItems: [URLQueryItem] { get }
    /// Of the mono signed 16-bit little-endian audio the provider is sent.
    var sampleRate: Int { get }
    var limits: LiveSpeechLimits { get }

    func headers(apiKey: String) -> [String: String]
    /// Messages that configure the session, sent once the server greeted.
    func opening() throws -> [String]
    func encode(_ message: LiveSpeechMessage) throws -> [String]
    func event(from message: String) -> LiveSpeechEvent
}

extension LiveSpeechWire {
    public var queryItems: [URLQueryItem] { [] }
    public var limits: LiveSpeechLimits { LiveSpeechLimits() }
    public func opening() throws -> [String] { [] }

    /// What an hour of speech sends, base64 included.
    public var approximateBytesPerHour: Int { sampleRate * 2 * 4 / 3 * 3_600 }
}

/// Audio to send, and whether the text up to its end is to be settled.
public struct LiveSpeechMessage: Equatable, Sendable {
    public let audio: Data
    public let duration: TimeInterval
    public let commit: Bool
}

/// `item` names the commit a text belongs to, for providers that may answer commits
/// out of order; the others leave it out.
public enum LiveSpeechEvent: Equatable, Sendable {
    /// The server greeted: audio may follow.
    case started
    /// An item exists, before any text: items are ordered as they first appear.
    case opened(item: String)
    /// The whole text so far of audio not settled yet.
    case partial(String, item: String = "")
    /// More of that text, for providers that send only what is new.
    case addition(String, item: String = "")
    /// The settled text of a commit: the item's, or the oldest unanswered one's.
    case committed(String, item: String = "")
    /// The server is ending the session. `code` is one of the provider's fixed
    /// names, never its message; `isPermanent` when a new connection would fail too.
    case failed(code: String, isPermanent: Bool)
    case other
}

/// When a session commits. The client always does, so it knows which audio a
/// settled text covers.
public struct LiveSpeechLimits: Equatable, Sendable {
    /// Uncommitted audio after which the next pause commits.
    public var preferredSegment: TimeInterval = 15
    /// Uncommitted audio that commits wherever it stands. Below any limit at which
    /// the server would commit by itself.
    public var maximumSegment: TimeInterval = 45
    /// Silence added before the last commit, above the least audio the server commits.
    public var closingSilence: TimeInterval = 0.5

    public init() {}
}

extension CloudLiveModel {
    /// The one place that pairs a model with the way its provider is spoken to.
    public func wire(language: MeetingLanguage) -> any LiveSpeechWire {
        switch self {
        case .scribeV2Realtime, .scribeV3Live: return ScribeLiveWire(model: self, language: language)
        case .gptLiveTranscribe: return OpenAILiveWire(model: self, language: language)
        }
    }
}
