//
//  LiveTranscriptTimeline.swift
//  KurnCore
//
//  Turns a live transcription into timed segments. Streaming engines hand back
//  one growing text; each time it grows, the length reached and the position of
//  the audio heard so far are kept, and the final text is cut at those marks. The
//  text is therefore always the engine's own, and only the times are approximate
//  (within the engine's chunk), whichever engine produced it.
//

import Foundation

public struct LiveTranscriptTimeline: Sendable {
    /// Text appearing after a silence was said shortly before it appeared, not
    /// throughout the silence.
    static let maximumLag: TimeInterval = 3
    static let paragraphPause: TimeInterval = 1.5
    static let preferredSegmentDuration: TimeInterval = 15
    static let maximumSegmentDuration: TimeInterval = 30

    private struct Mark: Sendable {
        let length: Int
        let position: TimeInterval
    }

    private struct Piece {
        var text: String
        let start: TimeInterval
        let end: TimeInterval
    }

    private var marks: [Mark] = []

    public init() {}

    /// The whole text so far, heard up to `position` seconds into the recording.
    public mutating func observe(_ text: String, at position: TimeInterval) {
        guard position.isFinite, position >= 0 else { return }
        let length = text.utf8.count
        // An engine may rewrite its tail: marks past the new end no longer hold.
        while let last = marks.last, last.length > length { marks.removeLast() }
        guard length > (marks.last?.length ?? 0) else { return }
        marks.append(Mark(length: length, position: max(position, marks.last?.position ?? 0)))
    }

    /// Whether a live pass that processed `processed` seconds heard the recording
    /// whole, but for a few seconds. A transcript with a hole in it must not be
    /// saved as if it were the meeting's.
    public static func covers(processed: TimeInterval, recorded: TimeInterval) -> Bool {
        guard processed.isFinite, recorded.isFinite, processed > 0, recorded > 0 else { return false }
        return recorded - processed <= max(5, recorded * 0.02)
    }

    /// The final text as chronological segments of one speaker: a live pass does
    /// not separate voices.
    public func segments(finalText: String, recorded: TimeInterval, speakerLabel: String = "Speaker 1") -> [TranscriptSegment] {
        var segments: [TranscriptSegment] = []
        var current: Piece?

        func flush() {
            guard let piece = current else { return }
            current = nil
            let text = piece.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return }
            segments.append(TranscriptSegment(
                speakerLabel: speakerLabel, startTime: piece.start, endTime: piece.end, text: text
            ))
        }

        for piece in pieces(of: finalText, recorded: max(0, recorded)) {
            guard let open = current else {
                current = piece
                continue
            }
            let isLongEnough = open.end - open.start >= Self.preferredSegmentDuration && Self.endsSentence(open.text)
            if piece.start - open.end >= Self.paragraphPause || isLongEnough
                || piece.end - open.start > Self.maximumSegmentDuration {
                flush()
                current = piece
            } else {
                current = Piece(text: open.text + piece.text, start: open.start, end: max(open.end, piece.end))
            }
        }
        flush()
        return segments
    }

    /// The text so far as it is shown while recording, cut where it will be when saved.
    public func paragraphs(of text: String) -> [String] {
        segments(finalText: text, recorded: marks.last?.position ?? 0).map(\.text)
    }

    private func pieces(of text: String, recorded: TimeInterval) -> [Piece] {
        var marks = marks.map { Mark(length: $0.length, position: min($0.position, recorded)) }
        if (marks.last?.length ?? 0) < text.utf8.count {
            marks.append(Mark(length: text.utf8.count, position: recorded))
        }

        var pieces: [Piece] = []
        var pending = ""
        var pendingMark = 0
        var mark = 0
        var offset = 0
        var previousWasSpace = true

        func close() {
            guard !pending.isEmpty else { return }
            let end = marks[pendingMark].position
            let previous = pendingMark > 0 ? marks[pendingMark - 1].position : 0
            pieces.append(Piece(text: pending, start: max(previous, end - Self.maximumLag), end: end))
            pending = ""
        }

        for character in text {
            while mark < marks.count - 1, marks[mark].length <= offset { mark += 1 }
            // Cut between words, or between characters where words are not spaced.
            if mark != pendingMark, previousWasSpace || character.isWhitespace || Self.isUnspaced(character) {
                close()
                pendingMark = mark
            }
            pending.append(character)
            previousWasSpace = character.isWhitespace
            offset += character.utf8.count
        }
        close()
        return pieces
    }

    private static func isUnspaced(_ character: Character) -> Bool {
        guard let scalar = character.unicodeScalars.first?.value else { return false }
        // Thai to Khmer, then kana and ideographs; Hangul is spaced.
        return (0x0E00...0x109F).contains(scalar) || (0x1780...0x17FF).contains(scalar)
            || (0x3040...0x9FFF).contains(scalar) || (0x20000...0x3FFFF).contains(scalar)
    }

    private static func endsSentence(_ text: String) -> Bool {
        guard let last = text.trimmingCharacters(in: .whitespacesAndNewlines).last else { return false }
        return ".!?…。！？".contains(last)
    }
}

/// A finished live transcription, ready to be saved as a recording's first
/// transcript.
public struct LiveTranscript: Sendable, Equatable {
    public let segments: [TranscriptSegment]
    public let language: MeetingLanguage
    public let engine: LiveTranscriptionEngine

    public init(segments: [TranscriptSegment], language: MeetingLanguage, engine: LiveTranscriptionEngine) {
        self.segments = segments
        self.language = language
        self.engine = engine
    }
}

extension PipelineReport {
    private static let liveEnginePrefix = "live:"

    /// The report of a transcript made while recording: one engine pass, with no
    /// speaker separation asked for.
    public static func live(engine: LiveTranscriptionEngine) -> PipelineReport {
        let engine = liveEnginePrefix + engine.id
        return PipelineReport(stages: [
            PipelineStageReport(stage: .transcription, outcome: .succeeded, requestedEngine: engine, effectiveEngine: engine),
            PipelineStageReport(stage: .diarization, outcome: .skipped, reason: .notRequested)
        ])
    }

    /// Whether the transcript was made while recording rather than from the
    /// finished audio.
    public var isLive: Bool {
        self[.transcription]?.effectiveEngine?.hasPrefix(Self.liveEnginePrefix) == true
    }
}
