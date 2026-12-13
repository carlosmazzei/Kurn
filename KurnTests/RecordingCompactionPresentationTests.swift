import Foundation
import KurnCore
import Testing
@testable import Kurn

struct RecordingCompactionPresentationTests {
    private func present(_ result: RecordingCompactionResult?) -> RecordingCompactionPresentation {
        RecordingCompactionPresentation(result) { "\($0) B" }
    }

    @Test func aCompleteRunReadsAsSuccessWithTheFreedSize() {
        let view = present(RecordingCompactionResult(total: 2, compacted: 2, bytesFreed: 40, stop: .none))
        #expect(view.isWarning == false)
        #expect(view.title == NSLocalizedString("settings.compact.done", comment: ""))
        #expect(view.message == String(format: NSLocalizedString("settings.compact.result", comment: ""), "40 B"))
    }

    @Test func aStopHalfWayIsAWarningWithTheCounts() {
        let view = present(RecordingCompactionResult(total: 4, compacted: 1, bytesFreed: 10, stop: .cancelled))
        #expect(view.isWarning)
        #expect(view.title == NSLocalizedString("settings.compact.stopped_title", comment: ""))
        #expect(view.message == String(format: NSLocalizedString("settings.compact.stopped_message", comment: ""), 1, 4, "10 B"))
    }

    @Test func aStopBeforeAnythingIsAWarningThatSaysNothingChanged() {
        let view = present(RecordingCompactionResult(total: 4, compacted: 0, bytesFreed: 0, stop: .failed(code: "x")))
        #expect(view.isWarning)
        #expect(view.title == NSLocalizedString("settings.compact.none_title", comment: ""))
    }

    @Test func nothingToDoIsNotAWarning() {
        let view = present(RecordingCompactionResult(total: 0, compacted: 0, bytesFreed: 0, stop: .none))
        #expect(view.isWarning == false)
        #expect(view.title == NSLocalizedString("settings.compact.nothing_title", comment: ""))
    }

    @Test func noResultIsEmpty() {
        #expect(present(nil) == .empty)
    }
}
