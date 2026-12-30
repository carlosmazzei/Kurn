//
//  KnowledgeBackfillResultRows.swift
//  Kurn
//
//  OF2: the first meetings a Knowledge batch could not update, with why, under
//  the counts the progress section already shows. Wording is `OperationBatchPresentation`.
//

import KurnCore
import SwiftUI

struct KnowledgeBackfillResultRows: View {
    let outcome: OperationOutcome?
    let presentation: OperationBatchPresentation

    var body: some View {
        OperationFeedbackBanner(outcome: outcome, onDismiss: {})
        if let stopped = presentation.stoppedLine {
            Text(stopped).font(Theme.footnote).foregroundStyle(Theme.textSecondary)
                .accessibilityIdentifier("knowledge.settings.backfill.stopped")
        }
        ForEach(presentation.rows) { row in
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(row.title).font(Theme.body).foregroundStyle(Theme.textPrimary)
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
    }
}
