//
//  AttachmentImportSummary.swift
//  KurnCore
//
//  OF2.6: what importing one or more PDFs did, as one outcome. A file kept
//  with no readable text, or with its text cut, is attached but adds less than
//  the person expects to prompts, so it is counted apart from a clean import
//  and its reason is shown, not hidden behind "imported".
//

import Foundation

public struct AttachmentImportSummary: Equatable, Sendable {
    public static let operation = "attachment_import"

    /// Attached with all of their text.
    public var clean: Int
    /// Attached, but no text could be read (scanned beyond the OCR page limit).
    public var withoutText: Int
    /// Attached, but only the first part of the text is used.
    public var truncated: Int
    public var failed: Int
    /// Code of the first failure, for the reason line.
    public var firstFailureCode: String?

    public init(clean: Int = 0, withoutText: Int = 0, truncated: Int = 0, failed: Int = 0, firstFailureCode: String? = nil) {
        self.clean = max(0, clean)
        self.withoutText = max(0, withoutText)
        self.truncated = max(0, truncated)
        self.failed = max(0, failed)
        self.firstFailureCode = firstFailureCode
    }

    public var attached: Int { clean + withoutText + truncated }
    public var total: Int { attached + failed }

    public func outcome(operationID: OperationID? = nil, finishedAt: Date? = nil) -> OperationOutcome? {
        guard total > 0 else { return nil }
        var tally = OperationOutcome.Tally(done: clean, skipped: withoutText + truncated, failed: failed)
        if withoutText > 0 { tally.addReason("no_text") }
        if truncated > 0 { tally.addReason("text_truncated") }
        if let code = firstFailureCode, failed > 0 { tally.addReason(code) }
        return .batch(Self.operation, tally: tally, operationID: operationID, finishedAt: finishedAt)
    }
}
