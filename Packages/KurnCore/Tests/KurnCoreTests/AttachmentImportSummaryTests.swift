import Testing
@testable import KurnCore

struct AttachmentImportSummaryTests {
    @Test func nothingImportedHasNoOutcome() {
        #expect(AttachmentImportSummary().outcome() == nil)
    }

    @Test func cleanImportsSucceed() {
        #expect(AttachmentImportSummary(clean: 2).outcome()?.state == .succeeded)
    }

    @Test func aFileWithoutTextIsPartialWithItsReason() {
        guard case .partial(let tally)? = AttachmentImportSummary(clean: 1, withoutText: 1).outcome()?.state else {
            Issue.record("expected a partial result")
            return
        }
        #expect(tally.done == 1)
        #expect(tally.skipped == 1)
        #expect(tally.reasons == ["no_text"])
    }

    @Test func aTruncatedFileKeepsItsReason() {
        guard case .partial(let tally)? = AttachmentImportSummary(truncated: 1, failed: 0).outcome()?.state else {
            Issue.record("expected a partial result")
            return
        }
        #expect(tally.reasons == ["text_truncated"])
    }

    @Test func onlyFailuresFailWithTheFirstCode() {
        let outcome = AttachmentImportSummary(failed: 2, firstFailureCode: "locked").outcome()
        #expect(outcome?.state == .failed(code: "locked"))
    }

    @Test func mixedResultsListEveryDistinctReasonOnce() {
        guard case .partial(let tally)? = AttachmentImportSummary(
            clean: 1, withoutText: 2, truncated: 1, failed: 1, firstFailureCode: "locked"
        ).outcome()?.state else {
            Issue.record("expected a partial result")
            return
        }
        #expect(tally.reasons == ["no_text", "text_truncated", "locked"])
        #expect(tally.failed == 1)
    }
}
