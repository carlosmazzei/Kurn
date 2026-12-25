//
//  DiagnosticReportsListView.swift
//  Kurn
//
//  Lists on-device MetricKit diagnostic reports (crash/hang) captured by
//  DiagnosticsSubscriber. Sharing a report writes a *temporary copy* rather
//  than sharing the persisted store file's URL directly, because
//  ActivityView's completion handler deletes the parent directory of every
//  shared file — sharing the original would delete the user's only copy the
//  moment the share sheet closes.
//

import SwiftUI
import KurnCore

struct DiagnosticReportsListView: View {
    @State private var entries: [DiagnosticReportEntry] = []
    @State private var shareItem: ShareItem?
    @State private var shareError: AppError?

    var body: some View {
        List {
            if entries.isEmpty {
                Text(NSLocalizedString("settings.diagnostic_reports.empty", comment: "No diagnostic reports"))
                    .foregroundStyle(Theme.textSecondary)
                    .swipeableCardRow(position: .only)
            } else {
                ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                    Button {
                        share(entry)
                    } label: {
                        HStack {
                            Image(systemName: entry.kind == .crash ? "exclamationmark.triangle.fill" : "hourglass")
                                .foregroundStyle(entry.kind == .crash ? Theme.destructive : Theme.warning)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading) {
                                Text(entry.kind == .crash
                                    ? NSLocalizedString("settings.diagnostic_reports.crash", comment: "Crash")
                                    : NSLocalizedString("settings.diagnostic_reports.hang", comment: "Hang"))
                                Text(entry.receivedAt.meetingDisplay)
                                    .font(Theme.caption)
                                    .foregroundStyle(Theme.textSecondary)
                            }
                            Spacer()
                            Image(systemName: "square.and.arrow.up")
                                .foregroundStyle(Theme.textSecondary)
                                .accessibilityHidden(true)
                        }
                    }
                    .buttonStyle(.plain)
                    .swipeableCardRow(position: .init(index: index, count: entries.count))
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) { deleteEntry(entry) } label: {
                            Label(NSLocalizedString("common.delete", comment: "Delete"), systemImage: "trash")
                        }
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(NSLocalizedString("settings.diagnostic_reports.view", comment: "View diagnostic reports"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { refresh() }
        .sheet(item: $shareItem) { item in
            ActivityView(items: item.urls)
        }
        .errorAlert($shareError)
    }

    private func refresh() {
        entries = DiagnosticReportStore.list()
    }

    private func share(_ entry: DiagnosticReportEntry) {
        do {
            let text = try String(contentsOf: entry.url, encoding: .utf8)
            let url = try ExportTemporaryFile.write(
                markdown: text,
                suggestedName: "kurn-diagnostic-\(entry.kind.rawValue)-\(entry.id)"
            )
            shareItem = ShareItem(urls: [url])
        } catch {
            shareError = .persistenceFailed(error.localizedDescription)
        }
    }

    private func deleteEntry(_ entry: DiagnosticReportEntry) {
        DiagnosticReportStore.delete(entry)
        refresh()
    }
}
