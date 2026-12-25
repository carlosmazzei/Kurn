//
//  Buttons.swift
//  Kurn
//
//  Button treatments. Which one an action takes is "Button language" in
//  `Theme.swift`.
//

import SwiftUI

private struct InkProminentModifier: ViewModifier {
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        content
            .buttonStyle(.glassProminent)
            .tint(Theme.ink)
            .foregroundStyle(isEnabled ? Theme.onInk : Theme.textPrimary)
    }
}

private struct KurnRoundControlModifier: ViewModifier {
    let diameter: CGFloat
    let fill: Color

    func body(content: Content) -> some View {
        content
            .frame(width: diameter, height: diameter)
            .background(fill, in: Circle())
            .frame(minWidth: Theme.Metrics.touchTarget, minHeight: Theme.Metrics.touchTarget)
            .contentShape(Rectangle())
    }
}

extension View {
    /// The prominent ink action used across the app: `glassProminent` tinted
    /// `Theme.ink` with a label that tracks the enabled and disabled surfaces.
    func inkProminent() -> some View {
        modifier(InkProminentModifier())
    }

    /// The secondary action beside a primary one: a quiet fill with an ink
    /// label. Blue stays for links and check marks.
    func inkSecondary() -> some View {
        buttonStyle(.bordered).tint(Theme.ink)
    }

    /// A glyph on a filled circle, with a 44pt target however small it is drawn.
    func kurnRoundControl(diameter: CGFloat, fill: Color = Theme.fill) -> some View {
        modifier(KurnRoundControlModifier(diameter: diameter, fill: fill))
    }
}

/// The ghost "Cancel" a running generation offers (the Summary bar's
/// writing state): ⓧ + "Cancel" in footnote/secondary, 44pt tall. Shared so
/// every cancellable generation (summary, knowledge update) looks the same.
struct GenerationCancelButton: View {
    let action: () -> Void

    var body: some View {
        Button(role: .cancel, action: action) {
            HStack(spacing: 6) {
                Image(systemName: "xmark.circle")
                    .accessibilityHidden(true)
                Text(NSLocalizedString("common.cancel", comment: "Cancel"))
            }
            .font(Theme.footnote)
            .foregroundStyle(Theme.textSecondary)
            .padding(.horizontal, 12)
            .frame(minHeight: Theme.Metrics.touchTarget)
        }
        .buttonStyle(.plain)
    }
}
