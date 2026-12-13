import Foundation
import Testing
@testable import KurnCore

struct OperationFailureIndexTests {
    private func event(
        _ outcome: ReliabilityEvent.Outcome, code: String? = nil, subject: String? = "r1",
        at seconds: TimeInterval, operation: String = "transcription"
    ) -> ReliabilityEvent {
        ReliabilityEvent(
            operationID: OperationID(), operation: operation, outcome: outcome, code: code,
            recordedAt: Date(timeIntervalSince1970: seconds), subject: subject
        )
    }

    @Test func aFailureIsKeptByItsSubject() {
        let codes = OperationFailureIndex.latestFailureCodes(
            in: [event(.failed, code: "disk_full", at: 1)], operation: "transcription"
        )
        #expect(codes == ["r1": "disk_full"])
    }

    @Test func aLaterSuccessClearsTheFailure() {
        let codes = OperationFailureIndex.latestFailureCodes(
            in: [event(.failed, code: "x", at: 1), event(.succeeded, at: 2)], operation: "transcription"
        )
        #expect(codes.isEmpty)
    }

    @Test func aNewRunStartingClearsTheOldFailure() {
        let codes = OperationFailureIndex.latestFailureCodes(
            in: [event(.failed, code: "x", at: 1), event(.started, at: 2)], operation: "transcription"
        )
        #expect(codes.isEmpty)
    }

    @Test func theNewestFailureWinsWhateverTheInputOrder() {
        let codes = OperationFailureIndex.latestFailureCodes(
            in: [event(.failed, code: "new", at: 5), event(.failed, code: "old", at: 1)], operation: "transcription"
        )
        #expect(codes == ["r1": "new"])
    }

    @Test func otherOperationsAndMissingSubjectsAreIgnored() {
        let codes = OperationFailureIndex.latestFailureCodes(
            in: [
                event(.failed, code: "a", at: 1, operation: "summary_generation"),
                event(.failed, code: "b", subject: nil, at: 2),
                event(.failed, code: nil, subject: "r2", at: 3)
            ],
            operation: "transcription"
        )
        #expect(codes.isEmpty)
    }

    @Test func subjectsAreIndependent() {
        let codes = OperationFailureIndex.latestFailureCodes(
            in: [event(.failed, code: "a", subject: "r1", at: 1), event(.failed, code: "b", subject: "r2", at: 2)],
            operation: "transcription"
        )
        #expect(codes == ["r1": "a", "r2": "b"])
    }
}
