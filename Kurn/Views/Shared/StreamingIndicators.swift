//
//  StreamingIndicators.swift
//  Kurn
//
//  The cues for a model's output on its way into view: the blinking cursor
//  trailing text that is still being written (the chat's reply and the
//  summary's live draft) and the pulsing sparkle of a line that says a model
//  is working.
//

import SwiftUI

/// A small blinking bar trailing a streaming reply's text, the same "still
/// typing" cue Claude/ChatGPT-style chat UIs use. Purely decorative — the
/// growing text and the status line beside it already convey progress to
/// VoiceOver, so this renders solid (no blink) rather than looping under
/// Reduce Motion, matching `RecorderView`'s `PulsingDot`.
struct StreamingCursor: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dim = false

    var body: some View {
        Capsule()
            .fill(Theme.textSecondary)
            .frame(width: 2, height: 14)
            .opacity(dim ? 0.15 : 1)
            .accessibilityHidden(true)
            .onAppear {
                guard !reduceMotion else { return }
                // static-policy:allow design-motion - a loop started only when Reduce Motion is off
                withAnimation(.easeInOut(duration: 0.6).repeatForever(autoreverses: true)) {
                    dim = true
                }
            }
    }
}

/// The sparkle that starts every line saying a model is working (Ask's status
/// and reasoning lines, the summary's status line). It pulses while the work
/// runs and stays still under Reduce Motion; the words beside it carry the
/// meaning, so it is hidden from VoiceOver.
struct WorkingSparkle: View {
    var isActive = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Image(systemName: "sparkle")
            .font(Theme.caption)
            .foregroundStyle(Theme.textSecondary)
            .symbolEffect(.pulse, isActive: isActive && !reduceMotion)
            .accessibilityHidden(true)
    }
}
