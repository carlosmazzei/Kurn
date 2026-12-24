//
//  SpeechAudioEncoder.swift
//  Kurn
//
//  Decodes any audio file Core Audio can read and writes it as the app's mono
//  AAC storage format. Shared by `RecordingCompactor`, which re-encodes the
//  app's own recordings, and `MeetingAudioImporter`, which brings in audio
//  recorded elsewhere. No DSP chain: the diarizer reads the stored file and
//  depends on natural timbre.
//

import AVFoundation
import KurnCore
import os

struct SpeechAudioEncoder: Sendable {
    let targetBitRate: Int
    /// Thrown when the output format or the input cannot be set up.
    let failure: AppError
    let logLabel: String

    /// Never upsample: audio captured over a narrowband route is already below
    /// the storage rate, and resampling up would cost bytes.
    static func outputSampleRate(forInput inputSampleRate: Double) -> Double {
        min(AudioRecorderService.storageSampleRate, inputSampleRate)
    }

    /// Renders `source` into a new AAC file at `destination`, returning the
    /// frames written. The `AVAudioFile` is released, and the container
    /// finalized, by the time this returns.
    func encode(from source: URL, to destination: URL, outputSampleRate: Double) async throws -> AVAudioFramePosition {
        guard let outputFormat = OfflineAudioRenderer.monoFormat(sampleRate: outputSampleRate) else {
            throw failure
        }
        let outFile = try openForWriting(destination, sampleRate: outputSampleRate)
        let renderer = OfflineAudioRenderer(outputFormat: outputFormat, failure: failure, logLabel: logLabel)
        return try await renderer.render(url: source) { buffer in
            try Task.checkCancellation()
            try outFile.write(from: buffer)
        }
    }

    /// Open the output file, falling back to the codec's own bit rate if it
    /// rejects the requested one.
    ///
    /// AAC's valid bit rates depend on the sample rate, and audio captured over
    /// a narrowband route is encoded at 16kHz — where the encoder refuses a rate
    /// it accepts happily at 24kHz, throwing out of `AVAudioFile`'s initializer.
    /// `AudioRecorderService.beginEngine` carries the same fallback.
    private func openForWriting(_ url: URL, sampleRate: Double) throws -> AVAudioFile {
        var settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: targetBitRate,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
        ]
        do {
            return try AVAudioFile(forWriting: url, settings: settings)
        } catch {
            AppLog.recorder.atInfo.info("\(self.logLabel, privacy: .public): encoder rejected \(self.targetBitRate, privacy: .public)bps at \(sampleRate, privacy: .public)Hz; letting the codec choose")
            // The failed attempt can leave a stub behind.
            try? FileManager.default.removeItem(at: url)
            settings.removeValue(forKey: AVEncoderBitRateKey)
            return try AVAudioFile(forWriting: url, settings: settings)
        }
    }

    /// Re-opens the written file and checks it decodes to about the expected
    /// length, which catches a container that was never finalized. Tolerant on
    /// the low side only: AAC adds priming and padding.
    static func decodesToExpectedLength(_ url: URL, expectedDuration: TimeInterval) -> Bool {
        guard let written = try? AVAudioFile(forReading: url),
              written.processingFormat.sampleRate > 0 else { return false }
        let writtenDuration = Double(written.length) / written.processingFormat.sampleRate
        return writtenDuration >= expectedDuration - max(expectedDuration * 0.02, 0.5)
    }
}
