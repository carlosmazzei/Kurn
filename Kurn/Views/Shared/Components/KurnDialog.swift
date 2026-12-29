//
//  KurnDialog.swift
//  Kurn
//
//  The app's confirmation dialog. When to use it rather than a sheet is
//  "Modal weight" in `Theme.swift`. It covers only the view it is attached to,
//  so it goes on the screen, never on a row, a card or a button.
//

import SwiftUI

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
            .allowsHitTesting(!isPresented)
            .accessibilityHidden(isPresented)
            .overlay {
                if isPresented {
                    ZStack {
                        // static-policy:allow design-color - the scrim behind a dialog is black in both appearances
                        Color.black.opacity(0.42)
                            .ignoresSafeArea()
                            .accessibilityHidden(true)

                        dialog
                            .padding(.horizontal, Theme.Spacing.xxl)
                            .padding(.vertical, Theme.Spacing.m)
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
                    .zIndex(100)
                    .accessibilityElement(children: .contain)
                    .accessibilityAddTraits(.isModal)
                }
            }
            .kurnAnimation(Theme.Motion.quick, value: isPresented)
    }

    private var dialog: some View {
        ViewThatFits(in: .vertical) {
            VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                dialogHeading
                dialogActions
            }
            .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                ScrollView { dialogHeading }
                dialogActions
            }
        }
        .padding(Theme.Spacing.l)
        .frame(maxWidth: 380, alignment: .leading)
        .background(Theme.surface, in: Theme.Corner.card)
        .overlay(
            Theme.Corner.card
                .stroke(Theme.separator, lineWidth: 1)
        )
        // static-policy:allow design-color - a shadow is black in both appearances
        .shadow(color: .black.opacity(0.24), radius: 22, x: 0, y: 12)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) {
            guard secondaryTitle != nil else { return }
            cancel()
        }
    }

    private var dialogHeading: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.m) {
            ZStack {
                Circle()
                    .fill(Theme.wash(iconTint))
                    .frame(width: 36, height: 36)
                Image(systemName: iconSystemName)
                    .font(Theme.calloutEmphasized)
                    .foregroundStyle(iconTint)
            }
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: Theme.Spacing.label) {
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
    }

    private var dialogActions: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.Spacing.group) {
                secondaryButton(singleLine: true)
                primaryButton(singleLine: true)
            }
            VStack(spacing: Theme.Spacing.group) {
                primaryButton(singleLine: false)
                secondaryButton(singleLine: false)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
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
            ? (role == .destructive ? Theme.onAccent : Theme.onInk)
            : Theme.textPrimary

        return Button(role: role == .destructive ? .destructive : nil, action: action) {
            Text(title)
                // White text on `Theme.accentFill` (#D92B21) measures 4.86:1 in
                // both appearances; `Theme.onInk` (systemBackground) on
                // `Theme.ink` (label) is ≥ 15:1 — both clear the 4.5:1 WCAG AA
                // floor at every size.
                .font(isPrimary ? Theme.subheadlineEmphasized : Theme.footnoteEmphasized)
                .lineLimit(singleLine ? 1 : nil)
                .fixedSize(horizontal: singleLine, vertical: true)
                .multilineTextAlignment(.center)
                .padding(.horizontal, Theme.Spacing.m)
                .padding(.vertical, Theme.Spacing.s)
                .frame(maxWidth: .infinity, minHeight: 46)
                .foregroundStyle(foreground)
                .background(background, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

extension View {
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
