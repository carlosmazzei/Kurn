import Testing
@testable import KurnCore

struct RecordingCompactionResultTests {
    @Test func noCandidatesIsUpToDate() {
        let result = RecordingCompactionResult(total: 0, compacted: 0, bytesFreed: 0, stop: .none)
        #expect(result.kind == .nothingToDo)
        #expect(result.outcome().state == .upToDate)
    }

    @Test func everyRecordingCompactedIsASuccess() {
        let result = RecordingCompactionResult(total: 3, compacted: 3, bytesFreed: 900, stop: .none)
        #expect(result.kind == .complete)
        #expect(result.outcome().state == .succeeded)
    }

    @Test func aStopBeforeAnythingWasDoneIsCancelledOrFailed() {
        let cancelled = RecordingCompactionResult(total: 3, compacted: 0, bytesFreed: 0, stop: .cancelled)
        #expect(cancelled.kind == .stoppedWithNothingDone)
        #expect(cancelled.outcome().state == .cancelled)
        let failed = RecordingCompactionResult(total: 3, compacted: 0, bytesFreed: 0, stop: .failed(code: "disk_full"))
        #expect(failed.outcome().state == .failed(code: "disk_full"))
        #expect(failed.failureCode == "disk_full")
    }

    @Test func aStopHalfWayKeepsWhatWasDone() {
        let result = RecordingCompactionResult(total: 4, compacted: 2, bytesFreed: 500, stop: .cancelled)
        #expect(result.kind == .stoppedEarly)
        guard case .partial(let tally) = result.outcome().state else {
            Issue.record("expected a partial result")
            return
        }
        #expect(tally.done == 2)
        #expect(tally.skipped == 2)
        #expect(tally.failed == 0)
    }

    @Test func aFailureHalfWayCountsTheFailedOneApartFromTheRest() {
        let result = RecordingCompactionResult(total: 5, compacted: 2, bytesFreed: 500, stop: .failed(code: "audio_error"))
        guard case .partial(let tally) = result.outcome().state else {
            Issue.record("expected a partial result")
            return
        }
        #expect(tally.done == 2)
        #expect(tally.failed == 1)
        #expect(tally.skipped == 2)
        #expect(tally.reasons == ["audio_error"])
    }

    @Test func countsAreClamped() {
        let result = RecordingCompactionResult(total: 2, compacted: 9, bytesFreed: -5, stop: .none)
        #expect(result.compacted == 2)
        #expect(result.bytesFreed == 0)
    }
}
