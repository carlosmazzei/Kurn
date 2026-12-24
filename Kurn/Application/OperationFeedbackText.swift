//
//  OperationFeedbackText.swift
//  Kurn
//
//  OF0: the words for an `OperationOutcome`. KurnCore decides what happened
//  (`OperationOutcomePresentation`); this maps it to localized text, outside
//  `Views/` so the coverage gate measures it. A headline is looked up per
//  operation first (`operation.outcome.succeeded.wiki_generation` reads
//  "Page ready"), then falls back to the generic one.
//

import Foundation
import KurnCore

enum OperationFeedbackText {
    private static let missing = "\u{0}"

    /// The headline: a step while running, the result once it ended.
    static func title(for outcome: OperationOutcome) -> String {
        if outcome.operation == "bulk_export", outcome.isRunning {
            return NSLocalizedString("share.exporting", comment: "Preparing files")
        }
        if outcome.operation == "model_download" {
            switch outcome.state {
            case .succeeded:
                return NSLocalizedString("operation.outcome.succeeded.model_download", comment: "Model ready")
            case .failed:
                return NSLocalizedString("operation.outcome.failed.model_download", comment: "Model download failed")
            case .cancelled:
                return NSLocalizedString("operation.outcome.cancelled.model_download", comment: "Model download cancelled")
            default:
                break
            }
        }
        let presentation = OperationOutcomePresentation(outcome)
        let specific = NSLocalizedString("\(presentation.titleKey).\(outcome.operation)", value: missing, comment: "Operation headline")
        let format = specific == missing
            ? NSLocalizedString(presentation.titleKey, comment: "Operation headline")
            : specific
        guard let argument = presentation.titleArgument else { return format }
        return String(format: format, argument)
    }

    /// "2 of 4" for a running step that knows both numbers.
    static func progressText(for outcome: OperationOutcome) -> String? {
        guard let counts = OperationOutcomePresentation(outcome).progressCounts else { return nil }
        return String(format: NSLocalizedString("operation.progress.count", comment: "Step N of M"), counts.completed, counts.total)
    }

    /// The reason a result needs the person's attention, when there is one.
    static func detail(for outcome: OperationOutcome) -> String? {
        guard let code = OperationOutcomePresentation(outcome).detailCode else { return nil }
        return reason(forCode: code, operation: outcome.operation)
    }

    /// What VoiceOver announces when the state changes: the headline and, for a
    /// result that needs attention, its reason.
    static func announcement(for outcome: OperationOutcome) -> String {
        let headline = title(for: outcome)
        guard OperationOutcomePresentation(outcome).staysOnScreen, let detail = detail(for: outcome) else { return headline }
        return headline + ". " + detail
    }

    static func reason(forCode code: String, operation: String) -> String {
        if operation == KnowledgeSettingsCoordinator.operationName, isKnowledgeDeferralCode(code) {
            let error = AppError.wikiGenerationDeferred(reason: code)
            return error.errorDescription ?? error.localizedDescription
        }
        if operation == AttachmentImportSummary.operation {
            switch code {
            case "no_text": return NSLocalizedString("operation.reason.attachment.no_text", comment: "A PDF was attached but has no readable text")
            case "text_truncated": return NSLocalizedString("operation.reason.attachment.text_truncated", comment: "Only the first part of a PDF's text is used")
            default: break
            }
        }
        return KnowledgeFailureReason.message(forCode: code)
    }

    private static func isKnowledgeDeferralCode(_ code: String) -> Bool {
        KnowledgeJobDeferred.Reason(rawValue: code) != nil
            || [OperationSkipReason.noTranscript, .cloudReviewRequired, .featureOff].map(\.code).contains(code)
            || code == "last_attempt_failed"
    }
}
