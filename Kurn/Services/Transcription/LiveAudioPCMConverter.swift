//
//  LiveAudioPCMConverter.swift
//  Kurn
//
//  Turns the recorder's buffers into the mono 16-bit samples a cloud live
//  transcription is sent, at the rate its provider takes. One instance per recording: the resampler carries
//  state from one buffer to the next.
//

import AVFoundation
import KurnCore

final class LiveAudioPCMConverter {
    private var converter: AVAudioConverter?
    private let output: AVAudioFormat?

    init(sampleRate: Int) {
        output = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: Double(sampleRate), channels: 1, interleaved: true)
    }

    func samples(from buffer: AVAudioPCMBuffer) throws -> Data {
        guard let output else { throw Self.failure }
        if converter?.inputFormat != buffer.format {
            converter = AVAudioConverter(from: buffer.format, to: output)
        }
        let ratio = output.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 64
        guard let converter, let converted = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: capacity) else {
            throw Self.failure
        }
        let input = Input(buffer)
        var error: NSError?
        let status = converter.convert(to: converted, error: &error) { _, outStatus in
            guard let next = input.take() else {
                outStatus.pointee = .noDataNow
                return nil
            }
            outStatus.pointee = .haveData
            return next
        }
        guard status != .error, let samples = converted.int16ChannelData else { throw Self.failure }
        return Data(bytes: samples[0], count: Int(converted.frameLength) * MemoryLayout<Int16>.size)
    }

    private static var failure: AppError { .audioError("live audio conversion failed") }

    /// `AVAudioConverter` calls its `@Sendable` input block synchronously, on this
    /// thread, before `convert` returns (see `RecordingSink`).
    private final class Input: @unchecked Sendable {
        private var buffer: AVAudioPCMBuffer?

        init(_ buffer: AVAudioPCMBuffer) { self.buffer = buffer }

        func take() -> AVAudioPCMBuffer? {
            defer { buffer = nil }
            return buffer
        }
    }
}
