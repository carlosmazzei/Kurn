//
//  MeetingAudioImporter.swift
//  Kurn
//
//  Adds audio recorded elsewhere to a meeting, from a Files pick or a file
//  another app shared into Kurn. The result is an ordinary recording segment
//  in the app's storage format, so playback, transcription and export treat it
//  like one the app captured. The order never leaves half a result behind:
//
//  1. Convert the source into a temporary mono AAC file (`SpeechAudioEncoder`).
//     Reading it is also the validation; the source is never changed.
//  2. Verify the result and protect it, then move it into the recordings
//     directory and save the row in one synchronous step, so the launch sweep
//     cannot adopt the file in between.
//

import AVFoundation
import Foundation
import KurnCore
import SwiftData

@MainActor
struct MeetingAudioImporter {
    /// Converts `source` into `destination` and returns the source's duration.
    typealias Convert = @Sendable (_ source: URL, _ destination: URL, _ bitRate: Int) async throws -> TimeInterval

    /// Shortest audio kept, matching what orphan recovery accepts.
    nonisolated static let minimumDuration: TimeInterval = 0.5

    static let liveConvert: Convert = { source, destination, bitRate in
        try await convertToStorageFormat(source: source, destination: destination, bitRate: bitRate)
    }

    private let library: MeetingLibrary
    private let bitRate: Int
    private let convert: Convert
    private let recordEvent: @Sendable (ReliabilityEvent) -> Void

    init(
        library: MeetingLibrary,
        bitRate: Int = AudioQuality.standard.bitRate,
        convert: @escaping Convert = MeetingAudioImporter.liveConvert,
        recordEvent: @escaping @Sendable (ReliabilityEvent) -> Void = ReliabilityLog.record
    ) {
        self.library = library
        self.bitRate = bitRate
        self.convert = convert
        self.recordEvent = recordEvent
    }

    @discardableResult
    func importAudio(from source: URL, into meeting: Meeting) async throws(AppError) -> Recording {
        let operationID = OperationID()
        let startedAt = Date()
        // Read before the conversion: the access window below may be the only
        // one in which the source's attributes are readable.
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        let recordedAt = Self.recordingDate(of: source)

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("kurn_import_\(UUID().uuidString).m4a")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let recordingID = UUID()
        let fileName = AudioFileStore.fileName(meetingID: meeting.id, recordingID: recordingID)
        let duration: TimeInterval
        do {
            guard !Task.isCancelled else { throw CancellationError() }
            let convert = self.convert
            let bitRate = self.bitRate
            duration = try await withResourceReservation(.preprocessing) {
                try await convert(source, tempURL, bitRate)
            }
            try Task.checkCancellation()
            try RecordingProtection.applyAndVerify(to: tempURL)
            let directory = try AudioFileStore.ensureRecordingsDirectory()
            try FileManager.default.moveItem(at: tempURL, to: directory.appendingPathComponent(fileName))
        } catch {
            let cancelled = error is CancellationError
            let failure = Self.failure(for: error)
            record(operationID, stage: "convert", outcome: cancelled ? .cancelled : .failed,
                   startedAt: startedAt, code: cancelled ? "cancelled" : failure.logCode)
            throw failure
        }

        do throws(AppError) {
            let recording = try library.addImportedRecording(
                to: meeting, id: recordingID, fileName: fileName,
                duration: duration, recordedAt: recordedAt
            )
            record(operationID, stage: "save", outcome: .succeeded, startedAt: startedAt, code: nil)
            return recording
        } catch {
            record(operationID, stage: "save", outcome: .failed, startedAt: startedAt, code: error.logCode)
            throw error
        }
    }

    /// When the file was created, which for a voice memo or a recorder's export
    /// is when it was recorded; now when the file does not say.
    static func recordingDate(of source: URL, now: Date = Date()) -> Date {
        let created = (try? source.resourceValues(forKeys: [.creationDateKey]))?.creationDate
        guard let created, created < now else { return now }
        return created
    }

    nonisolated private static func convertToStorageFormat(
        source: URL, destination: URL, bitRate: Int
    ) async throws -> TimeInterval {
        let unreadable = AppError.audioImportFailed(
            NSLocalizedString("audio_import.error.unreadable", comment: "The file is not readable audio")
        )
        guard let file = try? AVAudioFile(forReading: source),
              file.processingFormat.sampleRate > 0 else { throw unreadable }
        let inputSampleRate = file.processingFormat.sampleRate
        let duration = Double(file.length) / inputSampleRate
        guard duration.isFinite, duration >= minimumDuration else {
            throw AppError.audioImportFailed(
                NSLocalizedString("audio_import.error.too_short", comment: "The file holds no audio")
            )
        }
        try await ResourceGuard.requireTranscriptionHeadroom()

        let encoder = SpeechAudioEncoder(targetBitRate: bitRate, failure: unreadable, logLabel: "import")
        _ = try await encoder.encode(
            from: source,
            to: destination,
            outputSampleRate: SpeechAudioEncoder.outputSampleRate(forInput: inputSampleRate)
        )
        guard SpeechAudioEncoder.decodesToExpectedLength(destination, expectedDuration: duration) else {
            throw AppError.audioImportFailed(
                NSLocalizedString("audio_import.error.incomplete", comment: "The audio could not be fully converted")
            )
        }
        return duration
    }

    private static func failure(for error: any Error) -> AppError {
        (error as? AppError) ?? .audioImportFailed(error.localizedDescription)
    }

    private func record(
        _ operationID: OperationID,
        stage: String,
        outcome: ReliabilityEvent.Outcome,
        startedAt: Date,
        code: String?
    ) {
        recordEvent(ReliabilityEvent(
            operationID: operationID, operation: "audio_import", stage: stage,
            outcome: outcome, elapsedSeconds: Date().timeIntervalSince(startedAt), code: code
        ))
    }
}
