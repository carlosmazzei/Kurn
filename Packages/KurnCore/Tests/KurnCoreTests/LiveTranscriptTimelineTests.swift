import Foundation
import Testing
@testable import KurnCore

struct LiveTranscriptTimelineTests {
    @Test func textIsTimedByWhenItAppeared() {
        var timeline = LiveTranscriptTimeline()
        timeline.observe("Hello every", at: 2)
        timeline.observe("Hello everyone.", at: 4)
        timeline.observe("Hello everyone. Next topic", at: 60)

        let segments = timeline.segments(finalText: "Hello everyone. Next topic", recorded: 61)

        #expect(segments.map(\.text) == ["Hello everyone.", "Next topic"])
        #expect(segments[0].startTime == 0)
        #expect(segments[1].startTime == 57)
        #expect(segments[1].endTime == 60)
        #expect(Set(segments.map(\.speakerLabel)) == ["Speaker 1"])
    }

    @Test func aPauseStartsAParagraphWhileRecording() {
        var timeline = LiveTranscriptTimeline()
        #expect(timeline.paragraphs(of: "").isEmpty)
        timeline.observe("First idea", at: 2)
        timeline.observe("First idea goes on", at: 4)
        #expect(timeline.paragraphs(of: "First idea goes on") == ["First idea goes on"])
        timeline.observe("First idea goes on Second", at: 14)
        #expect(timeline.paragraphs(of: "First idea goes on Second") == ["First idea goes on", "Second"])
    }

    @Test func wordsAreNeverCutAndNoTextIsLost() {
        let text = "Vamos rever o orçamento da área. Depois falamos do cronograma e das próximas entregas."
        var timeline = LiveTranscriptTimeline()
        var position = 0.0
        for length in stride(from: 5, through: text.count, by: 5) {
            position += 5
            timeline.observe(String(text.prefix(length)), at: position)
        }

        let segments = timeline.segments(finalText: text, recorded: position + 1)

        #expect(segments.count > 1)
        #expect(segments.map(\.text).joined(separator: " ") == text)
        #expect(zip(segments, segments.dropFirst()).allSatisfy { $0.startTime <= $1.startTime })
        #expect(TranscriptIntegrityGate.diagnose(segments: segments, sourceDuration: position + 1, hadTranscribedInput: true) == nil)
    }

    @Test func aLongMonologueIsSplit() {
        var timeline = LiveTranscriptTimeline()
        var text = ""
        for index in 1...60 {
            text += (text.isEmpty ? "" : " ") + "word\(index)"
            timeline.observe(text, at: Double(index) * 2)
        }
        let segments = timeline.segments(finalText: text, recorded: 120)
        #expect(segments.allSatisfy { $0.duration <= 30 })
        #expect(segments.map(\.text).joined(separator: " ") == text)
    }

    @Test func unspacedTextIsCutWithoutAddingSpaces() {
        var timeline = LiveTranscriptTimeline()
        timeline.observe("今日は", at: 2)
        timeline.observe("今日は予算です", at: 40)
        #expect(timeline.segments(finalText: "今日は予算です", recorded: 41).map(\.text) == ["今日は", "予算です"])
    }

    @Test func aRewrittenTailDropsItsMarks() {
        var timeline = LiveTranscriptTimeline()
        timeline.observe("one two three", at: 2)
        timeline.observe("one", at: 4)
        timeline.observe("one four", at: 6)
        let segments = timeline.segments(finalText: "one four", recorded: 6)
        #expect(segments.map(\.text) == ["one four"])
        #expect(segments[0].endTime == 6)
    }

    @Test func textTheEngineOnlyGaveAtTheEndIsKept() {
        let segments = LiveTranscriptTimeline().segments(finalText: "All at once", recorded: 10)
        #expect(segments.map(\.text) == ["All at once"])
        #expect(segments[0].endTime == 10)
        #expect(LiveTranscriptTimeline().segments(finalText: "  ", recorded: 10).isEmpty)
        #expect(LiveTranscriptTimeline().segments(finalText: "", recorded: 10).isEmpty)
    }

    @Test func invalidPositionsAreIgnored() {
        var timeline = LiveTranscriptTimeline()
        timeline.observe("a", at: .nan)
        timeline.observe("a", at: -1)
        #expect(timeline.segments(finalText: "a", recorded: 3).map(\.endTime) == [3])
    }

    @Test func onlyAWholeRecordingIsCovered() {
        #expect(LiveTranscriptTimeline.covers(processed: 56, recorded: 60))
        #expect(!LiveTranscriptTimeline.covers(processed: 50, recorded: 60))
        #expect(LiveTranscriptTimeline.covers(processed: 3_540, recorded: 3_600))
        #expect(!LiveTranscriptTimeline.covers(processed: 1_800, recorded: 3_600))
        #expect(!LiveTranscriptTimeline.covers(processed: 0, recorded: 2))
        #expect(!LiveTranscriptTimeline.covers(processed: .nan, recorded: 2))
    }

    @Test func theLiveReportIsRecognisedAndHasNoWarnings() {
        let report = PipelineReport.live(engine: .onDevice(.automatic))
        #expect(report.isLive)
        #expect(!report.hasWarnings)
        #expect(report[.diarization]?.outcome == .skipped)
        #expect(!PipelineReport().isLive)
        let cloud = PipelineReport.live(engine: .cloud(.scribeV2Realtime))
        #expect(cloud.isLive)
        #expect(cloud[.transcription]?.effectiveEngine == "live:scribe_v2_realtime")
        #expect(LiveTranscriptionEngine.cloud(.scribeV3Live).isCloud)
        #expect(!LiveTranscriptionEngine.onDevice(.automatic).isCloud)
        #expect(Set(CloudLiveModel.allCases.map(\.displayName)).count == CloudLiveModel.allCases.count)
    }
}
