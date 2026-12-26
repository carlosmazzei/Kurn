//
//  LiveTranscriber.swift
//  Kurn
//
//  What `LiveTranscriptionService` asks of whatever turns a recording into text
//  while it is made, on the device or in the cloud. The service owns the queue, the
//  session and what is shown and kept; a transcriber owns its model or connection.
//

import AVFoundation
import KurnCore
import KurnProviders

protocol LiveTranscriber: Actor {
    /// `handler` receives the whole text so far each time it changes.
    func onText(_ handler: @escaping @Sendable (String) -> Void) async
    /// Takes the next audio, in order. Throwing `LiveTranscriptionStopped` ends the
    /// live text; any other error loses only this buffer.
    func transcribe(_ buffer: sending AVAudioPCMBuffer) async throws
    /// Transcribes what is left, releases everything and returns the whole text.
    func finish() async throws -> String
    /// Releases everything; the text is not wanted.
    func discard() async
}

/// A transcriber that cannot go on. `code` is a fixed name, safe to log.
struct LiveTranscriptionStopped: Error {
    let code: String
}

/// Where a recording's live text comes from.
enum LiveTranscriptionSource: Sendable {
    case onDevice(FluidAudioLiveModel)
    case cloud(CloudLiveTranscription)

    var engine: LiveTranscriptionEngine {
        switch self {
        case .onDevice(let model): return .onDevice(model)
        case .cloud(let cloud): return .cloud(cloud.model)
        }
    }

    /// A transcriber ready for audio: its model loaded, or its connection open.
    func makeTranscriber(language: MeetingLanguage) async throws -> any LiveTranscriber {
        switch self {
        case .onDevice(let model):
            #if canImport(FluidAudio)
            return try await FluidAudioLiveTranscriber.load(model, language: language)
            #else
            throw AppError.modelDownloadRequired(model.displayName)
            #endif
        case .cloud(let cloud):
            let request = try cloud.request(language: language)
            let transcriber = CloudLiveTranscriber(wire: cloud.model.wire(language: language)) {
                URLSessionLiveSocket(request: request)
            }
            try await transcriber.connect()
            return transcriber
        }
    }
}
