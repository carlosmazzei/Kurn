//
//  MeetingDetailActions.swift
//  Kurn
//
//  Playback, transcription, summary, sharing, and deletion actions for
//  `MeetingDetailView`. Isolated here so the main view file stays under
//  SwiftLint's file-length limit.
//

import SwiftUI
import KurnCore

extension MeetingDetailView {

    // `meeting.recordings` itself is not used here: SwiftData doesn't refresh
    // the in-memory relationship array on this already-on-screen `Meeting`
    // when a `Recording` sets its inverse from the child side (as the recorder
    // sheet does), so a segment just added wouldn't show up until the meeting
    // was refetched. `queriedRecordings` is a `@Query` instead, which re-runs
    // against the store on every context save.
    var timeline: MeetingTimeline { MeetingTimeline(recordings: queriedRecordings) }

    /// The summary currently shown in the Summary tab — used both for
    /// rendering and for export, so the two can never disagree.
    var selectedSummary: Summary? {
        meeting.summaries.first { $0.id == selectedSummaryID } ?? meeting.latestSummary
    }

    /// What the floating read-aloud bar plays: the summary on screen.
    var readAloudItem: ReadAloudItem? {
        selectedSummary.map { .summary($0, meeting: meeting) }
    }

    func togglePlay(_ recording: Recording) {
        playback.toggle(recording, title: meeting.title, enhancement: enhancement, settings: settings)
    }

    func toggleEnhancement(_ recording: Recording) {
        playback.toggleEnhancement(of: recording, enhancement: enhancement, settings: settings)
    }

    /// A knowledge fact's `[m:ss]` chip: the evidence timestamp is
    /// recording-relative, so add the recording's meeting offset and reuse
    /// the transcript seek path.
    func seekEvidence(_ recordingID: UUID, _ time: TimeInterval) {
        guard let absolute = timeline.meetingTime(inRecording: recordingID, at: time) else { return }
        jumpToTime(absolute)
    }

    func seek(_ recording: Recording, to time: TimeInterval) {
        playback.play(recording, from: time, title: meeting.title, enhancement: enhancement, settings: settings)
    }

    func suggestTags() {
        let provider = settings.aiProvider
        tagging.suggest(for: meeting, context: modelContext, provider: provider, model: settings.summaryModel(for: provider))
    }

    func startTranscription(_ recording: Recording) {
        guard recording.isReadyForConsumption else { return }
        // A deliberate user action gets a fresh automatic-resume budget,
        // regardless of how many unattended attempts already failed (H4).
        transcription?.resetAutomaticResumeBudget(for: recording)
        // Routed through the coordinator's task registry so the run can be
        // cancelled (by the user or when the background grace window expires).
        transcription?.startTranscription(
            recording,
            language: meeting.language,
            config: settings.pipelineConfiguration
        )
    }

    func retryCaptureRecovery(_ recording: Recording) {
        Task {
            if let error = await RecordingRecovery.retryRecovery(for: recording, context: modelContext) {
                actionError = error
            }
        }
    }

    func cancelTranscription(_ recording: Recording) {
        transcription?.cancelTranscription(recording)
    }

    func stopTranscription(_ recording: Recording) {
        transcription?.stopTranscription(recording)
    }

    func retranscribe(_ recording: Recording) {
        // `transcribe` replaces any existing transcript for this recording.
        startTranscription(recording)
    }

    func retranscribeAll() {
        guard let transcription else { return }
        Task {
            await transcription.retranscribeAll(
                meeting,
                language: meeting.language,
                config: settings.pipelineConfiguration
            )
        }
    }

    /// "Update knowledge": a forced explicit recompile of this meeting's
    /// facts — the same request the Knowledge tab's Update button issues, with
    /// the coordinator's progress/result/failure state driving the tab's rows.
    func updateKnowledge() {
        Task {
            let outcome = await knowledgeCompilation.compile(meetingID: meeting.id, trigger: .explicit, force: true)
            meetingKnowledge.invalidate()
            knowledgeRefresh += 1
            presentKnowledgeFailure(after: outcome)
        }
    }

    /// The menu action can run from any tab, where the Knowledge tab's inline
    /// failure row is not on screen: say why nothing was updated.
    private func presentKnowledgeFailure(after outcome: KnowledgeJobQueue.Outcome) {
        guard outcome != .completed,
              let failure = knowledgeCompilation.lastExplicitFailure, failure.meetingID == meeting.id else { return }
        actionError = .wikiGenerationDeferred(reason: failure.code)
    }

    /// A transcript and a usable summary provider, for the AI title action.
    var canGenerateTitle: Bool {
        timeline.hasTranscript && settings.aiProvider.isUsable
    }

    var isGeneratingTitle: Bool {
        transcription?.isGeneratingTitle(for: meeting) ?? false
    }

    /// Build (or rebuild) this meeting's AI title from its own overflow
    /// menu, so that an automatic title that never ran (off, blocked, or the
    /// meeting predates the feature) shouldn't need a trip anywhere else to
    /// get one.
    func regenerateTitle() {
        transcription?.regenerateTitle(for: meeting, settings: settings)
    }

    func generateSummary() {
        presentedSheet = .summaryTemplate
    }

    func runSummary(with template: SummaryTemplate) {
        guard let summaries else { return }
        settings.lastSummaryTemplateID = template.id
        let provider = settings.aiProvider
        let model = settings.summaryModel(for: provider)
        summaries.startSummary(
            for: meeting,
            provider: provider,
            model: model,
            template: template
        )
    }

    func cancelSummary() {
        summaries?.cancelSummary()
    }

    func runTranslateSummary(_ summary: Summary, to language: MeetingLanguage) {
        guard let summaries else { return }
        let provider = settings.aiProvider
        let model = settings.summaryModel(for: provider)
        summaries.startTranslateSummary(
            source: summary,
            meeting: meeting,
            targetLanguage: language,
            provider: provider,
            model: model
        )
    }

    func cancelTranslateSummary() {
        summaries?.cancelTranslateSummary()
    }

    func deleteSummary(_ summary: Summary) {
        let wasSelected = selectedSummaryID == summary.id
        do throws(AppError) {
            try MeetingLibrary(context: modelContext).deleteSummary(summary)
        } catch {
            actionError = error
        }
        if wasSelected {
            selectedSummaryID = meeting.latestSummary?.id
        }
    }

    func deleteRecording(_ recording: Recording) {
        let id = recording.id
        let next = timeline.recordings.neighbour { $0.id == id }
        if playback.player.loadedFileName == recording.fileName { playback.player.stop() }
        enhancement.cancel(recording)
        do throws(AppError) {
            try MeetingLibrary(context: modelContext).deleteRecording(recording)
            deleteFocus = next.map { .recording($0.id) } ?? .addRecording
        } catch {
            deleteFocus = .recording(id)
            actionError = error
        }
    }

    func deletePhoto(_ photo: MeetingPhoto) {
        if case .photo(let shown) = presentedSheet, shown.id == photo.id { presentedSheet = nil }
        do throws(AppError) {
            try MeetingLibrary(context: modelContext).deletePhoto(photo)
        } catch {
            actionError = error
        }
    }
}
