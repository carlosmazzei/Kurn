//
//  MeetingDetailTranscript.swift
//  Kurn
//
//  The Transcript tab of `MeetingDetailView`: the per-recording banners
//  (corrupted transcript, diarization fallback, pipeline warnings) above the
//  `TranscriptTab` content, and the empty-state copy when nothing has a
//  transcript yet. Split out of `MeetingDetailView.swift` to keep it under
//  SwiftLint's file-length limit.
//

import KurnCore
import SwiftUI

extension MeetingDetailView {
    @ViewBuilder
    var transcriptTab: some View {
        let timeline = self.timeline
        let state = MeetingTranscriptState(recordings: timeline.recordings) { transcription?.isTranscribing($0) == true }
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            if FluidAudioModelPresentation.downloadSection(for: downloads.downloadOutcomeModel) == .diarization {
                ModelDownloadFeedback(downloads: downloads) { presentedSheet = .transcriptionSettings }
            }
            ForEach(timeline.recordings, id: \.id) { recording in
                if recording.transcript?.isSegmentsDataCorrupted == true {
                    transcriptCorruptedBanner
                }
                if let warning = transcription?.diarizationWarnings[recording.id] {
                    diarizationWarningBanner(warning)
                }
                pipelineWarningsBanner(for: recording)
                liveTranscriptBanner(for: recording)
            }
            if case .ready(let transcribed) = state {
                transcriptActions
                TranscriptTab(
                    meeting: meeting,
                    recordings: transcribed,
                    isReading: settings.transcriptReadingMode,
                    player: playback.player,
                    offsetFor: { timeline.startOffset(of: $0) },
                    onSeek: { rec, time in seek(rec, to: time) },
                    onRenameCommit: { if let failure = modelContext.saveOrError() { actionError = failure } },
                    onAddToGlossary: { presentedSheet = .glossary($0) },
                    onDeletePhoto: { deletePhoto($0) }
                )
            } else {
                transcriptPlaceholder(for: state)
            }
        }
    }

    /// Reading mode, and the way to the audio while a recording is loaded in the player;
    /// re-transcribing is in the meeting menu.
    private var transcriptActions: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            FlowLayout(horizontalSpacing: Theme.Spacing.l, verticalSpacing: 0) {
                FilterChip(
                    title: NSLocalizedString("transcript.reading_mode", comment: "Reading mode"),
                    isSelected: settings.transcriptReadingMode
                ) { settings.transcriptReadingMode.toggle() }
                    .accessibilityIdentifier("detail.transcript.reading_mode")
                if playback.player.loadedFileName != nil {
                    Button { tab = .recordings } label: {
                        Label(NSLocalizedString("detail.transcript.go_to_audio", comment: "Go to Audio"), systemImage: "waveform")
                            .frame(minHeight: Theme.Metrics.touchTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.link)
                    .accessibilityIdentifier("detail.transcript.open_audio")
                }
            }
            if settings.transcriptReadingMode {
                Text(NSLocalizedString("transcript.reading_mode.note", comment: "What reading mode hides"))
                    .font(Theme.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .accessibilityIdentifier("detail.transcript.reading_note")
            }
        }
    }

    /// What to say when no recording has text (`MeetingTranscriptState` decides which of these it is).
    @ViewBuilder
    private func transcriptPlaceholder(for state: MeetingTranscriptState) -> some View {
        switch state {
        case .ready:
            EmptyView()
        case .corrupted:
            placeholder(
                icon: "exclamationmark.triangle",
                title: NSLocalizedString("detail.transcript.corrupted.title", comment: ""),
                subtitle: NSLocalizedString("detail.transcript.corrupted.subtitle", comment: "")
            )
        case .transcribing(let running):
            transcribingState(running)
        case .failed(let failed):
            transcriptionFailedState(failed)
        case .noSpeech:
            ContentUnavailableView {
                Label(
                    NSLocalizedString("detail.transcript.no_speech.title", comment: ""),
                    systemImage: "waveform.slash"
                )
            } description: {
                Text(NSLocalizedString("detail.transcript.no_speech.subtitle", comment: ""))
            }
            .padding(.top, Theme.Spacing.xxl)
        case .notTranscribed:
            ContentUnavailableView {
                Label(
                    NSLocalizedString("detail.transcript.empty.title", comment: ""),
                    systemImage: "text.alignleft"
                )
            } description: {
                Text(NSLocalizedString("detail.transcript.empty.subtitle", comment: ""))
            } actions: {
                Button {
                    tab = .recordings
                } label: {
                    Text(NSLocalizedString("detail.transcript.go_to_audio", comment: "Go to Audio tab"))
                }
                .inkProminent()
            }
            .padding(.top, Theme.Spacing.xxl)
        }
    }

    /// A transcription running right now: the phase in words as the title,
    /// a determinate bar with its percent, the leave-screen hint, and the
    /// same pause/stop actions the Audio tab's row offers.
    private func transcribingState(_ recording: Recording) -> some View {
        let phase = transcription?.phase(for: recording)
        let active = phase ?? .preparing
        let percent = Int((active.fractionComplete * 100).rounded())
        // "Separating speakers" — the phase name with the trailing ellipsis
        // stripped; the percent lives under the bar instead.
        let title = active.baseName.trimmingCharacters(in: CharacterSet(charactersIn: "…."))
        return ContentUnavailableView {
            Label(title, systemImage: "waveform")
        } description: {
            VStack(spacing: Theme.Spacing.group) {
                ProgressView(value: active.fractionComplete)
                    .tint(Theme.ink)
                    .frame(width: 200)
                Text("\(percent)%")
                    .font(Theme.footnote)
                    .foregroundStyle(Theme.textSecondary)
                Text(NSLocalizedString("detail.transcript.leave_hint", comment: "You can leave this screen"))
            }
        } actions: {
            HStack(spacing: Theme.Spacing.m) {
                Button {
                    cancelTranscription(recording)
                } label: {
                    Text(NSLocalizedString("recorder.pause", comment: "Pause"))
                }
                .inkSecondary()
                Button {
                    stopTranscription(recording)
                } label: {
                    Text(NSLocalizedString("recorder.stop", comment: "Stop"))
                }
                .inkSecondary()
            }
        }
        .padding(.top, Theme.Spacing.xxl)
    }

    /// The last run failed: the error itself, a reassurance the audio is
    /// safe, a retry, and a link straight to the engine settings.
    private func transcriptionFailedState(_ recording: Recording) -> some View {
        let errorText = transcription?.transcriptionError(for: recording)?.errorDescription
            ?? NSLocalizedString("detail.transcript.failed.subtitle", comment: "")
        return ContentUnavailableView {
            Label {
                Text(NSLocalizedString("detail.transcript.failed.title", comment: ""))
            } icon: {
                Image(systemName: "exclamationmark.triangle")
                    .foregroundStyle(Theme.destructive)
            }
        } description: {
            Text("\(errorText) \(NSLocalizedString("detail.transcript.failed.hint", comment: "Audio is kept"))")
        } actions: {
            Button {
                startTranscription(recording)
            } label: {
                Text(NSLocalizedString("detail.try_again", comment: "Try again"))
            }
            .inkProminent()
            Button {
                presentedSheet = .transcriptionSettings
            } label: {
                Text(NSLocalizedString("detail.transcript.open_settings", comment: "Transcription settings"))
                    .foregroundStyle(Theme.link)
            }
            .buttonStyle(.plain)
        }
        .padding(.top, Theme.Spacing.xxl)
    }

    /// Shown per recording (like `diarizationWarningBanner` below) rather
    /// than only in `transcriptPlaceholder`: a meeting with several
    /// recordings shows the transcript tab's normal content the moment any
    /// *one* of them decodes cleanly, so a corrupted sibling would never
    /// reach that all-empty placeholder at all without its own banner here.
    var transcriptCorruptedBanner: some View {
        NoticeBanner(message: NSLocalizedString(
            "detail.transcript.corrupted_banner",
            comment: "This recording's transcript could not be loaded"
        ))
    }

    func diarizationWarningBanner(_ message: String) -> some View {
        NoticeBanner(message: message) {
            // The consent prompt lives here, not only in Settings. The neural
            // diarizer is the default, but it cannot download itself, and a user
            // who never opens Settings would silently keep the fallback engine
            // forever — the new default would reach nobody. This is the one
            // moment they can see the difference it would make.
            if settings.pipeline.diarizationEngine == .fluidAudio,
               !settings.pipeline.fluidAudioDiarizationModelsConsented {
                Button {
                    downloads.selectDiarizationEngine(.fluidAudio, settings: settings)
                } label: {
                    Text(NSLocalizedString(
                        "detail.download_diarization_models",
                        comment: "Download the speaker separation models"
                    ))
                    .font(Theme.footnoteEmphasized)
                }
                .inkProminent()
                .disabled(downloads.isDownloading)
            }
        }
    }

    /// Says a transcript was made while recording, so its missing speakers read
    /// as a first version rather than as a result, and offers the full run.
    @ViewBuilder
    func liveTranscriptBanner(for recording: Recording) -> some View {
        if recording.transcript?.pipelineReport?.isLive == true, transcription?.isTranscribing(recording) != true {
            NoticeBanner(message: NSLocalizedString(
                "detail.transcript.live_banner",
                comment: "Transcript made while recording, without speakers"
            )) {
                Button {
                    pendingRetranscribe = recording
                } label: {
                    Text(NSLocalizedString("detail.retranscribe", comment: "Re-transcribe"))
                        .font(Theme.footnoteEmphasized)
                }
                .inkSecondary()
            }
        }
    }

    /// "Completed with warnings" for `recording`'s durable `PipelineReport`
    /// (H5 PR 13) — distinct from `diarizationWarningBanner` above, which is
    /// transient in-memory state for the run that just finished. This reads
    /// from what was actually persisted, so it still shows after navigating
    /// away and back, or for a transcript from an earlier session. Correction
    /// is the one stage cheap enough to retry in isolation (see
    /// `TranscriptionCoordinator.retryCorrection`); every other warning falls
    /// back to the existing full re-transcribe confirmation.
    @ViewBuilder
    func pipelineWarningsBanner(for recording: Recording) -> some View {
        if let report = recording.transcript?.pipelineReport, report.hasWarnings {
            NoticeBanner(message: String(
                format: NSLocalizedString(
                    "detail.transcript.warnings_banner",
                    comment: "Completed with warnings in: %@"
                ),
                report.warnings.map { $0.stage.displayName }.joined(separator: ", ")
            )) {
                HStack(spacing: Theme.Spacing.s) {
                    if report.warnings.contains(where: { $0.stage == .correction }) {
                        let isRetrying = transcription?.correctionRetryIDs.contains(recording.id) == true
                        Button {
                            transcription?.retryCorrection(recording, language: meeting.language, config: settings.pipelineConfiguration)
                        } label: {
                            if isRetrying {
                                ProgressView().controlSize(.small)
                            } else {
                                Text(NSLocalizedString("detail.retry_correction", comment: "Retry Correction"))
                                    .font(Theme.footnoteEmphasized)
                            }
                        }
                        .inkSecondary()
                        .disabled(isRetrying)
                    }
                    Button {
                        pendingRetranscribe = recording
                    } label: {
                        Text(NSLocalizedString("detail.retranscribe", comment: "Re-transcribe"))
                            .font(Theme.footnoteEmphasized)
                    }
                    .inkSecondary()
                }
            }
        }
    }
}
