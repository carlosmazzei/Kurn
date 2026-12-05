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
        try stereoFile(seconds.map { (peak: $0 == nil ? 0 : 0.5, rightSign: $0 ?? 0) })
    }

    /// One second per entry: a 440 Hz tone of `peak` amplitude on the left
    /// channel, and the same tone times `rightSign` on the right.
    private func stereoFile(_ seconds: [(peak: Float, rightSign: Float)]) throws -> URL {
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

    @Test func quietInPhaseStereoStaysBelowTheSilenceFloor() async throws {
        // A 0.01 peak is about -43 dBFS, under the -40 dBFS floor. Summing the
        // channels without averaging, or the squares without dividing by the
        // sample count, would lift it over the floor and join the two regions.
        let url = try stereoFile([(peak: 0.5, rightSign: 1), (peak: 0.01, rightSign: 1), (peak: 0.5, rightSign: 1)])
        defer { try? FileManager.default.removeItem(at: url) }

        let regions = await EnergyVAD().detectSpeech(url: url)

        #expect(regions.count == 2)
        #expect(abs((regions.first?.end ?? -1) - 1) < 0.11)
        #expect(abs((regions.last?.start ?? -1) - 2) < 0.11)
    }

    @Test func speechInTheLastPartialReadIsKept() async throws {
        // Seven seconds span two reads (5 s, then a 2 s partial one); the tone
        // after the gap sits entirely in the second.
        let url = try stereoFile([1, 1, 1, 1, nil, 1, 1])
        defer { try? FileManager.default.removeItem(at: url) }

        let regions = await EnergyVAD().detectSpeech(url: url)

        #expect(regions.count == 2)
        #expect(abs((regions.first?.end ?? -1) - 4) < 0.11)
        #expect(abs((regions.last?.start ?? -1) - 5) < 0.11)
        #expect(abs((regions.last?.end ?? -1) - 7) < 0.11)
    }

    @Test func aQuietRecordingStillSplitsIntoItsSpeechRegions() async throws {
        // A 0.005 peak is about -49 dBFS: under a fixed -40 dBFS floor the whole
        // clip would read as silence.
        let url = try stereoFile([(peak: 0.005, rightSign: 1), (peak: 0, rightSign: 0), (peak: 0.005, rightSign: 1)])
        defer { try? FileManager.default.removeItem(at: url) }

        let regions = await EnergyVAD().detectSpeech(url: url)

        #expect(regions.count == 2)
        #expect(abs((regions.first?.end ?? -1) - 1) < 0.11)
        #expect(abs((regions.last?.start ?? -1) - 2) < 0.11)
    }
}
