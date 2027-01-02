//
//  TranscriptView.swift
//  Kurn
//
//  Renders speaker-attributed transcript segments. Tapping a segment asks the
//  parent to seek the audio player to that timestamp. The active segment (while
//  the owning recording plays) is highlighted.
//

import KurnCore
import SwiftUI

struct TranscriptView: View {
    let segments: [TranscriptSegment]
    let speakerStyles: [String: TranscriptSpeakerStyle]
    let playhead: TranscriptPlayhead
    /// Seconds from the meeting start to this recording, added only to the
    /// displayed timestamp so a multi-segment transcript reads as one continuous
    /// timeline. Seeking and active-segment highlighting still use the raw,
    /// recording-relative times, since playback is per recording.
    var offset: TimeInterval = 0
    /// Recording-relative highlight markers, same convention as `startTime`.
    var highlights: [Highlight] = []
    /// Photos captured during this recording, same recording-relative
    /// timestamp convention as `highlights`.
    var photos: [MeetingPhoto] = []
    let onSeek: (TimeInterval) -> Void
    /// Presents a photo full-screen. `nil` (the default) hides the inline
    /// photo marker entirely, so call sites that don't pass `photos` don't
    /// need to pass this either.
    var onShowPhoto: ((MeetingPhoto) -> Void)?
    /// Touch and hold on a line offers to teach the glossary one of its words;
    /// `nil` leaves the line without a menu.
    var onAddToGlossary: ((TranscriptSegment) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            ForEach(segments) { segment in
                segmentRow(segment)
            }
        }
    }

    @ViewBuilder
    private func segmentRow(_ segment: TranscriptSegment) -> some View {
        let style = speakerStyles[segment.speakerLabel]
        let name = style?.name ?? segment.speakerLabel
        let isActive = playhead.activeSegmentIDs.contains(segment.id)
        let matchingHighlights = highlights.filter { $0.timestamp >= segment.startTime && $0.timestamp < segment.endTime }
        let matchingPhotos = photos.filter { $0.capturedAt >= segment.startTime && $0.capturedAt < segment.endTime }

        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack(spacing: Theme.Spacing.s) {
                SpeakerAvatar(name: name, colorHex: style?.colorHex ?? "#888888")
                Text(name)
                    .font(Theme.subheadlineEmphasized)
                    .foregroundStyle(Theme.textPrimary)
                Spacer(minLength: 0)
                Button {
                    onSeek(segment.startTime)
                } label: {
                    Text((segment.startTime + offset).clockDisplay)
                        .font(Theme.footnote)
                        .monospacedDigit()
                        .foregroundStyle(Theme.textSecondary)
                        .kurnTouchTarget()
                }
                .buttonStyle(.plain)
                .accessibilityLabel(String(
                    format: NSLocalizedString("transcript.seek_to", comment: "Seek to a timestamp"),
                    (segment.startTime + offset).clockDisplay
                ))
                .accessibilityIdentifier("detail.transcript.timestamp")
            }
            .frame(minHeight: 28)

            if !matchingHighlights.isEmpty || !matchingPhotos.isEmpty {
                FlowLayout(horizontalSpacing: Theme.Spacing.xs, verticalSpacing: Theme.Spacing.xs) {
                    ForEach(matchingHighlights) { highlight in
                        Button {
                            onSeek(highlight.timestamp)
                        } label: {
                            Image(systemName: "bookmark.fill")
                                .font(Theme.caption2)
                                .foregroundStyle(Theme.warning)
                                .kurnTouchTarget()
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(NSLocalizedString("transcript.jump_to_highlight", comment: "Jump to highlight"))
                    }
                    ForEach(matchingPhotos) { photo in
                        Button {
                            onShowPhoto?(photo)
                        } label: {
                            Image(systemName: "camera.fill")
                                .font(Theme.caption2)
                                .foregroundStyle(Theme.link)
                                .kurnTouchTarget()
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(NSLocalizedString("transcript.view_photo", comment: "View photo"))
                    }
                }
                .padding(.leading, 30)
            }

            Button {
                onSeek(segment.startTime)
            } label: {
                Text(segment.text)
                    .font(Theme.body)
                    .lineSpacing(4)
                    .foregroundStyle(Theme.textPrimary)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("detail.transcript.text")
            .contextMenu {
                if let onAddToGlossary {
                    Button {
                        onAddToGlossary(segment)
                    } label: {
                        Label(
                            NSLocalizedString("glossary.shortcut.action", comment: "Add to Glossary"),
                            systemImage: "character.book.closed"
                        )
                    }
                    .accessibilityIdentifier("detail.transcript.add_to_glossary")
                }
            }
        }
        .padding(.horizontal, isActive ? Theme.Spacing.group : 0)
        .padding(.vertical, isActive ? Theme.Spacing.s : 0)
        .background(
            isActive ? AnyShapeStyle(Theme.fill) : AnyShapeStyle(.clear),
            in: Theme.Corner.small
        )
        .accessibilityElement(children: .contain)
    }
}
