//
//  EnergyVADTests.swift
//  KurnTests
//
//  Drives `EnergyVAD.detectSpeech` over synthetic stereo PCM so the channel
//  mixdown and the frame-energy measurement are exercised, not only the
//  frame-range state machine.
//

import AVFoundation
import Foundation
import KurnCore
import Testing
@testable import Kurn

struct EnergyVADTests {
    private static let sampleRate = 16_000.0

    /// One second per entry: `nil` is silence, otherwise the right channel's
    /// sign relative to the left (+1 in phase, -1 in phase opposition).
    private func stereoFile(_ seconds: [Float?]) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("energy-vad-\(UUID().uuidString).wav")
        let format = try #require(AVAudioFormat(
            commonFormat: .pcmFormatFloat32, sampleRate: Self.sampleRate, channels: 2, interleaved: false
        ))
        let perSecond = Int(Self.sampleRate)
        let buffer = try #require(AVAudioPCMBuffer(
            pcmFormat: format, frameCapacity: AVAudioFrameCount(perSecond * seconds.count)
        ))
        buffer.frameLength = buffer.frameCapacity
        let channels = try #require(buffer.floatChannelData)
        for (second, sign) in seconds.enumerated() {
            for offset in 0..<perSecond {
                let index = second * perSecond + offset
                let phase: Float = 2 * .pi * 440 * Float(index) / Float(Self.sampleRate)
                let sample: Float = sign == nil ? 0 : 0.5 * sin(phase)
                channels[0][index] = sample
                channels[1][index] = sample * (sign ?? 0)
            }
        }
        let file = try AVAudioFile(
            forWriting: url, settings: format.settings, commonFormat: .pcmFormatFloat32, interleaved: false
        )
        try file.write(from: buffer)
        return url
    }

    @Test func inPhaseStereoIsSpeechAndSilenceSplitsIt() async throws {
        let url = try stereoFile([1, nil, 1])
        defer { try? FileManager.default.removeItem(at: url) }

        let regions = await EnergyVAD().detectSpeech(url: url)

        #expect(regions.count == 2)
        #expect(abs((regions.first?.start ?? -1) - 0) < 0.11)
        #expect(abs((regions.first?.end ?? -1) - 1) < 0.11)
        #expect(abs((regions.last?.start ?? -1) - 2) < 0.11)
        #expect(abs((regions.last?.end ?? -1) - 3) < 0.11)
    }

    @Test func channelsInPhaseOppositionCancelInTheMixdown() async throws {
        let url = try stereoFile([1, -1, 1])
        defer { try? FileManager.default.removeItem(at: url) }

        let regions = await EnergyVAD().detectSpeech(url: url)

        // The middle second averages to silence, so it splits the clip exactly
        // as real silence does.
        #expect(regions.count == 2)
        #expect(abs((regions.first?.end ?? -1) - 1) < 0.11)
        #expect(abs((regions.last?.start ?? -1) - 2) < 0.11)
    }
}
