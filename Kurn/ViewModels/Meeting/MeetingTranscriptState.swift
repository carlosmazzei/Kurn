import Foundation

/// What the Transcript tab shows for a meeting's recordings.
enum MeetingTranscriptState: Equatable {
    /// At least one recording has text; these are the ones that do.
    case ready([Recording])
    /// A transcript failed its integrity check. Asked first among the empty states, because such a transcript also reads
    /// as having no segments and would match the others.
    case corrupted
    case transcribing(Recording)
    case failed(Recording)
    /// The run finished and heard nothing: a silent recording, not a failure.
    case noSpeech
    case notTranscribed

    init(recordings: [Recording], isTranscribing: (Recording) -> Bool) {
        let transcribed = recordings.filter { $0.transcript?.segments.isEmpty == false }
        if !transcribed.isEmpty {
            self = .ready(transcribed)
        } else if recordings.contains(where: { $0.transcript?.isSegmentsDataCorrupted == true }) {
            self = .corrupted
        } else if let running = recordings.first(where: isTranscribing) {
            self = .transcribing(running)
        } else if let failed = recordings.first(where: { $0.transcriptionStatus == .failed }) {
            self = .failed(failed)
        } else if recordings.contains(where: { $0.transcriptionStatus == .done }) {
            self = .noSpeech
        } else {
            self = .notTranscribed
        }
    }
}
