//
//  SupportSettingsView.swift
//  Kurn
//
//  What is opened when something went wrong, or out of curiosity: recovery,
//  diagnostics and the on-device usage counters. An error that needs one of
//  these screens still opens it directly (`View+ErrorAlert`).
//

import SwiftData
import SwiftUI

struct SupportSettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @State private var hasAudioToRecover = false

    var body: some View {
        Form {
            Section {
                SettingsHubLink(
                    NSLocalizedString("health.title", comment: "Health & Recovery"),
                    systemImage: "waveform.path.ecg",
                    needsAttention: hasAudioToRecover,
                    identifier: "settings.link.health"
                ) {
                    HealthRecoveryView()
                }
                SettingsHubLink(
                    NSLocalizedString("settings.diagnostics", comment: "Diagnostics"),
                    systemImage: "info.circle",
                    identifier: "settings.link.diagnostics"
                ) {
                    DiagnosticsSettingsView()
                }
                SettingsHubLink(
                    NSLocalizedString("usage_insights.title", comment: "Usage"),
                    systemImage: "chart.bar",
                    identifier: "settings.link.usage"
                ) {
                    UsageInsightsView()
                }
            }
        }
        .navigationTitle(NSLocalizedString("settings.support.title", comment: "Support"))
        .task { hasAudioToRecover = await HealthRecoveryAggregation.hasAudioToRecover(in: modelContext) }
    }
}
