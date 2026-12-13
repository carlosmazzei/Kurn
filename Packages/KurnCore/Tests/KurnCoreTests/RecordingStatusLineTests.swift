import Testing
@testable import KurnCore

struct RecordingStatusLineTests {
    private func decide(
        _ status: TranscriptionStatus, attempts: Int = 0, error: AppError? = nil, warnings: Int = 0
    ) -> RecordingStatusLine {
        RecordingStatusLine.decide(
            status: status, automaticResumeAttempts: attempts, maximumAttempts: 3,
            error: error, warningCount: warnings
        )
    }

    @Test func aFirstWaitIsNotARetry() {
        #expect(decide(.pending) == .none)
    }

    @Test func aResumeNamesItsAttempt() {
        #expect(decide(.pending, attempts: 1) == .queued(attempt: 2, of: 3))
        #expect(decide(.pending, attempts: 2) == .queued(attempt: 3, of: 3))
    }

    @Test func theAttemptNeverPassesTheBudget() {
        #expect(decide(.pending, attempts: 9) == .queued(attempt: 3, of: 3))
    }

    @Test func aFailureKeepsItsReasonAndAction() {
        let error = AppError.noAPIKey(provider: "x")
        #expect(decide(.failed, error: error) == .failed(code: error.logCode, action: error.recoveryAction))
    }

    @Test func aFailureAfterRelaunchHasNoReasonUnlessTheStoreKeptItsCode() {
        #expect(decide(.failed) == .failed(code: nil, action: nil))
        let kept = RecordingStatusLine.decide(
            status: .failed, automaticResumeAttempts: 0, maximumAttempts: 3,
            error: nil, persistedFailureCode: "disk_full", warningCount: 0
        )
        #expect(kept == .failed(code: "disk_full", action: nil))
    }

    @Test func theLiveErrorWinsOverTheStoredCode() {
        let error = AppError.noAPIKey(provider: "x")
        let line = RecordingStatusLine.decide(
            status: .failed, automaticResumeAttempts: 0, maximumAttempts: 3,
            error: error, persistedFailureCode: "old", warningCount: 0
        )
        #expect(line == .failed(code: error.logCode, action: error.recoveryAction))
    }

    @Test func warningsShowOnlyOnADoneTranscript() {
        #expect(decide(.done, warnings: 2) == .completedWithWarnings(count: 2))
        #expect(decide(.done) == .none)
        #expect(decide(.inProgress, warnings: 2) == .none)
        #expect(decide(.none) == .none)
    }
}
