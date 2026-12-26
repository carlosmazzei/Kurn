//
//  Reading.swift
//  Kurn
//
//  Long text to be read: a summary, a document, an answer.
//

import SwiftUI

private struct KurnReadingColumnModifier: ViewModifier {
    let alignment: Alignment

    @ScaledMetric(relativeTo: .body) private var lineSpacing = Theme.Reading.lineSpacing

    func body(content: Content) -> some View {
        content
            .lineSpacing(lineSpacing)
            .frame(maxWidth: Theme.Reading.maxWidth, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: alignment)
    }
}

extension View {
    /// The measure and line spacing of text that is read rather than scanned.
    /// `alignment` places the column on a screen wider than it.
    func kurnReadingColumn(alignment: Alignment = .center) -> some View {
        modifier(KurnReadingColumnModifier(alignment: alignment))
    }
}
