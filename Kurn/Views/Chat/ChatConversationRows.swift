//
//  ChatConversationRows.swift
//  Kurn
//
//  Self-contained rows of the chat conversation, split out of
//  `MeetingChatConversationView`: the starter questions and the retry button.
//

import SwiftUI

/// Four tappable questions while the conversation is empty — tapping one
/// fills the composer and sends it, same text either scope.
struct ChatStarterSuggestions: View {
    let onPick: (String) -> Void

    static let suggestionKeys = [
        "chat.suggest.decisions",
        "chat.suggest.next_steps",
        "chat.suggest.open",
        "chat.suggest.email"
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.group) {
            ForEach(Self.suggestionKeys, id: \.self) { key in
                let text = NSLocalizedString(key, comment: "Starter suggestion")
                Button {
                    onPick(text)
                } label: {
                    Text(text)
                        .font(Theme.footnote)
                        .foregroundStyle(Theme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, Theme.Spacing.row)
                        .padding(.vertical, Theme.Spacing.group)
                        .kurnCard(padding: 0, isOutlined: true)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// Shown under an unanswered question — cancelled mid-stream, or failed
/// before/without producing an answer — so the interruption isn't a dead
/// end. Only one can exist at a time (there's at most one trailing
/// unanswered question), mirroring Claude/ChatGPT's own retry affordance.
struct ChatRetryButton: View {
    let isEnabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Theme.Spacing.label) {
                Image(systemName: "arrow.clockwise")
                    .font(Theme.caption)
                    .accessibilityHidden(true)
                Text(NSLocalizedString("chat.retry", comment: "Retry a cancelled or failed question"))
                    .font(Theme.footnote)
            }
            .foregroundStyle(Theme.link)
            .kurnChip(isInteractive: true)
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityIdentifier("chat.retry")
    }
}
