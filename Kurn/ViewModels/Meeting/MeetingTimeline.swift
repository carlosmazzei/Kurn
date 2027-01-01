import Foundation

/// The recordings of one meeting laid end to end: what turns a time within a recording into a time within the meeting,
/// and back. Built from the recordings a screen queried rather than from `Meeting.recordings`, which SwiftData does not
/// refresh on a meeting already on screen.
struct MeetingTimeline {
    /// Oldest first.
    let recordings: [Recording]

    struct Moment: Equatable {
        let recording: Recording
        /// Seconds into `recording`.
        let time: TimeInterval
    }

    var duration: TimeInterval {
        recordings.reduce(0) { $0 + $1.duration }
    }

    var hasTranscript: Bool {
        recordings.contains { $0.transcript?.segments.isEmpty == false }
    }

    /// Photos of every recording, oldest first: shown as soon as a recording is saved, before any transcript exists.
    var photos: [MeetingPhoto] {
        recordings.flatMap(\.photos).sorted { $0.createdAt < $1.createdAt }
    }

    func startOffset(of recording: Recording) -> TimeInterval {
        recordings.prefix { $0.id != recording.id }.reduce(0) { $0 + $1.duration }
    }

    /// The recording playing at `time` of the meeting, for a cited `[m:ss]`.
    func position(at time: TimeInterval) -> Moment? {
        var offset: TimeInterval = 0
        for recording in recordings {
            if time >= offset, time <= offset + recording.duration {
                return Moment(recording: recording, time: time - offset)
            }
            offset += recording.duration
        }
        return nil
    }

    /// The meeting time of a moment `time` seconds into a recording, for evidence that names its recording.
    func meetingTime(inRecording id: UUID, at time: TimeInterval) -> TimeInterval? {
        recordings.first { $0.id == id }.map { startOffset(of: $0) + time }
    }

    /// When `photo` was taken on the meeting's own clock, like every other time the screen shows.
    func meetingTime(of photo: MeetingPhoto) -> TimeInterval {
        guard let recording = recordings.first(where: { $0.photos.contains { $0.id == photo.id } }) else {
            return photo.capturedAt
        }
        return startOffset(of: recording) + photo.capturedAt
    }

    /// The photo a summary's reference points at. Nearest rather than equal: the model copies the "[mm:ss]" it was
    /// shown, which is rounded to the second.
    func photo(nearest time: TimeInterval) -> MeetingPhoto? {
        recordings.flatMap(\.photos).min { abs(meetingTime(of: $0) - time) < abs(meetingTime(of: $1) - time) }
    }
}

extension Array {
    /// Where the focus goes once the elements that `isRemoved` are deleted: the next one kept, else the one before them.
    func neighbour(ofRemoved isRemoved: (Element) -> Bool) -> Element? {
        guard let index = firstIndex(where: isRemoved) else { return nil }
        return dropFirst(index + 1).first { !isRemoved($0) } ?? prefix(index).last
    }
}
