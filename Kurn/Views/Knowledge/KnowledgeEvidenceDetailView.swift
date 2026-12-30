import KurnCore
import SwiftUI

struct KnowledgeEvidenceDetailView: View {
    let source: KnowledgeEvidenceRead
    var isPlaying: Bool = false
    var isLoadingAudio: Bool = false
    var currentTime: TimeInterval = 0
    var duration: TimeInterval = 0
    var playbackRate: Float = 1
    var audioError: AppError?
    var onSeek: (TimeInterval) -> Void = { _ in }
    var onSkip: (TimeInterval) -> Void = { _ in }
    var onCycleRate: () -> Void = {}
    let onPlay: () -> Void

    /// When the meeting was recorded and where in it the passage sits.
    private var range: String {
        let start = (Double(source.evidence.startMs) / 1_000).clockDisplay
        let end = (Double(source.evidence.endMs) / 1_000).clockDisplay
        return "\(start) – \(end)"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                Text(verbatim: "\(source.meetingTitle) · \(source.fileName)")
                    .font(Theme.footnote).foregroundStyle(Theme.textSecondary)
                Text(verbatim: MeetingKnowledgeClaimPresentation.text(source.entry))
                    .font(Theme.bodyEmphasized).foregroundStyle(Theme.textPrimary)
                    .accessibilityIdentifier("knowledge.browser.claim")
                playerCard
                SectionLabel(KnowledgeBrowserCopy.text("evidence")).padding(.top, Theme.Spacing.xs)
                VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    QuoteBlock(text: source.evidence.quote)
                        .accessibilityIdentifier("knowledge.browser.quote")
                    Text(String(format: NSLocalizedString("detail.knowledge.attribution", comment: "Attribution"), source.evidence.attributedSpeaker))
                        .font(Theme.caption).foregroundStyle(Theme.textSecondary)
                    RowSeparator()
                    NavigationLink(value: KnowledgeBrowserRoute.transcript(assertionID: source.entry.fact.id, evidenceID: source.evidence.id)) {
                        ActionChipLabel(title: KnowledgeBrowserCopy.text("open_transcript"), systemImage: "text.alignleft")
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("knowledge.browser.openTranscript")
                }
                .kurnCard()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.Spacing.screen).padding(.top, Theme.Spacing.l).padding(.bottom, Theme.Spacing.xxl)
        }
        .kurnPageBackground()
    }

    /// The recordings' own player, over the cited recording: the passage's m:ss
    /// range above it, and no enhanced voice or close button.
    private var playerCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Text(verbatim: range)
                .font(Theme.footnote.monospacedDigit()).foregroundStyle(Theme.textSecondary)
            SegmentPlaybackScrubber(
                currentTime: currentTime, duration: duration, isPlaying: isPlaying, playbackRate: playbackRate,
                isLoading: isLoadingAudio,
                positionIdentifier: "knowledge.browser.position", playIdentifier: "knowledge.browser.play",
                onSeek: onSeek, onSkip: onSkip, onTogglePlay: onPlay, onCycleRate: onCycleRate
            )
            if let audioError {
                Text(verbatim: audioError.localizedDescription)
                    .font(Theme.footnote).foregroundStyle(Theme.destructive)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("knowledge.browser.audioError")
            }
        }
        .kurnCard()
    }
}

struct KnowledgeSourceTranscriptView: View {
    let source: KnowledgeEvidenceRead
    let isPlaying: Bool
    let isLoadingAudio: Bool
    let onPlay: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            HStack(spacing: Theme.Spacing.m) {
                Text(verbatim: source.meetingTitle)
                    .font(Theme.headline).foregroundStyle(Theme.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if isLoadingAudio { ProgressView().controlSize(.small) }
                ActionChip(title: KnowledgeBrowserCopy.text(isPlaying ? "stop" : "play"),
                                    systemImage: isPlaying ? "stop.fill" : "play.fill", action: onPlay)
                    .disabled(isLoadingAudio)
                    .accessibilityIdentifier("knowledge.browser.play")
            }
            .padding(.horizontal, Theme.Spacing.screen).padding(.top, Theme.Spacing.m)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: Theme.Spacing.group) {
                        ForEach(source.segments) { segment in
                            VStack(alignment: .leading, spacing: Theme.Spacing.label) {
                                Text(verbatim: segment.speakerLabel + " · " + segment.startTime.clockDisplay)
                                    .font(Theme.caption2Emphasized).foregroundStyle(Theme.textSecondary)
                                Text(verbatim: segment.text).font(Theme.body).foregroundStyle(Theme.textPrimary)
                                    .accessibilityIdentifier(isCited(segment) ? "knowledge.browser.citedSegment" : "knowledge.browser.segment")
                            }
                            // The cited passage sits on a soft fill, as an
                            // active transcript segment does — no coloured stroke.
                            .kurnInset(fill: isCited(segment) ? Theme.fill : Theme.surface)
                            .id(segment.id)
                        }
                    }
                    .padding(.horizontal, Theme.Spacing.screen).padding(.vertical, Theme.Spacing.m)
                }
                .task(id: source.transcriptFingerprint) {
                    await Task.yield()
                    if let anchor = source.evidence.segmentIDs.first.flatMap(UUID.init(uuidString:)) { proxy.scrollTo(anchor, anchor: .center) }
                }
            }
        }
        .kurnPageBackground()
    }

    private func isCited(_ segment: TranscriptSegment) -> Bool { source.evidence.segmentIDs.contains(segment.id.uuidString.lowercased()) }
}
