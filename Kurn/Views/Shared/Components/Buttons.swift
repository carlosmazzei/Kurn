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
            .kurnTouchTarget()
    }
}

extension View {
    /// The 44pt target of an icon-only control, on the button's label.
    func kurnTouchTarget() -> some View {
        frame(minWidth: Theme.Metrics.touchTarget, minHeight: Theme.Metrics.touchTarget)
            .contentShape(Rectangle())
    }

    /// The Record action, the one prominent button that is red.
    func recordProminent() -> some View {
        buttonStyle(.glassProminent).tint(Theme.record)
    }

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
            HStack(spacing: Theme.Spacing.label) {
                Image(systemName: "xmark.circle")
                    .accessibilityHidden(true)
                Text(NSLocalizedString("common.cancel", comment: "Cancel"))
            }
            .font(Theme.footnote)
            .foregroundStyle(Theme.textSecondary)
            .padding(.horizontal, Theme.Spacing.m)
            .frame(minHeight: Theme.Metrics.touchTarget)
        }
        .buttonStyle(.plain)
    }
}

/// ⓧ at the end of a row: closes, removes or cancels what the row shows.
struct DismissButton: View {
    /// What VoiceOver says it dismisses.
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark.circle.fill")
                .font(Theme.body)
                .foregroundStyle(Theme.textTertiary)
                .kurnTouchTarget()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// The glass copy button beside a sheet's primary action. The glyph turns into
/// a check mark once the text is on the clipboard.
struct CopyButton: View {
    let label: String
    let didCopy: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: didCopy ? "checkmark" : "doc.on.doc")
                .frame(width: Theme.Metrics.touchTarget, height: Theme.Metrics.touchTarget)
        }
        .buttonStyle(.glass)
        .accessibilityLabel(label)
    }
}

/// A chevron that is a button of its own, for a row whose body does something
/// else, such as choosing the folder the chevron opens.
struct DisclosureButton: View {
    /// What VoiceOver says it opens.
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            DisclosureChevron()
                .frame(minWidth: Theme.Metrics.touchTarget, alignment: .trailing)
                // The target reaches into the row's own padding, so a row with
                // a chevron is no taller than one without.
                .padding(.vertical, 14)
                .contentShape(Rectangle())
                .padding(.vertical, -14)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
