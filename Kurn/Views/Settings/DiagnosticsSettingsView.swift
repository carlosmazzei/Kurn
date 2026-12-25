//
//  DiagnosticsSettingsView.swift
//  Kurn
//
//  Logging threshold, log export, and the opt-in on-device MetricKit reports.
//  Nothing here leaves the device unless the user shares an exported file.
//

import SwiftUI
import KurnCore

struct DiagnosticsSettingsView: View {
    @Environment(AppSettings.self) private var settings

    /// Share sheet payload for an exported log file, set by `exportLogs()`.
    @State private var shareItem: ShareItem?
    /// The file is being written: the row says so and takes no second tap.
    @State private var isExporting = false
    /// Surfaced if reading/writing the log export fails.
    @State private var logExportError: AppError?
    /// Consent dialog for opting in to on-device MetricKit diagnostic reports.
    @State private var showingDiagnosticReportsConsent = false

    var body: some View {
        Form {
            loggingSection
            diagnosticReportsSection
            reliabilityEventsSection
        }
        .navigationTitle(NSLocalizedString("settings.diagnostics", comment: "Diagnostics"))
        .sheet(item: $shareItem) { item in
            ActivityView(items: item.urls)
        }
        .errorAlert($logExportError, offersRecovery: false)
        .kurnDialog(
            isPresented: $showingDiagnosticReportsConsent,
            iconSystemName: "exclamationmark.triangle.fill",
            iconTint: Theme.info,
            title: NSLocalizedString("settings.diagnostic_reports.consent_title", comment: "Enable diagnostic reports"),
            message: NSLocalizedString("settings.diagnostic_reports.consent_message", comment: "Explains on-device diagnostic reports"),
            primaryTitle: NSLocalizedString("settings.diagnostic_reports.enable", comment: "Enable"),
            primaryAction: { settings.diagnostics.diagnosticReportsConsented = true },
            secondaryTitle: NSLocalizedString("common.cancel", comment: "Cancel")
        )
    }

    // MARK: - Sections

    // One section per topic (logging / crash reports / reliability events) so
    // each control's explanation sits under it, not in a shared footer four
    // rows below the toggle it describes.
    private var loggingSection: some View {
        Section {
            Picker(
                selection: Binding(
                    get: { settings.diagnostics.logLevel },
                    set: { settings.diagnostics.logLevel = $0 }
                )
            ) {
                ForEach(LogLevel.allCases) { Text($0.displayName).tag($0) }
            } label: {
                SettingsRowLabel(
                    title: NSLocalizedString("settings.log_level", comment: "Logging level"),
                    detail: NSLocalizedString("settings.log_level_footer", comment: "Explains logging levels")
                )
            }
            verboseLoggingRow
            Button {
                exportLogs()
            } label: {
                Label {
                    SettingsRowLabel(
                        title: NSLocalizedString("settings.export_logs", comment: "Export logs"),
                        detail: isExporting
                            ? NSLocalizedString("share.exporting", comment: "Preparing files")
                            : NSLocalizedString("settings.export_logs_footer", comment: "Explains log export")
                    )
                } icon: {
                    if isExporting { ProgressView() } else { Image(systemName: "square.and.arrow.up") }
                }
            }
            .disabled(isExporting)
            .accessibilityIdentifier("settings.diagnostics.export")
            NavigationLink {
                LogEntriesListView()
            } label: {
                Label(NSLocalizedString("settings.view_logs", comment: "View recent logs"), systemImage: "doc.text.magnifyingglass")
            }
        }
    }

    /// "Log everything for an hour" (OF1): one row that starts the window or,
    /// while it runs, says how long is left and offers to stop it.
    @ViewBuilder private var verboseLoggingRow: some View {
        if let window = settings.diagnostics.verboseLogWindow {
            Button {
                settings.diagnostics.stopVerboseLogging()
            } label: {
                Label {
                    SettingsRowLabel(
                        title: String(
                            format: NSLocalizedString("settings.verbose_log.active", comment: "Verbose logging is on; minutes left"),
                            window.minutesRemaining(at: Date())
                        ),
                        detail: NSLocalizedString("settings.verbose_log.stop", comment: "Stop verbose logging now")
                    )
                } icon: {
                    Image(systemName: "stop.circle")
                }
            }
        } else {
            Button {
                settings.diagnostics.startVerboseLogging()
            } label: {
                Label {
                    SettingsRowLabel(
                        title: NSLocalizedString("settings.verbose_log.start", comment: "Log everything for one hour"),
                        detail: NSLocalizedString("settings.verbose_log.footer", comment: "Explains the one-hour verbose window")
                    )
                } icon: {
                    Image(systemName: "text.badge.plus")
                }
            }
        }
    }

    private var diagnosticReportsSection: some View {
        Section {
            Toggle(
                isOn: Binding(
                    get: { settings.diagnostics.diagnosticReportsConsented },
                    set: { enabled in
                        if enabled {
                            showingDiagnosticReportsConsent = true
                        } else {
                            settings.diagnostics.diagnosticReportsConsented = false
                        }
                    }
                )
            ) {
                SettingsRowLabel(
                    title: NSLocalizedString("settings.diagnostic_reports", comment: "Diagnostic reports"),
                    detail: NSLocalizedString("settings.diagnostic_reports_footer", comment: "Explains diagnostic reports")
                )
            }
            NavigationLink {
                DiagnosticReportsListView()
            } label: {
                Label(
                    NSLocalizedString("settings.diagnostic_reports.view", comment: "View diagnostic reports"),
                    systemImage: "exclamationmark.triangle"
                )
            }
        } footer: {
            Text(NSLocalizedString("settings.diagnostic_reports_share_footer", comment: "Explains reports never leave the device automatically"))
        }
    }

    private var reliabilityEventsSection: some View {
        Section {
            NavigationLink {
                ReliabilityEventsListView()
            } label: {
                Label(
                    NSLocalizedString("settings.reliability_events.view", comment: "View reliability events"),
                    systemImage: "checklist"
                )
            }
        } header: {
            Text(NSLocalizedString("settings.reliability_events", comment: "Reliability events"))
        } footer: {
            Text(NSLocalizedString("settings.reliability_events_footer", comment: "Explains reliability events"))
        }
    }

    private func exportLogs() {
        guard !isExporting else { return }
        isExporting = true
        AccessibilityNotification.Announcement(NSLocalizedString("share.exporting", comment: "Preparing files")).post()
        Task {
            defer { isExporting = false }
            do {
                shareItem = ShareItem(urls: [try await LogExport.prepareFile()])
            } catch {
                logExportError = .logExportFailed(error.localizedDescription)
            }
        }
    }
}
