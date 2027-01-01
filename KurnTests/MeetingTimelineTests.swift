import Foundation
import KurnCore
import SwiftData
import Testing
@testable import Kurn

/// Times within a recording against times within its meeting, and what the meeting's screen shows from the recordings.
@MainActor
struct MeetingTimelineTests {
    private let container = TestModelContainer.make()
    private var context: ModelContext { container.mainContext }

    private func recording(
        _ duration: TimeInterval, status: TranscriptionStatus = .none, text: String? = nil, corrupted: Bool = false
    ) -> Recording {
        let recording = Recording(fileName: "\(UUID().uuidString).m4a", duration: duration, transcriptionStatus: status)
        context.insert(recording)
        if text != nil || corrupted {
            let segments = text.map { [TranscriptSegment(speakerLabel: "Speaker 1", startTime: 0, endTime: 1, text: $0)] } ?? []
            let transcript = Transcript(recording: recording, segments: segments, language: "en")
            context.insert(transcript)
            if corrupted { transcript.segmentsData = Data("not json".utf8) }
            recording.transcript = transcript
        }
        return recording
    }

    private func photo(in recording: Recording, at time: TimeInterval, created: TimeInterval) -> MeetingPhoto {
        let photo = MeetingPhoto(
            fileName: "\(UUID().uuidString).jpg", capturedAt: time, createdAt: Date(timeIntervalSince1970: created)
        )
        context.insert(photo)
        recording.photos.append(photo)
        return photo
    }

    @Test func recordingsAreLaidEndToEnd() throws {
        let (first, second) = (recording(60), recording(30))
        let timeline = MeetingTimeline(recordings: [first, second])
        #expect(timeline.duration == 90)
        #expect(timeline.startOffset(of: first) == 0)
        #expect(timeline.startOffset(of: second) == 60)
        #expect(timeline.meetingTime(inRecording: second.id, at: 5) == 65)
        #expect(timeline.meetingTime(inRecording: UUID(), at: 5) == nil)

        #expect(timeline.position(at: 10) == MeetingTimeline.Moment(recording: first, time: 10))
        #expect(timeline.position(at: 60) == MeetingTimeline.Moment(recording: first, time: 60))
        #expect(timeline.position(at: 75) == MeetingTimeline.Moment(recording: second, time: 15))
        #expect(timeline.position(at: 91) == nil)
        #expect(timeline.position(at: -1) == nil)
    }

    @Test func photosAreTimedOnTheMeetingsClock() {
        let (first, second) = (recording(60), recording(30))
        let late = photo(in: second, at: 10, created: 200)
        let early = photo(in: first, at: 50, created: 100)
        let timeline = MeetingTimeline(recordings: [first, second])
        #expect(timeline.photos.map(\.id) == [early.id, late.id])
        #expect(timeline.meetingTime(of: late) == 70)
        #expect(timeline.photo(nearest: 52)?.id == early.id)
        #expect(timeline.photo(nearest: 69)?.id == late.id)
        #expect(MeetingTimeline(recordings: [first]).meetingTime(of: late) == 10, "a photo of no recording here keeps its own time")
        #expect(MeetingTimeline(recordings: []).photo(nearest: 0) == nil)
    }

    @Test func focusMovesToTheNextItemThenToTheOneBefore() {
        #expect([1, 2, 3].neighbour { $0 == 2 } == 3)
        #expect([1, 2, 3].neighbour { $0 == 3 } == 2)
        #expect([1].neighbour { $0 == 1 } == nil)
        #expect([1, 2].neighbour { $0 == 9 } == nil)
        #expect([1, 2, 3, 4].neighbour { $0 == 2 || $0 == 3 } == 4)
        #expect([1, 2, 3].neighbour { $0 > 1 } == 1)
    }

    @Test func theTranscriptTabSaysWhyItIsEmpty() {
        let text = recording(10, status: .done, text: "hello")
        let silent = recording(10, status: .done)
        let failed = recording(10, status: .failed)
        let corrupted = recording(10, status: .done, corrupted: true)
        let idle = recording(10)

        func state(_ recordings: [Recording], running: Recording? = nil) -> MeetingTranscriptState {
            MeetingTranscriptState(recordings: recordings) { $0.id == running?.id }
        }
        #expect(state([failed, text, corrupted]) == .ready([text]))
        #expect(state([idle, corrupted], running: idle) == .corrupted)
        #expect(state([failed, idle], running: idle) == .transcribing(idle))
        #expect(state([silent, failed]) == .failed(failed))
        #expect(state([idle, silent]) == .noSpeech)
        #expect(state([idle]) == .notTranscribed)
        #expect(MeetingTimeline(recordings: [idle, text]).hasTranscript)
        #expect(!MeetingTimeline(recordings: [idle, silent]).hasTranscript)
    }

    @Test func aMeetingOpensOnWhatItWasLeftOnElseItsMostFinishedContent() {
        func initial(_ remembered: MeetingDetailMode?, knowledge: Bool = false, summary: Bool, transcript: Bool) -> MeetingDetailMode {
            .initial(remembered: remembered, knowledgeEnabled: knowledge, hasSummary: summary, hasTranscript: transcript)
        }
        #expect(initial(.recordings, summary: true, transcript: true) == .recordings)
        #expect(initial(.knowledge, knowledge: true, summary: true, transcript: true) == .knowledge)
        #expect(initial(.knowledge, summary: true, transcript: true) == .summary)
        #expect(initial(nil, summary: false, transcript: true) == .transcript)
        #expect(initial(nil, summary: false, transcript: false) == .recordings)
    }
}
