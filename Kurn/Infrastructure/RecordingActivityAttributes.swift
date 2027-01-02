//
//  RecordingActivityAttributes.swift
//  Kurn
//
//  Shared between the Kurn app target and KurnLiveActivityExtension so the two
//  sides of the Live Activity always agree on the same Codable shape —
//  ActivityKit requires an exact match to decode/render updates.
//

import ActivityKit
import Foundation

struct RecordingActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var isPaused: Bool
        var elapsed: TimeInterval
        var referenceDate: Date
        var highlightCount: Int
        /// The system, not the person, paused it.
        var isInterrupted = false
    }

    var meetingTitle: String
}

extension RecordingActivityAttributes.ContentState {
    /// Written by hand because a Live Activity outlives an app update: one an
    /// older build started has no `isInterrupted`.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            isPaused: try container.decode(Bool.self, forKey: .isPaused),
            elapsed: try container.decode(TimeInterval.self, forKey: .elapsed),
            referenceDate: try container.decode(Date.self, forKey: .referenceDate),
            highlightCount: try container.decode(Int.self, forKey: .highlightCount),
            isInterrupted: try container.decodeIfPresent(Bool.self, forKey: .isInterrupted) ?? false
        )
    }

    /// What the Live Activity shows once pause is toggled at `now`: pausing
    /// folds the running time into `elapsed` and freezes it; resuming restarts
    /// the timer from there. The Live Activity's own buttons apply it before
    /// the system can suspend the app, rather than waiting for the recorder's
    /// asynchronous update (see `RecordingControlIntent`).
    func togglingPause(at now: Date = Date()) -> Self {
        let elapsedNow = isPaused ? elapsed : elapsed + max(0, now.timeIntervalSince(referenceDate))
        return Self(isPaused: !isPaused, elapsed: elapsedNow, referenceDate: now, highlightCount: highlightCount)
    }
}

/// What a Live Activity button asks the recorder to do. Part of the Live
/// Activity contract this file shares with the widget extension, so the
/// recorder's command router (Services/) can take it without naming a type
/// declared in AppIntents/.
enum RecordingControlAction: String, Sendable, CaseIterable {
    case togglePause
    case stop
    case highlight
}

/// The process-local request `StartRecordingIntent` posts and the reply the app's
/// `RecordingLauncher` sends. Here, in the contract file both targets compile, so the
/// launcher (Services/) names nothing declared in AppIntents/.
extension Notification.Name {
    static let kurnStartRecordingRequested = Notification.Name("ai.kurn.app.startRecordingRequested")
    /// H8 PR 20, item 8: posted by `RecordingLauncher` once it has decided
    /// whether the request could actually be queued —
    /// `userInfo["accepted"]` is a `Bool`. `perform()` awaits this (bounded
    /// by a timeout) instead of claiming success the instant the request
    /// notification goes out, so a cold-launch race (no launcher listening
    /// yet, the store still opening) is reported truthfully to
    /// Siri/Shortcuts rather than assumed.
    static let kurnStartRecordingRequestHandled = Notification.Name("ai.kurn.app.startRecordingRequestHandled")
}
