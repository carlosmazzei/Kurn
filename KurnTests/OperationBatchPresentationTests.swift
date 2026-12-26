//
//  OperationBatchPresentationTests.swift
//  KurnTests
//
//  OF2: the lines a finished batch run shows.
//

import Foundation
import KurnCore
import Testing
@testable import Kurn

struct OperationBatchPresentationTests {
    private let ids = (0..<8).map { _ in UUID() }

    private func presentation(_ results: [OperationBatchReport.Result], stop: OperationBatchReport.Stop? = nil,
                              titles: [UUID: String] = [:]) -> OperationBatchPresentation {
        var report = OperationBatchReport(operation: KnowledgeSettingsCoordinator.operationName, planned: ids)
        for (index, result) in results.enumerated() { report.record(result, for: ids[index]) }
        if let stop { report.stop(stop) }
        return OperationBatchPresentation(report: report, titles: titles, operation: KnowledgeSettingsCoordinator.operationName)
    }

    @Test func theSummaryListsOnlyWhatHappened() {
        let run = presentation([.done, .done, .upToDate, .failed(code: "x")], stop: .failure(code: "x"))
        let expected = [
            String(format: NSLocalizedString("operation.batch.done", comment: ""), 2),
            String(format: NSLocalizedString("operation.batch.up_to_date", comment: ""), 1),
            String(format: NSLocalizedString("operation.batch.not_done", comment: ""), 1)
        ].joined(separator: " · ")
        #expect(run.summary == expected)
    }

    @Test func aRunWithNothingRecordedReadsAsUpToDate() {
        #expect(presentation([]).summary == NSLocalizedString("operation.outcome.up_to_date", comment: ""))
    }

    @Test func aStoppedRunSaysHowFarItGotAndWhy() {
        let run = presentation([.done, .failed(code: "recording")], stop: .failure(code: "recording"))
        let reason = OperationFeedbackText.reason(forCode: "recording", operation: KnowledgeSettingsCoordinator.operationName)
        let line = String(format: NSLocalizedString("operation.batch.stopped", comment: ""), 2, 8) + " — " + reason
        #expect(run.stoppedLine == line)
        #expect(presentation([.done, .done, .done, .done, .done, .done, .done, .done]).stoppedLine == nil)
        let cancelled = presentation([.done], stop: .cancelled)
        #expect(cancelled.stoppedLine == String(format: NSLocalizedString("operation.batch.stopped", comment: ""), 1, 8))
    }

    @Test func rowsCarryTheTitleAndTheReasonAndAreBounded() {
        let limit = OperationBatchPresentation.maximumFailureRows
        let many = (0..<limit + 3).map { _ in UUID() }
        var report = OperationBatchReport(operation: KnowledgeSettingsCoordinator.operationName, planned: many)
        report.record(.done, for: many[0])
        for id in many.dropFirst() { report.record(.failed(code: "offline"), for: id) }
        let run = OperationBatchPresentation(report: report, titles: Dictionary(uniqueKeysWithValues: many.enumerated().map { ($1, "Meeting \($0)") }),
                                             operation: KnowledgeSettingsCoordinator.operationName)
        #expect(run.rows.count == limit)
        #expect(run.rows.first?.title == "Meeting 1")
        #expect(run.rows.first?.reason.contains("offline") == true)
        #expect(run.hiddenRowCount == 2)
        #expect(run.canRetry)
    }

    @Test func aBenignSkipHasNoRowAndNothingToRetry() {
        let run = presentation([.skipped(code: "already_running"), .done, .done, .done, .done, .done, .done, .done])
        #expect(run.rows.isEmpty)
        #expect(!run.canRetry)
        let untitled = presentation([.failed(code: "x")])
        #expect(untitled.rows.first?.title == NSLocalizedString("operation.batch.untitled", comment: ""))
    }
}
