//
//  MeetingDetailTabs.swift
//  Kurn
//
//  Tab content split out of `MeetingDetailView` to keep that file under
//  SwiftLint's length limits: the speaker-attributed transcript tab (with inline
//  speaker renaming) and the AI summary tab.
//

import KurnCore
import SwiftUI

/// One recording's transcript. Owns the playhead so the player's 10 Hz
/// position reaches only `TranscriptPlayheadTracker`, never the rows.
private struct RecordingTranscriptSection: View {
    let recording: Recording
    /// Shows one person's lines; `nil` shows everyone's.
    let speaker: String?
    /// The language to read in, or `nil` to show the lines as transcribed.
    let readingLanguage: MeetingLanguage?
    let speakerStyles: [String: TranscriptSpeakerStyle]
    let player: AudioPlayerService
    let offset: TimeInterval
    let onSeek: (TimeInterval) -> Void
    let onShowPhoto: (MeetingPhoto) -> Void
    let onAddToGlossary: (TranscriptSegment) -> Void

    @State private var playhead = TranscriptPlayhead()
    @State private var reader = TranscriptReader()

    private var segments: [TranscriptSegment] {
        let lines = recording.transcript?.segments ?? []
        let shown = readingLanguage.map { reader.paragraphs(of: lines, language: $0) } ?? lines
        return shown.filter { speaker == nil || $0.speakerLabel == speaker }
    }

    var body: some View {
        let segments = self.segments
        TranscriptView(
            segments: segments,
            speakerStyles: speakerStyles,
            playhead: playhead,
            offset: offset,
            highlights: recording.highlights,
            photos: recording.photos,
            onSeek: onSeek,
            onShowPhoto: onShowPhoto,
            // A word is picked from the line it was heard in, not from a paragraph.
            onAddToGlossary: readingLanguage == nil ? onAddToGlossary : nil
        )
        .background(
            TranscriptPlayheadTracker(
                player: player, fileName: recording.fileName, segments: segments, playhead: playhead
            )
        )
    }
}

/// The only view that reads `player.currentTime` for the transcript.
private struct TranscriptPlayheadTracker: View {
    let player: AudioPlayerService
    let fileName: String
    let segments: [TranscriptSegment]
    let playhead: TranscriptPlayhead

    var body: some View {
        let time = player.loadedFileName == fileName ? player.currentTime : nil
        Color.clear
            .accessibilityHidden(true)
            .onChange(of: time, initial: true) { _, time in
                playhead.update(time: time, segments: segments)
            }
            .onChange(of: segments) { _, segments in
                playhead.update(time: time, segments: segments)
            }
    }
}

/// Transcript tab content: speaker filter chips + speaker-attributed bubbles +
/// inline speaker renaming.
struct TranscriptTab: View {
    let meeting: Meeting
    let recordings: [Recording]
    /// Paragraphs without hesitations in place of the lines as transcribed.
    let isReading: Bool
    let player: AudioPlayerService
    /// Computed by the parent from the meeting's *full* recordings list (not
    /// just `recordings` above, which is filtered to transcribed segments) —
    /// the offset accounts for every earlier recording, transcribed or not.
    let offsetFor: (Recording) -> TimeInterval
    let onSeek: (Recording, TimeInterval) -> Void
    let onRenameCommit: () -> Void
    let onAddToGlossary: (TranscriptSegment) -> Void
    var onDeletePhoto: ((MeetingPhoto) -> Void)?

    @State private var selectedSpeaker: String?
    @State private var presentedPhoto: MeetingPhoto?

    /// Labels that actually say something in the transcripts on screen.
    ///
    /// `meeting.speakers` can outlive them: a row the user has named is kept
    /// when a re-transcription stops producing its label, because deleting it
    /// would throw away what they typed (see `syncSpeakers`). Keeping it is the
    /// right call for the data and the wrong one for this view — it would render
    /// as a chip that filters to nothing and a row in a list of people who are
    /// not in the transcript.
    private var spokenLabels: Set<String> {
        var labels: Set<String> = []
        for recording in recordings {
            for segment in recording.transcript?.segments ?? [] {
                labels.insert(segment.speakerLabel)
            }
        }
        return labels
    }

    private var sortedSpeakers: [Speaker] {
        let spoken = spokenLabels
        return meeting.orderedSpeakers.filter { spoken.contains($0.label) }
    }

    var body: some View {
        // Read once: each of these walks every decoded segment.
        let speakers = sortedSpeakers
        let speakerStyles = TranscriptSpeakerStyle.styles(for: meeting.speakers)
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            if !speakers.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Theme.Spacing.s) {
                        FilterChip(title: NSLocalizedString("filter.all", comment: "All"),
                                   isSelected: selectedSpeaker == nil) { selectedSpeaker = nil }
                        ForEach(speakers) { speaker in
                            FilterChip(
                                title: speaker.displayName,
                                isSelected: selectedSpeaker == speaker.label,
                                tint: Color(hex: speaker.color)
                            ) {
                                selectedSpeaker = (selectedSpeaker == speaker.label) ? nil : speaker.label
                            }
                        }
                    }
                }
            }

            ForEach(recordings) { recording in
                RecordingTranscriptSection(
                    recording: recording,
                    speaker: selectedSpeaker,
                    readingLanguage: isReading ? meeting.language : nil,
                    speakerStyles: speakerStyles,
                    player: player,
                    offset: offsetFor(recording),
                    onSeek: { time in onSeek(recording, time) },
                    onShowPhoto: { presentedPhoto = $0 },
                    onAddToGlossary: onAddToGlossary
                )
            }

            if !speakers.isEmpty {
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    SectionLabel(NSLocalizedString("detail.participants", comment: "Participants"))
                    VStack(spacing: 0) {
                        ForEach(Array(speakers.enumerated()), id: \.element.id) { index, speaker in
                            SpeakerRow(speaker: speaker, onCommit: onRenameCommit)
                            if index < speakers.count - 1 {
                                RowSeparator(inset: .text)
                            }
                        }
                    }
                    .kurnGroup()
                    Text(NSLocalizedString("detail.speakers.note", comment: "Auto-detected note"))
                        .font(Theme.footnote).foregroundStyle(Theme.textSecondary)
                }
                .padding(.top, Theme.Spacing.s)
            }
        }
        .sheet(item: $presentedPhoto) { photo in
            PhotoViewerView(photo: photo, onDelete: onDeletePhoto == nil ? nil : { onDeletePhoto?(photo) })
        }
    }
}

/// Inline-editable speaker name with its color avatar, inside the grouped
/// Participants container (separators are drawn by the parent).
private struct SpeakerRow: View {
    @Bindable var speaker: Speaker
    let onCommit: () -> Void

    var body: some View {
        HStack(spacing: Theme.Spacing.group) {
            SpeakerAvatar(name: speaker.displayName, colorHex: speaker.color)
            TextField(speaker.label, text: $speaker.name).onSubmit(onCommit)
            Text(speaker.label).font(Theme.caption2).foregroundStyle(Theme.textTertiary)
        }
        .padding(.horizontal, Theme.Spacing.row)
        .padding(.vertical, Theme.Spacing.m)
    }
}

/// Summary tab content: a switcher across every generated summary (when more
/// than one exists), the selected summary's body, and a button to generate
/// another one (or an empty state when none exist yet).
/// Summary tab content: the summary bar (pill menu + Listen + page dots), the
/// selected summary rendered on paper, a discreet streaming state while a
/// summary is being written, and an empty state offering generation.
struct SummaryTab: View {
    let meeting: Meeting
    let settings: AppSettings
    let isSummarizing: Bool
    let isTranslatingSummary: Bool
    /// The language an in-flight translation targets, to label the inline
    /// progress line. `nil` whenever `isTranslatingSummary` is false.
    var translationTargetLanguage: MeetingLanguage?
    /// (stage, total) when a long transcript is summarized in parts; nil for
    /// single-pass summaries.
    var summaryProgress: (stage: Int, total: Int)?
    /// A single request was refused as too long, so the run moved to staged notes.
    var summaryFellBackToStaged = false
    /// Approximate words the model has streamed so far in the current
    /// request; nil until text starts arriving.
    var summaryWordsReceived: Int?
    /// The unformatted draft streaming in for the request in flight; empty
    /// before its first fragment.
    var summaryDraft = ""
    /// When the request in flight started, for the elapsed counter.
    var summaryRequestStartedAt: Date?
    /// Currently selected summary's id; falls back to the newest when nil or
    /// no longer present (e.g. it was just deleted).
    let selectedSummaryID: UUID?
    let hasAnyTranscript: Bool
    let onGenerate: () -> Void
    let onGoToAudio: () -> Void
    let onCancel: () -> Void
    let onSelectSummary: (Summary) -> Void
    let onDeleteSummary: (Summary) -> Void
    let onTranslateSummary: (Summary) -> Void
    let onCancelTranslateSummary: () -> Void
    let onCompare: () -> Void
    let onShare: () -> Void
    let onCopySummary: (Summary) -> Void
    /// Taps a section's photo reference chip; `nil` when the meeting has no
    /// photos, hiding the chip row entirely (see `SummaryView.onShowPhoto`).
    var onShowPhoto: ((TimeInterval) -> Void)?

    private var sortedSummaries: [Summary] {
        meeting.summaries.sorted { $0.createdAt > $1.createdAt }
    }

    private var selectedSummary: Summary? {
        sortedSummaries.first { $0.id == selectedSummaryID } ?? sortedSummaries.first
    }

    private var readAloudItem: ReadAloudItem? {
        selectedSummary.map { .summary($0, meeting: meeting) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            if isSummarizing || selectedSummary != nil {
                MeetingDetailSummaryBar(
                    meeting: meeting,
                    summaries: sortedSummaries,
                    selectedID: selectedSummary?.id,
                    isSummarizing: isSummarizing,
                    generatingTitle: generatingTitle,
                    onSelectSummary: onSelectSummary,
                    onGenerate: onGenerate,
                    onCompare: onCompare,
                    onTranslateSummary: onTranslateSummary,
                    onCopySummary: onCopySummary,
                    onShare: onShare,
                    onDeleteSummary: onDeleteSummary,
                    onCancel: onCancel,
                    listenItem: readAloudItem
                )
            }

            // Above the summary, not under it: a long summary pushed the line
            // below the fold and the translation looked like it did nothing.
            if isTranslatingSummary, let translationTargetLanguage {
                translatingRow(to: translationTargetLanguage)
            }

            if isSummarizing {
                generatingState
            } else if let selectedSummary {
                SummaryView(summary: selectedSummary, onShowPhoto: onShowPhoto)
            } else {
                summaryEmptyState(canGenerate: hasAnyTranscript)
            }
        }
    }

    private var generatingTitle: String {
        settings.summaryTemplates.first { $0.id == settings.lastSummaryTemplateID }?.displayName
            ?? NSLocalizedString("detail.summary.untitled", comment: "Summary")
    }

    /// Streaming replaces the finished summary in place — the pill reads
    /// "<template> · writing…" above and this streams the raw draft with one
    /// discreet status line underneath; no card, no border.
    private var generatingState: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.group) {
            if !summaryDraft.isEmpty {
                SummaryDraftView(draft: summaryDraft)
            }
            if let progressValue {
                ProgressView(value: progressValue)
                    .progressViewStyle(.linear)
                    .tint(Theme.ink)
            }
            if let progress = summaryProgress, progress.total > 0 {
                Text(SummaryStatusLine.stageText(stage: progress.stage, total: progress.total))
                .font(Theme.footnote)
                .foregroundStyle(Theme.textSecondary)
            }
            if summaryFellBackToStaged {
                Text(NSLocalizedString("detail.summary.fallback_staged", comment: "The transcript was too long for one request"))
                    .font(Theme.footnote)
                    .foregroundStyle(Theme.textSecondary)
            }
            HStack(spacing: Theme.Spacing.label) {
                WorkingSparkle()
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    // One line: the model's name goes first when it does not fit.
                    ViewThatFits(in: .horizontal) {
                        Text(generatingStats(
                            at: context.date,
                            model: settings.summaryModel(for: settings.aiProvider)
                        ))
                        .lineLimit(1)
                        Text(generatingStats(at: context.date, model: ""))
                    }
                }
                .font(Theme.footnote)
                .foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(.top, Theme.Spacing.s)
    }

    private func generatingStats(at now: Date, model: String) -> String {
        SummaryStatusLine.text(
            model: model,
            elapsed: now.timeIntervalSince(summaryRequestStartedAt ?? now),
            words: summaryWordsReceived ?? 0,
            isStaged: progressValue != nil
        )
    }

    private var progressValue: Double? {
        summaryProgress.flatMap { SummaryStatusLine.completedFraction(stage: $0.stage, total: $0.total) }
    }

    /// Same spot and weight as the generating state — a translation is quick
    /// and starts from an already-visible summary, so it gets one line with a
    /// cancel glyph, nothing more.
    private func translatingRow(to language: MeetingLanguage) -> some View {
        HStack(spacing: Theme.Spacing.s) {
            ProgressView()
                .controlSize(.small)
                .accessibilityHidden(true)
            Text(String(
                format: NSLocalizedString("detail.summary.translating_to", comment: "Translating to a language"),
                language.displayName
            ))
            .font(Theme.subheadline)
            .foregroundStyle(Theme.textPrimary)
            Spacer(minLength: 0)
            DismissButton(label: NSLocalizedString("detail.summary.cancel_translate", comment: "Cancel translation"), action: onCancelTranslateSummary)
        }
        .padding(.horizontal, Theme.Spacing.row)
        .padding(.vertical, Theme.Spacing.xxs)
        .background(Theme.fill, in: Theme.Corner.card)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("summary.translating")
    }

    private func summaryEmptyState(canGenerate: Bool) -> some View {
        MeetingGenerateEmptyState(
            systemImage: "sparkles",
            title: NSLocalizedString("detail.summary.empty.title", comment: "No summary yet"),
            description: NSLocalizedString(
                canGenerate ? "detail.summary.empty.hint" : "detail.summary.needs_transcript",
                comment: "Summary empty state"
            ),
            actionTitle: canGenerate
                ? NSLocalizedString("detail.summary.generate", comment: "Generate summary")
                : NSLocalizedString("detail.transcript.go_to_audio", comment: "Go to Audio"),
            footnote: canGenerate ? summaryModelNudge : nil,
            action: canGenerate ? onGenerate : onGoToAudio
        )
    }

    private var summaryModelNudge: String {
        MeetingGenerateEmptyState.modelNudge(
            provider: settings.aiProvider,
            model: settings.summaryModel(for: settings.aiProvider)
        )
    }
}

private struct SummaryDraftView: View {
    let draft: String

    private static let endID = "summary.draft.end"

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.label) {
            Text(NSLocalizedString("detail.summary.draft.title", comment: "Live unformatted summary draft"))
                .font(Theme.caption2Emphasized)
                .foregroundStyle(Theme.textTertiary)
            ScrollViewReader { proxy in
                ScrollView {
                    HStack(alignment: .lastTextBaseline, spacing: Theme.Spacing.xs) {
                        Text(draft)
                            .font(Theme.footnote)
                            .italic()
                            .foregroundStyle(Theme.textSecondary)
                        StreamingCursor()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Color.clear
                        .frame(height: 1)
                        .id(Self.endID)
                }
                .frame(maxHeight: 200)
                .onChange(of: draft) {
                    proxy.scrollTo(Self.endID, anchor: .bottom)
                }
            }
            .kurnInset()
        }
    }
}

/// The shared "nothing generated yet" layout for the detail tabs (Summary
/// and Knowledge) — one glyph/title/description/button/footnote shape so the two
/// empty states cannot drift. `actionTitle`/`footnote`/`action` are all
/// gated on `actionTitle`: without it the state is description-only.
struct MeetingGenerateEmptyState: View {
    let systemImage: String
    let title: String
    let description: String
    var descriptionIdentifier: String?
    var actionTitle: String?
    var actionIdentifier: String?
    var footnote: String?
    /// Localized "last attempt failed" line shown when an explicit generate
    /// already failed — destructive, under the button.
    var errorText: String?
    var action: (() -> Void)?

    var body: some View {
        ContentUnavailableView {
            Label {
                Text(title)
                    // Long localized titles wrap instead of truncating.
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: systemImage)
            }
        } description: {
            Text(description)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier(descriptionIdentifier ?? "")
        } actions: {
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .inkProminent()
                    .accessibilityIdentifier(actionIdentifier ?? "")
                if let errorText {
                    Text(errorText)
                        .font(Theme.footnote)
                        .foregroundStyle(Theme.destructive)
                }
                if let footnote {
                    Text(footnote)
                        .font(Theme.footnote)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
        }
        .padding(.top, Theme.Spacing.xxl)
    }

    /// The shared footnote under the generate button: "Will use <provider> ·
    /// model <model>" for a cloud pick, or the on-device wording when the
    /// resolved provider is Apple Intelligence.
    static func modelNudge(provider: AIProvider, model: String) -> String {
        if provider.kind == .appleOnDevice {
            return NSLocalizedString("detail.generate.on_device", comment: "On-device generation footnote")
        }
        guard !model.isEmpty else {
            return NSLocalizedString("detail.summary.model_missing", comment: "No summary model selected")
        }
        return String(
            format: NSLocalizedString("detail.summary.model_nudge", comment: "Summary model nudge"),
            provider.displayName,
            model
        )
    }
}
