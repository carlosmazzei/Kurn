//
//  Theme+Layout.swift
//  Kurn
//
//  Spacing, corner and size tokens. A value that is not here is a decision
//  about one screen; a value used twice belongs here.
//

import SwiftUI

extension Theme {
    enum Spacing {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 20
        /// Side margin of a scrolling page.
        static let screen = xl
        /// Padding inside a card.
        static let card = l
        /// Leading inset of a row inside a grouped card.
        static let row: CGFloat = 14
    }

    /// Four corner sizes, chosen by what the surface is rather than by its size.
    enum Radius {
        /// Icon wells, thumbnails and code blocks.
        static let small: CGFloat = 8
        /// A box nested in a card or page: a notice, a draft, a highlighted row.
        static let control: CGFloat = 12
        /// Cards, grouped rows and chat bubbles.
        static let card: CGFloat = 18
        /// Surfaces that float over a page: the composer, the read-aloud bar.
        static let sheet: CGFloat = 26
    }

    /// `Radius` as ready shapes, so every corner is continuous:
    /// `.background(Theme.surface, in: Theme.Corner.card)`.
    enum Corner {
        static let small = RoundedRectangle(cornerRadius: Radius.small, style: .continuous)
        static let control = RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
        static let card = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        static let sheet = RoundedRectangle(cornerRadius: Radius.sheet, style: .continuous)
    }

    /// Fixed geometry shared by several components.
    enum Metrics {
        /// The smallest side of anything that can be tapped.
        static let touchTarget: CGFloat = 44
        static let iconWell: CGFloat = 32
        static let avatar: CGFloat = 22
        /// Hairlines and card outlines.
        static let stroke: CGFloat = 1
    }
}
