//
//  CompatibleVendor.swift
//  Kurn
//
//  What a known service behind the OpenAI-compatible shape does differently:
//  default models and voices, listing quirks and optional request features.
//  Resolved from the endpoint's host, so a custom provider pointed at one of
//  these services behaves like the built-in. Everything else is `.generic`,
//  which gets the OpenAI defaults and none of the optional features.
//

import Foundation
import KurnCore

enum CompatibleVendor: Sendable, Equatable {
    case openAI, groq, openRouter, generic

    init(baseURLString: String) {
        switch URLComponents(string: baseURLString)?.host?.lowercased() {
        case "api.openai.com": self = .openAI
        case "api.groq.com": self = .groq
        case "openrouter.ai": self = .openRouter
        default: self = .generic
        }
    }

    // MARK: - Speech to text

    var defaultTranscriptionModel: String {
        switch self {
        case .groq: "whisper-large-v3"
        case .openRouter: "openai/whisper-1"
        case .openAI, .generic: "whisper-1"
        }
    }

    /// Streamed while recording. A service that copies the shape rarely copies this.
    var liveTranscriptionModels: [CloudLiveModel] { self == .openAI ? [.gptLiveTranscribe] : [] }

    // MARK: - Read aloud (`/audio/speech`)

    /// The first one is the default.
    var speechModels: [String] {
        switch self {
        case .groq: ["canopylabs/orpheus-v1-english", "canopylabs/orpheus-arabic-saudi"]
        // ElevenLabs' models, which OpenRouter serves through the OpenAI route.
        case .openRouter: ["elevenlabs/eleven-multilingual-v2", "elevenlabs/eleven-flash-v2.5", "elevenlabs/eleven-v3"]
        case .openAI, .generic: ["gpt-4o-mini-tts", "tts-1", "tts-1-hd"]
        }
    }

    /// The first one is the default.
    var speechVoices: [String] {
        switch self {
        case .groq: ["troy", "austin", "daniel", "autumn", "diana", "hannah"]
        case .openRouter: ["george", "sarah", "adam", "alice", "brian", "matilda"]
        case .openAI, .generic:
            ["alloy", "ash", "ballad", "coral", "echo", "fable", "nova", "onyx", "sage", "shimmer", "verse"]
        }
    }

    /// Groq's Orpheus caps a request at 200 characters; OpenAI caps at 4096.
    var maxSpeechCharacters: Int { self == .groq ? 200 : 4_000 }

    var speechIsWAVOnly: Bool { self == .groq }

    // MARK: - Text generation and model listing

    /// Documents `response_format` `json_object`.
    var supportsJSONMode: Bool { self == .openAI || self == .groq }

    /// Extra query for `/models`: OpenRouter pages at 500 by default, close to
    /// the size of its catalog.
    var modelListQuery: [URLQueryItem] {
        self == .openRouter ? [URLQueryItem(name: "limit", value: "1000")] : []
    }

    /// Whether a listed model can be asked directly. OpenRouter lists `:batch`
    /// variants that only its batch route serves.
    func isRequestable(model: String) -> Bool {
        !(self == .openRouter && model.hasSuffix(":batch"))
    }
}

extension AIProvider {
    var compatibleVendor: CompatibleVendor { CompatibleVendor(baseURLString: baseURLString) }
}
