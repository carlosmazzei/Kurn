import Foundation
import Testing
@testable import KurnCore

struct VerboseLogWindowTests {
    private let start = Date(timeIntervalSince1970: 1_000_000)

    @Test func windowLastsOneHour() {
        let window = VerboseLogWindow.starting(at: start, previousLevel: "notice")
        #expect(window.expiresAt == start.addingTimeInterval(3600))
        #expect(!window.isExpired(at: start))
        #expect(!window.isExpired(at: start.addingTimeInterval(3599)))
        #expect(window.isExpired(at: start.addingTimeInterval(3600)))
        #expect(window.isExpired(at: start.addingTimeInterval(99_999)))
    }

    @Test func remainingNeverGoesNegativeAndRoundsMinutesUp() {
        let window = VerboseLogWindow.starting(at: start, previousLevel: "error")
        #expect(window.remaining(at: start.addingTimeInterval(7200)) == 0)
        #expect(window.minutesRemaining(at: start) == 60)
        #expect(window.minutesRemaining(at: start.addingTimeInterval(3541)) == 1)
        #expect(window.minutesRemaining(at: start.addingTimeInterval(3600)) == 0)
    }

    @Test func roundTripsThroughJSON() throws {
        let window = VerboseLogWindow.starting(at: start, previousLevel: "info")
        let data = try JSONEncoder().encode(window)
        #expect(try JSONDecoder().decode(VerboseLogWindow.self, from: data) == window)
    }

    @Test func headerKeepsOrderAndCollapsesNewlines() {
        let text = LogExportHeader.render([("App", "Kurn 1.7 (42)"), ("Note", "a\nb")])
        #expect(text == "App: Kurn 1.7 (42)\nNote: a b\n")
        #expect(LogExportHeader.render([]).isEmpty)
    }
}
