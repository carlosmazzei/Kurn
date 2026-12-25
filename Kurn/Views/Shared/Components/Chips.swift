//
//  Chips.swift
//  Kurn
//
//  Every capsule in the app. A new chip is `kurnChip` around its label, or one of
//  the ready-made ones below; none draws its own capsule, so all of them share
//  the 44pt target, Button Shapes and Increase Contrast.
//

import SwiftUI

enum KurnChipSize {
    /// Inline metadata beside text: a tag, a time.
    case tag
    /// A chip in a dense row: a player, the composer.
    case compact
    /// A chip that stands on its own.
    case regular
    /// Metadata led by a `SpeakerAvatar`, which sits close to the edge.
    case avatar

    var insets: EdgeInsets {
        switch self {
        case .tag: EdgeInsets(top: 3, leading: 8, bottom: 3, trailing: 8)
        case .compact: EdgeInsets(top: 6, leading: 10, bottom: 6, trailing: 10)
        case .regular: EdgeInsets(top: 7, leading: 14, bottom: 7, trailing: 14)
        case .avatar: EdgeInsets(top: 3, leading: 3, bottom: 3, trailing: 10)
        }
    }
}

private struct KurnChipModifier: ViewModifier {
    let size: KurnChipSize
    let fill: Color
    let isOutlined: Bool
    let isInteractive: Bool
    @Environment(\.accessibilityShowButtonShapes) private var showButtonShapes
    @Environment(\.colorSchemeContrast) private var contrast

    private var showsStroke: Bool {
        isOutlined || contrast == .increased || (isInteractive && showButtonShapes)
    }

    func body(content: Content) -> some View {
        content
            .padding(size.insets)
            .background(isOutlined ? Color.clear : fill, in: Capsule())
            .overlay {
                if showsStroke {
                    Capsule().strokeBorder(Theme.separator, lineWidth: Theme.Metrics.stroke)
                }
            }
            .frame(
                minWidth: isInteractive ? Theme.Metrics.touchTarget : nil,
                minHeight: isInteractive ? Theme.Metrics.touchTarget : nil
            )
            .contentShape(Rectangle())
    }
}

extension View {
    /// Draws the capsule around a chip's label. `isInteractive` belongs on the
    /// label of a `Button` or `Menu`: it adds the 44pt target.
    func kurnChip(
        _ size: KurnChipSize = .regular,
        fill: Color = Theme.fill,
        isOutlined: Bool = false,
        isInteractive: Bool = false
    ) -> some View {
        modifier(KurnChipModifier(size: size, fill: fill, isOutlined: isOutlined, isInteractive: isInteractive))
    }
}

/// The label of a secondary action: a grey capsule with footnote text, never
/// the system tint. Use it inside a `NavigationLink` or `Menu`;
/// `ActionChip` is the plain button.
struct ActionChipLabel: View {
    let title: String
    var systemImage: String?
    /// Marks a chip that opens a choice.
    var opensMenu = false

    var body: some View {
        HStack(spacing: 6) {
            if let systemImage {
                Image(systemName: systemImage).accessibilityHidden(true)
            }
            Text(title).lineLimit(2)
            if opensMenu {
                Image(systemName: "chevron.down").font(Theme.caption2Emphasized).accessibilityHidden(true)
            }
        }
        .font(Theme.footnoteEmphasized)
        .foregroundStyle(Theme.ink)
        .kurnChip(isInteractive: true)
    }
}

struct ActionChip: View {
    let title: String
    var systemImage: String?
    var opensMenu = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ActionChipLabel(title: title, systemImage: systemImage, opensMenu: opensMenu)
        }
        .buttonStyle(.plain)
    }
}

/// A cited moment ("12:34"): tapping it opens the passage or photo it names.
struct TimestampChip: View {
    let time: TimeInterval
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: systemImage).font(Theme.caption2).accessibilityHidden(true)
                Text(time.clockDisplay).font(Theme.captionEmphasized)
            }
            .foregroundStyle(Theme.link)
            .kurnChip(.compact, isInteractive: true)
        }
        .buttonStyle(.plain)
    }
}

/// Selectable rounded chip used for list filters and speaker filters.
struct FilterChip: View {
    let title: String
    let isSelected: Bool
    /// Optional accent (e.g. a speaker color). Defaults to `Theme.ink`.
    var tint: Color = Theme.ink
    let action: () -> Void
    @Environment(\.accessibilityShowButtonShapes) private var showButtonShapes
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(isSelected ? Theme.footnoteEmphasized : Theme.footnote)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .padding(KurnChipSize.regular.insets)
                .foregroundStyle(isSelected ? selectedForeground : Theme.textSecondary)
                .background(
                    isSelected ? AnyShapeStyle(selectedBackground) : AnyShapeStyle(Theme.fill),
                    in: Capsule()
                )
                .overlay {
                    if isSelected, tint != Theme.ink {
                        Capsule()
                            .strokeBorder(tint, lineWidth: 1.5)
                    } else if showButtonShapes || contrast == .increased {
                        Capsule()
                            .strokeBorder(isSelected ? selectedForeground.opacity(0.4) : Theme.separator, lineWidth: 1)
                    }
                }
                .frame(minWidth: Theme.Metrics.touchTarget, minHeight: Theme.Metrics.touchTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var selectedBackground: Color {
        tint == Theme.ink ? Theme.ink : Theme.wash(tint)
    }

    private var selectedForeground: Color {
        tint == Theme.ink ? Theme.onInk : Theme.textPrimary
    }
}
