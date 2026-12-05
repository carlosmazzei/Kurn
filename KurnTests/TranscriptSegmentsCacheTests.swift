//
//  TranscriptSegmentsCacheTests.swift
//  KurnTests
//

import Foundation
import KurnCore
import Testing
@testable import Kurn

private final class DecodeCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    var count: Int { lock.withLock { value } }

    func cache() -> TranscriptSegmentsCache {
        TranscriptSegmentsCache { data in
            self.lock.withLock { self.value += 1 }
            return JSONStorage.decodeAuthoritative([TranscriptSegment].self, from: data)
        }
    }
}

@MainActor
struct TranscriptSegmentsCacheTests {
    private func segment(_ text: String, speaker: String = "Speaker 1", start: TimeInterval = 0) -> TranscriptSegment {
        TranscriptSegment(speakerLabel: speaker, startTime: start, endTime: start + 2, text: text)
    }

    private func encoded(_ segments: [TranscriptSegment]) throws -> Data {
        try #require(JSONStorage.encodeAuthoritative(segments))
    }

    @Test func servesTheDecodedSegmentsAndPlainText() throws {
        let counter = DecodeCounter()
        let cache = counter.cache()
        let segments = [segment("Hello"), segment("World", speaker: "Speaker 2", start: 2)]
        let data = try encoded(segments)
        let id = UUID()

        #expect(cache.outcome(for: id, data: data).decodedValue == segments)
        #expect(cache.outcome(for: id, data: data).decodedValue == segments)
        #expect(cache.plainText(for: id, data: data) == "Speaker 1: Hello\nSpeaker 2: World")
        #expect(cache.plainText(for: id, data: data) == "Speaker 1: Hello\nSpeaker 2: World")
        #expect(counter.count == 1)
    }

    @Test func changedBytesAreDecodedAgain() throws {
        let counter = DecodeCounter()
        let cache = counter.cache()
        let id = UUID()
        let first = [segment("Before")]
        let second = [segment("After")]

        let firstData = try encoded(first)
        let secondData = try encoded(second)

        #expect(cache.outcome(for: id, data: firstData).decodedValue == first)
        #expect(cache.outcome(for: id, data: secondData).decodedValue == second)
        #expect(cache.plainText(for: id, data: secondData) == "Speaker 1: After")
        #expect(counter.count == 2)
    }

    @Test func corruptedAndEmptyBytesKeepTheirOutcome() {
        let cache = TranscriptSegmentsCache()
        let id = UUID()

        #expect(cache.outcome(for: id, data: Data("broken".utf8)).isUnreadable)
        #expect(cache.plainText(for: id, data: Data("broken".utf8)).isEmpty)
        #expect(cache.outcome(for: id, data: Data()).isUnreadable == false)
        #expect(cache.outcome(for: id, data: Data()).decodedValue == nil)
    }

    @Test func removeAllStillReturnsTheStoredValue() throws {
        let cache = TranscriptSegmentsCache()
        let id = UUID()
        let segments = [segment("Kept")]
        let data = try encoded(segments)
        _ = cache.outcome(for: id, data: data)

        cache.removeAll()

        #expect(cache.outcome(for: id, data: data).decodedValue == segments)
    }

    @Test func transcriptReadsFollowItsStoredBytes() throws {
        let transcript = Transcript(segments: [segment("One")])
        #expect(transcript.segments.map(\.text) == ["One"])
        #expect(transcript.plainText == "Speaker 1: One")

        transcript.segments = [segment("Two")]
        #expect(transcript.segments.map(\.text) == ["Two"])
        #expect(transcript.plainText == "Speaker 1: Two")

        transcript.segmentsData = Data("broken".utf8)
        #expect(transcript.segments.isEmpty)
        #expect(transcript.isSegmentsDataCorrupted)
    }

    @Test func playheadTracksTheSegmentsUnderTheTime() {
        let playhead = TranscriptPlayhead()
        let first = segment("One")
        let second = segment("Two", start: 2)

        playhead.update(time: 1, segments: [first, second])
        #expect(playhead.activeSegmentIDs == [first.id])
        playhead.update(time: 2, segments: [first, second])
        #expect(playhead.activeSegmentIDs == [second.id])
        playhead.update(time: 10, segments: [first, second])
        #expect(playhead.activeSegmentIDs.isEmpty)
        playhead.update(time: 1, segments: [first, second])
        playhead.update(time: nil, segments: [first, second])
        #expect(playhead.activeSegmentIDs.isEmpty)
    }

    @Test func speakerStylesAreKeyedByLabel() {
        let speaker = Speaker(label: "Speaker 1", color: "#FFFFFF")
        let styles = TranscriptSpeakerStyle.styles(for: [speaker])
        #expect(styles["Speaker 1"] == TranscriptSpeakerStyle(name: speaker.displayName, colorHex: "#FFFFFF"))
        #expect(styles["Speaker 2"] == nil)
    }
}
