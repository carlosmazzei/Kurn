//
//  Surfaces.swift
//  Kurn
//
//  What content sits on: cards, grouped rows, nested boxes, notices and the
//  floating composer.
//

import SwiftUI

private struct KurnCardModifier: ViewModifier {
    let padding: CGFloat
    let fill: Color
    let isOutlined: Bool
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(fill, in: Theme.Corner.card)
            .overlay {
                if isOutlined || contrast == .increased {
                    Theme.Corner.card.strokeBorder(Theme.separator, lineWidth: Theme.Metrics.stroke)
                }
            }
    }
}

private struct KurnComposerSurfaceModifier: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        content
            .background(
                reduceTransparency || contrast == .increased
                    ? AnyShapeStyle(Theme.surface) : AnyShapeStyle(.ultraThinMaterial),
                in: Theme.Corner.sheet
            )
            .overlay(
                Theme.Corner.sheet
                    .stroke(Theme.separator, lineWidth: contrast == .increased ? 1.5 : 1)
            )
    }
}

private struct KurnFloatingSurfaceModifier<Surface: InsettableShape>: ViewModifier {
    let shape: Surface
    let isInteractive: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        if reduceTransparency || contrast == .increased {
            content
                .background(Theme.surface, in: shape)
                .overlay {
                    shape.strokeBorder(
                        contrast == .increased ? Theme.textTertiary : Theme.separator,
                        lineWidth: contrast == .increased ? 1.5 : Theme.Metrics.stroke
                    )
                }
        } else {
            content.glassEffect(isInteractive ? .regular.interactive() : .regular, in: shape)
        }
    }
}

/// Something the person should know about the content under it, with the
/// actions that settle it. For a finished operation use `OperationFeedbackBanner`.
struct NoticeBanner<Actions: View>: View {
    let message: String
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.group) {
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .font(Theme.footnote)
                .foregroundStyle(Theme.warning)
                .fixedSize(horizontal: false, vertical: true)
            actions()
        }
        .kurnInset(fill: Theme.wash(Theme.warning))
    }
}

extension NoticeBanner where Actions == EmptyView {
    init(message: String) {
        self.init(message: message) { EmptyView() }
    }
}

extension View {
    /// The rounded card used across screens. Pass `Theme.fill` on a
    /// `readingBackground` page, where `surface` is invisible in light mode;
    /// `isOutlined` is for a card that sits among text, such as a chat reply.
    func kurnCard(
        padding: CGFloat = Theme.Spacing.card,
        fill: Color = Theme.surface,
        isOutlined: Bool = false
    ) -> some View {
        modifier(KurnCardModifier(padding: padding, fill: fill, isOutlined: isOutlined))
    }

    /// A card of rows: each row carries its own padding, with a `RowSeparator`
    /// between them.
    func kurnGroup(fill: Color = Theme.surface) -> some View {
        kurnCard(padding: 0, fill: fill)
    }

    /// A box nested in a card or a page.
    func kurnInset(fill: Color = Theme.fill) -> some View {
        padding(Theme.Spacing.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(fill, in: Theme.Corner.control)
    }

    /// Glass that floats over a page: a bar, a result, a wait. Opaque with an
    /// outline under Reduce Transparency or Increase Contrast. `isInteractive`
    /// is for a surface that carries the controls itself.
    func kurnFloatingSurface(_ shape: some InsettableShape, isInteractive: Bool = false) -> some View {
        modifier(KurnFloatingSurfaceModifier(shape: shape, isInteractive: isInteractive))
    }

    /// Floating composer surface, opaque with Reduce Transparency or Increase Contrast.
    func kurnComposerSurface() -> some View {
        modifier(KurnComposerSurfaceModifier())
    }

    /// The floating glass card of an operation: its progress while it runs and its result after.
    func kurnFeedbackSurface() -> some View {
        padding(.horizontal, Theme.Spacing.l)
            .padding(.vertical, Theme.Spacing.group)
            .kurnFloatingSurface(Theme.Corner.card)
    }

    /// The backdrop of a scrolling page of cards.
    func kurnPageBackground() -> some View {
        background(Theme.background.ignoresSafeArea())
    }

    /// Strip the default `List` row chrome (separator + background) so cards sit
    /// directly on the themed background while keeping swipe actions available.
    func clearListRow(insets: EdgeInsets? = nil) -> some View {
        self
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .listRowInsets(insets ?? EdgeInsets(top: Theme.Spacing.xs, leading: Theme.Spacing.screen, bottom: Theme.Spacing.xs, trailing: Theme.Spacing.screen))
    }
}
