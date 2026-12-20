//
//  MeetingTranscriptGroup.swift
//  Kurn
//
//  One recording's transcript placed on the meeting's timeline, and the
//  prompt-ready text every generator (summary, wiki, chat, title) reads. A
//  model-level value, so `Meeting.assembledTranscriptText()` builds it without
//  naming a service.
//

import Foundation
import KurnCore

/// One recording's segments, highlights and photos with its offset from the
/// meeting start.
struct MeetingTranscriptGroup {
    let offset: TimeInterval
    let segments: [TranscriptSegment]
    let highlights: [Highlight]
    /// Photos captured during this recording, with recognized (OCR) text
    /// where available — the additional context a "photo timeline"
    /// contributes to summary/wiki/chat prompts. Defaulted so existing
    /// call sites that predate photos don't need to change.
    var photos: [MeetingPhoto] = []

    /// Assemble a single prompt-ready transcript string from per-recording
    /// segment lists. `[mm:ss] Speaker: text` lines, one per segment. Each group
    /// carries the recording's `offset` (seconds from the meeting start), so the
    /// timestamps read as one continuous, chronologically ordered timeline across
    /// multiple recordings rather than restarting at 0:00 per segment.
    static func assembleText(from groups: [MeetingTranscriptGroup]) -> String {
        var lines: [String] = []
        for group in groups {
            for segment in group.segments {
                let stamp = (segment.startTime + group.offset).clockDisplay
                let isHighlighted = group.highlights.contains { $0.timestamp >= segment.startTime && $0.timestamp < segment.endTime }
                let prefix = isHighlighted ? "⭐ " : ""
                lines.append("\(prefix)[\(stamp)] \(segment.speakerLabel): \(segment.text)")
                for photo in group.photos where photo.capturedAt >= segment.startTime && photo.capturedAt < segment.endTime {
                    guard let text = photo.contextText else { continue }
                    let photoStamp = (photo.capturedAt + group.offset).clockDisplay
                    lines.append("[\(photoStamp)] 📷 Photo: \(text)")
                }
            }
        }
        return lines.joined(separator: "\n")
    }
}
