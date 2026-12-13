//
//  OperationBatchReportTests.swift
//  KurnCoreTests
//
//  OF2: a batch run says what each item did and what to retry.
//

import Foundation
import Testing
@testable import KurnCore

struct OperationBatchReportTests {
    private let ids = (0..<5).map { _ in UUID() }

    private func report(_ results: [OperationBatchReport.Result], stop: OperationBatchReport.Stop? = nil) -> OperationBatchReport {
        var report = OperationBatchReport(operation: "wiki_bulk", planned: ids)
        for (index, result) in results.enumerated() { report.record(result, for: ids[index]) }
        if let stop { report.stop(stop) }
        return report
    }

    @Test func aCleanRunSucceedsAndOffersNothingToRetry() {
        let run = report([.done, .done, .done, .done, .done])
        #expect(run.outcome().state == .succeeded)
        #expect(run.retryIDs.isEmpty)
        #expect(run.stoppedAfter == nil)
        #expect(run.doneCount == 5)
    }

    @Test func aRunWhereEverythingWasCurrentIsUpToDate() {
        let run = report([.upToDate, .upToDate, .upToDate, .upToDate, .upToDate])
        #expect(run.outcome().state == .upToDate)
        #expect(run.upToDateCount == 5)
        #expect(run.retryIDs.isEmpty)
    }

    @Test func aFailureStopsTheRunAndSaysHowFarItGot() {
        let run = report([.done, .done, .failed(code: "auth")], stop: .failure(code: "auth"))
        guard case .partial(let tally) = run.outcome().state else {
            Issue.record("expected partial")
            return
        }
        #expect(tally.done == 2 && tally.failed == 1 && tally.skipped == 2)
        #expect(tally.reasons == ["auth"])
        #expect(run.stoppedAfter?.processed == 3 && run.stoppedAfter?.total == 5)
        #expect(run.retryIDs == Array(ids[2...]))
        #expect(run.failures.map(\.id) == [ids[2]])
    }

    @Test func aRunThatFailsOnTheFirstItemIsAFailure() {
        let run = report([.failed(code: "offline")], stop: .failure(code: "offline"))
        #expect(run.outcome().state == .failed(code: "offline"))
    }

    @Test func stoppingBeforeAnyWorkIsCancelled() {
        #expect(report([], stop: .cancelled).outcome().state == .cancelled)
        let afterWork = report([.done, .done], stop: .cancelled)
        guard case .partial = afterWork.outcome().state else {
            Issue.record("expected partial after cancelled work")
            return
        }
        #expect(afterWork.stoppedAfter?.processed == 2)
    }

    @Test func benignSkipsAreNotRetriedButActionableOnesAre() {
        let run = report([.skipped(code: "already_running"), .skipped(code: "no_transcript"), .done, .done, .done])
        #expect(run.retryIDs == [ids[1]])
        guard case .partial(let tally) = run.outcome().state else {
            Issue.record("expected partial")
            return
        }
        #expect(tally.skipped == 2 && tally.reasons == ["already_running", "no_transcript"])
    }

    @Test func aRunWithNoStopCountsNoUnreachedItemsAsSkipped() {
        // Planned five, recorded two, never stopped: the others are simply not reported.
        let run = report([.done, .done])
        #expect(run.tally.skipped == 0)
        #expect(run.notReached.count == 3)
        #expect(run.stoppedAfter == nil)
    }
}
