//
//  RecorderStatusView.swift
//  Kurn
//
//  The state of the capture under the recorder's timer, with the reason and the
//  next step right below it when something stopped the capture.
//

import SwiftUI

struct RecorderStatusView: View {
    let vm: RecorderViewModel

    private var status: RecorderCaptureStatus { vm.captureStatus }

    var body: some View {
        VStack(spacing: Theme.Spacing.s) {
            if status != .idle {
                HStack(spacing: Theme.Spacing.s) {
                    indicator
                        .accessibilityHidden(true)
                    Text(status.line(microphone: vm.currentMicName))
                        .font(Theme.footnote)
                        .foregroundStyle(Theme.Stage.secondary)
                        .multilineTextAlignment(.center)
                        .accessibilityIdentifier("recorder.status")
                }
            }
            if let detail = vm.statusDetail {
                Label(detail, systemImage: "exclamationmark.triangle.fill")
                    .font(Theme.footnote)
                    .foregroundStyle(Theme.Stage.warning)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("recorder.status.detail")
            }
        }
    }

    @ViewBuilder
    private var indicator: some View {
        switch status {
        case .recording:
            PulsingDot(color: Theme.Stage.record, size: 9)
        case .paused, .interrupted:
            Circle()
                .fill(Theme.Stage.warning)
                .frame(width: 9, height: 9)
        case .starting, .saving:
            ProgressView()
                .tint(Theme.Stage.primary)
        case .idle:
            EmptyView()
        }
    }
}
