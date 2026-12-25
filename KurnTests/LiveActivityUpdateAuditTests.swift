//
//  LiveActivityUpdateAuditTests.swift
//  KurnTests
//

import Foundation
import Testing
@testable import Kurn

struct LiveActivityUpdateAuditTests {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    private func state(at seconds: TimeInterval, paused: Bool = false) -> RecordingActivityAttributes.ContentState {
        .init(isPaused: paused, elapsed: seconds, referenceDate: start.addingTimeInterval(seconds), highlightCount: 0)
    }

    @Test func theFirstUpdateHasNothingToJudge() {
        var audit = LiveActivityUpdateAudit()
        #expect(audit.willSend(state(at: 15), shown: state(at: 0), now: start.addingTimeInterval(15)) == nil)
    }

    @Test func anUpdateTheActivityHoldsWasApplied() {
        var audit = LiveActivityUpdateAudit()
        _ = audit.willSend(state(at: 15), shown: state(at: 0), now: start.addingTimeInterval(15))
        #expect(audit.willSend(state(at: 30), shown: state(at: 15.2), now: start.addingTimeInterval(30)) == true)
    }

    @Test func anActivityStillOnTheOlderStateIgnoredIt() {
        var audit = LiveActivityUpdateAudit()
        _ = audit.willSend(state(at: 15), shown: state(at: 0), now: start.addingTimeInterval(15))
        #expect(audit.willSend(state(at: 30), shown: state(at: 0), now: start.addingTimeInterval(30)) == false)
        #expect(audit.willSend(state(at: 45), shown: state(at: 30, paused: true), now: start.addingTimeInterval(45)) == false)
    }

    @Test func anUpdateJustSentIsNotJudged() {
        var audit = LiveActivityUpdateAudit()
        _ = audit.willSend(state(at: 15), shown: state(at: 0), now: start.addingTimeInterval(15))
        #expect(audit.willSend(state(at: 16), shown: state(at: 0), now: start.addingTimeInterval(16)) == nil)
    }
}
