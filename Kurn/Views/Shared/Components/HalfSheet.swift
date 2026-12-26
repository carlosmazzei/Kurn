//
//  HalfSheet.swift
//  Kurn
//
//  A sheet that opens at half height over the screen it came from. There iOS
//  draws it as translucent glass, which an opaque page would hide; pulled up
//  to full height, it is a page like any other.
//

import SwiftUI

private extension EnvironmentValues {
    /// The page is inside a sheet at half height, so the glass is its background.
    @Entry var isOnSheetGlass = false
}

private struct HalfSheetModifier: ViewModifier {
    @State private var detent = PresentationDetent.medium
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    func body(content: Content) -> some View {
        content
            // Only an upright iPhone has half-height sheets; elsewhere the same sheet is opaque.
            .environment(\.isOnSheetGlass, detent == .medium && horizontalSizeClass == .compact && verticalSizeClass == .regular)
            .presentationDetents([.medium, .large], selection: $detent)
    }
}

private struct HalfSheetPageModifier: ViewModifier {
    @Environment(\.isOnSheetGlass) private var isOnSheetGlass

    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .background((isOnSheetGlass ? Color.clear : Theme.background).ignoresSafeArea())
    }
}

extension View {
    /// On the content of a sheet that opens at half height and can be pulled up.
    func kurnHalfSheet() -> some View {
        modifier(HalfSheetModifier())
    }

    /// On the `List`, `Form` or `ScrollView` inside a `kurnHalfSheet()`. In any
    /// other place it is a page on `Theme.background`.
    func kurnHalfSheetPage() -> some View {
        modifier(HalfSheetPageModifier())
    }
}
