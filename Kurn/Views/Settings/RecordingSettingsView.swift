//
//  RecordingSettingsView.swift
//  Kurn
//
//  Capture-time preferences: which microphone and quality to record at, and
//  enhanced playback. Each control of a section with several carries its own
//  explanation under its title (`SettingsRowLabel`) instead of a footer
//  paragraph per control. Live transcription is under Transcription.
//

import KurnCore
import SwiftUI

struct RecordingSettingsView: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        Form {
            captureSection
            playbackSection
        }
        .navigationTitle(NSLocalizedString("settings.recording", comment: "Recording"))
    }

    // MARK: - Capture

    @ViewBuilder
    private var captureSection: some View {
        Section {
            Picker(
                selection: Binding(
                    get: { settings.capture.micPickup },
                    set: { settings.capture.micPickup = $0 }
                )
            ) {
                ForEach(MicPickup.allCases) { Text($0.displayName).tag($0) }
            } label: {
                SettingsRowLabel(
                    title: NSLocalizedString("settings.mic_pickup", comment: "Microphone"),
                    detail: NSLocalizedString("settings.mic_pickup_footer", comment: "Explains pickup modes")
                )
            }
            Picker(
                selection: Binding(
                    get: { settings.capture.audioQuality },
                    set: { settings.capture.audioQuality = $0 }
                )
            ) {
                ForEach(AudioQuality.allCases) { Text($0.displayName).tag($0) }
            } label: {
                SettingsRowLabel(
                    title: NSLocalizedString("settings.audio_quality", comment: "Audio quality"),
                    detail: NSLocalizedString("settings.audio_quality_footer", comment: "Explains that every tier preserves speech")
                )
            }
            LabeledContent(
                NSLocalizedString("settings.audio_quality.usage", comment: "Storage per hour"),
                value: String(
                    format: NSLocalizedString("settings.audio_quality.per_hour", comment: "Size per hour of recording"),
                    AudioFileStore.formattedSize(settings.capture.audioQuality.approximateBytesPerHour)
                )
            )
            Toggle(
                isOn: Binding(
                    get: { settings.capture.alwaysUseBuiltInMic },
                    set: { settings.capture.alwaysUseBuiltInMic = $0 }
                )
            ) {
                SettingsRowLabel(
                    title: NSLocalizedString("settings.always_use_built_in_mic", comment: "Always use iPhone microphone"),
                    detail: NSLocalizedString("settings.always_use_built_in_mic_footer", comment: "Explains forcing the iPhone mic vs. being asked")
                )
            }
        } header: {
            Text(NSLocalizedString("settings.recording_section_capture", comment: "Capture"))
        }
    }

    // MARK: - Playback

    // Playback-side, unlike the capture section above. It lives on this screen
    // because it is about listening to recordings, and the per-recording
    // control is the pill in the player.
    @ViewBuilder
    private var playbackSection: some View {
        Section {
            Toggle(
                NSLocalizedString("settings.playback_enhancement", comment: "Enhanced playback"),
                isOn: Binding(
                    get: { settings.playbackEnhancementEnabled },
                    set: { settings.playbackEnhancementEnabled = $0 }
                )
            )
        } header: {
            Text(NSLocalizedString("settings.recording_section_playback", comment: "Playback"))
        } footer: {
            Text(NSLocalizedString("settings.playback_enhancement_footer", comment: "Explains the enhanced playback copy"))
        }
    }
}
