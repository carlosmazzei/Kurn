//
//  DesignSystemGallery.swift
//  Kurn
//
//  Every shared component on one page, for Xcode previews: check a new or
//  changed one here in light, dark and a large text size before using it.
//  See docs/design/design-system.md.
//

#if DEBUG
import KurnCore
import SwiftUI

struct DesignSystemGallery: View {
    @State private var filter = 0
    @State private var showsHalfSheet = false
    @State private var showsDialog = false
    @State private var outcome: OperationOutcome?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                    chips
                    surfaces
                    rows
                    controls
                    reading
                }
                .padding(.horizontal, Theme.Spacing.screen)
                .padding(.vertical, Theme.Spacing.l)
            }
            .kurnPageBackground()
        }
        .kurnDialog(
            isPresented: $showsDialog,
            iconSystemName: "trash.circle.fill",
            iconTint: Theme.destructive,
            title: "A question",
            message: "What is lost if the answer is yes.",
            primaryTitle: "Delete",
            primaryRole: .destructive,
            primaryAction: {},
            secondaryTitle: "Cancel"
        )
    }

    @ViewBuilder
    private var chips: some View {
        SectionLabel("Chips")
        FlowLayout(horizontalSpacing: Theme.Spacing.s, verticalSpacing: Theme.Spacing.xs) {
            ForEach(0..<3, id: \.self) { index in
                FilterChip(title: "Filter \(index + 1)", isSelected: filter == index) { filter = index }
            }
        }
        FlowLayout(horizontalSpacing: Theme.Spacing.s, verticalSpacing: Theme.Spacing.xs) {
            ActionChip(title: "Action", systemImage: "sparkles") {}
            ActionChip(title: "Choice", systemImage: "list.bullet", opensMenu: true) {}
            Menu { Button("One") {} } label: { ActionChipLabel(title: "Menu", opensMenu: true) }
            TimestampChip(time: 754, systemImage: "clock") {}
            Text(verbatim: "Metadata").font(Theme.footnote).kurnChip(.compact, isOutlined: true)
            Text(verbatim: "Tag").font(Theme.caption2Emphasized).kurnChip(.tag)
            StatusBadge(status: .inProgress)
        }
    }

    @ViewBuilder
    private var surfaces: some View {
        SectionLabel("Surfaces")
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            Text(verbatim: "Card").font(Theme.headline)
            QuoteBlock(text: "A quoted passage inside a card.")
            Text(verbatim: "An inset box").font(Theme.subheadline).kurnInset()
        }
        .kurnCard()
        Text(verbatim: "Operation surface").font(Theme.subheadline).kurnFeedbackSurface()
        NoticeBanner(message: "Something to know about the content below.") {
            Button("Settle it") {}.inkSecondary()
        }
        OperationFeedbackBanner(outcome: outcome) { outcome = nil }
        Text(verbatim: "Floats over a page")
            .font(Theme.subheadline)
            .padding(Theme.Spacing.m)
            .kurnFloatingSurface(Theme.Corner.card)
        Text(verbatim: "Composer")
            .font(Theme.subheadline)
            .padding(Theme.Spacing.l)
            .kurnComposerSurface()
    }

    @ViewBuilder
    private var rows: some View {
        SectionLabel("Rows")
        VStack(spacing: 0) {
            LinkRow(route: "first") {
                HStack(spacing: Theme.Spacing.m) {
                    IconWell(systemImage: "book")
                    Text(verbatim: "Opens a page").font(Theme.subheadline)
                }
            }
            RowSeparator(inset: .icon)
            HStack(spacing: Theme.Spacing.m) {
                IconWell(systemImage: "exclamationmark.triangle", tint: Theme.warning)
                Text(verbatim: "Reports a state").font(Theme.subheadline)
                Spacer()
                SelectionCheckmark()
                DisclosureChevron()
            }
            .padding(.horizontal, Theme.Spacing.row)
            .padding(.vertical, Theme.Spacing.m)
            RowSeparator(inset: .text)
            HStack(spacing: Theme.Spacing.m) {
                SelectionCircle(isSelected: true)
                SelectionCircle(isSelected: false)
                SpeakerAvatar(name: "Ana", colorHex: "#5AC8FA")
                ColorSwatch(hex: "#5AC8FA", isSelected: true)
                ColorSwatch(hex: "#5AC8FA", isSelected: false)
            }
            .padding(.horizontal, Theme.Spacing.row)
            .padding(.vertical, Theme.Spacing.m)
            RowSeparator(inset: .text)
            HStack(spacing: Theme.Spacing.m) {
                ColorDot(color: Theme.success)
                SettingsRowLabel(title: "Setting", detail: "What it changes, under its name.")
                Spacer()
                DismissButton(label: "Remove") {}
                DisclosureButton(label: "Open") {}
            }
            .padding(.horizontal, Theme.Spacing.row)
            .padding(.vertical, Theme.Spacing.m)
        }
        .kurnGroup()
        List {
            Text(verbatim: "Swipeable card rows").cardSectionHeader()
            ForEach(0..<2, id: \.self) { index in
                Text(verbatim: "Row \(index + 1)").swipeableCardRow(position: .init(index: index, count: 2))
            }
            Text(verbatim: "What the group is for.").cardSectionFooter()
            Text(verbatim: "Free content").clearListRow()
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .frame(height: 260)
    }

    @ViewBuilder
    private var reading: some View {
        SectionLabel("Reading")
        MarkdownText(Self.markdownSample).kurnReadingColumn()
        HStack(alignment: .top, spacing: Theme.Spacing.s) {
            BulletDot()
            Text(verbatim: "A point outside Markdown").font(Theme.body)
        }
        HStack(spacing: Theme.Spacing.s) {
            QuoteBar()
            Text(SummaryStatusLine.text(model: "model", elapsed: 12, words: 0, isStaged: false))
                .font(Theme.footnote)
                .foregroundStyle(Theme.textSecondary)
                .modifier(BreathingOpacity())
            StreamingCursor()
        }
        .fixedSize(horizontal: false, vertical: true)
        MarkdownText(Self.markdownSample)
            .environment(\.markdownStyle, .compact)
            .kurnCard()
    }

    private static let markdownSample = """
    ## Heading
    A paragraph with **strong** words, read like an article.
    - A point that wraps under its own text when it is long enough
      - A detail
    - [ ] A task
    """

    @ViewBuilder
    private var controls: some View {
        SectionLabel("Controls")
        HStack(spacing: Theme.Spacing.m) {
            Button("Primary") {}.inkProminent()
            Button("Secondary") {}.inkSecondary()
            GenerationCancelButton {}
        }
        HStack(spacing: Theme.Spacing.m) {
            Button("Record") {}.recordProminent()
            CopyButton(label: "Copy", didCopy: false) {}
            Button {} label: {
                Image(systemName: "pause.fill").foregroundStyle(Theme.ink).kurnRoundControl(diameter: 36)
            }
            .accessibilityLabel(Text(verbatim: "Pause"))
            Button {} label: {
                Image(systemName: "arrow.clockwise").foregroundStyle(Theme.ink).kurnTouchTarget()
            }
            .accessibilityLabel(Text(verbatim: "Retry"))
        }
        HStack(spacing: Theme.Spacing.m) {
            Button("Dialog") { showsDialog = true }.inkSecondary()
            Button("Outcome") { outcome = OperationOutcome(operation: "gallery", state: .succeeded) }.inkSecondary()
        }
        Button("Half sheet") { showsHalfSheet = true }
            .inkSecondary()
            .sheet(isPresented: $showsHalfSheet) {
                List { chips }
                    .kurnHalfSheetPage()
                    .kurnHalfSheet()
            }
    }
}

#Preview("Light") { DesignSystemGallery().preferredColorScheme(.light) }

#Preview("Dark") { DesignSystemGallery().preferredColorScheme(.dark) }

#Preview("Large text") { DesignSystemGallery().dynamicTypeSize(.accessibility3) }
#endif
