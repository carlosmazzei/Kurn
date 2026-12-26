//
//  TranscriptionCoordinator+LiveTranscript.swift
//  Kurn
//
//  Saves the transcript made while recording as the recording's first one.
//  It fills an absence only: a transcript that exists, or a run in progress or
//  asked for, always wins. Re-transcribing replaces it like any other.
//

import Foundation
import KurnCore
import SwiftData

extension TranscriptionCoordinator {
    @discardableResult
    func saveLiveTranscript(_ live: LiveTranscript, recordingID: UUID) -> Bool {
        var descriptor = FetchDescriptor<Recording>(predicate: #Predicate { $0.id == recordingID })
        descriptor.fetchLimit = 1
        // The recording may have been deleted, or transcribed, in the meantime.
        guard let recording = try? modelContext.fetch(descriptor).first,
              recording.isReadyForConsumption,
              recording.transcriptionStatus == .none,
              recording.transcript == nil,
              !isTranscribing(recording),
              !live.segments.isEmpty else { return false }
        if let diagnostic = TranscriptIntegrityGate.diagnose(
            segments: live.segments, sourceDuration: recording.duration, hadTranscribedInput: true
        ) {
            AppLog.transcription.atError.error("VM: live transcript rejected reason=\(diagnostic.failure.rawValue, privacy: .public) detail=\(diagnostic.detail.rawValue, privacy: .public)")
            return false
        }
        let output = TranscriptionService.Output(
            segments: live.segments,
            language: live.language.localeIdentifier ?? "",
            speakerLabels: Array(Set(live.segments.map(\.speakerLabel))).sorted(),
            report: .live(engine: live.engine)
        )
        do {
            try saveTranscript(output, for: recording)
        } catch {
            AppLog.transcription.atError.error("VM: live transcript not saved code=\(error.publicLogCode, privacy: .public)")
            return false
        }
        recording.transcriptionMode = live.engine.isCloud ? .whisperAPI : .onDevice
        persist()
        AppLog.transcription.atNotice.notice("VM: live transcript saved id=\(recordingID, privacy: .public) segments=\(live.segments.count, privacy: .public)")
        if let settings = appSettings {
            postTranscription.start(for: recording, settings: settings) { [weak self] meeting, settings in
                await self?.generateAITitle(for: meeting, settings: settings)
            }
        }
        return true
    }
}
