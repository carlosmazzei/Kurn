import Foundation
import Testing
@testable import KurnKnowledge

struct KnowledgeBatchPaceTests {
    private let start = Date(timeIntervalSince1970: 1_000)

    @Test func theEstimateStartsWithTheFirstCompiledMeeting() {
        var pace = KnowledgeBatchPace()
        #expect(pace.elapsed(at: start) == nil)
        pace.begin(at: start)
        #expect(pace.elapsed(at: start + 30) == 30)
        #expect(pace.remaining(meetings: 3, at: start + 30) == nil)
        pace.end(.completed, at: start + 60)
        #expect(pace.elapsed(at: start + 60) == nil)
        #expect(pace.remaining(meetings: 2, at: start + 60) == nil)
        pace.begin(at: start + 60)
        #expect(pace.remaining(meetings: 2, at: start + 60) == 120)
        #expect(pace.remaining(meetings: 2, at: start + 80) == 100)
        // Slower than the average, it stops counting down instead of eating the next meeting's time.
        #expect(pace.remaining(meetings: 2, at: start + 300) == 60)
    }

    @Test func meetingsNotCompiledSayNothingAboutTheTime() {
        var pace = KnowledgeBatchPace()
        for attempt in [KnowledgeBackfillBatch.Attempt.upToDate, .failed(code: "x"), .deferred(code: "interrupted")] {
            pace.begin(at: start)
            pace.end(attempt, at: start + 5)
        }
        pace.begin(at: start)
        #expect(pace.remaining(meetings: 4, at: start) == nil)
        pace.end(.completed, at: start + 10)
        pace.end(.completed, at: start + 500)
        pace.begin(at: start)
        #expect(pace.remaining(meetings: 4, at: start) == 40)
        // A clock set back never makes a negative time.
        #expect(pace.elapsed(at: start - 10) == 0)
    }
}
