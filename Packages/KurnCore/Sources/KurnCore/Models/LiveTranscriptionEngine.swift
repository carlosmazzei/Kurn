//
//  LiveTranscriptionEngine.swift
//  KurnCore
//
//  What transcribes while recording: a model on the device, or a cloud
//  provider's streaming model, which receives the audio as it is spoken.
//

import Foundation

/// A provider's streaming speech model. Raw values are the provider's own model
/// names and are persisted.
public enum CloudLiveModel: String, Codable, Sendable, CaseIterable, Identifiable {
    case scribeV2Realtime = "scribe_v2_realtime"
    case scribeV3Live = "scribe_v3_live"
    case gptLiveTranscribe = "gpt-live-transcribe"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .scribeV2Realtime: return "ElevenLabs Scribe v2 Realtime"
        case .scribeV3Live: return "ElevenLabs Scribe v3 Live"
        case .gptLiveTranscribe: return "OpenAI GPT Live Transcribe"
        }
    }
}

public enum LiveTranscriptionEngine: Hashable, Sendable {
    case onDevice(FluidAudioLiveModel)
    case cloud(CloudLiveModel)

    /// Recorded in the transcript's pipeline report.
    public var id: String {
        switch self {
        case .onDevice(let model): return model.rawValue
        case .cloud(let model): return model.rawValue
        }
    }

    public var isCloud: Bool {
        if case .cloud = self { return true }
        return false
    }
}
