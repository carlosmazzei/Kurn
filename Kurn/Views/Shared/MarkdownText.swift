//
//  MarkdownText.swift
//  Kurn
//
//  SwiftUI renderer for the blocks `MarkdownBlockParser` produces: headings
//  (H1–H6), nested/task/ordered lists, blockquotes, fenced code, simple GFM
//  tables, rules, and paragraphs. Still avoids a third-party dependency —
//  inline styling (bold/italic/links/code spans) goes through Foundation's
//  `AttributedString(markdown:)`.
//

import KurnCore
import SwiftUI

struct MarkdownText: View {
    private let blocks: [MarkdownBlock]

    init(_ raw: String) {
        blocks = MarkdownBlockParser.parse(raw)
    }

    var body: some View {
        MarkdownBlocksView(blocks: blocks)
    }
}

/// Renders a block list; split from `MarkdownText` so blockquotes can recurse
/// into their inner blocks.
struct MarkdownBlocksView: View {
    let blocks: [MarkdownBlock]

    @Environment(\.markdownStyle) private var style
    @ScaledMetric(relativeTo: .body) private var readingLineSpacing = Theme.Reading.lineSpacing

    private var isReading: Bool { style == .reading }

    var body: some View {
        VStack(alignment: .leading, spacing: isReading ? Theme.Reading.blockSpacing : Theme.Spacing.label) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
                blockView(block)
                    .padding(.top, extraTopSpacing(for: block, at: index))
            }
        }
        .lineSpacing(isReading ? readingLineSpacing : 0)
    }

    /// A heading sits closer to the text it introduces than to the text before.
    private func extraTopSpacing(for block: MarkdownBlock, at index: Int) -> CGFloat {
        guard isReading, index > 0, case .heading = block else { return 0 }
        return Theme.Reading.headingSpacing
    }

    @ViewBuilder
    private func blockView(_ block: MarkdownBlock) -> some View {
        switch block {
        case .heading(let level, let text):
            headingView(level: level, text: text)
        case .paragraph(let text):
            markdownInlineText(text)
        case .list(let items):
            listView(items)
        case .blockquote(let inner):
            blockquoteView(inner)
        case .codeBlock(_, let code):
            codeView(code)
        case .table(let headers, let rows):
            tableView(headers: headers, rows: rows)
        case .horizontalRule:
            RowSeparator()
        }
    }

    private func headingView(level: Int, text: String) -> some View {
        markdownInlineText(text)
            .font(MarkdownPresentation.headingFont(level: level, style: style))
            .accessibilityAddTraits(.isHeader)
    }

    private func listView(_ items: [MarkdownListItem]) -> some View {
        VStack(alignment: .leading, spacing: isReading ? Theme.Reading.itemSpacing : Theme.Spacing.xs) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                MarkdownListRow(item: item)
            }
        }
    }

    private func blockquoteView(_ inner: [MarkdownBlock]) -> some View {
        HStack(alignment: .top, spacing: Theme.Spacing.s) {
            QuoteBar()
            MarkdownBlocksView(blocks: inner)
                .foregroundStyle(Theme.textSecondary)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func codeView(_ code: String) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            Text(code)
                .font(Theme.footnoteMonospaced)
                .textSelection(.enabled)
                .padding(Theme.Spacing.group)
        }
        .background(Theme.fill, in: Theme.Corner.small)
    }

    private func tableView(headers: [String], rows: [[String]]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            Grid(
                alignment: .leading,
                horizontalSpacing: isReading ? Theme.Spacing.l : Theme.Spacing.m,
                verticalSpacing: isReading ? Theme.Spacing.s : Theme.Spacing.label
            ) {
                GridRow {
                    ForEach(Array(headers.enumerated()), id: \.offset) { _, header in
                        markdownInlineText(header)
                            .font(Theme.subheadlineEmphasized)
                    }
                }
                Divider()
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    GridRow {
                        ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                            markdownInlineText(cell)
                                .font(Theme.subheadline)
                        }
                    }
                }
            }
            .padding(.vertical, Theme.Spacing.xxs)
        }
    }
}

/// One list item: the marker in its own column, so wrapped lines hang under
/// the text. Shared between the block renderer and `SummaryView`'s items. A
/// task checkbox is not interactive.
struct MarkdownListRow: View {
    let item: MarkdownListItem

    @Environment(\.markdownStyle) private var style
    @ScaledMetric(relativeTo: .body) private var readingMarkerWidth = Theme.Reading.markerWidth

    private var isReading: Bool { style == .reading }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: isReading ? Theme.Spacing.s : Theme.Spacing.label) {
            marker
                .frame(minWidth: isReading ? readingMarkerWidth : nil, alignment: .leading)
            markdownInlineText(item.text)
                // Nested detail steps back so the main points can be scanned.
                .foregroundStyle(isReading && item.indent > 0
                    ? AnyShapeStyle(Theme.textSecondary) : AnyShapeStyle(.foreground))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, CGFloat(item.indent) * (isReading ? Theme.Spacing.xl : Theme.Spacing.m))
    }

    @ViewBuilder
    private var marker: some View {
        switch item.marker {
        case .task(let checked):
            Image(systemName: checked ? "checkmark.square" : "square")
                .foregroundStyle(checked ? Theme.link : Theme.textSecondary)
                .font(Theme.subheadline)
                .accessibilityLabel(taskAccessibilityLabel(checked: checked))
        case .bullet:
            Text(MarkdownPresentation.bulletGlyph(indent: item.indent))
                .foregroundStyle(isReading ? AnyShapeStyle(Theme.textTertiary) : AnyShapeStyle(.foreground))
                .accessibilityHidden(true)
        case .ordered(let number):
            Text("\(number).")
                .foregroundStyle(Theme.textSecondary)
                .monospacedDigit()
        }
    }

    private func taskAccessibilityLabel(checked: Bool) -> Text {
        Text(
            checked
                ? NSLocalizedString("markdown.task.checked", comment: "Checked task accessibility label")
                : NSLocalizedString("markdown.task.unchecked", comment: "Unchecked task accessibility label")
        )
    }
}

/// Render inline Markdown for any summary text, falling back to plain text when
/// a provider returns malformed Markdown.
func markdownInlineText(_ text: String) -> Text {
    if let attributed = MarkdownPresentation.inlineAttributedString(text) {
        return Text(attributed)
    }
    return Text(text)
}
