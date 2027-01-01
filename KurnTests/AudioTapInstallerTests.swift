//
//  AudioTapInstallerTests.swift
//  KurnTests
//
//  The one place the recorder's tap meets the real AVFAudio: a tap the system
//  refuses must come back as an error. Without the wrapper the refusal is an
//  NSException, which ends the whole test process. The engine renders offline,
//  so no microphone or audio session is involved.
//

import AVFoundation
import Testing
@testable import Kurn

@Suite("Audio tap installer")
struct AudioTapInstallerTests {
    private func offlineMixer() throws -> (AVAudioEngine, AVAudioMixerNode, AVAudioFormat) {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1))
        let engine = AVAudioEngine()
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 4096)
        return (engine, engine.mainMixerNode, format)
    }

    @Test func aTapIsInstalled() throws {
        let (engine, mixer, format) = try offlineMixer()
        defer { withExtendedLifetime(engine) {} }

        try KurnAudioTapInstaller.installTap(on: mixer, bufferSize: 4096, format: format) { _, _ in }

        mixer.removeTap(onBus: 0)
    }

    @Test func aRefusedTapThrowsInsteadOfAborting() throws {
        let (engine, mixer, format) = try offlineMixer()
        defer { withExtendedLifetime(engine) {} }
        try KurnAudioTapInstaller.installTap(on: mixer, bufferSize: 4096, format: format) { _, _ in }
        defer { mixer.removeTap(onBus: 0) }

        // A bus takes one tap only.
        #expect(throws: (any Error).self) {
            try KurnAudioTapInstaller.installTap(on: mixer, bufferSize: 4096, format: format) { _, _ in }
        }
    }
}
