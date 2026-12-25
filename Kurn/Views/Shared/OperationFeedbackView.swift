//
//  OperationFeedbackView.swift
//  Kurn
//
//  OF0: the one presentation of an `OperationOutcome`. A running operation
//  shows its step (and "N of M" with a bar when it knows them); a finished one
//  shows a glass capsule that leaves after a few seconds when all is well, and
//  stays, with its reason, when the person may need to act. The haptic and the
//  VoiceOver announcement belong to this view, so a call site that shows the
//  outcome cannot forget either. All wording and decisions are in KurnCore's
//  `OperationOutcomePresentation` and `OperationFeedbackText`.
//

import KurnCore
import SwiftUI
import UIKit

struct OperationFeedbackBanner: View {
    let outcome: OperationOutcome?
    let onDismiss: () -> Void
    /// Tries again; offered on a result that stays (a failure or a stop the person can act on).
    var onRetry: (() -> Void)?
    var failureDetail: String?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if let outcome {
                content(outcome)
                    .transition(reduceMotion ? .identity : .opacity.combined(with: .move(edge: .top)))
            }
        }
        .kurnAnimation(Theme.Motion.quick, value: outcome)
        .task(id: outcome) { await settle(outcome) }
    }

    @ViewBuilder
    private func content(_ outcome: OperationOutcome) -> some View {
        let presentation = OperationOutcomePresentation(outcome)
        if outcome.isRunning {
            runningRow(outcome, presentation: presentation)
        } else {
            capsule(outcome, presentation: presentation)
        }
    }

    private func runningRow(_ outcome: OperationOutcome, presentation: OperationOutcomePresentation) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(OperationFeedbackText.title(for: outcome))
                    .font(Theme.footnote).foregroundStyle(Theme.textSecondary)
                if let counts = OperationFeedbackText.progressText(for: outcome) {
                    Text(counts).font(Theme.footnote).foregroundStyle(Theme.textTertiary)
                }
            }
            if let fraction = presentation.progressFraction {
                ProgressView(value: fraction).tint(Theme.ink)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("operation.outcome.running")
    }

    private func capsule(_ outcome: OperationOutcome, presentation: OperationOutcomePresentation) -> some View {
        let reason = failureDetail ?? OperationFeedbackText.detail(for: outcome)
        return HStack(alignment: .center, spacing: 10) {
            Image(systemName: Self.symbol(for: presentation.tone))
                .foregroundStyle(Self.color(for: presentation.tone))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(OperationFeedbackText.title(for: outcome))
                    .font(Theme.subheadlineEmphasized).foregroundStyle(Theme.textPrimary)
                if let reason, presentation.staysOnScreen {
                    Text(reason).font(Theme.footnote).foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            if presentation.staysOnScreen {
                if let onRetry {
                    Button(action: onRetry) {
                        Image(systemName: "arrow.clockwise").font(Theme.bodyEmphasized).foregroundStyle(Theme.ink)
                            .frame(minWidth: Theme.Metrics.touchTarget, minHeight: Theme.Metrics.touchTarget).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(NSLocalizedString("detail.try_again", comment: "Try again"))
                    .accessibilityIdentifier("operation.outcome.retry")
                }
                Button(action: onDismiss) {
                    Image(systemName: "xmark").font(Theme.footnote).foregroundStyle(Theme.textSecondary)
                        .frame(minWidth: Theme.Metrics.touchTarget, minHeight: Theme.Metrics.touchTarget).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(NSLocalizedString("operation.outcome.dismiss", comment: "Dismiss a result"))
                .accessibilityIdentifier("operation.outcome.dismiss")
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .glassEffect(in: .rect(cornerRadius: Theme.Radius.card))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("operation.outcome.\(Self.identifier(for: presentation.tone))")
    }

    /// The side effects of a state change: a haptic and an announcement once,
    /// then removal of a result that does not need to stay.
    private func settle(_ outcome: OperationOutcome?) async {
        guard let outcome, !outcome.isRunning else { return }
        let presentation = OperationOutcomePresentation(outcome)
        if let tone = presentation.hapticTone { Self.haptic(for: tone) }
        let announcement = if presentation.staysOnScreen, let failureDetail {
            OperationFeedbackText.title(for: outcome) + ". " + failureDetail
        } else {
            OperationFeedbackText.announcement(for: outcome)
        }
        AccessibilityNotification.Announcement(announcement).post()
        guard !presentation.staysOnScreen else { return }
        try? await Task.sleep(for: .seconds(presentation.displaySeconds))
        if !Task.isCancelled { onDismiss() }
    }

    private static func haptic(for tone: OperationOutcomePresentation.Tone) {
        let generator = UINotificationFeedbackGenerator()
        switch tone {
        case .success: generator.notificationOccurred(.success)
        case .warning: generator.notificationOccurred(.warning)
        case .error: generator.notificationOccurred(.error)
        case .progress, .neutral: break
        }
    }

    private static func symbol(for tone: OperationOutcomePresentation.Tone) -> String {
        switch tone {
        case .success: "checkmark.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .error: "xmark.octagon.fill"
        case .neutral, .progress: "checkmark.circle"
        }
    }

    private static func color(for tone: OperationOutcomePresentation.Tone) -> Color {
        switch tone {
        case .error: Theme.destructive
        default: Theme.textSecondary
        }
    }

    private static func identifier(for tone: OperationOutcomePresentation.Tone) -> String {
        switch tone {
        case .success: "succeeded"
        case .neutral: "neutral"
        case .warning: "warning"
        case .error: "failed"
        case .progress: "running"
        }
    }
}
