//
//  GeminiSpeechAudio.swift
//  KurnProviders
//
//  The audio in a Gemini `generateContent` reply with an AUDIO modality:
//  base64 PCM in the first inline-data part, wrapped in a WAVE header so a
//  player can open it. Pure and network-free; `GeminiSpeechProvider.audio(from:)`
//  in the app maps its outcomes to `AppError`.
//

import Foundation
import KurnCore

public enum GeminiSpeechAudio {
    /// What Gemini's TTS models emit when the MIME type names no rate.
    public static let defaultSampleRate = 24_000

    /// The reply's audio as a WAVE file, or `nil` when it carries none (a text
    /// part only, or empty data). Throws the decoder's error when the body is
    /// not a `generateContent` reply.
    public static func wave(from data: Data) throws -> Data? {
        let response = try JSONDecoder().decode(GeminiSpeechResponse.self, from: data)
        let parts = response.candidates?.first?.content?.parts ?? []
        guard let inline = parts.lazy.compactMap(\.inlineData).first,
              let pcm = Data(base64Encoded: inline.data),
              !pcm.isEmpty else { return nil }
        let rate = PCMWaveFile.sampleRate(fromMimeType: inline.mimeType ?? "") ?? defaultSampleRate
        return PCMWaveFile.wrap(pcm: pcm, sampleRate: rate)
    }
}

private struct GeminiSpeechResponse: Decodable {
    struct Candidate: Decodable { let content: Content? }
    struct Content: Decodable { let parts: [Part]? }
    struct Part: Decodable { let inlineData: InlineData? }
    struct InlineData: Decodable {
        let mimeType: String?
        let data: String
    }

    let candidates: [Candidate]?
}
