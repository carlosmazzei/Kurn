//
//  RecorderPermissionView.swift
//  Kurn
//
//  Shown in the recorder when the microphone is denied: what is missing, the
//  way to Settings, and a close button that discards the empty session. Coming
//  back with the permission granted starts the recording without another tap
//  (`RecordingSessionController.resumeAfterMicrophoneAccess`).
//

import SwiftUI
import UIKit

struct RecorderPermissionView: View {
    let isStarting: Bool
    let onRetry: () -> Void
    let onClose: () -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.l) {
                Image(systemName: "mic.slash")
                    .font(Theme.heroGlyph)
                    .foregroundStyle(Theme.Stage.secondary)
                    .accessibilityHidden(true)
                Text(NSLocalizedString("recorder.permission.title", comment: "Mic permission"))
                    .font(Theme.title3)
                    .foregroundStyle(Theme.Stage.primary)
                    .multilineTextAlignment(.center)
                Text(NSLocalizedString("recorder.permission.message", comment: "How to allow the microphone and what happens then"))
                    .font(Theme.callout)
                    .foregroundStyle(Theme.Stage.secondary)
                    .multilineTextAlignment(.center)
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        openURL(url)
                    }
                } label: {
                    Text(NSLocalizedString("recorder.permission.open_settings", comment: "Open Settings"))
                        .font(Theme.calloutEmphasized)
                }
                .inkProminent()
                .controlSize(.large)
                .disabled(isStarting)
                .padding(.top, Theme.Spacing.label)
                Button(NSLocalizedString("detail.try_again", comment: "Try again"), action: onRetry)
                    .foregroundStyle(Theme.Stage.primary)
                    .disabled(isStarting)
                    .accessibilityIdentifier("recorder.permission.retry")
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 32)
            // Clear of the close button.
            .padding(.vertical, 56)
        }
        .defaultScrollAnchor(.center, for: .alignment)
        .scrollBounceBehavior(.basedOnSize)
        .overlay(alignment: .topTrailing) {
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(Theme.bodyEmphasized)
                    .foregroundStyle(Theme.Stage.secondary)
                    .padding(Theme.Spacing.row)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(NSLocalizedString("common.close", comment: "Close"))
            .padding(Theme.Spacing.group)
        }
    }
}
