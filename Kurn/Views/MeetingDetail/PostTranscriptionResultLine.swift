//
//  PostTranscriptionResultLine.swift
//  Kurn
//
//  OF2.3: "Title ✓ · Indexed ✓ · Wiki ✗" under a recording once its
//  best-effort enrichment has finished with something to read. Tapping it
//  reads the reasons and marks the line seen. Words only; the mark never
//  carries the meaning alone.
//

import KurnCore
import SwiftUI
import UIKit

struct PostTranscriptionResultLine: View {
    let report: PostTranscriptionReport
    let onSeen: () -> Void
    /// Hands back the result to announce, once (`PostTranscriptionReport.claimAnnouncement`).
    let claimAnnouncement: () -> OperationOutcome?
    @State private var showsReasons = false

    var body: some View {
        Button {
            showsReasons.toggle()
            if showsReasons { onSeen() }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(summary)
                    .font(Theme.caption2)
                    .foregroundStyle(Theme.warning)
                if showsReasons {
                    ForEach(report.failures, id: \.step) { failure in
                        Text("\(Self.name(failure.step)): \(OperationFeedbackText.reason(forCode: failure.code, operation: PostTranscriptionReport.operation))")
                            .font(Theme.caption2)
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .task(id: report) {
            guard let outcome = claimAnnouncement() else { return }
            UIAccessibility.post(notification: .announcement, argument: OperationFeedbackText.announcement(for: outcome))
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
        }
        .accessibilityIdentifier("operation.outcome.post_transcription")
        .accessibilityHint(NSLocalizedString("post_result.hint", comment: "Shows why a step did not finish"))
    }

    private var summary: String {
        report.entries.map { "\(Self.name($0.step)) \(Self.mark($0.result))" }.joined(separator: " · ")
    }

    private static func mark(_ result: PostTranscriptionResult) -> String {
        switch result {
        case .done, .upToDate: NSLocalizedString("post_result.ok", comment: "Step finished")
        case .running: "…"
        case .cancelled: NSLocalizedString("post_result.cancelled", comment: "Step stopped")
        case .failed, .skipped: NSLocalizedString("post_result.failed", comment: "Step did not finish")
        }
    }

    private static func name(_ step: PostTranscriptionStep) -> String {
        switch step {
        case .title: NSLocalizedString("post_result.title", comment: "Title step")
        case .index: NSLocalizedString("post_result.index", comment: "Index step")
        case .page: NSLocalizedString("post_result.page", comment: "Wiki step")
        case .knowledge: NSLocalizedString("post_result.knowledge", comment: "Knowledge step")
        }
    }
}
