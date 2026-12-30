//
//  HealthRecoveryView+Sections.swift
//  Kurn
//
//  The six aggregated sections, split out of HealthRecoveryView.swift to keep
//  that file under SwiftLint's type-body-length warning as this grows.
//

import SwiftUI
import KurnCore

extension HealthRecoveryView {
    @ViewBuilder
    var recoverySection: some View {
        if !recoveryNeeded.isEmpty {
            Section {
                ForEach(recoveryNeeded) { recording in
                    HStack {
                        // Two independent sibling `Button`s, not a row-level
                        // tap gesture with a button nested inside it — the
                        // latter risks the outer gesture swallowing the
                        // inner button's own taps in a `List`.
                        Button {
                            openMeeting(for: recording)
                        } label: {
                            rowLabel(
                                title: meetingTitle(for: recording),
                                subtitle: recording.recordedAt.meetingDisplay,
                                systemImage: "exclamationmark.triangle.fill",
                                tint: Theme.destructive
                            )
                        }
                        .buttonStyle(.plain)
                        Spacer()
                        Button {
                            retryCaptureRecovery(recording)
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(NSLocalizedString("detail.retry_recovery", comment: "Retry recording recovery"))
                    }
                }
            } header: {
                Text(NSLocalizedString("health.recovery_needed", comment: "Pending recovery"))
            } footer: {
                Text(NSLocalizedString("health.recovery_needed_footer", comment: "Explains pending recovery"))
            }
        }
    }

    @ViewBuilder
    var stalledSection: some View {
        if !stalledTranscriptions.isEmpty {
            Section {
                ForEach(stalledTranscriptions) { recording in
                    HStack {
                        Button {
                            openMeeting(for: recording)
                        } label: {
                            rowLabel(
                                title: meetingTitle(for: recording),
                                subtitle: recording.transcriptionStatus.displayName,
                                systemImage: "waveform.badge.exclamationmark",
                                tint: Theme.warning
                            )
                        }
                        .buttonStyle(.plain)
                        Spacer()
                        Button {
                            retryTranscription(recording)
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(NSLocalizedString("detail.try_again", comment: "Retry transcription"))
                        .disabled(transcription?.isTranscribing(recording) == true)
                    }
                }
            } header: {
                Text(NSLocalizedString("health.stalled_transcriptions", comment: "Failed or deferred transcriptions"))
            } footer: {
                Text(NSLocalizedString("health.stalled_transcriptions_footer", comment: "Explains failed/deferred jobs"))
            }
        }
    }

    @ViewBuilder
    var degradedSection: some View {
        if !degraded.isEmpty {
            Section {
                ForEach(degraded) { item in
                    HStack {
                        Button {
                            openMeeting(for: item.recording)
                        } label: {
                            rowLabel(
                                title: meetingTitle(for: item.recording),
                                subtitle: HealthRecoveryAggregation.degradedSubtitle(for: item.report),
                                systemImage: "exclamationmark.triangle.fill",
                                tint: Theme.warning
                            )
                        }
                        .buttonStyle(.plain)
                        Spacer()
                        if HealthRecoveryAggregation.canRetryCorrection(item.report) {
                            Button {
                                retryCorrection(item.recording)
                            } label: {
                                Image(systemName: "arrow.clockwise")
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(NSLocalizedString("detail.retry_correction", comment: "Retry correction"))
                            .disabled(transcription?.correctionRetryIDs.contains(item.recording.id) == true)
                        }
                    }
                }
            } header: {
                Text(NSLocalizedString("health.degraded_transcripts", comment: "Completed with warnings"))
            } footer: {
                Text(NSLocalizedString("health.degraded_transcripts_footer", comment: "Explains degraded transcripts"))
            }
        }
    }

    @ViewBuilder
    var quarantineSection: some View {
        if !quarantineItems.isEmpty {
            Section {
                ForEach(quarantineItems, id: \.id) { item in
                    HStack {
                        rowLabel(
                            title: item.reason.localizedDescription,
                            subtitle: "\(item.quarantinedAt.meetingDisplay) · \(AudioFileStore.formattedSize(item.byteSize))",
                            systemImage: "shippingbox.fill",
                            tint: Theme.warning
                        )
                        Spacer()
                        Button {
                            recoverQuarantined(item)
                        } label: {
                            Image(systemName: "arrow.uturn.backward")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(NSLocalizedString("store_recovery.restore_button", comment: "Recover quarantined item"))
                        Button {
                            exportQuarantined(item)
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(NSLocalizedString("meetings.selection.export", comment: "Export quarantined item"))
                        Button {
                            pendingQuarantineDeletion = item
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(NSLocalizedString("common.delete", comment: "Delete"))
                        .tint(Theme.destructive)
                    }
                }
            } header: {
                Text(NSLocalizedString("quarantine.section", comment: "Preserved recordings"))
            } footer: {
                Text(NSLocalizedString("quarantine.footer", comment: "Explains the quarantine"))
            }
        }
    }

    @ViewBuilder
    var modelsSection: some View {
        if !corruptModels.isEmpty {
            Section {
                ForEach(corruptModels) { model in
                    HStack {
                        rowLabel(
                            title: model.displayName,
                            subtitle: NSLocalizedString("settings.models.corrupt", comment: "Model failed verification"),
                            systemImage: "exclamationmark.triangle.fill",
                            tint: Theme.destructive
                        )
                        Spacer()
                        Button {
                            downloads.pendingModelDeletion = model
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(NSLocalizedString("common.delete", comment: "Delete"))
                        .tint(Theme.destructive)
                        .disabled(downloads.isDownloading)
                    }
                }
            } header: {
                Text(NSLocalizedString("health.model_verification", comment: "Model verification"))
            } footer: {
                Text(NSLocalizedString("health.model_verification_footer", comment: "Explains model verification"))
            }
        }
    }

    @ViewBuilder
    var blockedProvidersSection: some View {
        if !blockedProviders.isEmpty {
            Section {
                ForEach(blockedProviders, id: \.self) { providerID in
                    HStack {
                        rowLabel(
                            title: providerDisplayName(for: providerID),
                            subtitle: NSLocalizedString(
                                "health.blocked_provider_subtitle",
                                comment: "Automatic AI generation paused for this provider"
                            ),
                            systemImage: "bolt.slash.fill",
                            tint: Theme.warning
                        )
                        Spacer()
                        Button {
                            retryProvider(providerID)
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(NSLocalizedString("error.recovery.retry", comment: "Retry provider"))
                    }
                    .accessibilityIdentifier("health.blocked_provider")
                }
            } header: {
                Text(NSLocalizedString("health.blocked_providers", comment: "Blocked AI providers"))
            } footer: {
                Text(NSLocalizedString("health.blocked_providers_footer", comment: "Explains blocked providers"))
            }
        }
    }

    @ViewBuilder
    var eventsSection: some View {
        if !recentFailures.isEmpty {
            Section {
                ForEach(Array(recentFailures.enumerated()), id: \.offset) { _, event in
                    VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                        Text(event.logLine)
                            .font(Theme.footnoteMonospaced)
                        Text(event.recordedAt.meetingDisplay)
                            .font(Theme.caption2)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .padding(.vertical, Theme.Spacing.xxs)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("health.recent_failure")
                }
                NavigationLink {
                    ReliabilityEventsListView()
                } label: {
                    Text(NSLocalizedString("health.view_all_events", comment: "View all reliability events"))
                }
                .accessibilityIdentifier("health.view_all_events")
            } header: {
                Text(NSLocalizedString("health.recent_failures", comment: "Recent failure codes"))
            }
        }
    }

    func meetingTitle(for recording: Recording) -> String {
        HealthRecoveryAggregation.meetingTitle(for: recording)
    }

    func rowLabel(title: String, subtitle: String, systemImage: String, tint: Color) -> some View {
        HStack(alignment: .top, spacing: Theme.Spacing.s) {
            Image(systemName: systemImage)
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(title)
                Text(subtitle)
                    .font(Theme.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
    }
}
