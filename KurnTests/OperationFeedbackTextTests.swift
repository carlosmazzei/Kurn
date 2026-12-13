//
//  OperationFeedbackTextTests.swift
//  KurnTests
//
//  OF0: the words for each outcome come from the localization tables, never
//  from a literal.
//

import Foundation
import KurnCore
import Testing
@testable import Kurn

struct OperationFeedbackTextTests {
    private func outcome(_ state: OperationOutcome.State, operation: String = WikiCoordinator.operationName) -> OperationOutcome {
        OperationOutcome(operation: operation, state: state)
    }

    @Test func aWikiResultUsesItsOwnHeadline() {
        #expect(OperationFeedbackText.title(for: outcome(.succeeded))
            == NSLocalizedString("operation.outcome.succeeded.wiki_generation", comment: ""))
        #expect(OperationFeedbackText.title(for: outcome(.upToDate))
            == NSLocalizedString("operation.outcome.up_to_date", comment: ""))
    }

    @Test func anOperationWithoutItsOwnHeadlineUsesTheGenericOne() {
        #expect(OperationFeedbackText.title(for: outcome(.succeeded, operation: "something_else"))
            == NSLocalizedString("operation.outcome.succeeded", comment: ""))
    }

    @Test func aPartialResultCarriesItsCounts() {
        let partial = outcome(.partial(.init(done: 2, failed: 1, reasons: ["timeout"])))
        let format = NSLocalizedString("operation.outcome.partial", comment: "")
        #expect(OperationFeedbackText.title(for: partial) == String(format: format, "2/3"))
    }

    @Test func aRunningStepShowsItsNameAndCounts() {
        let running = outcome(.running(step: "condensing", completed: 2, total: 4))
        #expect(OperationFeedbackText.title(for: running) == NSLocalizedString("operation.step.condensing", comment: ""))
        #expect(OperationFeedbackText.progressText(for: running)
            == String(format: NSLocalizedString("operation.progress.count", comment: ""), 2, 4))
        #expect(OperationFeedbackText.progressText(for: outcome(.running(step: "x", completed: nil, total: nil))) == nil)
    }

    @Test func aWikiDeferralReadsAsTheSentenceTheTabAlreadyShows() {
        let expected = AppError.wikiGenerationDeferred(reason: "recording").errorDescription
        #expect(OperationFeedbackText.detail(for: outcome(.skipped(code: "recording"))) == expected)
        #expect(OperationFeedbackText.detail(for: outcome(.skipped(code: "no_transcript")))
            == AppError.wikiGenerationDeferred(reason: "no_transcript").errorDescription)
    }

    @Test func anUnknownCodeStaysSearchable() {
        let detail = OperationFeedbackText.detail(for: outcome(.failed(code: "weird_code")))
        #expect(detail?.contains("weird_code") == true)
        #expect(OperationFeedbackText.detail(for: outcome(.succeeded)) == nil)
    }

    @Test func theAnnouncementAddsTheReasonOnlyWhenTheResultNeedsAttention() {
        let done = outcome(.succeeded)
        #expect(OperationFeedbackText.announcement(for: done) == OperationFeedbackText.title(for: done))
        let blocked = outcome(.skipped(code: "no_transcript"))
        let announcement = OperationFeedbackText.announcement(for: blocked)
        #expect(announcement.hasPrefix(OperationFeedbackText.title(for: blocked)))
        #expect(announcement.count > OperationFeedbackText.title(for: blocked).count)
    }
}
