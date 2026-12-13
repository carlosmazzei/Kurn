//
//  SemanticIndexCoordinator.swift
//  Kurn
//
//  Owns building and persisting a meeting's on-device semantic index. All
//  SwiftData reads/writes happen here on the main actor; the expensive
//  embedding runs off-main in `SemanticIndexService`. Used two ways:
//  transcription completion indexes the just-finished meeting, and a launch/
//  foreground backfill sweeps meetings that were transcribed before indexing
//  existed (or by an older embedder model).
//

import Foundation
import KurnCore
import Observation
import SwiftData

@MainActor
@Observable
final class SemanticIndexCoordinator {
    private let modelContext: ModelContext
    private let indexService: SemanticIndexService

    /// App-wide settings, injected at construction; the index respects the
    /// `semanticSearchEnabled` toggle without threading settings through
    /// callers. `nil` (tests) reads as the feature being off.
    let appSettings: AppSettings?

    /// Meetings currently being indexed, so the UI can show progress and repeat
    /// requests for the same meeting coalesce instead of racing.
    private(set) var indexingMeetingIDs: Set<UUID> = []
    /// True while a backfill sweep is running, so it never overlaps itself.
    private(set) var isBackfilling = false

    /// `indexService` wraps the on-device embedder; tests pass one over a
    /// deterministic embedder so no `NLContextualEmbedding` asset is needed.
    init(
        modelContext: ModelContext,
        appSettings: AppSettings? = nil,
        indexService: SemanticIndexService = SemanticIndexService()
    ) {
        self.modelContext = modelContext
        self.appSettings = appSettings
        self.indexService = indexService
    }

    // MARK: - Single meeting

    /// Rebuild `meeting`'s semantic chunks from its current transcripts. A no-op
    /// (clearing any stale chunks) when the meeting has no transcript text.
    func index(_ meeting: Meeting) async {
        let meetingID = meeting.id
        guard !indexingMeetingIDs.contains(meetingID) else { return }
        indexingMeetingIDs.insert(meetingID)
        defer { indexingMeetingIDs.remove(meetingID) }

        let inputs = Self.chunkInputs(for: meeting)
        let chunks = TranscriptChunker.chunk(inputs)
        let scope = OperationScope.begin("semantic_index", subject: OperationLogStore.reference(for: meetingID))
        guard !chunks.isEmpty else {
            replaceChunks(of: meeting, with: [])
            scope.skip(code: "no_transcript_text")
            return
        }

        do {
            let embedded = try await indexService.embed(chunks)
            // The meeting/context could have changed while embedding ran off-main;
            // re-check the object is still live before mutating it.
            guard !embedded.isEmpty else {
                scope.skip(code: "nothing_embedded")
                return
            }
            replaceChunks(of: meeting, with: embedded)
            scope.succeed()
            AppLog.transcription.atNotice.notice("semanticIndex: indexed meeting \(OperationLogStore.reference(for: meetingID), privacy: .public) chunks=\(embedded.count, privacy: .public)")
        } catch is CancellationError {
            // Leave existing chunks in place; a later pass retries.
            scope.cancel()
        } catch {
            scope.fail(code: error.publicLogCode)
            AppLog.transcription.atError.error("semanticIndex: failed for meeting \(OperationLogStore.reference(for: meetingID), privacy: .public) code=\(error.publicLogCode, privacy: .public) detail=\(error.localizedDescription, privacy: .private)")
        }
    }

    // MARK: - Backfill / maintenance

    /// Index every meeting that has a transcript but no up-to-date semantic
    /// index. Low priority and cancellable; skipped entirely when the feature is
    /// off. Safe to call on every foreground — meetings already indexed by the
    /// current model are skipped.
    func backfill() async {
        guard appSettings?.semanticSearchEnabled ?? false, !isBackfilling else { return }
        isBackfilling = true
        defer { isBackfilling = false }

        let stale = (try? modelContext.fetch(FetchDescriptor<Meeting>()))?.filter(needsIndexing) ?? []
        guard !stale.isEmpty else { return }
        AppLog.transcription.atNotice.notice("semanticIndex: backfill \(stale.count, privacy: .public) meeting(s)")
        for meeting in stale {
            if Task.isCancelled { return }
            await index(meeting)
        }
    }

    /// Delete the whole on-device index (Settings → Clear index).
    func clearIndex() {
        let all = (try? modelContext.fetch(FetchDescriptor<SemanticChunk>())) ?? []
        for chunk in all { modelContext.delete(chunk) }
        persist()
    }

    /// Re-index every meeting from scratch (Settings → Rebuild index),
    /// replacing each meeting's passages only after its new embeddings succeed,
    /// so an interrupted rebuild preserves the existing index. Passages whose
    /// source recording no longer exists (or no longer has a transcript) are
    /// pruned up front, so deleted text can never survive a failed rebuild.
    /// Ignores the enabled toggle so the user can rebuild even while deciding
    /// whether to keep the feature on.
    func rebuild() async {
        let allMeetings = (try? modelContext.fetch(FetchDescriptor<Meeting>())) ?? []
        let transcribedRecordingIDs = Set(allMeetings.flatMap { meeting in
            meeting.recordings
                .filter { recording in
                    guard let transcript = recording.transcript else { return false }
                    return !transcript.segments.isEmpty || transcript.isSegmentsDataCorrupted
                }
                .map(\.id)
        })
        let stale = ((try? modelContext.fetch(FetchDescriptor<SemanticChunk>())) ?? []).filter { chunk in
            chunk.meeting == nil || !transcribedRecordingIDs.contains(chunk.recordingID)
        }
        if !stale.isEmpty {
            for chunk in stale { modelContext.delete(chunk) }
            persist()
        }
        for meeting in allMeetings where meeting.hasAnyTranscript {
            if Task.isCancelled { return }
            await index(meeting)
        }
    }

    /// Number of indexed passages, for the Settings status row.
    func indexedChunkCount() -> Int {
        (try? modelContext.fetchCount(FetchDescriptor<SemanticChunk>())) ?? 0
    }

    // MARK: - Helpers

    /// A meeting needs indexing when it has transcript text but no chunks, or its
    /// chunks were produced by a different/older embedder model.
    private func needsIndexing(_ meeting: Meeting) -> Bool {
        guard meeting.hasAnyTranscript else { return false }
        if meeting.semanticChunks.isEmpty { return true }
        return meeting.semanticChunks.contains { $0.modelIdentifier != indexService.modelIdentifier }
    }

    private static func chunkInputs(for meeting: Meeting) -> [TranscriptChunker.Input] {
        meeting.recordings
            .sorted { $0.recordedAt < $1.recordedAt }
            .compactMap { recording in
                guard let segments = recording.transcript?.segments, !segments.isEmpty else { return nil }
                return TranscriptChunker.Input(
                    recordingID: recording.id,
                    offset: meeting.startOffset(of: recording),
                    segments: segments
                )
            }
    }

    /// Replace a meeting's chunks wholesale (delete old, insert new), so a
    /// re-index never leaves a mix of old and new passages.
    private func replaceChunks(of meeting: Meeting, with embedded: [SemanticIndexService.EmbeddedChunk]) {
        for existing in meeting.semanticChunks { modelContext.delete(existing) }
        for item in embedded {
            let chunk = SemanticChunk(
                meeting: meeting,
                recordingID: item.chunk.recordingID,
                text: item.chunk.text,
                startTime: item.chunk.startTime,
                endTime: item.chunk.endTime,
                speakerLabel: item.chunk.speakerLabel,
                vector: item.vector,
                modelIdentifier: indexService.modelIdentifier
            )
            modelContext.insert(chunk)
        }
        persist()
    }

    private func persist() {
        do {
            try modelContext.save()
        } catch {
            AppLog.persistence.atError.error("semanticIndex: persist failed code=\(error.publicLogCode, privacy: .public) detail=\(error.localizedDescription, privacy: .private)")
        }
    }
}
