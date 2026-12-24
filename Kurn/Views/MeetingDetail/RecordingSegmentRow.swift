//
//  RecordingSegmentRow.swift
//  Kurn
//
//  One recording in `MeetingDetailView`'s Audio tab: a play/pause well,
//  title + "time · duration" subtitle, a trailing transcription status, and
//  an actions menu (also the row's context menu) holding re-transcribe,
//  enhanced audio and delete. Playback controls live in the separate player
//  card under the section once the recording is loaded. Split out of
//  `MeetingDetailView.swift`; it reads everything from its parameters, so it
//  holds no meeting state of its own.
//

import KurnCore
import SwiftUI

struct RecordingSegmentRow: View {
    let recording: Recording
    let index: Int
    let player: AudioPlayerService
    let transcription: TranscriptionCoordinator?
    let enhancement: PlaybackEnhancementViewModel
    @Binding var pendingRetranscribe: Recording?
    let onTogglePlay: () -> Void
    let onToggleEnhancement: () -> Void
    let onCancelTranscription: () -> Void
    let onStopTranscription: () -> Void
    let onStartTranscription: () -> Void
    let onRetryCaptureRecovery: () -> Void
    let deleteFocus: AccessibilityFocusState<MeetingDetailView.DeleteFocus?>.Binding
    let onRequestDelete: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var isLoaded: Bool { player.loadedFileName == recording.fileName }
    private var isTranscribing: Bool { transcription?.isTranscribing(recording) == true }
    private var isCancelling: Bool { transcription?.isCancelling(recording) == true }
    private var phase: TranscriptionPhase? { transcription?.phase(for: recording) }
    private var postTranscriptionPhase: PostTranscriptionPhase? { transcription?.postTranscriptionPhase(for: recording) }
    private var enhancementProgress: Double? { enhancement.progress(for: recording) }
    private var isEnhancing: Bool { enhancementProgress != nil }
    private var isTranscribed: Bool { recording.transcriptionStatus == .done && recording.transcript?.segments.isEmpty == false }

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) {
                    recordingDetails
                    HStack(spacing: 12) {
                        playWell
                        Spacer(minLength: 0)
                        trailingControls
                    }
                }
            } else {
                HStack(spacing: 12) {
                    playWell
                    recordingDetails.layoutPriority(1)
                    trailingControls.fixedSize()
                }
            }
        }
        .padding(.vertical, 4)
        .contextMenu { menuItems }
    }

    private var recordingDetails: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(String(format: NSLocalizedString("detail.recording_n", comment: ""), index + 1))
                .font(Theme.body)
                .foregroundStyle(Theme.textPrimary)
            if isTranscribing {
                Text(transcribingStatus)
                    .font(Theme.footnote)
                    .foregroundStyle(Theme.textSecondary)
                ProgressView(value: (phase ?? .preparing).fractionComplete)
                    .tint(Theme.ink)
            } else {
                Text(subtitle)
                    .font(Theme.footnote)
                    .foregroundStyle(Theme.textSecondary)
                statusLine
            }
        }
        .accessibilityElement(children: .combine)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var trailingControls: some View {
        HStack(spacing: 8) {
            trailingStatus
            actionsMenu
        }
    }

    // MARK: - Leading

    private var playWell: some View {
        Button { onTogglePlay() } label: {
            ZStack {
                Circle().fill(Theme.fill).frame(width: 36, height: 36)
                if recording.isCaptureInProgress {
                    Image(systemName: "record.circle")
                        .foregroundStyle(Theme.record)
                } else if !recording.isReadyForConsumption {
                    Image(systemName: "waveform.badge.exclamationmark")
                        .foregroundStyle(Theme.warning)
                } else if isEnhancing {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .controlSize(.small)
                } else {
                    Image(systemName: (isLoaded && player.isPlaying) ? "pause.fill" : "play.fill")
                        .foregroundStyle(Theme.ink)
                }
            }
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isEnhancing || !recording.isReadyForConsumption)
        .accessibilityIdentifier("detail.recording.play")
        .accessibilityLabel(
            recording.isCaptureInProgress
                ? NSLocalizedString("detail.recording_in_progress", comment: "Recording in progress")
                : !recording.isReadyForConsumption
                ? NSLocalizedString("detail.recording_recovery_needed", comment: "Recording needs recovery")
                : (isEnhancing
                    ? NSLocalizedString("detail.enhancing_audio", comment: "Enhancing audio")
                    : ((isLoaded && player.isPlaying)
                        ? NSLocalizedString("detail.pause_recording", comment: "Pause recording")
                        : NSLocalizedString("detail.play_recording", comment: "Play recording")))
        )
    }

    /// "<time> · <duration>", plus " · not transcribed" while the recording
    /// has no transcript.
    private var subtitle: String {
        var text = "\(recording.recordedAt.shortTime) · \(recording.duration.clockDisplay)"
        // `.failed` already carries "Transcription failed" as its status
        // line; doubling it with "not transcribed" is just noise.
        if recording.transcriptionStatus != .done && recording.transcriptionStatus != .failed {
            text += " · \(NSLocalizedString("detail.recording.not_transcribed", comment: "not transcribed"))"
        }
        return text
    }

    /// The one status line under the subtitle: capture running, recovery
    /// needed, transcription/post-transcription work, or enhancement progress.
    @ViewBuilder
    private var statusLine: some View {
        if recording.isCaptureInProgress {
            Text(NSLocalizedString("detail.recording_in_progress", comment: "Recording in progress"))
                .font(Theme.caption2)
                .foregroundStyle(Theme.record)
        } else if !recording.isReadyForConsumption {
            Text(NSLocalizedString(
                "detail.recording_recovery_message",
                comment: "The recording is preserved but unavailable until recovery succeeds"
            ))
            .font(Theme.caption2)
            .foregroundStyle(Theme.warning)
        } else if let postTranscriptionPhase {
            HStack(spacing: 6) {
                ProgressView()
                    .progressViewStyle(.circular)
                    .controlSize(.mini)
                Text(postTranscriptionPhase.displayName)
                    .font(Theme.caption2)
                    .foregroundStyle(Theme.textTertiary)
            }
        } else if let report = transcription?.postTranscriptionReport(for: recording) {
            PostTranscriptionResultLine(report: report, onSeen: {
                transcription?.markPostTranscriptionSeen(for: recording)
            }, claimAnnouncement: {
                transcription?.claimPostTranscriptionAnnouncement(for: recording)
            })
        } else if !isLoaded, let enhancementProgress {
            EnhancementProgressView(progress: enhancementProgress)
        } else {
            transcriptionResultLine
        }
    }

    /// OF2.4: the row's transcription result, decided by `RecordingStatusLine`
    /// so a failure says why and what to do, a resume says which attempt, and a
    /// finish with fallbacks says so here as well as in the transcript banner.
    @ViewBuilder
    private var transcriptionResultLine: some View {
        switch RecordingStatusLine.decide(
            status: recording.transcriptionStatus,
            automaticResumeAttempts: recording.automaticResumeAttempts,
            maximumAttempts: TranscriptionCoordinator.maxAutomaticResumeAttemptsWithoutProgress,
            error: transcription?.transcriptionError(for: recording),
            persistedFailureCode: transcription?.failureCode(for: recording),
            warningCount: recording.transcript?.pipelineReport?.warnings.count ?? 0
        ) {
        case .none:
            if recording.transcriptionStatus == .pending {
                Text(NSLocalizedString("meetings.status.queued", comment: "Queued to resume"))
                    .font(Theme.footnote)
                    .foregroundStyle(Theme.textSecondary)
            }
        case .queued(let attempt, let total):
            Text(String(format: NSLocalizedString("meetings.status.queued_attempt", comment: "Queued to resume, attempt n of m"), attempt, total))
                .font(Theme.footnote)
                .foregroundStyle(Theme.textSecondary)
        case .failed(let code, let action):
            VStack(alignment: .leading, spacing: 2) {
                Text(failureText)
                    .font(Theme.footnote)
                    .foregroundStyle(Theme.destructive)
                // After a relaunch only the fixed code survives, not the sentence.
                if let code, transcription?.transcriptionError(for: recording) == nil {
                    Text(String(format: NSLocalizedString("meetings.status.failed_code", comment: "Failure code kept after a relaunch"), code))
                        .font(Theme.caption2)
                        .foregroundStyle(Theme.textSecondary)
                }
                if let action {
                    Text(NSLocalizedString("meetings.status.next.\(action.rawValue)", comment: "Suggested next step after a failed transcription"))
                        .font(Theme.caption2)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
        case .completedWithWarnings(let count):
            Text(String(format: NSLocalizedString("meetings.status.completed_with_warnings", comment: "Finished with fallbacks"), count))
                .font(Theme.footnote)
                .foregroundStyle(Theme.warning)
        }
    }

    private var failureText: String {
        guard let reason = transcription?.transcriptionError(for: recording)?.errorDescription else {
            return NSLocalizedString("meetings.status.transcription_failed", comment: "Transcription failed")
        }
        return String(format: NSLocalizedString("meetings.status.failed_reason", comment: "Transcription failed: reason"), reason)
    }

    /// "<phase>… <overall %>": the phase's base name (which already carries
    /// its ellipsis) plus the single `fractionComplete` percent.
    private var transcribingStatus: String {
        let active = phase ?? .preparing
        return "\(active.baseName) \(Int((active.fractionComplete * 100).rounded()))%"
    }

    // MARK: - Trailing status

    @ViewBuilder
    private var trailingStatus: some View {
        if recording.isCaptureInProgress {
            EmptyView()
        } else if !recording.isReadyForConsumption {
            Button {
                onRetryCaptureRecovery()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(Theme.footnoteEmphasized)
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 30, height: 30)
                    .background(Theme.fill, in: Circle())
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(NSLocalizedString("detail.retry_recovery", comment: "Retry recording recovery"))
        } else if isTranscribing {
            if isCancelling {
                ProgressView()
                    .progressViewStyle(.circular)
                    .controlSize(.small)
            } else {
                Button {
                    onCancelTranscription()
                } label: {
                    Image(systemName: "pause.fill")
                        .font(Theme.footnoteEmphasized)
                        .foregroundStyle(Theme.textSecondary)
                        .frame(width: 30, height: 30)
                        .background(Theme.fill, in: Circle())
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(NSLocalizedString("detail.cancel_transcription", comment: "Pause transcription"))
            }
        } else if recording.transcriptionStatus == .pending {
            // Interrupted mid-run with a checkpoint; tapping resumes right
            // away instead of waiting for the next foreground pass.
            Button {
                onStartTranscription()
            } label: {
                Image(systemName: "play.fill")
                    .font(Theme.footnoteEmphasized)
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 30, height: 30)
                    .background(Theme.fill, in: Circle())
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(NSLocalizedString("detail.resume_transcription", comment: "Resume transcription"))
        } else if recording.transcriptionStatus == .done {
            Image(systemName: "checkmark.circle")
                .foregroundStyle(Theme.success)
                .accessibilityLabel(NSLocalizedString("status.done", comment: "Transcribed"))
        } else if recording.transcriptionStatus == .failed {
            Button {
                onStartTranscription()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(Theme.footnoteEmphasized)
                    .foregroundStyle(Theme.ink)
                    .frame(width: 30, height: 30)
                    .background(Theme.fill, in: Circle())
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(NSLocalizedString("detail.recording.try_again", comment: "Try again"))
            .accessibilityIdentifier("recording.retry")
        } else if recording.transcriptionStatus == .inProgress {
            // Persisted `.inProgress` but not actually running in this
            // process (a stale row awaiting the next recovery sweep, which
            // moves it to `.pending` to resume or `.failed` to retry).
            // Show the honest badge without a dead start button.
            StatusBadge(status: .inProgress)
        } else {
            Button {
                onStartTranscription()
            } label: {
                Text(NSLocalizedString("detail.transcribe", comment: "Transcribe"))
                    .font(Theme.footnoteEmphasized)
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 30)
                    .background(Theme.fill, in: Capsule())
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Actions menu / context menu

    private var actionsMenu: some View {
        Menu {
            menuItems
        } label: {
            Image(systemName: "ellipsis.circle")
                .foregroundStyle(Theme.ink)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(NSLocalizedString("detail.recording.actions", comment: "Recording actions"))
        .accessibilityIdentifier("recording.actions")
        .accessibilityFocused(deleteFocus, equals: .recording(recording.id))
    }

    /// Shared by the trailing ⋯ menu and the long-press context menu.
    @ViewBuilder
    private var menuItems: some View {
        if isTranscribed {
            Button {
                pendingRetranscribe = recording
            } label: {
                Label(NSLocalizedString("detail.retranscribe", comment: "Re-transcribe"), systemImage: "arrow.clockwise")
            }
        }
        Toggle(isOn: Binding(
            get: { isLoaded && player.isPlayingEnhanced },
            set: { _ in onToggleEnhancement() }
        )) {
            Label(NSLocalizedString("detail.playback_enhancement", comment: "Enhanced audio"), systemImage: "wand.and.stars")
        }
        .disabled(!recording.isReadyForConsumption || isEnhancing)
        Divider()
        Button(role: .destructive) {
            onRequestDelete()
        } label: {
            Label(NSLocalizedString("detail.recording.delete", comment: "Delete recording"), systemImage: "trash")
        }
    }
}

extension View {
    /// Confirmation dialog before deleting a recording — reached from the
    /// row's ⋯ menu, its long-press context menu, and the swipe action, so
    /// all three ask once at the root of `MeetingDetailView`.
    func recordingDeleteDialog(
        pending: Binding<Recording?>,
        recordings: [Recording],
        onConfirm: @escaping (Recording) -> Void,
        onCancel: @escaping (Recording) -> Void
    ) -> some View {
        let index = recordings.firstIndex { $0.id == pending.wrappedValue?.id }
        return kurnDialog(
            isPresented: Binding(
                get: { pending.wrappedValue != nil },
                set: { if !$0 { pending.wrappedValue = nil } }
            ),
            iconSystemName: "trash.circle.fill",
            iconTint: Theme.destructive,
            title: index.map {
                String(format: NSLocalizedString("detail.recording.delete_confirm.numbered", comment: "Delete recording N?"), $0 + 1)
            } ?? NSLocalizedString("detail.recording.delete_confirm.title", comment: "Delete recording confirmation"),
            message: NSLocalizedString("detail.recording.delete_confirm.message", comment: "Delete recording message"),
            primaryTitle: NSLocalizedString("detail.recording.delete", comment: "Delete recording"),
            primaryRole: .destructive,
            primaryAction: {
                guard let recording = pending.wrappedValue else { return }
                onConfirm(recording)
            },
            secondaryTitle: NSLocalizedString("common.cancel", comment: "Cancel"),
            secondaryAction: {
                if let recording = pending.wrappedValue { onCancel(recording) }
            }
        )
    }
}
