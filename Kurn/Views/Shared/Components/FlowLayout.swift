//
//  FlowLayout.swift
//  Kurn
//
//  Wrapping layout for chips and metadata.
//

import SwiftUI

/// Compact wrapping layout for metadata and chips. Items move to the next line
/// as a unit, so an icon never becomes separated from its label.
struct FlowLayout: Layout {
    var horizontalSpacing: CGFloat = Theme.Spacing.label
    var verticalSpacing: CGFloat = Theme.Spacing.label

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        let proposedWidth = proposal.width
        let availableWidth = proposedWidth.flatMap { $0.isFinite ? $0 : nil } ?? .infinity
        let result = layout(subviews: subviews, width: availableWidth)
        let width = proposedWidth.flatMap { $0.isFinite ? $0 : nil } ?? result.width
        return CGSize(width: width, height: result.height)
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = measuredSize(of: subview, maxWidth: bounds.width)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + verticalSpacing
                rowHeight = 0
            }
            subview.place(
                at: CGPoint(x: x, y: y),
                anchor: .topLeading,
                proposal: ProposedViewSize(size)
            )
            x += size.width + horizontalSpacing
            rowHeight = max(rowHeight, size.height)
        }
    }

    private func layout(subviews: Subviews, width: CGFloat) -> (width: CGFloat, height: CGFloat) {
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var contentWidth: CGFloat = 0

        for subview in subviews {
            let size = measuredSize(of: subview, maxWidth: width)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + verticalSpacing
                rowHeight = 0
            }
            contentWidth = max(contentWidth, x + size.width)
            x += size.width + horizontalSpacing
            rowHeight = max(rowHeight, size.height)
        }

        return (contentWidth, subviews.isEmpty ? 0 : y + rowHeight)
    }

    private func measuredSize(of subview: LayoutSubview, maxWidth: CGFloat) -> CGSize {
        let natural = subview.sizeThatFits(.unspecified)
        guard maxWidth.isFinite, maxWidth > 0, natural.width > maxWidth else {
            return natural
        }
        let constrained = subview.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
        return CGSize(width: min(natural.width, max(constrained.width, maxWidth)), height: constrained.height)
    }
}
