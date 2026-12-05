//
//  WholeClipVADTests.swift
//  KurnTests
//
//  `WholeClipVAD.detectSpeech` reports the whole clip as one region, whatever the
//  clip contains.
//

import AVFoundation
import Foundation
import KurnCore
import Testing
@testable import Kurn

struct WholeClipVADTests {
    private static let sampleRate = 16_000.0

    /// One second per entry: `nil` is silence, otherwise the right channel's
    /// sign relative to the left (+1 in phase, -1 in phase opposition).
    private func stereoFile(_ seconds: [Float?]) throws -> URL {
        try stereoFile(seconds.map { (peak: $0 == nil ? 0 : 0.5, rightSign: $0 ?? 0) })
    }

    /// One second per entry: a 440 Hz tone of `peak` amplitude on the left
    /// channel, and the same tone times `rightSign` on the right.
    private func stereoFile(_ seconds: [(peak: Float, rightSign: Float)]) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("whole-clip-vad-\(UUID().uuidString).wav")
        let format = try #require(AVAudioFormat(
            commonFormat: .pcmFormatFloat32, sampleRate: Self.sampleRate, channels: 2, interleaved: false
        ))
        let perSecond = Int(Self.sampleRate)
        let buffer = try #require(AVAudioPCMBuffer(
            pcmFormat: format, frameCapacity: AVAudioFrameCount(perSecond * seconds.count)
        ))
        buffer.frameLength = buffer.frameCapacity
        let channels = try #require(buffer.floatChannelData)
        for (second, tone) in seconds.enumerated() {
            for offset in 0..<perSecond {
                let index = second * perSecond + offset
                let phase: Float = 2 * .pi * 440 * Float(index) / Float(Self.sampleRate)
                let sample: Float = tone.peak * sin(phase)
                channels[0][index] = sample
                channels[1][index] = sample * tone.rightSign
            }
        }
        // The pool releases the writer, which is what finalizes the WAV header.
        try autoreleasepool {
            let file = try AVAudioFile(
                forWriting: url, settings: format.settings, commonFormat: .pcmFormatFloat32, interleaved: false
            )
            try file.write(from: buffer)
        }
        return url
    }

    @Test func aClipWithASilentSecondIsOneWholeClipRegion() async throws {
        let url = try stereoFile([1, nil, 1])
        defer { try? FileManager.default.removeItem(at: url) }

        let regions = await WholeClipVAD().detectSpeech(url: url)

        #expect(regions.count == 1)
        #expect(regions.first?.start == 0)
        #expect(abs((regions.first?.end ?? -1) - 3) < 0.01)
    }

    @Test func anUnreadableFileIsOneEmptyRegion() async {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("whole-clip-vad-missing-\(UUID().uuidString).wav")

        let regions = await WholeClipVAD().detectSpeech(url: url)

        #expect(regions == [SpeechRegion(start: 0, end: 0)])
    }
}
