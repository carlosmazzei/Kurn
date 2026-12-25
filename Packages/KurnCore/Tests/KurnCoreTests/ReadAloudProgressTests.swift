import Foundation
import KurnCore
import Testing

struct ReadAloudProgressTests {

    @Test func chunksWeighByTheirLength() {
        #expect(ReadAloudProgress.fraction(chunkLengths: [100, 300], index: 0, within: 0.5) == 0.125)
        #expect(ReadAloudProgress.fraction(chunkLengths: [100, 300], index: 1, within: 0) == 0.25)
        #expect(ReadAloudProgress.fraction(chunkLengths: [100, 300], index: 1, within: 1) == 1)
    }

    @Test func valuesOutsideTheTextAreBounded() {
        #expect(ReadAloudProgress.fraction(chunkLengths: [], index: 0, within: 0.5) == 0)
        #expect(ReadAloudProgress.fraction(chunkLengths: [10], index: 3, within: 0.5) == 0)
        #expect(ReadAloudProgress.fraction(chunkLengths: [10], index: 0, within: 4) == 1)
        #expect(ReadAloudProgress.fraction(chunkLengths: [10], index: 0, within: .nan) == 0)
    }

    @Test func aWaitCountsFromItsOwnStartAndListeningAccumulates() {
        let start = Date(timeIntervalSince1970: 1_000)
        var clock = ReadAloudClock()
        #expect(clock.elapsed(at: start) == 0)

        clock.enter(.waiting, at: start)
        #expect(clock.elapsed(at: start + 4) == 4)

        clock.enter(.listening, at: start + 4)
        clock.enter(.listening, at: start + 6)
        #expect(clock.elapsed(at: start + 10) == 6)

        clock.enter(.paused, at: start + 10)
        #expect(clock.elapsed(at: start + 60) == 6)

        clock.enter(.waiting, at: start + 60)
        #expect(clock.elapsed(at: start + 62) == 2)

        clock.enter(.listening, at: start + 62)
        #expect(clock.elapsed(at: start + 65) == 9)

        clock.enter(.idle, at: start + 65)
        clock.enter(.listening, at: start + 70)
        #expect(clock.elapsed(at: start + 71) == 1)
    }
}
