//
//  MeetingBulkExportView.swift
//  Kurn
//
//  Exports several meetings at once from the list's selection mode: their
//  latest summaries and/or transcripts, one file per meeting or a single file
//  grouped by meeting, in any `MeetingExportFormat`. It only renders
//  `MeetingBulkExportViewModel`; the plan is `MeetingBulkExport`.
//

import KurnCore
import SwiftUI

struct MeetingBulkExportView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppSettings.self) private var settings
    @State private var model: MeetingBulkExportViewModel

    @State private var preparation: Task<Void, Never>?
    @State private var shareItem: ShareItem?

    init(meetings: [Meeting]) {
        _model = State(initialValue: MeetingBulkExportViewModel(meetings: meetings))
    }

    var body: some View {
        NavigationStack {
            Form {
                if model.isPreparing {
                    OperationFeedbackBanner(outcome: model.outcome, onDismiss: {})
                } else {
                    if model.outcome?.state == .cancelled {
                        Text(cancelledText)
                            .accessibilityIdentifier("operation.outcome.neutral")
                    }
                    if model.files.isEmpty {
                        options
                    } else {
                        results
                    }
                }
            }
            .navigationTitle(NSLocalizedString("bulk_export.title", comment: "Export meetings"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(closeTitle) {
                        if model.isPreparing { preparation?.cancel() } else { dismiss() }
                    }
                    .accessibilityIdentifier("bulk_export.cancel")
                }
            }
            .safeAreaBar(edge: .bottom) {
                if !model.isPreparing, model.files.isEmpty || !model.preparedURLs.isEmpty { shareBar }
            }
            .sheet(item: $shareItem) { item in
                ActivityView(items: item.urls, cleansUpFiles: false)
            }
        }
        .presentationDetents([.large])
        .onAppear { model.export.format = settings.exportFormat }
        .onChange(of: model.export.format) { _, format in settings.exportFormat = format }
        .interactiveDismissDisabled(model.isPreparing)
        .onChange(of: model.outcome) { _, outcome in
            guard let outcome, !outcome.isRunning else { return }
            let announcement = outcome.state == .cancelled
                ? cancelledText
                : [model.preparedURLs.isEmpty ? nil : readyText, model.failedFiles.isEmpty ? nil : failedText]
                    .compactMap { $0 }.joined(separator: ". ")
            AccessibilityNotification.Announcement(announcement).post()
        }
        .onDisappear {
            guard shareItem == nil else { return }
            preparation?.cancel()
            model.discardPreparedFiles()
        }
    }

    private var closeTitle: String {
        if model.isPreparing { return NSLocalizedString("common.cancel", comment: "Cancel preparation") }
        return model.files.isEmpty
            ? NSLocalizedString("common.cancel", comment: "Cancel export")
            : NSLocalizedString("common.done", comment: "Close export")
    }

    @ViewBuilder
    private var options: some View {
        Section {
            Toggle(
                NSLocalizedString("share.select.summaries", comment: "Summaries"),
                isOn: $model.export.includesSummaries
            )
            .accessibilityIdentifier("bulk_export.summaries")
            Toggle(
                NSLocalizedString("share.select.transcripts", comment: "Transcripts"),
                isOn: $model.export.includesTranscripts
            )
            .accessibilityIdentifier("bulk_export.transcripts")
        } header: {
            Text(NSLocalizedString("bulk_export.include", comment: "Include"))
        } footer: {
            Text(model.export.availabilityText)
        }

        Section {
            Picker(
                NSLocalizedString("bulk_export.grouping", comment: "Files"),
                selection: $model.export.grouping
            ) {
                ForEach(MeetingBulkExport.Grouping.allCases) { grouping in
                    Text(grouping.title).tag(grouping)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("bulk_export.grouping")
        } header: {
            Text(NSLocalizedString("bulk_export.grouping", comment: "Files"))
        } footer: {
            Text(model.export.grouping.detail)
        }

        Section {
            Picker(
                NSLocalizedString("share.format.picker", comment: "Format"),
                selection: $model.export.format
            ) {
                ForEach(MeetingExportFormat.allCases, id: \.self) { option in
                    Text(option.title).tag(option)
                }
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("bulk_export.format_picker")
        } header: {
            Text(NSLocalizedString("share.format.picker", comment: "Format"))
        } footer: {
            Text(model.export.format.explanation)
        }
    }

    @ViewBuilder
    private var results: some View {
        let urls = model.preparedURLs
        let failures = model.failedFiles
        if !urls.isEmpty {
            Section {
                ForEach(model.files) { file in
                    if let url = file.url { Text(url.lastPathComponent) }
                }
            } header: {
                Text(readyText)
                    .accessibilityIdentifier(failures.isEmpty ? "operation.outcome.succeeded" : "operation.outcome.warning")
            }
        }
        if !failures.isEmpty {
            Section {
                ForEach(failures) { file in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(file.item.suggestedName)
                        Text(file.failure == .diskFull
                            ? NSLocalizedString("bulk_export.storage_full", comment: "Free storage to retry")
                            : NSLocalizedString("bulk_export.write_failed", comment: "Could not prepare this file"))
                            .font(Theme.footnote)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .accessibilityElement(children: .combine)
                }
                Button(NSLocalizedString("bulk_export.retry_failed", comment: "Retry failed files")) {
                    startPreparation(retryingFailures: true)
                }
                .accessibilityIdentifier("operation.outcome.retry")
            } header: {
                Text(failedText)
                    .accessibilityIdentifier("operation.outcome.failed")
            }
        }
        Button(NSLocalizedString("bulk_export.change_options", comment: "Change export options")) {
            model.discardPreparedFiles()
        }
        .accessibilityIdentifier("bulk_export.change_options")
    }

    private var shareBar: some View {
        HStack(spacing: 12) {
            if model.files.isEmpty {
                copyButton
                Button {
                    startPreparation()
                } label: {
                    Label(actionTitle(NSLocalizedString("bulk_export.prepare", comment: "Prepare files"), count: model.export.fileCount),
                          systemImage: "doc.badge.plus")
                        .frame(maxWidth: .infinity)
                }
                .inkProminent()
                .disabled(!model.canPrepare)
                .accessibilityIdentifier("bulk_export.prepare")
            } else if !model.preparedURLs.isEmpty {
                Button {
                    shareItem = ShareItem(urls: model.preparedURLs)
                } label: {
                    Label(actionTitle(NSLocalizedString("share.share_action", comment: "Share"), count: model.preparedURLs.count),
                          systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                }
                .inkProminent()
                .accessibilityIdentifier("bulk_export.share_button")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var copyButton: some View {
        Button { model.copyAll() } label: {
            Label(
                NSLocalizedString("share.copy_all", comment: "Copy All"),
                systemImage: model.didCopy ? "checkmark" : "doc.on.doc"
            )
        }
        .buttonStyle(.glass)
        .labelStyle(.iconOnly)
        .disabled(!model.export.canExport)
        .accessibilityLabel(NSLocalizedString("share.copy_all", comment: "Copy All"))
        .accessibilityIdentifier("bulk_export.copy_all")
    }

    private func startPreparation(retryingFailures: Bool = false) {
        guard preparation == nil else { return }
        preparation = Task {
            await model.prepare(retryingFailures: retryingFailures)
            preparation = nil
        }
    }

    private var readyText: String {
        String(format: NSLocalizedString("bulk_export.ready_count", comment: "Number of prepared files"), model.preparedURLs.count)
    }

    private var failedText: String {
        String(format: NSLocalizedString("bulk_export.failed_count", comment: "Number of failed files"), model.failedFiles.count)
    }

    private var cancelledText: String {
        NSLocalizedString("bulk_export.cancelled", comment: "File preparation stopped")
    }

    private func actionTitle(_ action: String, count: Int) -> String {
        count > 0 ? "\(action) (\(count))" : action
    }
}
