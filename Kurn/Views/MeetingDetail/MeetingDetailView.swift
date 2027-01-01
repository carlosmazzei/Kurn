//
//  MeetingDetailView.swift
//  Kurn
//
//  The hub for one meeting, with Recordings / Transcript / Summary / Chat
//  and the independently enabled Knowledge mode. Recordings can be played and
//  transcribed; the transcript is speaker-filterable; the summary is generated
//  by the configured AI provider. Sharing exports a structured Markdown file.
//

import SwiftData
import KurnCore
import QuickLook
import SwiftUI
import UniformTypeIdentifiers

struct MeetingDetailView: View {
    @Bindable var meeting: Meeting
    /// Scoped to this meeting so the recordings list refreshes on every
    /// context save — see `MeetingTimeline`
    /// for why `meeting.recordings` itself isn't used.
    @Query var queriedRecordings: [Recording]

    @Environment(\.modelContext) var modelContext
    @Environment(\.dynamicTypeSize) var dynamicTypeSize
    @Environment(AppSettings.self) var settings
    /// Only for the diarization-model prompt in the transcript's warning banner.
    @Environment(ModelDownloadController.self) var downloads
    /// Shared, app-wide transcription coordinator (injected from `KurnApp`). Using
    /// the same instance the foreground resume pass uses means a run it restarted
    /// shows here as in-progress with live progress, instead of a stale badge.
    @Environment(TranscriptionCoordinator.self) private var sharedTranscription
    /// Shared summary generation/translation state, so a summary still
    /// running shows its progress when this screen is reopened.
    @Environment(SummaryViewModel.self) private var sharedSummaries
    /// Shared by all detail screens so a long enhancement remains observable
    /// across back-navigation instead of being orphaned with the old view.
    @Environment(PlaybackEnhancementViewModel.self) var enhancement
    /// Explicit per-meeting knowledge compiles ("Update knowledge"); the tab's
    /// progress row reads `progress(for:)` off the same coordinator.
    @Environment(KnowledgeCompilationCoordinator.self) var knowledgeCompilation
    /// The app-wide recording session "Add segment" starts (or re-opens, when
    /// a recording is already running minimized).
    @Environment(RecordingSessionController.self) private var recordingSession
    /// Per-meeting memory of the last chosen tab; optional so previews work.
    @Environment(MeetingDetailTabMemory.self) private var tabMemory: MeetingDetailTabMemory?
    /// Not `private` — `MeetingDetailDialogs.swift` pops the detail after
    /// the delete-meeting confirm.
    @Environment(\.dismiss) var dismiss

    typealias Tab = MeetingDetailMode

    @State var playback = MeetingPlaybackViewModel()
    /// Optional passthroughs, so a preview or test host without the
    /// environment objects renders instead of trapping.
    var transcription: TranscriptionCoordinator? { sharedTranscription }
    var summaries: SummaryViewModel? { sharedSummaries }
    /// This screen's own action failures (delete, rename). Kept
    /// here rather than written into a shared coordinator's `error`, which
    /// would surface on whichever screen happens to observe it next. Not
    /// `private` — the `MeetingDetail*` extensions set it.
    @State var actionError: AppError?
    /// The first transcription failure among this meeting's own recordings
    /// (H9 PR 21) — `transcription` is one app-wide shared instance, so this screen
    /// must only ever surface an error that actually belongs to a recording
    /// it's showing, never a different meeting's background transcription
    /// failure. Dismissing clears just that recording's slot: if another of
    /// this meeting's recordings also has a queued failure, the next `get`
    /// picks it up automatically.
    private var transcriptionErrorBinding: Binding<AppError?> {
        Binding(
            get: {
                guard let transcription else { return nil }
                return queriedRecordings.lazy.compactMap { transcription.transcriptionError(for: $0) }.first
            },
            set: { newValue in
                guard newValue == nil, let transcription else { return }
                if let recording = queriedRecordings.first(where: { transcription.transcriptionError(for: $0) != nil }) {
                    transcription.clearTranscriptionError(for: recording)
                }
            }
        )
    }
    /// Not `private` — `MeetingDetailToolbar.swift` reads it for the menu.
    @State var tab: Tab = .summary
    @State private var tabInitialized = false
    @State var meetingKnowledge = MeetingKnowledgeViewModel()
    /// Not `private` — `MeetingDetailActions.updateKnowledge()` bumps it after
    /// a compile so the Knowledge tab's fact list re-reads the store.
    @State var knowledgeRefresh = 0

    /// The Documents section's state. Not `private` —
    /// `MeetingDetailAttachments.swift` and the toolbar need it.
    @State var attachments = MeetingAttachmentsViewModel()
    /// "Import audio" state (the Audio tab and the overflow menu).
    @State var audioImport = MeetingAudioImportViewModel()
    /// The sheet the person opened. Not `private` — the `MeetingDetail*` extensions set it.
    @State var presentedSheet: MeetingDetailSheet?
    /// The files an export just wrote, for the system share sheet.
    @State var shareItem: ShareItem?
    /// Which of `meeting.summaries` is currently shown in the Summary tab.
    /// Falls back to the newest summary when nil or no longer present.
    @State var selectedSummaryID: UUID?
    /// Set when the user picks "Delete" on a summary chip; drives the
    /// confirmation dialog.
    @State var pendingDeleteSummary: Summary?
    /// Set when the user taps redo on a transcribed recording; drives the
    /// per-segment re-transcription confirmation dialog.
    @State var pendingRetranscribe: Recording?
    /// Set from a recording row's actions menu, context menu or swipe action;
    /// drives the delete-recording confirmation dialog.
    @State var pendingDeleteRecording: Recording?
    @AccessibilityFocusState var deleteFocus: DeleteFocus?
    enum DeleteFocus: Hashable {
        case attachment(UUID)
        case addAttachment
        case recording(UUID)
        case addRecording
        case more
    }
    /// Set when the user picks "Re-transcribe all" from the menu. Not
    /// `private` — `MeetingDetailToolbar.swift` needs it.
    @State var pendingRetranscribeAll = false
    @State var tagging = MeetingAutoTaggingViewModel()
    /// Drives the delete-meeting confirmation from the overflow menu.
    @State var pendingDeleteMeeting = false
    private let showSavedCapture: Bool

    init(meeting: Meeting, showSavedCapture: Bool = false) {
        self.meeting = meeting
        self.showSavedCapture = showSavedCapture
        let meetingID = meeting.id
        _queriedRecordings = Query(
            filter: #Predicate<Recording> { $0.meeting?.id == meetingID },
            sort: \Recording.recordedAt
        )
    }

    var body: some View {
        detailOverlays(base)
    }

    /// The screen itself — split from `detailOverlays` so neither half of
    /// the modifier chain is one giant expression for the type-checker
    /// (CI's slower compiler timed out here).
    private var base: some View {
        VStack(spacing: 0) {
            if !dynamicTypeSize.isAccessibilitySize { detailHeader }
            tabContent
        }
        // The summary/transcript/wiki tabs read on the white "paper" surface;
        // Audio sits on the app background like the list it is.
        .background((tab == .recordings ? Theme.background : Theme.readingBackground).ignoresSafeArea())
        .navigationTitle(meeting.title)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            // While the summary is being read aloud, the floating read-aloud
            // bar takes over the Ask bar's spot — and it stays up after a
            // failure (phase idle + error) so the error text can be seen and
            // dismissed instead of vanishing with the bar.
            if let item = readAloudItem,
               ReadAloudController.shared.phase(for: item.id) != .idle
                 || ReadAloudController.shared.error(for: item.id) != nil {
                ReadAloudBar(item: item)
            } else {
                AskBar { presentedSheet = .ask }
            }
        }
        .sheet(item: $presentedSheet, content: sheetContent)
        .onAppear(perform: applyInitialTab)
        .onChange(of: tab) { _, newTab in
            tabMemory?.set(newTab, for: meeting.id)
        }
        // Lets an outside actor (the meetings list, after a recording saved
        // into this meeting) flip the tab live: the memory is the only
        // channel reaching a detail already on screen. `tab`'s own onChange
        // writes the same value back, so this never loops.
        .onChange(of: tabMemory?.tab(for: meeting.id)) { _, remembered in
            if let remembered, remembered != tab,
               Tab.visible(knowledgeEnabled: settings.knowledgeEnabled).contains(remembered) {
                tab = remembered
            }
        }
        .background {
            if settings.knowledgeEnabled {
                MeetingKnowledgeRefreshDriver(meetingID: meeting.id, model: meetingKnowledge, refreshID: knowledgeRefresh)
            }
        }
        .onChange(of: settings.knowledgeEnabled) { _, enabled in
            meetingKnowledge.invalidate()
            if !enabled, tab == .knowledge { tab = .summary }
        }
        .toolbar { toolbarContent }
        .modelDownloadAlerts(downloads, settings: settings)
    }

    /// Sheets, alerts and confirmation dialogs layered over `base` — the
    /// second half of the split that keeps `body` under the CI type-check
    /// budget.
    private func detailOverlays(_ content: some View) -> some View {
        content
            .onDisappear { playback.player.stop(); meetingKnowledge.invalidate() }
            .readAloudCoordination(player: playback.player, meetingID: meeting.id, isRecording: recordingSession.isActive)
            .errorAlert(Binding(get: { enhancement.error }, set: { enhancement.error = $0 }))
            .sheet(item: $shareItem) { item in ActivityView(items: item.urls) }
            .fileImporter(
                isPresented: $attachments.isShowingImporter,
                allowedContentTypes: [.pdf],
                allowsMultipleSelection: true
            ) { result in
                Task { await attachments.importPicked(result, into: meeting, context: modelContext) }
            }
            .quickLookPreview($attachments.previewURL)
            .audioImporter(
                audioImport, into: meeting, context: modelContext,
                bitRate: settings.capture.audioQuality.bitRate
            )
            .errorAlert($attachments.error)
            .errorAlert($audioImport.error)
            .errorAlert(transcriptionErrorBinding, onOpenNetworkSettings: { presentedSheet = .transcriptionSettings })
            .errorAlert($tagging.error)
            .errorAlert($playback.error)
            .errorAlert($actionError)
            .errorAlert(Binding(get: { summaries?.error }, set: { summaries?.error = $0 }))
            .errorAlert(Binding(get: { transcription?.error }, set: { transcription?.error = $0 }))
            .sheet(item: $tagging.suggestion) { suggestion in
                AutoTagConfirmView(
                    meeting: meeting,
                    suggestion: suggestion,
                    onApply: { tagging.apply($0, to: meeting, context: modelContext) }
                )
            }
            .sheet(item: crossMeetingMatchBinding, content: crossMeetingMatchSheetContent)
            .detailRetranscribeDialog(pending: $pendingRetranscribe) { retranscribe($0) }
            .detailDeleteSummaryDialog(pending: $pendingDeleteSummary) { deleteSummary($0) }
            .detailDeleteMeetingDialog(
                isPresented: $pendingDeleteMeeting,
                meetingTitle: meeting.title,
                onConfirm: deleteMeetingAndDismiss,
                onCancel: { deleteFocus = .more }
            )
            .recordingDeleteDialog(
                pending: $pendingDeleteRecording,
                recordings: timeline.recordings,
                onConfirm: deleteRecording,
                onCancel: { deleteFocus = .recording($0.id) }
            )
            .attachmentDeleteDialog(
                attachments: attachments,
                onConfirm: confirmAttachmentDelete,
                onCancel: cancelAttachmentDelete
            )
            .detailRetranscribeAllDialog(isPresented: $pendingRetranscribeAll, onConfirm: retranscribeAll)
    }

    private func applyInitialTab() {
        guard !tabInitialized else { return }
        tabInitialized = true
        tab = Tab.initial(
            remembered: tabMemory?.tab(for: meeting.id),
            knowledgeEnabled: settings.knowledgeEnabled,
            hasSummary: meeting.latestSummary != nil,
            hasTranscript: timeline.hasTranscript
        )
    }

    // MARK: - Tab content

    @ViewBuilder
    private var tabContent: some View {
        switch tab {
        case .recordings:
            recordingsList
        case .transcript:
            ScrollView {
                scrollableDetailHeader
                transcriptTab.padding(.horizontal, Theme.Spacing.screen).padding(.top, Theme.Spacing.l).padding(.bottom, Theme.Spacing.xxl)
            }
        case .summary:
            ScrollView {
                scrollableDetailHeader
                SummaryTab(
                    meeting: meeting,
                    settings: settings,
                    isSummarizing: summaries?.isSummarizing == true,
                    isTranslatingSummary: summaries?.isTranslatingSummary == true,
                    translationTargetLanguage: summaries?.translationTargetLanguage,
                    summaryProgress: summaries?.summaryProgress,
                    summaryFellBackToStaged: summaries?.summaryFellBackToStaged == true,
                    summaryWordsReceived: summaries?.summaryWordsReceived,
                    summaryDraft: summaries?.summaryDraft ?? "",
                    summaryRequestStartedAt: summaries?.summaryRequestStartedAt,
                    selectedSummaryID: selectedSummaryID,
                    hasAnyTranscript: timeline.hasTranscript,
                    onGenerate: { generateSummary() },
                    onGoToAudio: { tab = .recordings },
                    onCancel: { cancelSummary() },
                    onSelectSummary: { selectedSummaryID = $0.id },
                    onDeleteSummary: { pendingDeleteSummary = $0 },
                    onTranslateSummary: { presentedSheet = .translate($0) },
                    onCancelTranslateSummary: { cancelTranslateSummary() },
                    onCompare: { presentedSheet = .compareSummaries },
                    onShare: { presentedSheet = .share(.summary) },
                    onCopySummary: { MeetingPasteboard.copy(SummaryService.markdownText(from: $0.sections)) },
                    onShowPhoto: timeline.photos.isEmpty ? nil : { showPhoto(atMeetingRelativeTime: $0) }
                )
                .padding(.horizontal, Theme.Spacing.screen).padding(.top, Theme.Spacing.l).padding(.bottom, Theme.Spacing.xxl)
            }
            .onChange(of: meeting.summaries.count) { _, _ in
                selectedSummaryID = meeting.latestSummary?.id
            }
        case .knowledge:
            if settings.knowledgeEnabled {
                MeetingKnowledgeView(meeting: meeting, state: meetingKnowledge.presentation(for: meeting.id),
                    hasTranscript: timeline.hasTranscript, header: { scrollableDetailHeader }, onRefresh: {
                        meetingKnowledge.invalidate()
                        knowledgeRefresh += 1
                    }, onSeek: seekEvidence)
            }
        }
    }

    /// Tap on a `[m:ss]` cited in a chat answer: play the recording it falls in from there.
    func jumpToTime(_ absolute: TimeInterval) {
        guard let position = timeline.position(at: absolute) else { return }
        tab = .transcript
        seek(position.recording, to: position.time)
    }

    // MARK: - Audio tab (grouped list on the app background)

    private var recordingsList: some View {
        List {
            if dynamicTypeSize.isAccessibilitySize {
                detailHeader.clearListRow(insets: EdgeInsets())
            }
            if showSavedCapture {
                Label(NSLocalizedString("recorder.saved_announcement", comment: "Recording saved"), systemImage: "checkmark.circle")
                    .font(Theme.footnote)
                    .foregroundStyle(Theme.textPrimary)
                    .accessibilityIdentifier("detail.recording_saved")
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            Text(NSLocalizedString("detail.recordings", comment: "Recordings")).cardSectionHeader()
            // Recordings and the "add" row form one card group; each row draws
            // its own surface so a swiped card moves whole.
            let recordings = timeline.recordings
            let rowCount = recordings.count + 2
            ForEach(Array(recordings.enumerated()), id: \.element.id) { index, recording in
                RecordingSegmentRow(
                    recording: recording,
                    index: index,
                    player: playback.player,
                    transcription: transcription,
                    enhancement: enhancement,
                    pendingRetranscribe: $pendingRetranscribe,
                    onTogglePlay: { togglePlay(recording) },
                    onToggleEnhancement: { toggleEnhancement(recording) },
                    onCancelTranscription: { cancelTranscription(recording) },
                    onStopTranscription: { stopTranscription(recording) },
                    onStartTranscription: { startTranscription(recording) },
                    onRetryCaptureRecovery: { retryCaptureRecovery(recording) },
                    deleteFocus: $deleteFocus,
                    onRequestDelete: { pendingDeleteRecording = recording }
                )
                .swipeableCardRow(position: .init(index: index, count: rowCount))
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) { pendingDeleteRecording = recording } label: {
                        Label(NSLocalizedString("common.delete", comment: "Delete"), systemImage: "trash")
                    }
                }
            }
            addRecordingRow
                .swipeableCardRow(position: .init(index: rowCount - 2, count: rowCount))
            importAudioRow
                .swipeableCardRow(position: .init(index: rowCount - 1, count: rowCount))

            if let loaded = loadedRecording {
                // A gap, so the player reads as its own card and not as a
                // continuation of the Recordings group.
                Color.clear
                    .frame(height: 12)
                    .accessibilityHidden(true)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets())
                playerCard(loaded)
                    .swipeableCardRow(position: .only)
            }

            photosSection
            attachmentsSection
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    // MARK: - Section picker

    /// These are view modes of one meeting, not top-level
    /// destinations, so they get a segmented control rather than a bottom bar —
    /// which leaves the bottom edge free for the floating Ask bar.
    var sectionPicker: some View {
        Picker(NSLocalizedString("detail.section", comment: "Meeting section"), selection: $tab) {
            ForEach(Tab.visible(knowledgeEnabled: settings.knowledgeEnabled), id: \.self) { value in
                Image(systemName: value.systemImage)
                    .accessibilityLabel(value.title)
                    .accessibilityIdentifier("tab.\(value)")
                    .tag(value)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }

    // MARK: - Shared bits

    func placeholder(icon: String, title: String, subtitle: String) -> some View {
        VStack(spacing: Theme.Spacing.group) {
            Image(systemName: icon).font(Theme.heroGlyph).foregroundStyle(Theme.textTertiary)
                .accessibilityHidden(true)
            Text(title).font(Theme.headline).foregroundStyle(Theme.textPrimary)
            Text(subtitle).font(Theme.subheadline).foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity).padding(.top, 60)
    }
}

private extension MeetingDetailView {
    /// The recording currently loaded into the player, if any — drives the
    /// grouped player card under the Recordings section.
    var loadedRecording: Recording? {
        guard let fileName = playback.player.loadedFileName else { return nil }
        return timeline.recordings.first { $0.fileName == fileName }
    }

    /// Elapsed/remaining, the scrub slider and the transport row for the
    /// recording being played — playback logic stays in `MeetingPlaybackViewModel`.
    func playerCard(_ recording: Recording) -> some View {
        MeetingPlayerCard(
            player: playback.player,
            recordingDuration: recording.duration,
            enhancementProgress: enhancement.progress(for: recording),
            onTogglePlay: { togglePlay(recording) },
            onToggleEnhancement: { toggleEnhancement(recording) }
        )
    }

    /// Last row of the Recordings group: starts a new segment, or — while a
    /// recording runs minimized — says so and re-opens it, since a second
    /// capture cannot start alongside it.
    var addRecordingRow: some View {
        Button { recordingSession.begin(meeting: meeting) } label: {
            HStack(spacing: Theme.Spacing.s) {
                Image(systemName: recordingSession.isActive ? "waveform" : "plus")
                    .foregroundStyle(recordingSession.isActive ? Theme.record : Theme.link)
                    .accessibilityHidden(true)
                Text(addSegmentTitle)
                    .font(Theme.body)
                    .foregroundStyle(recordingSession.isActive ? Theme.record : Theme.link)
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .accessibilityHint(recordingSession.isActive
            ? NSLocalizedString("recorder.mini.hint", comment: "Opens the full recorder")
            : "")
        .accessibilityFocused($deleteFocus, equals: .addRecording)
    }

    var addSegmentTitle: String {
        if recordingSession.isRecording(into: meeting) {
            return NSLocalizedString("detail.recording_in_progress", comment: "Recording in progress")
        }
        if recordingSession.isActive {
            return NSLocalizedString("detail.open_active_recording", comment: "Another meeting is being recorded; opens it")
        }
        return NSLocalizedString("detail.recording.add", comment: "Add recording")
    }
}

/// Reads the player's position in its own body, so the ten position updates
/// a second redraw this card and not the whole meeting detail screen.
private struct MeetingPlayerCard: View {
    let player: AudioPlayerService
    let recordingDuration: TimeInterval
    let enhancementProgress: Double?
    let onTogglePlay: () -> Void
    let onToggleEnhancement: () -> Void

    var body: some View {
        SegmentPlaybackScrubber(
            currentTime: player.currentTime,
            duration: player.duration > 0 ? player.duration : recordingDuration,
            isPlaying: player.isPlaying,
            playbackRate: player.playbackRate,
            isEnhanced: player.isPlayingEnhanced,
            enhancementProgress: enhancementProgress,
            onSeek: { player.seek(to: $0) },
            onSkip: { player.skip(by: $0) },
            onTogglePlay: onTogglePlay,
            onCycleRate: { player.cycleRate() },
            onToggleEnhancement: onToggleEnhancement,
            onClose: { player.stop() }
        )
    }
}
