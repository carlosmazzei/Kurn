//
//  TranscriptPlayhead.swift
//  Kurn
//
//  What the transcript rows read instead of the player and the `Speaker`
//  models: which segments are under the playhead, and each label's name and
//  color. Kept out of `Views/` so the coverage gate measures it.
//

import Foundation
import KurnCore
import Observation

/// What a transcript row shows for a speaker label, as plain values so the
/// rows compare without reading the `Speaker` models.
struct TranscriptSpeakerStyle: Equatable {
    var name: String
    var colorHex: String

    static func styles(for speakers: [Speaker]) -> [String: TranscriptSpeakerStyle] {
        Dictionary(
            speakers.map { ($0.label, TranscriptSpeakerStyle(name: $0.displayName, colorHex: $0.color)) },
            uniquingKeysWith: { first, _ in first }
        )
    }
}

/// Which segments sit under the playhead. The player publishes its position
/// ten times a second; this changes only when the playhead crosses a segment
/// boundary, so the rows that read it are rebuilt once per segment.
@MainActor
@Observable
final class TranscriptPlayhead {
    private(set) var activeSegmentIDs: Set<UUID> = []

    /// `time` is recording-relative, or nil when the recording is not loaded.
    func update(time: TimeInterval?, segments: [TranscriptSegment]) {
        var active: Set<UUID> = []
        if let time {
            for segment in segments where time >= segment.startTime && time < segment.endTime {
                active.insert(segment.id)
            }
        }
        if active != activeSegmentIDs { activeSegmentIDs = active }
    }
}
