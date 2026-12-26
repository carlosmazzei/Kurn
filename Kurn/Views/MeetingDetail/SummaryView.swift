//
//  SummaryView.swift
//  Kurn
//
//  Renders an AI summary: template-driven sections and a provenance footer
//  (provider + model + timestamp).
//

import KurnCore
import SwiftUI

struct SummaryView: View {
    let summary: Summary
    /// Taps a section's photo reference chip. `nil` hides the chip row
    /// entirely, so a call site that doesn't wire this up (if any is ever
    /// added) doesn't need to pass anything.
    var onShowPhoto: ((TimeInterval) -> Void)?

    @ScaledMetric(relativeTo: .body) private var lineSpacing = Theme.Reading.lineSpacing

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Reading.sectionSpacing) {
            ForEach(Array(summary.sections.enumerated()), id: \.offset) { _, section in
                sectionBlock(section)
            }

            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .accessibilityHidden(true)
                Text(
                    String(
                        format: summary.model == nil
                            ? NSLocalizedString("summary.footer", comment: "Provider footer")
                            : NSLocalizedString("summary.footer_with_model", comment: "Provider and model footer"),
                        summary.provider.displayName,
                        summary.model ?? summary.updatedAt.meetingDisplay,
                        summary.updatedAt.meetingDisplay
                    )
                )
            }
            .font(Theme.footnote)
            .foregroundStyle(Theme.textSecondary)
        }
        .lineSpacing(lineSpacing)
        .frame(maxWidth: Theme.Reading.maxWidth, alignment: .leading)
        .frame(maxWidth: .infinity)
        .environment(\.markdownStyle, .reading)
    }

    @ViewBuilder
    private func sectionBlock(_ section: SummarySection) -> some View {
        VStack(alignment: .leading, spacing: Theme.Reading.itemSpacing) {
            if !section.title.isEmpty {
                markdownInlineText(section.title)
                    .font(Theme.title3)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.bottom, Theme.Spacing.xs)
            }
            if !section.body.isEmpty {
                MarkdownText(section.body)
            }
            ForEach(Array(section.items.enumerated()), id: \.offset) { _, item in
                itemRow(item)
            }
            photoReferenceChips(section.photoTimestamps)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A row of tappable "see photo" chips — the same shape
    /// the chat uses for its citations, so a photo a
    /// section drew on isn't left as invisible provenance in the prose.
    @ViewBuilder
    private func photoReferenceChips(_ timestamps: [TimeInterval]) -> some View {
        if !timestamps.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(timestamps, id: \.self) { time in
                        TimestampChip(time: time, systemImage: "camera.fill") { onShowPhoto?(time) }
                        .disabled(onShowPhoto == nil)
                        .accessibilityLabel(String(
                            format: NSLocalizedString("summary.photo_reference", comment: "View photo at time"),
                            time.clockDisplay
                        ))
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func itemRow(_ item: String) -> some View {
        if item.contains("\n") {
            // A model sometimes stuffs an action item's Owner/Deadline/Context
            // onto sub-lines within a single bullet. Render the whole item with
            // the block renderer so those become sub-bullets instead of one run,
            // promoting a leading bare "[ ]"/"[x]" to a "- [ ]" task line so the
            // parser draws the checkbox.
            MarkdownText(Self.asMarkdownBlock(item))
        } else {
            MarkdownListRow(item: Self.listItem(item))
        }
    }

    private static func listItem(_ item: String) -> MarkdownListItem {
        if let task = MarkdownBlockParser.taskItem(in: item) {
            return MarkdownListItem(indent: 0, marker: .task(checked: task.checked), text: task.text)
        }
        return MarkdownListItem(indent: 0, marker: .bullet, text: item)
    }

    /// Turn a multi-line item into a markdown list so the block renderer draws a
    /// bullet/checkbox for the first line and nested bullets for the rest. A bare
    /// leading `[ ]`/`[x]` thus becomes `- [ ]`/`- [x]` (a task line); a line that
    /// already starts with a list marker is left as-is.
    private static func asMarkdownBlock(_ item: String) -> String {
        let trimmed = item.trimmingCharacters(in: .whitespaces)
        if let first = trimmed.first, "-*+".contains(first) {
            return trimmed
        }
        return "- \(trimmed)"
    }
}
