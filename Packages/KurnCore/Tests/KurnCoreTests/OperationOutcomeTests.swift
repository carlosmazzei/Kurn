//
//  OperationOutcomeTests.swift
//  KurnCoreTests
//
//  OF0: the closed outcome vocabulary and how each state is presented.
//

import Foundation
import Testing
@testable import KurnCore

struct OperationOutcomeTests {
    @Test func skipReasonCodesRoundTrip() {
        let reasons: [OperationSkipReason] = [
            .upToDate, .featureOff, .noTranscript, .cloudReviewRequired, .localOnlyMismatch, .alreadyRunning
        ]
        for reason in reasons { #expect(OperationSkipReason(code: reason.code) == reason) }
        #expect(OperationSkipReason(code: "feature_off") == .featureOff)
        #expect(OperationSkipReason.featureOff.code == "feature_disabled")
        #expect(OperationSkipReason(code: "weird_code") == .other(code: "weird_code"))
        #expect(OperationSkipReason(code: "weird_code").code == "weird_code")
    }

    @Test func onlyUpToDateAndAlreadyRunningAreBenign() {
        #expect(OperationSkipReason.upToDate.isBenign)
        #expect(OperationSkipReason.alreadyRunning.isBenign)
        #expect(!OperationSkipReason.noTranscript.isBenign)
        #expect(!OperationSkipReason.cloudReviewRequired.isBenign)
        #expect(!OperationSkipReason.other(code: "x").isBenign)
    }

    @Test func batchStatesFollowTheTally() {
        func state(_ tally: OperationOutcome.Tally) -> OperationOutcome.State {
            OperationOutcome.batch("wiki_bulk", tally: tally).state
        }
        #expect(state(.init(done: 3)) == .succeeded)
        #expect(state(.init()) == .upToDate)
        #expect(state(.init(done: 2, failed: 1, reasons: ["timeout"])) == .partial(.init(done: 2, failed: 1, reasons: ["timeout"])))
        #expect(state(.init(done: 1, skipped: 2)) == .partial(.init(done: 1, skipped: 2)))
        #expect(state(.init(failed: 2, reasons: ["offline"])) == .failed(code: "offline"))
        #expect(state(.init(failed: 2)) == .failed(code: "items_failed"))
        // Only skipped, nothing done and nothing failed: the person must see it.
        #expect(state(.init(skipped: 2)) == .partial(.init(skipped: 2)))
    }

    @Test func tallyKeepsDistinctBoundedCleanReasons() {
        var tally = OperationOutcome.Tally()
        for code in ["a", "a", "b", "c", "d", "e", "f", "  "] { tally.addReason(code) }
        #expect(tally.reasons == ["a", "b", "c", "d", "e"])
        #expect(OperationOutcome.Tally(done: -3, skipped: -1, failed: 2).done == 0)
        #expect(OperationOutcome.Tally(done: 1, skipped: 2, failed: 3).total == 6)
    }

    @Test func skippedSingleOperation() {
        #expect(OperationOutcome.skipped("wiki_generation", reason: .upToDate).state == .upToDate)
        #expect(OperationOutcome.skipped("wiki_generation", reason: .noTranscript).state == .skipped(code: "no_transcript"))
    }

    @Test func presentationOfEachState() {
        func present(_ state: OperationOutcome.State) -> OperationOutcomePresentation {
            OperationOutcomePresentation(OperationOutcome(operation: "x", state: state))
        }
        let running = present(.running(step: "writing_page", completed: 1, total: 4))
        #expect(running.tone == .progress)
        #expect(running.titleKey == "operation.step.writing_page")
        #expect(running.progressFraction == 0.25)
        #expect(running.progressCounts?.completed == 1 && running.progressCounts?.total == 4)
        #expect(running.hapticTone == nil)
        #expect(present(.running(step: nil, completed: nil, total: nil)).titleKey == "operation.running")
        #expect(present(.running(step: nil, completed: 5, total: 4)).progressFraction == 1)
        #expect(present(.running(step: nil, completed: 5, total: 4)).progressCounts?.completed == 4)
        #expect(present(.succeeded).progressCounts == nil)
        #expect(present(.running(step: nil, completed: 1, total: 0)).progressFraction == nil)

        let done = present(.succeeded)
        #expect(done.tone == .success && done.hapticTone == .success && !done.staysOnScreen)
        #expect(done.displaySeconds == 4)

        let current = present(.upToDate)
        #expect(current.tone == .neutral && current.hapticTone == nil)

        let partial = present(.partial(.init(done: 2, failed: 1, reasons: ["timeout"])))
        #expect(partial.tone == .warning && partial.staysOnScreen && partial.titleArgument == "2/3")
        #expect(partial.detailCode == "timeout" && partial.displaySeconds == 0)

        let failed = present(.failed(code: "offline"))
        #expect(failed.tone == .error && failed.staysOnScreen && failed.detailCode == "offline")
        #expect(failed.hapticTone == .error)

        let busy = present(.skipped(code: "already_running"))
        #expect(busy.tone == .neutral && !busy.staysOnScreen)
        let needsAction = present(.skipped(code: "cloud_review_required"))
        #expect(needsAction.tone == .warning && needsAction.staysOnScreen && needsAction.hapticTone == .warning)

        let cancelled = present(.cancelled)
        #expect(cancelled.tone == .neutral && !cancelled.staysOnScreen)
    }

    @Test func isRunningOnlyWhileRunning() {
        #expect(OperationOutcome(operation: "x", state: .running(step: nil, completed: nil, total: nil)).isRunning)
        #expect(!OperationOutcome(operation: "x", state: .succeeded).isRunning)
    }
}
