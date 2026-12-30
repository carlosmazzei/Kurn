import AgentHarness
import SwiftUI

/// What a running reply's activity block needs for its live line.
struct ChatLiveStatus {
    let phase: ChatRunPhase
    let retryDelaySeconds: Double?
    let outputTokens: Int?
    let startedAt: Date?
}

/// The live status line while the agent works: what it is doing, for how long and how many tokens
/// it has written ("✻ Reading transcript of Kickoff 0:12 · 1.2k tokens"). It heads the running
/// reply's activity block, or stands alone before there is one. The wording comes from
/// `ChatActivityPresentation` and `ChatRunPhase`.
struct ChatRunStatusLine: View {
    let status: ChatLiveStatus
    let steps: [AgentRunStep]
    var meetingTitles: [UUID: String] = [:]
    var documentTitles: [UUID: String] = [:]
    /// Whether the block below is open, nil when there is nothing to open.
    var isExpanded: Bool?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func localize(_ key: String) -> String { NSLocalizedString(key, comment: "Live run status") }

    var body: some View {
        let activity = ChatActivityPresentation.liveTitle(phase: status.phase, steps: steps, meetingTitles: meetingTitles,
                                                          documentTitles: documentTitles, localize: localize)
            ?? status.phase.statusText(retryDelaySeconds: status.retryDelaySeconds)
        let tokens = status.outputTokens.flatMap { ChatActivityPresentation.tokenText($0, localize: localize) }
        HStack(spacing: Theme.Spacing.label) {
            Image(systemName: "sparkle")
                .font(Theme.caption)
                .foregroundStyle(Theme.textSecondary)
                .symbolEffect(.pulse, isActive: !reduceMotion)
                .accessibilityHidden(true)
            Text(activity)
                .font(Theme.footnote.italic())
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(2)
                .accessibilityIdentifier("chat.run_status")
            if let startedAt = status.startedAt {
                Text(startedAt, style: .timer)
                    .font(Theme.footnote.monospacedDigit())
                    .foregroundStyle(Theme.textTertiary)
                    .accessibilityHidden(true)
            }
            if let tokens {
                Text(verbatim: "· " + tokens)
                    .font(Theme.footnote.monospacedDigit())
                    .foregroundStyle(Theme.textTertiary)
                    .accessibilityIdentifier("chat.live_usage")
            }
            if let isExpanded {
                Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                    .font(Theme.caption2)
                    .foregroundStyle(Theme.textTertiary)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
