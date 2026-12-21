import Foundation
import Testing
@testable import KurnCore

@Suite("PostTranscriptionReport (OF2.3)")
struct PostTranscriptionReportTests {
    @Test func nothingAttemptedShowsNoLineAndNoOutcome() {
        let report = PostTranscriptionReport()
        #expect(!report.isVisible)
        #expect(report.outcome() == nil)
    }

    @Test func entriesFollowRunningOrderNotInsertionOrder() {
        var report = PostTranscriptionReport()
        report.record(.done, for: .knowledge)
        report.record(.done, for: .title)
        #expect(report.entries.map(\.step) == [.title, .knowledge])
    }

    @Test func runningLineIsVisibleAndReportsProgress() {
        var report = PostTranscriptionReport()
        report.record(.done, for: .title)
        report.record(.running, for: .index)
        #expect(report.isRunning)
        #expect(report.isVisible)
        #expect(report.outcome()?.state == .running(step: "index", completed: 1, total: 2))
    }

    @Test func cleanRunDisappearsAndReadsAsSucceeded() {
        var report = PostTranscriptionReport()
        report.record(.done, for: .title)
        report.record(.upToDate, for: .index)
        #expect(!report.isVisible)
        #expect(!report.needsAttention)
        #expect(report.outcome()?.state == .succeeded)
    }

    @Test func allCurrentReadsAsUpToDate() {
        var report = PostTranscriptionReport()
        report.record(.upToDate, for: .index)
        #expect(report.outcome()?.state == .upToDate)
    }

    @Test func failureStaysUntilSeenThenHides() {
        var report = PostTranscriptionReport()
        report.record(.done, for: .title)
        report.record(.failed(code: "provider_rejected"), for: .knowledge)
        #expect(report.needsAttention)
        #expect(report.isVisible)
        #expect(report.failures.count == 1)
        #expect(report.failures.first?.step == .knowledge)
        report.markSeen()
        #expect(!report.isVisible)
    }

    @Test func newFailureAfterSeenIsNewsAgain() {
        var report = PostTranscriptionReport()
        report.record(.failed(code: "x"), for: .knowledge)
        report.markSeen()
        report.record(.failed(code: "y"), for: .knowledge)
        #expect(report.isVisible)
    }

    @Test func mixedResultIsPartialWithReasons() {
        var report = PostTranscriptionReport()
        report.record(.done, for: .title)
        report.record(.failed(code: "provider_rejected"), for: .knowledge)
        guard case .partial(let tally)? = report.outcome()?.state else {
            Issue.record("expected partial")
            return
        }
        #expect(tally.done == 1)
        #expect(tally.failed == 1)
        #expect(tally.reasons == ["provider_rejected"])
    }

    @Test func onlyFailuresReadAsFailed() {
        var report = PostTranscriptionReport()
        report.record(.failed(code: "provider_rejected"), for: .knowledge)
        #expect(report.outcome()?.state == .failed(code: "provider_rejected"))
    }

    @Test func benignSkipNeedsNoAttentionButActionableSkipDoes() {
        var report = PostTranscriptionReport()
        report.record(.skipped(code: "up_to_date"), for: .index)
        #expect(!report.needsAttention)
        report.record(.skipped(code: "cloud_review_required"), for: .knowledge)
        #expect(report.needsAttention)
        #expect(report.failures.map(\.code) == ["cloud_review_required"])
    }

    @Test func failureReachesTheCapsuleExactlyOnce() {
        var report = PostTranscriptionReport()
        report.record(.running, for: .knowledge)
        #expect(!report.hasUnannouncedFailure)
        report.record(.failed(code: "x"), for: .knowledge)
        let first = report.claimAnnouncement()
        let second = report.claimAnnouncement()
        #expect(first)
        #expect(!second)
    }

    @Test func cleanRunNeverAnnounces() {
        var report = PostTranscriptionReport()
        report.record(.done, for: .title)
        let claimed = report.claimAnnouncement()
        #expect(!claimed)
    }

    @Test func cancelledStepCountsAsNotDoneButNotAFailure() {
        var report = PostTranscriptionReport()
        report.record(.done, for: .title)
        report.record(.cancelled, for: .index)
        #expect(!report.needsAttention)
        guard case .partial(let tally)? = report.outcome()?.state else {
            Issue.record("expected partial")
            return
        }
        #expect(tally.done == 1)
        #expect(tally.skipped == 1)
        #expect(tally.failed == 0)
    }

    @Test func benignSkipAmongDoneStillReadsAsSucceeded() {
        var report = PostTranscriptionReport()
        report.record(.done, for: .title)
        report.record(.skipped(code: "already_running"), for: .index)
        #expect(report.outcome()?.state == .succeeded)
    }
}
