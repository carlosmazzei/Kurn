//
//  OperationBatchPresentation.swift
//  Kurn
//
//  OF2: the words for a finished batch run (Settings → Knowledge bulk): one line of
//  counts, how far a stopped run got, and the first failures with their
//  reasons. Outside `Views/` so the coverage gate measures it. Titles are
//  shown on screen only and never logged.
//

import Foundation
import KurnCore

struct OperationBatchPresentation {
    struct FailureRow: Equatable, Identifiable {
        let id: UUID
        let title: String
        let reason: String
    }

    let report: OperationBatchReport
    let titles: [UUID: String]
    let operation: String

    static let maximumFailureRows = 20

    /// "3 pages written · 1 already current · 1 not written"
    var summary: String {
        var parts: [String] = []
        if report.doneCount > 0 {
            parts.append(String(format: NSLocalizedString("operation.batch.done", comment: "Items done"), report.doneCount))
        }
        if report.upToDateCount > 0 {
            parts.append(String(format: NSLocalizedString("operation.batch.up_to_date", comment: "Items already current"), report.upToDateCount))
        }
        let notDone = report.failures.count + report.skipped.count
        if notDone > 0 {
            parts.append(String(format: NSLocalizedString("operation.batch.not_done", comment: "Items not done"), notDone))
        }
        return parts.isEmpty ? NSLocalizedString("operation.outcome.up_to_date", comment: "Nothing to do") : parts.joined(separator: " · ")
    }

    /// "Stopped after 4 of 12 — <reason>" for a run that did not reach every item.
    var stoppedLine: String? {
        guard let stopped = report.stoppedAfter else { return nil }
        let base = String(format: NSLocalizedString("operation.batch.stopped", comment: "Stopped after N of M"), stopped.processed, stopped.total)
        guard case .failure(let code)? = report.stop else { return base }
        return base + " — " + OperationFeedbackText.reason(forCode: code, operation: operation)
    }

    /// The first failures and actionable skips, with their reasons.
    var rows: [FailureRow] {
        let rows = report.items.compactMap { item -> FailureRow? in
            let code: String
            switch item.result {
            case .failed(let failedCode): code = failedCode
            case .skipped(let skippedCode) where !OperationSkipReason(code: skippedCode).isBenign: code = skippedCode
            default: return nil
            }
            return FailureRow(id: item.id, title: titles[item.id] ?? NSLocalizedString("operation.batch.untitled", comment: "Meeting without a known title"),
                              reason: OperationFeedbackText.reason(forCode: code, operation: operation))
        }
        return Array(rows.prefix(Self.maximumFailureRows))
    }

    /// Failures and actionable skips beyond the rows shown.
    var hiddenRowCount: Int {
        let all = report.failures.count + report.skipped.filter {
            if case .skipped(let code) = $0.result { !OperationSkipReason(code: code).isBenign } else { false }
        }.count
        return max(0, all - Self.maximumFailureRows)
    }

    var canRetry: Bool { !report.retryIDs.isEmpty }
}
