//
//  LiveActivityUpdateAudit.swift
//  Kurn
//
//  Whether the Live Activity took the last update it was sent. ActivityKit's
//  `update` neither throws nor returns a result, and iOS is reported to ignore
//  updates from an app using audio in the background, so the only evidence is
//  the state the activity still holds when the next update is due.
//

import Foundation

struct LiveActivityUpdateAudit {
    typealias State = RecordingActivityAttributes.ContentState

    /// How long an update is given to show up before it is judged.
    static let settleInterval: TimeInterval = 5
    /// Encoding and a button's own update move the times by fractions of a second.
    static let tolerance: TimeInterval = 1

    private var sent: (state: State, at: Date)?

    /// Call right before sending `next`, with the state the activity holds now.
    /// Returns whether the previous update was applied, or `nil` when there was
    /// none or it was sent too recently to tell.
    mutating func willSend(_ next: State, shown: State, now: Date = Date()) -> Bool? {
        defer { sent = (next, now) }
        guard let sent, now.timeIntervalSince(sent.at) >= Self.settleInterval else { return nil }
        return Self.matches(sent.state, shown)
    }

    private static func matches(_ lhs: State, _ rhs: State) -> Bool {
        lhs.isPaused == rhs.isPaused
            && lhs.highlightCount == rhs.highlightCount
            && abs(lhs.elapsed - rhs.elapsed) < tolerance
            && abs(lhs.referenceDate.timeIntervalSince(rhs.referenceDate)) < tolerance
    }
}
