//
//  TranscriptionCoordinator+Glossary.swift
//  Kurn
//
//  Applies one glossary entry to a meeting that is already transcribed, when
//  the person asks for it while adding the entry from the transcript.
//

import Foundation
import KurnCore

extension TranscriptionCoordinator {
    /// Replaces the misheard forms of `term` in the meeting's transcripts and
    /// refreshes its search passages, which quote them. Summaries and Knowledge
    /// stay as they are: redoing those can cost a cloud request. A recording
    /// being transcribed or corrected is left to that run.
    @discardableResult
    func applyGlossary(_ term: GlossaryTerm, to meeting: Meeting) throws(AppError) -> Task<Void, Never>? {
        let transcripts = meeting.recordings
            .filter { !isTranscribing($0) && !correctionRetryIDs.contains($0.id) }
            .compactMap(\.transcript)
        let changed = try MeetingLibrary(context: modelContext).applyGlossary(term, to: transcripts)
        guard changed > 0, appSettings?.semanticSearchEnabled == true, let semanticIndexCoordinator else { return nil }
        return Task { await semanticIndexCoordinator.index(meeting) }
    }
}
