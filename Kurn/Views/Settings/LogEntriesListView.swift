//
//  LogEntriesListView.swift
//  Kurn
//
//  A live in-app viewer for the app's own recent log entries — distinct from
//  DiagnosticReportsListView, which only lists MetricKit crash/hang reports.
//  Reuses LogExport.fetchRecentEntries, the same OSLogStore query the working
//  "Export Logs" action already relies on.
//

import SwiftUI
import KurnCore

struct LogEntriesListView: View {
    @State private var entries: [LogEntrySnapshot] = []
    @State private var fetchError: AppError?
    @State private var isLoading = true

    var body: some View {
        List {
            if entries.isEmpty, isLoading {
                ProgressView().frame(maxWidth: .infinity)
            } else if entries.isEmpty {
                Text(NSLocalizedString("settings.view_logs.empty", comment: "No recent log entries"))
                    .foregroundStyle(Theme.textSecondary)
            } else {
                ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                    VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                        HStack {
                            Text(entry.category)
                                .font(Theme.captionEmphasized)
                                .foregroundStyle(Theme.textSecondary)
                            Spacer()
                            Text(entry.level)
                                .font(Theme.caption)
                                .foregroundStyle(levelColor(entry.level))
                            Text(entry.date, style: .time)
                                .font(Theme.caption)
                                .foregroundStyle(Theme.textSecondary)
                        }
                        Text(entry.message)
                            .font(Theme.footnote)
                            .foregroundStyle(Theme.textPrimary)
                    }
                    .padding(.vertical, Theme.Spacing.xxs)
                }
            }
        }
        .navigationTitle(NSLocalizedString("settings.view_logs", comment: "View recent logs"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await refresh() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .accessibilityLabel(NSLocalizedString("common.refresh", comment: "Refresh"))
                .disabled(isLoading)
            }
        }
        .task { await refresh() }
        .errorAlert($fetchError)
    }

    private func refresh() async {
        isLoading = true
        defer { isLoading = false }
        do {
            // Newest first, for a live-debugging view; `fetchRecentEntries`
            // returns oldest-first (matching the export file's order).
            entries = try await LogExport.recentEntries().reversed()
        } catch {
            fetchError = .logExportFailed(error.localizedDescription)
        }
    }

    private func levelColor(_ level: String) -> Color {
        switch level {
        case "error", "fault": return Theme.destructive
        case "notice": return Theme.info
        default: return Theme.textSecondary
        }
    }
}
