//
//  PostTranscriptionWork.swift
//  Kurn
//
//  The best-effort enrichment that follows a saved transcript (AI title,
//  semantic index, wiki page, Knowledge), split out of
//  `TranscriptionCoordinator`: its tasks, the step each recording is on and
//  the per-step report the recording row shows (OF2.3). The transcript is
//  already durable when this starts, so nothing here changes a recording's
//  transcription status, and one step failing never stops the next.
//

import Foundation
import KurnCore
import Observation

@MainActor
@Observable
final class PostTranscriptionWork {
    /// Operation name of the enrichment run in the log and the outcome shown for it.
    nonisolated static let operationName = "post_transcription"

    /// Best-effort work still running after a transcript has already been saved.
    /// Kept apart from the coordinator's pipeline phases so the recording can
    /// honestly show `.done` instead of holding the transcription bar at
    /// "Finalizing".
    private(set) var phases: [UUID: PostTranscriptionPhase] = [:]
    /// What each enrichment step did, kept after the work ends so a failure
    /// stays readable until the person has seen it.
    private(set) var reports: [UUID: PostTranscriptionReport] = [:]

    /// Unstructured relative to the transcription task: pausing or stopping the
    /// audio pipeline no longer applies once its transcript has been persisted.
    @ObservationIgnored private var tasks: [UUID: Task<Void, Never>] = [:]
    /// Identity guard preventing a cancelled task's deferred cleanup from
    /// clearing a newer task registered for the same recording.
    @ObservationIgnored private var runIDs: [UUID: UUID] = [:]
    /// Meeting associated with each task. Starting another transcription for
    /// the same meeting cancels stale work based on the old transcript, even
    /// when it belongs to a different recording.
    @ObservationIgnored private var meetingIDs: [UUID: UUID] = [:]

    @ObservationIgnored let semanticIndex: SemanticIndexCoordinator?
    @ObservationIgnored let wiki: WikiCoordinator?
    @ObservationIgnored let knowledge: KnowledgeCompilationCoordinator?
    /// Whether a provider can run now: the Keychain and the on-device model in
    /// production, a fixed answer in tests.
    @ObservationIgnored let isProviderUsable: @MainActor (AIProvider) -> Bool

    init(
        semanticIndex: SemanticIndexCoordinator?,
        wiki: WikiCoordinator?,
        knowledge: KnowledgeCompilationCoordinator?,
        isProviderUsable: @escaping @MainActor (AIProvider) -> Bool = { $0.isUsable }
    ) {
        self.semanticIndex = semanticIndex
        self.wiki = wiki
        self.knowledge = knowledge
        self.isProviderUsable = isProviderUsable
    }

    func phase(for recordingID: UUID) -> PostTranscriptionPhase? {
        phases[recordingID]
    }

    /// The result line to show for a recording, or nil when there is nothing to read.
    func report(for recordingID: UUID) -> PostTranscriptionReport? {
        guard let report = reports[recordingID], report.isVisible else { return nil }
        return report
    }

    /// The result to announce for a recording, once: a failure reaches
    /// VoiceOver and the haptic a single time, not on every redraw of the row.
    func claimAnnouncement(for recordingID: UUID) -> OperationOutcome? {
        guard reports[recordingID]?.claimAnnouncement() == true else { return nil }
        return reports[recordingID]?.outcome(finishedAt: Date())
    }

    /// The person has read the line: stop keeping it.
    func markSeen(for recordingID: UUID) {
        reports[recordingID]?.markSeen()
    }

    /// Run the enrichment steps for a recording whose transcript was just
    /// saved. `generateTitle` is the coordinator's own title step, which keeps
    /// its explicit-regeneration path beside it.
    @discardableResult
    func start(
        for recording: Recording,
        settings: AppSettings,
        generateTitle: @escaping @MainActor (Meeting, AppSettings) async -> Void
    ) -> Task<Void, Never>? {
        guard let meeting = recording.meeting else { return nil }
        let recordingID = recording.id
        let meetingID = meeting.id
        let runID = UUID()

        tasks[recordingID]?.cancel()
        meetingIDs[recordingID] = meetingID
        runIDs[recordingID] = runID
        reports[recordingID] = PostTranscriptionReport()
        let task = Task { [weak self] in
            guard let self else { return }
            let scope = OperationScope.begin(Self.operationName, subject: OperationLogStore.reference(for: recordingID))
            defer {
                if Task.isCancelled {
                    scope.cancel()
                } else if let failure = self.reports[recordingID]?.failures.first {
                    scope.fail(code: failure.code)
                } else {
                    scope.succeed()
                }
                if self.runIDs[recordingID] == runID {
                    self.phases[recordingID] = nil
                    self.tasks[recordingID] = nil
                    self.meetingIDs[recordingID] = nil
                    self.runIDs[recordingID] = nil
                }
            }
            await self.run(meeting: meeting, recordingID: recordingID, settings: settings, generateTitle: generateTitle)
        }
        tasks[recordingID] = task
        return task
    }

    /// Stop enrichment based on a now-stale transcript before re-transcribing
    /// any recording in the same meeting.
    func cancel(meetingID: UUID?) {
        guard let meetingID else { return }
        let staleRecordingIDs = meetingIDs.compactMap { recordingID, candidateMeetingID in
            candidateMeetingID == meetingID ? recordingID : nil
        }
        for recordingID in staleRecordingIDs {
            tasks[recordingID]?.cancel()
            phases[recordingID] = nil
            reports[recordingID] = nil
        }
    }

    private func run(
        meeting: Meeting,
        recordingID: UUID,
        settings: AppSettings,
        generateTitle: @MainActor (Meeting, AppSettings) async -> Void
    ) async {
        if Self.shouldGenerateTitle(for: meeting, settings: settings, isUsable: isProviderUsable) {
            phases[recordingID] = .generatingTitle
            record(.running, .title, for: recordingID)
            await generateTitle(meeting, settings)
            record(
                Task.isCancelled ? .cancelled : (meeting.aiTitle == nil ? .failed(code: "title_not_generated") : .done),
                .title, for: recordingID
            )
        }
        guard !Task.isCancelled else { return }

        if settings.semanticSearchEnabled, let semanticIndex {
            phases[recordingID] = .indexing
            record(.running, .index, for: recordingID)
            await semanticIndex.index(meeting)
            record(Task.isCancelled ? .cancelled : .done, .index, for: recordingID)
        }
        guard !Task.isCancelled else { return }

        if Self.shouldGenerateWiki(settings: settings, isUsable: isProviderUsable), let wiki {
            phases[recordingID] = .generatingWiki
            record(.running, .page, for: recordingID)
            let outcome = await wiki.generate(meeting)
            record(Task.isCancelled ? .cancelled : outcome.postTranscriptionResult, .page, for: recordingID)
        }
        guard !Task.isCancelled else { return }

        if settings.knowledgeEnabled, let knowledge {
            record(.running, .knowledge, for: recordingID)
            let outcome = await knowledge.compile(meetingID: meeting.id)
            let result: PostTranscriptionResult = switch outcome {
            case .completed: .done
            case .deferred: .skipped(code: "deferred")
            case .failed: .failed(code: knowledge.lastFailureCode ?? "knowledge_failed")
            }
            record(Task.isCancelled ? .cancelled : result, .knowledge, for: recordingID)
        }
    }

    private func record(_ result: PostTranscriptionResult, _ step: PostTranscriptionStep, for recordingID: UUID) {
        reports[recordingID, default: PostTranscriptionReport()].record(result, for: step)
    }

    static func shouldGenerateTitle(
        for meeting: Meeting,
        settings: AppSettings,
        isUsable: @MainActor (AIProvider) -> Bool = { $0.isUsable }
    ) -> Bool {
        meeting.aiTitle == nil
            && meeting.hasAnyTranscript
            && isUsable(settings.aiProvider)
    }

    static func shouldGenerateWiki(
        settings: AppSettings,
        isUsable: @MainActor (AIProvider) -> Bool = { $0.isUsable }
    ) -> Bool {
        settings.wikiEnabled
            && isUsable(settings.aiProvider)
    }
}
