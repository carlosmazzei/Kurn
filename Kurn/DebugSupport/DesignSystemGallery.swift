//
//  DesignSystemGallery.swift
//  Kurn
//
//  Every shared component on one page, for Xcode previews: check a new or
//  changed one here in light, dark and a large text size before using it.
//  See docs/design/design-system.md.
//

#if DEBUG
import SwiftUI

struct DesignSystemGallery: View {
    @State private var filter = 0
    @State private var showsHalfSheet = false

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
        }
        .kurnGroup()
    }

    @ViewBuilder
    private var reading: some View {
        SectionLabel("Reading")
        MarkdownText(Self.markdownSample).kurnReadingColumn()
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
