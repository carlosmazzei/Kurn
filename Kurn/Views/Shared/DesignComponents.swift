//
//  DesignComponents.swift
//  Kurn
//
//  Reusable UI building blocks from the iOS design handoff: the status pill,
//  filter chips, and the rounded card surface. Kept in one place so every screen
//  shares the exact same tokens (radii, colors, padding).
//

import KurnCore
import SwiftUI

/// Compact wrapping layout for metadata and chips. Items move to the next line
/// as a unit, so an icon never becomes separated from its label.
struct FlowLayout: Layout {
    var horizontalSpacing: CGFloat = 6
    var verticalSpacing: CGFloat = 6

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

/// Small colored pill showing a transcription status (dot/symbol + label).
struct StatusBadge: View {
    let status: TranscriptionStatus
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        if let label {
            HStack(spacing: 4) {
                if differentiateWithoutColor {
                    Image(systemName: symbolName)
                        .font(.caption2.weight(.semibold))
                        .accessibilityHidden(true)
                } else {
                    Circle()
                        .fill(color)
                        .frame(width: 5, height: 5)
                        .accessibilityHidden(true)
                }
                Text(label)
                    .font(.caption2.weight(.semibold))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .background(color.opacity(contrast == .increased ? 0.10 : 0.12), in: Capsule())
            .overlay {
                if contrast == .increased {
                    Capsule().strokeBorder(color.opacity(0.75), lineWidth: 1)
                }
            }
            .foregroundStyle(color)
        }
    }

    private var symbolName: String {
        switch status {
        case .none: return "circle.dashed"
        case .inProgress: return "waveform"
        case .pending: return "clock.fill"
        case .done: return "checkmark.circle.fill"
        case .failed: return "exclamationmark.triangle.fill"
        }
    }

    private var label: String? {
        switch status {
        case .none: return NSLocalizedString("status.todo", comment: "To transcribe")
        case .inProgress: return NSLocalizedString("status.in_progress", comment: "")
        case .pending: return NSLocalizedString("status.pending", comment: "Queued to resume")
        case .done: return NSLocalizedString("status.done", comment: "")
        case .failed: return NSLocalizedString("status.failed", comment: "")
        }
    }

    private var color: Color {
        switch status {
        case .none: return Theme.textSecondary
        case .inProgress, .pending: return Theme.warning
        case .done: return Theme.success
        case .failed: return Theme.destructive
        }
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
                .font(.system(.footnote, design: .default, weight: isSelected ? .semibold : .regular))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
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
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var selectedBackground: Color {
        tint == Theme.ink ? Theme.ink : tint.opacity(0.18)
    }

    private var selectedForeground: Color {
        tint == Theme.ink ? Theme.onInk : Theme.textPrimary
    }
}

/// Title with its explanation directly underneath, for Form rows (toggles,
/// pickers, buttons) whose meaning would otherwise live in a section footer
/// several rows away from the control it describes.
/// The 30pt grey icon well used by every Settings hub row — one component
/// so all screens share the same well size, radius and glyph colour.
struct SettingsRowIcon: View {
    let systemImage: String

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 15))
            .foregroundStyle(Theme.textSecondary)
            .accessibilityHidden(true)
            .frame(width: 30, height: 30)
            .background(Theme.fill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

struct SettingsRowLabel: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
            Text(detail)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

enum KurnDialogActionRole: Equatable {
    case normal
    case destructive
}

/// App-styled modal confirmation surface used where native alerts are too
/// constrained for Kurn's settings flows.
struct KurnDialogModifier: ViewModifier {
    @Binding var isPresented: Bool
    @AccessibilityFocusState private var titleFocused: Bool
    let iconSystemName: String
    let iconTint: Color
    let title: String
    let message: String
    let primaryTitle: String
    let primaryRole: KurnDialogActionRole
    let primaryAction: () -> Void
    let secondaryTitle: String?
    let secondaryAction: () -> Void

    func body(content: Content) -> some View {
        content
            .accessibilityHidden(isPresented)
            .overlay {
                if isPresented {
                    ZStack {
                        Color.black.opacity(0.42)
                            .ignoresSafeArea()
                            .accessibilityHidden(true)

                        dialog
                            .padding(.horizontal, 24)
                            .padding(.vertical, 12)
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
                    .zIndex(100)
                    .accessibilityElement(children: .contain)
                    .accessibilityAddTraits(.isModal)
                }
            }
            .kurnAnimation(.easeInOut(duration: 0.18), value: isPresented)
    }

    private var dialog: some View {
        ViewThatFits(in: .vertical) {
            dialogContent
                .fixedSize(horizontal: false, vertical: true)
            ScrollView {
                dialogContent
            }
        }
        .padding(18)
        .frame(maxWidth: 380, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Theme.separator, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.24), radius: 22, x: 0, y: 12)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) {
            guard secondaryTitle != nil else { return }
            cancel()
        }
    }

    private var dialogContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    Circle()
                        .fill(iconTint.opacity(0.14))
                        .frame(width: 36, height: 36)
                    Image(systemName: iconSystemName)
                        .font(Theme.calloutEmphasized)
                        .foregroundStyle(iconTint)
                        .accessibilityHidden(true)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(title)
                        .font(Theme.headline)
                        .foregroundStyle(Theme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("dialog.title")
                        .accessibilityFocused($titleFocused)
                        .onAppear { titleFocused = true }
                    if !message.isEmpty {
                        Text(message)
                            .font(Theme.footnote)
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("dialog.message")
                    }
                }
            }

            // Side by side while both titles fit on one line each; otherwise
            // stacked full-width (primary first, as native alerts do), so a
            // long localized title wraps instead of shrinking or truncating.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    secondaryButton(singleLine: true)
                    primaryButton(singleLine: true)
                }
                VStack(spacing: 10) {
                    primaryButton(singleLine: false)
                    secondaryButton(singleLine: false)
                }
            }
        }
    }

    private func primaryButton(singleLine: Bool) -> some View {
        dialogButton(
            title: primaryTitle,
            role: primaryRole,
            isPrimary: true,
            singleLine: singleLine
        ) {
            primaryAction()
            isPresented = false
        }
        .accessibilityIdentifier("dialog.primary")
    }

    @ViewBuilder
    private func secondaryButton(singleLine: Bool) -> some View {
        if let secondaryTitle {
            dialogButton(
                title: secondaryTitle,
                role: .normal,
                isPrimary: false,
                singleLine: singleLine
            ) { cancel() }
            .accessibilityIdentifier("dialog.secondary")
        }
    }

    private func cancel() {
        secondaryAction()
        isPresented = false
    }

    /// `singleLine` keeps the title unwrapped and reports its full width, so
    /// `ViewThatFits` can reject the side-by-side layout when the titles
    /// would not fit; the stacked variant wraps instead.
    private func dialogButton(
        title: String,
        role: KurnDialogActionRole,
        isPrimary: Bool,
        singleLine: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let background = isPrimary
            ? (role == .destructive ? Theme.accentFill : Theme.ink)
            : Theme.fill
        let foreground = isPrimary
            ? (role == .destructive ? Color.white : Theme.onInk)
            : Theme.textPrimary

        return Button(role: role == .destructive ? .destructive : nil, action: action) {
            Text(title)
                // White text on `Theme.accentFill` (#D92B21) measures 4.86:1 in
                // both appearances; `Theme.onInk` (systemBackground) on
                // `Theme.ink` (label) is ≥ 15:1 — both clear the 4.5:1 WCAG AA
                // floor at every size.
                .font(isPrimary ? .system(.subheadline, design: .default, weight: .bold) : Theme.footnoteEmphasized)
                .lineLimit(singleLine ? 1 : nil)
                .fixedSize(horizontal: singleLine, vertical: true)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: 46)
                .foregroundStyle(foreground)
                .background(background, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

private struct KurnCardModifier: ViewModifier {
    let padding: CGFloat
    let cornerRadius: CGFloat
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay {
                if contrast == .increased {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Theme.separator, lineWidth: 1)
                }
            }
    }
}

private struct KurnComposerSurfaceModifier: ViewModifier {
    let cornerRadius: CGFloat
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        content
            .background(
                reduceTransparency ? AnyShapeStyle(Theme.surface) : AnyShapeStyle(.ultraThinMaterial),
                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(Theme.separator, lineWidth: contrast == .increased ? 1.5 : 1)
            )
    }
}

private struct InkProminentModifier: ViewModifier {
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        content
            .buttonStyle(.glassProminent)
            .tint(Theme.ink)
            .foregroundStyle(isEnabled ? Theme.onInk : Theme.textPrimary)
    }
}

extension View {
    /// The standard rounded card surface (#1C1C1E in dark) used across screens.
    func kurnCard(padding: CGFloat = 16, cornerRadius: CGFloat = Theme.Radius.card) -> some View {
        modifier(KurnCardModifier(padding: padding, cornerRadius: cornerRadius))
    }

    /// Floating composer surface that honors Reduce Transparency and Increase Contrast.
    func kurnComposerSurface(cornerRadius: CGFloat = Theme.Radius.sheet) -> some View {
        modifier(KurnComposerSurfaceModifier(cornerRadius: cornerRadius))
    }

    /// The prominent ink action used across the app: `glassProminent` tinted
    /// `Theme.ink` with a label that tracks the enabled and disabled surfaces.
    func inkProminent() -> some View {
        modifier(InkProminentModifier())
    }

    /// Strip the default `List` row chrome (separator + background) so cards sit
    /// directly on the themed background while keeping swipe actions available.
    func clearListRow(insets: EdgeInsets? = nil) -> some View {
        self
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .listRowInsets(insets ?? EdgeInsets(top: 4, leading: 20, bottom: 4, trailing: 20))
    }

    func kurnDialog(
        isPresented: Binding<Bool>,
        iconSystemName: String,
        iconTint: Color,
        title: String,
        message: String,
        primaryTitle: String,
        primaryRole: KurnDialogActionRole = .normal,
        primaryAction: @escaping () -> Void,
        secondaryTitle: String? = nil,
        secondaryAction: @escaping () -> Void = {}
    ) -> some View {
        modifier(
            KurnDialogModifier(
                isPresented: isPresented,
                iconSystemName: iconSystemName,
                iconTint: iconTint,
                title: title,
                message: message,
                primaryTitle: primaryTitle,
                primaryRole: primaryRole,
                primaryAction: primaryAction,
                secondaryTitle: secondaryTitle,
                secondaryAction: secondaryAction
            )
        )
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
            .frame(minHeight: 44)
        }
        .buttonStyle(.plain)
    }
}
