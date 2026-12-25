import SwiftUI

/// A self-contained pulsing dot. Isolating the `repeatForever` animation here
/// keeps it from interacting with the recorder's 20 Hz metering re-renders.
/// Shared with the mini bar (`RecordingMiniBar`).
struct PulsingDot: View {
    let color: Color
    var size: CGFloat = 10
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dim = false

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .opacity(dim ? 0.25 : 1)
            .accessibilityHidden(true)
            .onAppear { startPulseIfAllowed() }
            .onChange(of: reduceMotion) { _, reduced in
                if reduced {
                    dim = false
                } else {
                    startPulseIfAllowed()
                }
            }
    }

    private func startPulseIfAllowed() {
        // Reduce Motion: never start the infinite pulse, just render solid.
        guard !reduceMotion else { return }
        // static-policy:allow design-motion - a loop started only when Reduce Motion is off
        withAnimation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true)) {
            dim = true
        }
    }
}
