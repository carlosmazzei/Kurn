//
//  MeetingDetailHeader.swift
//  Kurn
//
//  The in-content header of the meeting detail screen: full on the Summary
//  tab (title, meta line, participant/folder/tag chips), collapsed to a
//  smaller title on every other tab, so the navigation bar itself stays
//  title-less.
//

import KurnCore
import SwiftUI

extension MeetingDetailView {
    var detailHeader: some View {
        VStack(spacing: 0) {
            MeetingDetailHeader(meeting: meeting, expanded: true, duration: timeline.duration)
            sectionPicker.padding(.horizontal, Theme.Spacing.screen).padding(.bottom, Theme.Spacing.m)
        }
    }

    @ViewBuilder
    var scrollableDetailHeader: some View {
        // At accessibility sizes the full header can take most of the screen.
        if dynamicTypeSize.isAccessibilitySize { detailHeader }
    }
}

struct MeetingDetailHeader: View {
    let meeting: Meeting
    /// Full form (Summary tab) vs collapsed title-only form (other tabs).
    let expanded: Bool
    /// Combined duration of the meeting's recordings.
    let duration: TimeInterval

    private static let durationFormatter: DateComponentsFormatter = {
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = [.hour, .minute]
        formatter.unitsStyle = .abbreviated
        formatter.zeroFormattingBehavior = .dropAll
        return formatter
    }()

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: expanded ? Theme.Spacing.label : 0) {
            // The user asked for a one-line title like the prototype; AX
            // text sizes get a second line so the label stays readable, and
            // VoiceOver still gets the full title via accessibilityLabel.
            Text(meeting.title)
                .font(expanded ? Theme.display : Theme.title)
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                .minimumScaleFactor(0.75)
                .truncationMode(.tail)
                .accessibilityLabel(meeting.title)
            if expanded {
                // Date · time · duration on one line; the language on its
                // own line underneath, so a long name ("Detect
                // automatically") never wraps the whole line.
                Text(metaLine)
                    .font(Theme.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                Text((meeting.transcribedLanguage ?? meeting.language).displayName)
                    .font(Theme.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                chips
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Theme.Spacing.screen)
        .padding(.top, expanded ? Theme.Spacing.m : Theme.Spacing.xs)
        .padding(.bottom, expanded ? Theme.Spacing.row : Theme.Spacing.group)
        .kurnAnimation(Theme.Motion.quick, value: expanded)
    }

    /// "Fri, Nov 21 · 18:28 · 12 min" — duration only when the recordings add
    /// up to something; the language is the line below.
    private var metaLine: String {
        var parts = [
            meeting.createdAt.formatted(Date.FormatStyle().weekday(.abbreviated).month(.abbreviated).day()),
            meeting.createdAt.shortTime
        ]
        if duration > 0, let formatted = Self.durationFormatter.string(from: duration) {
            parts.append(formatted)
        }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var chips: some View {
        let namedSpeakers = meeting.orderedSpeakers.filter { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty }
        if !namedSpeakers.isEmpty || meeting.folder != nil || !meeting.tags.isEmpty {
            FlowLayout(horizontalSpacing: Theme.Spacing.s, verticalSpacing: Theme.Spacing.s) {
                ForEach(namedSpeakers) { speaker in
                    SpeakerChip(speaker: speaker)
                }
                if let folder = meeting.folder {
                    outlinedChip {
                        Image(systemName: "folder.fill")
                            .foregroundStyle(Color(hex: folder.colorHex))
                            .accessibilityHidden(true)
                    } label: {
                        Text(folder.name)
                    }
                }
                ForEach(meeting.orderedTags) { tag in
                    outlinedChip {
                        ColorDot(color: Color(hex: tag.colorHex), size: .inline)
                    } label: {
                        Text(tag.name)
                    }
                }
            }
        }
    }

    private func outlinedChip<Icon: View, Label: View>(
        @ViewBuilder icon: () -> Icon,
        @ViewBuilder label: () -> Label
    ) -> some View {
        HStack(spacing: Theme.Spacing.label) {
            icon()
            label()
        }
        .font(Theme.footnote)
        .foregroundStyle(Theme.textPrimary)
        .kurnChip(.compact, isOutlined: true)
    }
}

/// A named participant: coloured initial-avatar plus their name on a filled
/// capsule, matching the transcript's speaker colours.
private struct SpeakerChip: View {
    let speaker: Speaker

    var body: some View {
        HStack(spacing: Theme.Spacing.label) {
            SpeakerAvatar(name: speaker.displayName, colorHex: speaker.color)
            Text(speaker.displayName)
        }
        .font(Theme.footnote)
        .foregroundStyle(Theme.textPrimary)
        .kurnChip(.avatar)
    }
}
