//
//  RecordingLiveActivityWidget.swift
//  KurnLiveActivityExtension
//
//  Live Activity + Dynamic Island for an active recording, styled to match the
//  iOS design handoff: Kurn logo, red record accent, a waveform strip, a live
//  timer, and Pause/Stop pills. Live Activities can't run continuous animations,
//  so the waveform/dot are rendered statically; the timer counts live via
//  `Text(_:style:)`.
//

import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct KurnLiveActivityExtensionBundle: WidgetBundle {
    var body: some Widget {
        RecordingLiveActivityWidget()
        StartRecordingControl()
        StartRecordingWidget()
    }
}

struct RecordingLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RecordingActivityAttributes.self) { context in
            LockScreenRecordingView(context: context)
                .activityBackgroundTint(Theme.Stage.backdrop)
                .activitySystemActionForegroundColor(Theme.Stage.primary)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: Theme.Spacing.s) {
                        KurnLogo(size: 26)
                        RecordingStatusBadge(context: context)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: Theme.Spacing.xxs) {
                        elapsedText(context)
                            // static-policy:allow design-font - fixed height of the Dynamic Island
                            .font(.system(size: 17, weight: .light).monospacedDigit())
                            .foregroundStyle(Theme.Stage.primary)
                        if context.state.highlightCount > 0 {
                            highlightCountBadge(context)
                        }
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    commandButtons(context, height: 34)
                        .padding(.horizontal, Theme.Spacing.xxs)
                        .padding(.top, Theme.Spacing.label)
                        .padding(.bottom, Theme.Spacing.xxs)
                }
            } compactLeading: {
                // Circular clip avoids pill-edge clipping on the icon corners.
                KurnLogo(size: 20)
                    .clipShape(Circle())
                    .padding(.leading, Theme.Spacing.xxs)
            } compactTrailing: {
                // Timer in accent color mirrors the phone-call trailing (one icon, one text).
                elapsedText(context)
                    // static-policy:allow design-font - fixed height of the Dynamic Island
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                    .foregroundStyle(context.state.isPaused ? Theme.Stage.warning : Theme.Stage.record)
                    .frame(width: 44)
                    .minimumScaleFactor(0.8)
                    .padding(.trailing, Theme.Spacing.xxs)
            } minimal: {
                // Circular icon keeps the minimal indicator on-brand.
                KurnLogo(size: 16)
                    .clipShape(Circle())
            }
            .keylineTint(Theme.Stage.record)
        }
    }
}

// MARK: - Lock screen

private struct LockScreenRecordingView: View {
    let context: ActivityViewContext<RecordingActivityAttributes>

    var body: some View {
        VStack(spacing: Theme.Spacing.l) {
            HStack(alignment: .center) {
                HStack(spacing: Theme.Spacing.s) {
                    KurnLogo(size: 28)
                    // The status word, not a colored dot beside the timer,
                    // says whether it is recording or paused: text carries
                    // the state without relying on color, and VoiceOver
                    // reads it as is.
                    VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                        Text("Kurn")
                            .font(Theme.footnoteEmphasized)
                            .foregroundStyle(Theme.Stage.secondary)
                        Text(statusText(context))
                            .font(Theme.captionEmphasized)
                            .foregroundStyle(Theme.Stage.primary)
                            .lineLimit(1)
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: Theme.Spacing.xxs) {
                    elapsedText(context)
                        .font(Theme.timer)
                        .foregroundStyle(Theme.Stage.primary)
                    if context.state.highlightCount > 0 {
                        highlightCountBadge(context)
                    }
                }
            }

            commandButtons(context, height: Theme.Metrics.touchTarget)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .padding(.vertical, Theme.Spacing.row)
        .padding(.horizontal, Theme.Spacing.l)
        .overlay(alignment: .top) {
            LinearGradient(
                colors: [.clear, Theme.Stage.record.opacity(0.65), .clear],
                startPoint: .leading, endPoint: .trailing
            )
            .frame(height: 2)
        }
    }
}

private struct RecordingStatusBadge: View {
    let context: ActivityViewContext<RecordingActivityAttributes>

    var body: some View {
        HStack(spacing: Theme.Spacing.label) {
            Circle()
                .fill(context.state.isPaused ? Theme.Stage.warning : Theme.Stage.record)
                .frame(width: 6, height: 6)
                .accessibilityHidden(true)
            Text(statusText(context))
                .font(Theme.captionEmphasized)
                .foregroundStyle(Theme.Stage.secondary)
                .lineLimit(1)
        }
    }
}

// MARK: - Shared pieces

/// Kurn app glyph: red gradient rounded square with a record-circle.
struct KurnLogo: View {
    var size: CGFloat
    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
            .fill(LinearGradient(
                // static-policy:allow design-color - the app icon's own gradient
                colors: [Color(red: 1, green: 0.231, blue: 0.188), Color(red: 1, green: 0.376, blue: 0.188)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            ))
            .frame(width: size, height: size)
            .overlay {
                ZStack {
                    Circle().stroke(Theme.Stage.primary, lineWidth: size * 0.06).frame(width: size * 0.55, height: size * 0.55)
                    Circle().fill(Theme.Stage.primary).frame(width: size * 0.22, height: size * 0.22)
                }
            }
            // Decorative branding everywhere it's used; in the Dynamic Island's
            // compact/minimal states especially, it shouldn't compete with the
            // actual recording state and timer for VoiceOver's attention.
            .accessibilityHidden(true)
    }
}

@MainActor
private func commandButtons(
    _ context: ActivityViewContext<RecordingActivityAttributes>,
    height: CGFloat
) -> some View {
    // Pause and Highlight grouped on the left; Stop alone on the right, the
    // only red element.
    HStack(spacing: Theme.Spacing.group) {
        HStack(spacing: Theme.Spacing.group) {
            commandLink(
                systemImage: context.state.isPaused ? "play.fill" : "pause.fill",
                label: context.state.isPaused ? "live_activity.resume" : "live_activity.pause",
                intent: RecordingControlIntent(.togglePause),
                style: .prominent,
                height: height
            )
            if !context.state.isPaused {
                Button(intent: RecordingControlIntent(.highlight)) {
                    Image(systemName: "bookmark.fill")
                        // static-policy:allow design-font - glyph in a circle of a fixed height
                        .font(.system(size: height < 40 ? 13 : 15, weight: .bold))
                        .foregroundStyle(Theme.Stage.primary)
                        .frame(width: height, height: height)
                        .background(Theme.Stage.fill, in: Circle())
                        .overlay(Circle().stroke(Theme.Stage.stroke, lineWidth: 0.5))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("live_activity.highlight"))
            }
        }
        Spacer(minLength: Theme.Spacing.group)
        commandLink(
            systemImage: "stop.fill",
            label: "live_activity.stop",
            intent: RecordingControlIntent(.stop),
            style: .destructive,
            height: height
        )
        .fixedSize()
    }
}

@ViewBuilder
private func highlightCountBadge(_ context: ActivityViewContext<RecordingActivityAttributes>) -> some View {
    let count = context.state.highlightCount
    HStack(spacing: Theme.Spacing.xs) {
        Image(systemName: "bookmark.fill")
            .font(Theme.caption2Emphasized)
            .accessibilityHidden(true)
        Text("\(count)")
            .font(Theme.captionEmphasized)
    }
    .foregroundStyle(Theme.Stage.warning)
    .accessibilityElement(children: .combine)
    .accessibilityLabel(highlightCountLabel(count))
}

private func highlightCountLabel(_ count: Int) -> String {
    let format = count == 1
        ? NSLocalizedString("live_activity.highlights.one", comment: "One highlight")
        : NSLocalizedString("live_activity.highlights.other", comment: "Multiple highlights")
    return String(format: format, count)
}

@ViewBuilder
private func elapsedText(_ context: ActivityViewContext<RecordingActivityAttributes>) -> some View {
    if context.state.isPaused {
        Text(context.state.elapsed.clockDisplay)
    } else {
        Text(context.state.referenceDate.addingTimeInterval(-context.state.elapsed), style: .timer)
            .multilineTextAlignment(.trailing)
    }
}

private func statusText(_ context: ActivityViewContext<RecordingActivityAttributes>) -> LocalizedStringKey {
    // Not `context.isStale`: iOS can ignore the app's updates while it records
    // in the background, so a missing update says nothing about the recorder.
    if context.state.isInterrupted { return "live_activity.interrupted" }
    return context.state.isPaused ? "live_activity.paused" : "live_activity.recording"
}

@MainActor
private func commandLink(
    systemImage: String,
    label: LocalizedStringKey,
    intent: RecordingControlIntent,
    style: RecordingCommandStyle,
    height: CGFloat
) -> some View {
    Button(intent: intent) {
        HStack(spacing: Theme.Spacing.label) {
            Image(systemName: systemImage)
                // static-policy:allow design-font - fixed height of the Dynamic Island
                .font(height < 40 ? .system(size: 11, weight: .bold) : Theme.footnoteEmphasized)
                .foregroundStyle(Theme.Stage.primary)
                .accessibilityHidden(true)
            Text(label)
                // static-policy:allow design-font - fixed height of the Dynamic Island
                .font(height < 40 ? .system(size: 12, weight: .semibold) : Theme.subheadlineEmphasized)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .foregroundStyle(Theme.Stage.primary)
        }
        .frame(height: height)
        .padding(.horizontal, height * 0.4)
        // static-policy:allow design-chip - the Live Activity's one command, not a chip
        .background(style.background, in: Capsule())
        .overlay(Capsule().stroke(style.border, lineWidth: 0.5))
    }
    .buttonStyle(.plain)
}

private enum RecordingCommandStyle {
    case prominent
    case destructive

    var background: Color {
        switch self {
        case .prominent: return Theme.Stage.fill
        case .destructive: return Theme.Stage.recordFill
        }
    }

    var border: Color {
        switch self {
        case .prominent: return Theme.Stage.stroke
        case .destructive: return .clear
        }
    }
}

private extension TimeInterval {
    var clockDisplay: String {
        let total = Int(self.rounded())
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%02d:%02d", minutes, seconds)
    }
}
