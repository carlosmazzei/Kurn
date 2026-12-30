//
//  StreamingIndicators.swift
//  Kurn
//
//  The cues for a model's output on its way into view: the blinking cursor
//  trailing text that is still being written (the chat's reply and the
//  summary's live draft) and the slow pulse of a summary's status line.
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

/// A slow, looping opacity pulse on a line that says a model is working, so a
/// long wait still reads as active. Reduce Motion keeps the line at full
/// opacity, matching `StreamingCursor`.
struct BreathingOpacity: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dim = false

    func body(content: Content) -> some View {
        content
            .opacity(dim ? 0.55 : 1)
            .onAppear {
                guard !reduceMotion else { return }
                // static-policy:allow design-motion - a loop started only when Reduce Motion is off
                withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                    dim = true
                }
            }
    }
}
