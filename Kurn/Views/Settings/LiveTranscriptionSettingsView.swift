//
//  LiveTranscriptionSettingsView.swift
//  Kurn
//
//  Transcribing while recording: whether it is on and which model does it.
//  Opened from the Transcription screen, whose choices are for the
//  transcription made after the recording.
//

import KurnCore
import SwiftUI

struct LiveTranscriptionSettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(ModelDownloadController.self) private var downloads
    /// Opens the large-transfer switches after they refused a download.
    let onOpenNetworkSettings: () -> Void
    @State private var pendingPermission: CloudLivePermission?

    var body: some View {
        Form {
            Section {
                Toggle(
                    NSLocalizedString("settings.live_transcription", comment: "Live transcription"),
                    isOn: Binding(
                        get: { settings.capture.liveTranscriptionEnabled },
                        set: { downloads.setLiveTranscriptionEnabled($0, settings: settings) }
                    )
                )
                .accessibilityIdentifier("settings.live_transcription.enabled")
                .disabled(downloads.isDownloading)
            } footer: {
                Text(NSLocalizedString("settings.live_transcription_footer", comment: "Explains live transcription"))
            }
            Section {
                LiveTranscriptionModelControls(pending: $pendingPermission)
                if FluidAudioModelPresentation.downloadSection(for: downloads.downloadOutcomeModel) == .live {
                    ModelDownloadFeedback(downloads: downloads, onOpenNetworkSettings: onOpenNetworkSettings)
                }
            }
        }
        .navigationTitle(NSLocalizedString("settings.live_transcription", comment: "Live transcription"))
        .modelDownloadAlerts(downloads, settings: settings)
        .cloudLivePermissionDialog($pendingPermission, settings: settings)
    }
}

/// Opens `LiveTranscriptionSettingsView` and says whether live transcription is on.
struct LiveTranscriptionRow: View {
    @Environment(AppSettings.self) private var settings
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Theme.Spacing.m) {
                Text(NSLocalizedString("settings.live_transcription", comment: "Live transcription"))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Text(settings.liveTranscriptionStatus)
                    .foregroundStyle(Theme.textSecondary)
                DisclosureChevron()
            }
            .font(Theme.body)
            .padding(.horizontal, Theme.Spacing.row)
            .padding(.vertical, Theme.Spacing.m)
            .frame(minHeight: Theme.Metrics.touchTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .kurnGroup()
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.vertical, Theme.Spacing.s)
        .accessibilityIdentifier("settings.transcription.live")
    }
}
