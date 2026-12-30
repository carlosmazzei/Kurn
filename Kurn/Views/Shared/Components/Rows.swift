//
//  Rows.swift
//  Kurn
//
//  The parts a row is made of: section title, icon well, separators, selection
//  marks, avatar and the row that opens something.
//

import SwiftUI

/// An uppercase, tracked section title in the tertiary colour, for pages of
/// cards. A `Form` or `List` section uses its native header.
struct SectionLabel: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text.uppercased())
            .font(Theme.caption2Emphasized)
            .tracking(0.8)
            .foregroundStyle(Theme.textTertiary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The grey square behind a row's leading glyph. It grows with the text size up
/// to 40pt, so the glyph never outgrows it and the text keeps its room.
struct IconWell: View {
    let systemImage: String
    /// Only for a state the row reports, such as `Theme.warning`; a well that
    /// just names the row stays grey.
    var tint: Color = Theme.textSecondary
    @ScaledMetric(relativeTo: .callout) private var side = Theme.Metrics.iconWell

    var body: some View {
        let side = min(self.side, 40)
        Image(systemName: systemImage)
            .font(Theme.callout)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .foregroundStyle(tint)
            .frame(width: side, height: side)
            .background(Theme.fill, in: Theme.Corner.small)
            .accessibilityHidden(true)
    }
}

/// The hairline between two rows of a `kurnGroup`.
struct RowSeparator: View {
    enum Inset {
        /// Edge to edge.
        case none
        /// Aligned with the text of a row without a glyph.
        case text
        /// Aligned with the text after an `IconWell`.
        case icon

        var leading: CGFloat {
            switch self {
            case .none: 0
            case .text: Theme.Spacing.row
            case .icon: Theme.Spacing.row + Theme.Metrics.iconWell + Theme.Spacing.m
            }
        }
    }

    var inset: Inset = .none

    var body: some View {
        Divider()
            .overlay(Theme.separator)
            .padding(.leading, inset.leading)
            .accessibilityHidden(true)
    }
}

/// The trailing chevron of a row that opens something.
struct DisclosureChevron: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .font(Theme.footnoteEmphasized)
            .foregroundStyle(Theme.indicator)
            .accessibilityHidden(true)
    }
}

/// The trailing check of the chosen row in a pick-one list. The row itself
/// carries the `.isSelected` trait.
struct SelectionCheckmark: View {
    var body: some View {
        Image(systemName: "checkmark")
            .font(Theme.footnoteEmphasized)
            .foregroundStyle(Theme.link)
            .accessibilityHidden(true)
    }
}

/// The leading circle of a row in a pick-many list. The row itself carries the
/// `.isSelected` trait.
struct SelectionCircle: View {
    let isSelected: Bool

    var body: some View {
        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
            .font(Theme.title3)
            .foregroundStyle(isSelected ? Theme.link : Theme.textTertiary)
            .accessibilityHidden(true)
    }
}

/// A speaker's initial on their colour. The letter keeps the label colour,
/// because not every speaker colour is readable as text.
struct SpeakerAvatar: View {
    let name: String
    let colorHex: String
    /// The person a sheet is about, rather than one beside a line of text.
    var isProminent = false
    @ScaledMetric(relativeTo: .caption2) private var smallSide = Theme.Metrics.avatar

    var body: some View {
        let color = Color(hex: colorHex)
        let side = isProminent ? smallSide * 2 : smallSide
        Text(String(name.prefix(1)).uppercased())
            .font(isProminent ? Theme.title3 : Theme.caption2Emphasized)
            .foregroundStyle(Theme.textPrimary)
            .frame(width: side, height: side)
            .background(Theme.wash(color), in: Circle())
            .overlay(Circle().strokeBorder(color, lineWidth: 1.5))
            .accessibilityHidden(true)
            .accessibilityIgnoresInvertColors(true)
    }
}

/// The dot that shows a tag's or a series' colour beside its name. The name
/// carries the meaning, so the dot is decoration to assistive technologies.
struct ColorDot: View {
    enum Size: CGFloat {
        /// Beside a word in a line, a chip or a legend.
        case inline = 6
        /// Leading a list row.
        case row = 10
    }

    let color: Color
    var size: Size = .row

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size.rawValue, height: size.rawValue)
        // No accessibility modifier, not even `accessibilityHidden`: a bare shape
        // is no element at all, and any of them makes it one without a
        // description, which the accessibility audit reports.
    }
}

/// One colour of a palette picker; the chosen one gets a ring of its own colour.
struct ColorSwatch: View {
    let hex: String
    let isSelected: Bool

    var body: some View {
        Circle()
            .fill(Color(hex: hex))
            .frame(width: 34, height: 34)
            .overlay {
                if isSelected {
                    Circle().stroke(Theme.surface, lineWidth: 3).padding(Theme.Spacing.xxs)
                    Circle().stroke(Color(hex: hex), lineWidth: 2)
                }
            }
            .kurnTouchTarget()
            .accessibilityIgnoresInvertColors(true)
    }
}

/// A row of a `kurnGroup` that opens a route: the content plus a chevron.
struct LinkRow<Route: Hashable, Content: View>: View {
    let route: Route
    @ViewBuilder let content: () -> Content

    var body: some View {
        NavigationLink(value: route) {
            HStack(alignment: .center, spacing: Theme.Spacing.m) {
                content().frame(maxWidth: .infinity, alignment: .leading)
                DisclosureChevron()
            }
            .padding(.horizontal, Theme.Spacing.row)
            .padding(.vertical, Theme.Spacing.m)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// The dot before a line of a bulleted list, level with its first line of text.
struct BulletDot: View {
    var body: some View {
        Image(systemName: "circle.fill")
            // static-policy:allow design-font - a dot, not text
            .font(.system(size: 6))
            .foregroundStyle(Theme.textTertiary)
            .padding(.top, 7)
            .accessibilityHidden(true)
    }
}

/// A quoted source passage, set off by a bar.
struct QuoteBlock: View {
    let text: String

    var body: some View {
        Text(verbatim: text)
            .font(Theme.body)
            .foregroundStyle(Theme.textPrimary)
            .padding(.leading, Theme.Spacing.m)
            .overlay(alignment: .leading) { QuoteBar() }
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The bar beside quoted text.
struct QuoteBar: View {
    var body: some View {
        Capsule().fill(Theme.separator).frame(width: 3).accessibilityHidden(true)
    }
}

/// Title with its explanation directly underneath, for Form rows (toggles,
/// pickers, buttons) whose meaning would otherwise live in a section footer
/// several rows away from the control it describes.
struct SettingsRowLabel: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(title)
            Text(detail)
                .font(Theme.footnote)
                .foregroundStyle(Theme.textSecondary)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}
