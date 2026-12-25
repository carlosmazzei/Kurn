//
//  KnowledgeBackfillBatchSection.swift
//  Kurn
//
//  The stored Knowledge backfill at the top of "Process older meetings": where it stands, Pause/Continue/Cancel while
//  it is active, and once it ends the result rows (OF2). Wording and buttons are `KnowledgeBackfillBatchStatus`.
//

import KurnCore
import SwiftUI

struct KnowledgeBackfillBatchSection: View {
    let management: KnowledgeSettingsCoordinator

    var body: some View {
        if let status = KnowledgeBackfillBatchStatus(batch: management.batch, storageFailed: management.batchStorageFailed) {
            Section(KnowledgeSettingsCopy.text("progress")) {
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    Text(status.headline)
                        .accessibilityIdentifier("knowledge.settings.batch.status")
                    if status.state == .running || status.state == .paused {
                        ProgressView(value: status.fraction).tint(Theme.ink)
                    }
                    Group {
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            if let timing = status.timing(management.pace, at: context.date) {
                                Text(timing).monospacedDigit()
                                    .accessibilityIdentifier("knowledge.settings.batch.timing")
                            }
                        }
                        if let progress = management.progress {
                            Text(String(format: KnowledgeSettingsCopy.text("progress_counts"),
                                        progress.completed, progress.deferred, progress.failed))
                        }
                    }
                    .font(Theme.footnote).foregroundStyle(Theme.textSecondary)
                }
                .padding(.vertical, Theme.Spacing.xs)
                if let hint = status.hint {
                    Text(hint).font(Theme.footnote).foregroundStyle(Theme.textSecondary)
                }
                if status.state == .finished, let report = management.report {
                    if management.failed { Text(KnowledgeSettingsCopy.text("failed")) }
                    KnowledgeBackfillResultRows(outcome: management.outcome, presentation: OperationBatchPresentation(
                        report: report, titles: management.reportTitles, operation: KnowledgeSettingsCoordinator.operationName))
                }
                ForEach(status.actions, id: \.self) { action in
                    Button(KnowledgeBackfillBatchStatus.title(action), role: action == .cancel ? .destructive : nil) {
                        perform(action)
                    }
                    .accessibilityIdentifier("knowledge.settings.batch." + action.rawValue)
                }
            }
        }
    }

    private func perform(_ action: KnowledgeBackfillBatchStatus.Action) {
        switch action {
        case .pause: management.pauseBatch()
        case .resume: management.continueBatch()
        case .cancel: management.cancelBatch()
        case .dismiss: Task { await management.dismissBatch() }
        }
    }
}
