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
                .activityBackgroundTint(.kurnActivityBackground)
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 8) {
                        KurnLogo(size: 26)
                        RecordingStatusBadge(context: context)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 2) {
                        elapsedText(context)
                            .font(.system(size: 17, weight: .light, design: .rounded).monospacedDigit())
                            .foregroundStyle(.white)
                        if context.state.highlightCount > 0 {
                            highlightCountBadge(context)
                        }
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    commandButtons(context, height: 34)
                        .padding(.horizontal, 2)
                        .padding(.top, 6)
                        .padding(.bottom, 2)
                }
            } compactLeading: {
                // Circular clip avoids pill-edge clipping on the icon corners.
                KurnLogo(size: 20)
                    .clipShape(Circle())
                    .padding(.leading, 2)
            } compactTrailing: {
                // Timer in accent color mirrors the phone-call trailing (one icon, one text).
                elapsedText(context)
                    .font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(context.state.isPaused ? Color.kurnPaused : Color.kurnAccent)
                    .frame(width: 44)
                    .minimumScaleFactor(0.8)
                    .padding(.trailing, 2)
            } minimal: {
                // Circular icon keeps the minimal indicator on-brand.
                KurnLogo(size: 16)
                    .clipShape(Circle())
            }
            .keylineTint(.kurnAccent)
        }
    }
}

// MARK: - Lock screen

private struct LockScreenRecordingView: View {
    let context: ActivityViewContext<RecordingActivityAttributes>

    var body: some View {
        VStack(spacing: 14) {
            HStack(alignment: .center) {
                HStack(spacing: 8) {
                    KurnLogo(size: 28)
                    // The status word, not a colored dot beside the timer,
                    // says whether it is recording or paused: text carries
                    // the state without relying on color, and VoiceOver
                    // reads it as is.
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Kurn")
                            .font(.system(.footnote, design: .default, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.65))
                        Text(statusText(context))
                            .font(.system(.caption, design: .rounded, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.85))
                            .lineLimit(1)
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    elapsedText(context)
                        .font(.system(.title2, design: .rounded, weight: .light).monospacedDigit())
                        .foregroundStyle(.white)
                    if context.state.highlightCount > 0 {
                        highlightCountBadge(context)
                    }
                }
            }

            commandButtons(context, height: 44)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .padding(.vertical, 14)
        .padding(.horizontal, 16)
        .overlay(alignment: .top) {
            LinearGradient(
                colors: [.clear, Color.kurnAccent.opacity(0.65), .clear],
                startPoint: .leading, endPoint: .trailing
            )
            .frame(height: 2)
        }
    }
}

private struct RecordingStatusBadge: View {
    let context: ActivityViewContext<RecordingActivityAttributes>

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(context.state.isPaused ? Color.kurnPaused : Color.kurnAccent)
                .frame(width: 6, height: 6)
                .accessibilityHidden(true)
            Text(statusText(context))
                .font(.system(.caption, design: .rounded, weight: .semibold))
                .foregroundStyle(.white.opacity(0.75))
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
                colors: [Color(red: 1, green: 0.231, blue: 0.188), Color(red: 1, green: 0.376, blue: 0.188)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            ))
            .frame(width: size, height: size)
            .overlay {
                ZStack {
                    Circle().stroke(.white, lineWidth: size * 0.06).frame(width: size * 0.55, height: size * 0.55)
                    Circle().fill(.white).frame(width: size * 0.22, height: size * 0.22)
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
    HStack(spacing: 10) {
        HStack(spacing: 10) {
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
                        .font(.system(size: height < 40 ? 13 : 15, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: height, height: height)
                        .background(Color.white.opacity(0.12), in: Circle())
                        .overlay(Circle().stroke(.white.opacity(0.1), lineWidth: 0.5))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("live_activity.highlight"))
            }
        }
        Spacer(minLength: 10)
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
    HStack(spacing: 3) {
        Image(systemName: "bookmark.fill")
            .font(.system(.caption2, weight: .bold))
            .accessibilityHidden(true)
        Text("\(count)")
            .font(.system(.caption, design: .rounded, weight: .semibold))
    }
    .foregroundStyle(Color.kurnHighlight)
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
    // Stale: the app stopped refreshing this activity, so its recorder was
    // suspended or is gone; say so instead of showing a timer that still runs.
    if context.isStale { return "live_activity.stale" }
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
        HStack(spacing: 7) {
            Image(systemName: systemImage)
                .font(height < 40 ? .system(size: 11, weight: .bold) : .system(.footnote, weight: .bold))
                .foregroundStyle(.white)
                .accessibilityHidden(true)
            Text(label)
                .font(height < 40 ? .system(size: 12, weight: .semibold) : .system(.subheadline, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .foregroundStyle(.white)
        }
        .frame(height: height)
        .padding(.horizontal, height * 0.4)
        .background(style.background, in: Capsule())
        .overlay(Capsule().stroke(.white.opacity(style.borderOpacity), lineWidth: 0.5))
    }
    .buttonStyle(.plain)
}

private enum RecordingCommandStyle {
    case prominent
    case destructive

    var background: Color {
        switch self {
        case .prominent: return .white.opacity(0.12)
        case .destructive: return .kurnStop.opacity(0.85)
        }
    }

    var borderOpacity: Double {
        switch self {
        case .prominent: return 0.1
        case .destructive: return 0
        }
    }
}

extension Color {
    static let kurnActivityBackground = Color(red: 0.055, green: 0.055, blue: 0.071)
    static let kurnAccent = Color(red: 1.0, green: 0.231, blue: 0.188)
    static let kurnPaused = Color(red: 1.0, green: 0.624, blue: 0.039)
    static let kurnStop = Color(red: 1.0, green: 0.231, blue: 0.188)
    /// Matches `Theme.warning` in the app target: orange = user-marked.
    static let kurnHighlight = Color(red: 1.0, green: 0.624, blue: 0.039)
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
