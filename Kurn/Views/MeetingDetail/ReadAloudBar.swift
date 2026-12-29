//
//  ReadAloudBar.swift
//  Kurn
//
//  The floating read-aloud bar that replaces the Ask bar at the bottom of a
//  meeting's detail screen while a summary is being read: what is
//  happening and for how long, prev/play/next, close, and the share of the text read so far (an
//  unmeasured bar while the audio is being prepared). State stays in `ReadAloudController.shared`, the same
//  singleton `ReadAloudControl` drives on the wiki and document screens —
//  this is only the summary's floating chrome for it.
//

import KurnCore
import SwiftUI

struct ReadAloudBar: View {
    let item: ReadAloudItem
    /// Line the bar leads with; the summary's "Reading the summary" by default,
    /// other surfaces pass their own ("Reading the document").
    var title: String = NSLocalizedString("detail.read_aloud.title", comment: "Reading the summary")

    @Environment(AppSettings.self) private var settings
    @Environment(\.colorSchemeContrast) private var contrast
    @ScaledMetric(relativeTo: .caption) private var progressHeight: CGFloat = 16

    private var controller: ReadAloudController { .shared }
    private var phase: ReadAloudController.Phase { controller.phase(for: item.id) }
    /// A failed read leaves `phase == .idle` plus a recorded error — the bar
    /// stays mounted in that state so the message is seen and can be closed.
    private var readError: AppError? { controller.error(for: item.id) }
    private var errorOnly: Bool { phase == .idle && readError != nil }

    var body: some View {
        Group {
            if errorOnly, let readError {
                errorRow(readError)
            } else {
                TimelineView(.periodic(from: .now, by: 0.5)) { context in
                    VStack(spacing: Theme.Spacing.label) {
                        transportRow(at: context.date)
                        // One height for both states, so the bar does not jump.
                        progressRow.frame(minHeight: progressHeight)
                        if let readError {
                            Text(readError.errorDescription ?? "")
                                .font(Theme.footnote)
                                .foregroundStyle(Theme.destructive)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, Theme.Spacing.row)
        .padding(.vertical, Theme.Spacing.group)
        // Opaque: small figures over a page of text do not read through glass.
        .background(Theme.surface, in: Theme.Corner.sheet)
        .overlay(
            Theme.Corner.sheet
                .strokeBorder(Theme.separator, lineWidth: contrast == .increased ? 1.5 : 1)
        )
        .padding(.horizontal, Theme.Spacing.row)
        .padding(.bottom, Theme.Spacing.label)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }

    private func errorRow(_ error: AppError) -> some View {
        HStack(spacing: Theme.Spacing.group) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(title)
                    .font(Theme.subheadlineEmphasized)
                    .foregroundStyle(Theme.textPrimary)
                Text(error.errorDescription ?? "")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.destructive)
            }
            Spacer(minLength: Theme.Spacing.s)
            transportButton(icon: "xmark",
                            label: NSLocalizedString("read_aloud.dismiss_error", comment: "Dismiss")) {
                controller.clearError(for: item.id)
            }
        }
    }

    /// What is happening and for how long, then the transport and close.
    private func transportRow(at date: Date) -> some View {
        HStack(spacing: Theme.Spacing.label) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(statusText)
                    .font(Theme.subheadlineEmphasized)
                    .foregroundStyle(Theme.textPrimary)
                Text(elapsedText(at: date))
                    .font(Theme.caption)
                    .monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .accessibilityElement(children: .combine)
            Spacer(minLength: Theme.Spacing.s)
            transportButton(icon: "backward.fill",
                            label: NSLocalizedString("read_aloud.previous", comment: "Previous paragraph")) {
                controller.skip(by: -1)
            }
            toggleButton
            transportButton(icon: "forward.fill",
                            label: NSLocalizedString("read_aloud.next", comment: "Next paragraph")) {
                controller.skip(by: 1)
            }
            transportButton(icon: "xmark",
                            label: NSLocalizedString("read_aloud.stop", comment: "Stop reading")) {
                controller.stop()
            }
        }
    }

    private var statusText: String {
        switch phase {
        case .preparing: return NSLocalizedString("read_aloud.status.preparing", comment: "Preparing")
        case .paused: return NSLocalizedString("read_aloud.status.paused", comment: "Paused")
        default: return NSLocalizedString("read_aloud.status.reading", comment: "Reading")
        }
    }

    /// While preparing there is no share to report: a provider answers with the
    /// whole audio at once.
    @ViewBuilder
    private var progressRow: some View {
        if phase == .preparing {
            IndeterminateBar()
                .accessibilityLabel(NSLocalizedString("read_aloud.preparing", comment: "Preparing audio"))
        } else {
            let fraction = controller.readFraction
            HStack(spacing: Theme.Spacing.group) {
                ProgressView(value: fraction)
                    .progressViewStyle(.linear)
                    .tint(Theme.ink)
                Text(fraction.formatted(.percent.precision(.fractionLength(0))))
                    .font(Theme.caption)
                    .monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
                    .accessibilityHidden(true)
            }
        }
    }

    private func elapsedText(at date: Date) -> String {
        let elapsed = controller.elapsed(at: date)
        guard phase == .preparing else { return elapsed.clockDisplay }
        return Duration.seconds(Int(elapsed)).formatted(.units(allowed: [.seconds], width: .narrow))
    }

    private func transportButton(icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(Theme.calloutEmphasized)
                .foregroundStyle(Theme.ink)
                .kurnTouchTarget()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var toggleButton: some View {
        Button {
            controller.toggle(item, settings: settings)
        } label: {
            Group {
                if phase == .preparing {
                    ProgressView()
                        .controlSize(.small)
                        .tint(Theme.onInk)
                } else {
                    Image(systemName: phase == .paused ? "play.fill" : "pause.fill")
                        .font(Theme.calloutEmphasized)
                        .foregroundStyle(Theme.onInk)
                }
            }
            .foregroundStyle(Theme.onInk)
            .kurnRoundControl(diameter: 38, fill: Theme.ink)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(toggleAccessibilityLabel)
        .accessibilityIdentifier("readAloud.toggle")
    }

    private var toggleAccessibilityLabel: String {
        switch phase {
        case .preparing: return NSLocalizedString("read_aloud.preparing", comment: "Preparing audio")
        case .paused: return NSLocalizedString("read_aloud.resume", comment: "Resume reading")
        default: return NSLocalizedString("read_aloud.pause", comment: "Pause reading")
        }
    }
}

/// A segment sliding along a track: work with no measurable share. It rests in
/// place with Reduce Motion.
private struct IndeterminateBar: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            TimelineView(.animation(paused: reduceMotion)) { context in
                let cycle = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.4) / 1.4
                Capsule()
                    .fill(Theme.ink)
                    .frame(width: width * 0.3)
                    .offset(x: reduceMotion ? width * 0.35 : width * (cycle * 1.3 - 0.3))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(height: 4)
        // static-policy:allow design-chip - a progress track, not a chip
        .background(Theme.fill, in: Capsule())
        .clipShape(Capsule())
        .accessibilityElement()
    }
}

/// The ghost "Listen" button that starts read-aloud for an item — the Summary
/// bar's and the Knowledge sheet's entry point. Playback chrome (transport,
/// progress, errors) lives in `ReadAloudBar`; this is only the way in.
struct ReadAloudListenButton: View {
    let item: ReadAloudItem

    @Environment(AppSettings.self) private var settings

    private var controller: ReadAloudController { .shared }

    var body: some View {
        Button { controller.toggle(item, settings: settings) } label: {
            HStack(spacing: Theme.Spacing.label) {
                Image(systemName: "speaker.wave.2")
                    .accessibilityHidden(true)
                Text(NSLocalizedString("detail.summary.listen", comment: "Listen"))
            }
            .font(Theme.footnote)
            .foregroundStyle(Theme.textSecondary)
            .padding(.horizontal, Theme.Spacing.m)
            .frame(minHeight: Theme.Metrics.touchTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("readAloud.listen")
    }
}
