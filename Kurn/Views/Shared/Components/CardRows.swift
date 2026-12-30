//
//  CardRows.swift
//  Kurn
//
//  Card rows of a plain `List`, for lists whose rows swipe: each row draws its
//  own part of the card, with a title and a footer for the group.
//

import SwiftUI

/// Where a row sits in its group; decides which corners round.
enum MeetingRowPosition {
    case only, first, middle, last

    init(index: Int, count: Int) {
        switch (index == 0, index == count - 1) {
        case (true, true): self = .only
        case (true, false): self = .first
        case (false, true): self = .last
        case (false, false): self = .middle
        }
    }

    var roundsTop: Bool { self == .only || self == .first }
    var roundsBottom: Bool { self == .only || self == .last }
}

/// The surface of one card row, drawn by the row itself.
///
/// An inset-grouped `List` keeps its rounded section mask fixed while a row is
/// swiped, so the text slid under a stationary left edge and the card looked
/// cut rather than moved. Each row now carries its own corners (and its own
/// hairline), so the whole card — shape included — travels with the swipe.
struct MeetingRowBackground: View {
    let position: MeetingRowPosition

    var body: some View {
        let radius = Theme.Radius.card
        UnevenRoundedRectangle(
            topLeadingRadius: position.roundsTop ? radius : 0,
            bottomLeadingRadius: position.roundsBottom ? radius : 0,
            bottomTrailingRadius: position.roundsBottom ? radius : 0,
            topTrailingRadius: position.roundsTop ? radius : 0,
            style: .continuous
        )
        .fill(Theme.surface)
        .overlay(alignment: .bottom) {
            if !position.roundsBottom {
                Rectangle()
                    .fill(Theme.separator)
                    .frame(height: 0.5)
                    .padding(.leading, Theme.Spacing.l)
            }
        }
        // A plain `List` paints a row background across the whole cell and ignores
        // `listRowInsets`, so the card's side margin is drawn here instead.
        .padding(.horizontal, MeetingRowBackground.sideMargin)
    }

    /// The gap between the screen edge and the card.
    static let sideMargin = Theme.Spacing.l
}

extension View {
    /// Makes a plain-`List` row draw its own rounded surface, like the meetings
    /// list, so the whole card travels with a swipe instead of sliding under a
    /// stationary grouped-section mask. The list must use `.listStyle(.plain)`.
    func swipeableCardRow(position: MeetingRowPosition) -> some View {
        self
            .padding(.horizontal, MeetingRowBackground.sideMargin + Theme.Spacing.l)
            .padding(.vertical, Theme.Spacing.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .listRowBackground(MeetingRowBackground(position: position))
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets())
    }
}

extension View {
    /// A section title as its own flat row above card rows (a plain `List`
    /// would pin a real `Section` header).
    func cardSectionHeader(topPadding: CGFloat = 0) -> some View {
        self
            .font(Theme.footnoteEmphasized)
            .foregroundStyle(Theme.textSecondary)
            .padding(.top, topPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: Theme.Spacing.s, leading: Theme.Spacing.screen, bottom: Theme.Spacing.xs, trailing: Theme.Spacing.screen))
    }

    /// Small explanatory text under a group of card rows.
    func cardSectionFooter() -> some View {
        self
            .font(Theme.footnote)
            .foregroundStyle(Theme.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: Theme.Spacing.xs, leading: Theme.Spacing.screen, bottom: 0, trailing: Theme.Spacing.screen))
    }
}
