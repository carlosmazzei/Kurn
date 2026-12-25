//
//  MeetingDetailSummaryBar.swift
//  Kurn
//
//  The Summary tab's top bar: an ink-toned pill menu naming the selected
//  summary (and housing every per-summary action), a "Listen" ghost button,
//  and page dots when more than one summary exists.
//

import KurnCore
import SwiftUI

struct MeetingDetailSummaryBar: View {
    let meeting: Meeting
    /// Newest first — a STABLE order for the page dots and the pill menu;
    /// the selection never reorders it (dots that moved under the finger
    /// read as broken).
    let summaries: [Summary]
    /// The summary shown; defaults to the newest when nil or missing.
    let selectedID: UUID?
    /// Shown while a summary is being written instead of the menu.
    let isSummarizing: Bool
    /// Template name of the in-flight request, for "<template> · writing…".
    let generatingTitle: String
    let onSelectSummary: (Summary) -> Void
    let onGenerate: () -> Void
    let onCompare: () -> Void
    let onTranslateSummary: (Summary) -> Void
    let onCopySummary: (Summary) -> Void
    let onShare: () -> Void
    let onDeleteSummary: (Summary) -> Void
    let onCancel: () -> Void
    /// The summary being read aloud by the trailing Listen ghost, when shown.
    let listenItem: ReadAloudItem?

    @Environment(AppSettings.self) private var settings
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var selected: Summary? {
        summaries.first { $0.id == selectedID } ?? summaries.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                if isSummarizing {
                    pillLabel(
                        title: "\(generatingTitle) · \(NSLocalizedString("detail.summary.writing", comment: "writing…"))",
                        interactive: false
                    )
                    Spacer(minLength: 0)
                    cancelGhost
                } else if let selected {
                    if dynamicTypeSize.isAccessibilitySize {
                        VStack(alignment: .leading, spacing: 6) {
                            summaryMenu(selected: selected)
                            summaryActions
                        }
                    } else {
                        summaryMenu(selected: selected)
                        Spacer(minLength: 0)
                        summaryActions
                    }
                }
            }
            .frame(minHeight: Theme.Metrics.touchTarget)

            if summaries.count > 1, let selected {
                pageDots(selected: selected)
            }
        }
    }

    private var summaryActions: some View {
        HStack(spacing: 8) {
            if let listenItem { ReadAloudListenButton(item: listenItem) }
            Button(action: onShare) {
                Image(systemName: "square.and.arrow.up")
                    .font(Theme.body)
                    .foregroundStyle(Theme.ink)
                    .frame(minWidth: Theme.Metrics.touchTarget, minHeight: Theme.Metrics.touchTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(NSLocalizedString("detail.summary.share_title", comment: "Share summary"))
            .accessibilityIdentifier("detail.summary.share")
        }
    }

    private func pillLabel(title: String, interactive: Bool = true) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "sparkles")
                .accessibilityHidden(true)
            Text(title)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                .multilineTextAlignment(.leading)
            if interactive {
                Image(systemName: "chevron.down")
                    .font(Theme.caption2Emphasized)
                    .accessibilityHidden(true)
            }
        }
        .font(Theme.footnoteEmphasized)
        .foregroundStyle(Theme.textPrimary)
        .kurnChip(isInteractive: interactive)
        .accessibilityIdentifier("detail.summary.pill")
    }

    private func summaryMenu(selected: Summary) -> some View {
        Menu {
            Section(NSLocalizedString("detail.summary.of_meeting", comment: "Summaries of this meeting")) {
                ForEach(summaries) { summary in
                    Toggle(isOn: Binding(
                        get: { summary.id == selected.id },
                        set: { _ in onSelectSummary(summary) }
                    )) {
                        Text(summaryTitle(for: summary))
                        Text(summarySubtitle(for: summary))
                    }
                }
            }
            Section {
                Button {
                    onGenerate()
                } label: {
                    Label(NSLocalizedString("detail.summary.new", comment: "New summary"), systemImage: "plus")
                }
                if summaries.count > 1 {
                    Button {
                        onCompare()
                    } label: {
                        Label(NSLocalizedString("detail.summary.compare", comment: "Compare side by side"),
                              systemImage: "rectangle.split.2x1")
                    }
                }
                Button {
                    onTranslateSummary(selected)
                } label: {
                    Label(NSLocalizedString("detail.summary.translate", comment: "Translate"), systemImage: "globe")
                }
                Button {
                    onCopySummary(selected)
                } label: {
                    Label(NSLocalizedString("share.copy", comment: "Copy"), systemImage: "doc.on.doc")
                }
            }
            Section {
                Button(role: .destructive) {
                    onDeleteSummary(selected)
                } label: {
                    Label(NSLocalizedString("detail.summary.delete", comment: "Delete this summary"), systemImage: "trash")
                }
            }
        } label: {
            pillLabel(title: pillTitle(for: selected))
        }
    }

    private var cancelGhost: some View {
        GenerationCancelButton(action: onCancel)
    }

    /// Tappable dots: the swipe the prototype suggested was dropped because a
    /// drag gesture on the summary body competed with the ScrollView and
    /// stopped vertical scrolling; the dots and the pill menu switch instead.
    private func pageDots(selected: Summary) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    ForEach(summaries) { summary in
                        Button { onSelectSummary(summary) } label: {
                            Circle()
                                .fill(summary.id == selected.id ? Theme.ink : Theme.textTertiary)
                                .frame(width: 8, height: 8)
                                .frame(minWidth: Theme.Metrics.touchTarget, minHeight: Theme.Metrics.touchTarget)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .id(summary.id)
                        .accessibilityLabel(summaryTitle(for: summary))
                        .accessibilityAddTraits(summary.id == selected.id ? .isSelected : [])
                    }
                }
            }
            // Few dots sit centred; many scroll sideways and keep the selected one in view.
            .defaultScrollAnchor(.center)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .frame(maxWidth: .infinity)
            .onAppear { proxy.scrollTo(selected.id, anchor: .center) }
            .onChange(of: selected.id) { _, id in
                withAnimation(Theme.Motion.scroll(reduceMotion: reduceMotion)) { proxy.scrollTo(id, anchor: .center) }
            }
        }
    }

    /// "<template> · <time>" — the time is short ("18:28"); the date lives in
    /// the menu's subtitle rows where there is room for it.
    private func pillTitle(for summary: Summary) -> String {
        "\(summaryTitle(for: summary)) · \(summary.createdAt.shortTime)"
    }

    private func summaryTitle(for summary: Summary) -> String {
        summary.templateName?.isEmpty == false
            ? summary.templateName!
            : NSLocalizedString("detail.summary.untitled", comment: "Summary")
    }

    private func summarySubtitle(for summary: Summary) -> String {
        let when = Calendar.current.isDateInToday(summary.createdAt)
            ? String(format: NSLocalizedString("detail.summary.today_at", comment: "Today at a time"),
                     summary.createdAt.shortTime)
            : summary.createdAt.meetingDisplay
        let engine = summary.model?.isEmpty == false
            ? summary.model!
            : summary.provider.displayName
        return "\(when) · \(engine)"
    }
}
