//
//  WikiBulkResultSection.swift
//  Kurn
//
//  OF2: what the last "Generate missing" / "Rebuild" run did, kept until
//  dismissed so it outlives the screen that started it. Counts, how far a
//  stopped run got and why, the first failures with their reasons, and a retry
//  for only the ones not done. Wording is `OperationBatchPresentation`.
//

import KurnCore
import SwiftUI

struct WikiBulkResultSection: View {
    @Environment(WikiCoordinator.self) private var wiki
    let onRetried: () -> Void

    var body: some View {
        if let run = wiki.lastBulkRun, wiki.bulkOperation == nil {
            let presentation = OperationBatchPresentation(
                report: run.report, titles: run.titles, operation: WikiCoordinator.operationName)
            VStack(alignment: .leading, spacing: 8) {
                OperationFeedbackBanner(outcome: run.report.outcome(finishedAt: run.finishedAt), onDismiss: {})
                Text(presentation.summary)
                    .font(Theme.subheadline).foregroundStyle(Theme.textPrimary)
                if let stopped = presentation.stoppedLine {
                    Text(stopped).font(Theme.footnote).foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("settings.wiki.bulk.stopped")
                }
                ForEach(presentation.rows) { row in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.title).font(Theme.footnote).foregroundStyle(Theme.textPrimary)
                        Text(row.reason).font(Theme.footnote).foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                }
                if presentation.hiddenRowCount > 0 {
                    Text(String(format: NSLocalizedString("operation.batch.more", comment: "More failures not listed"),
                                presentation.hiddenRowCount))
                        .font(Theme.footnote).foregroundStyle(Theme.textTertiary)
                }
                HStack {
                    if presentation.canRetry {
                        Button {
                            Task {
                                await wiki.retryLastBulkRun()
                                onRetried()
                            }
                        } label: {
                            Label(NSLocalizedString("operation.batch.retry", comment: "Retry the items not done"),
                                  systemImage: "arrow.clockwise")
                        }
                        .accessibilityIdentifier("settings.wiki.bulk.retry")
                    }
                    Spacer()
                    Button(NSLocalizedString("operation.outcome.dismiss", comment: "Dismiss a result")) { wiki.dismissBulkRun() }
                        .accessibilityIdentifier("settings.wiki.bulk.dismiss")
                }
            }
            .accessibilityIdentifier("settings.wiki.bulk.result")
        }
    }
}
