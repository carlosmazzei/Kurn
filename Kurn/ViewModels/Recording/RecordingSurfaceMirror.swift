//
//  RecordingSurfaceMirror.swift
//  Kurn
//
//  The two glanceable surfaces a live recording is mirrored to — the Lock
//  Screen / Dynamic Island Live Activity and the paired Watch — split out of
//  `RecorderViewModel`. Both show the same title, redacted when
//  `hideLiveActivityMeetingTitle` is on, because both can be read by someone
//  other than the owner.
//

import Foundation

@MainActor
final class RecordingSurfaceMirror {
    private let lockScreen = LockScreenRecordingController()
    private let hidesTitle: Bool
    private let meetingTitle: () -> String

    init(hidesTitle: Bool, meetingTitle: @escaping () -> String) {
        self.hidesTitle = hidesTitle
        self.meetingTitle = meetingTitle
    }

    /// Meeting title shown on the Live Activity and the Watch.
    var displayTitle: String {
        hidesTitle
            ? NSLocalizedString("recording.live_activity.generic_title", comment: "Generic Live Activity title")
            : meetingTitle()
    }

    /// Capture began: start the Live Activity.
    func start(state: AudioRecorderService.State, elapsed: TimeInterval) {
        lockScreen.start(title: displayTitle, state: state, elapsed: elapsed, highlightCount: 0)
    }

    /// State, time or highlight count changed: update both surfaces.
    func update(state: AudioRecorderService.State, elapsed: TimeInterval, highlightCount: Int) {
        refreshLiveActivity(state: state, elapsed: elapsed, highlightCount: highlightCount)
        PhoneSessionController.shared.pushState(
            state: state,
            meetingTitle: displayTitle,
            accumulatedElapsed: elapsed,
            referenceDate: Date(),
            isAvailable: state != .idle,
            highlightCount: highlightCount
        )
    }

    /// Refresh only the Live Activity (the continuity guard's heartbeat sends
    /// it again in case iOS ignored the last one; the Watch needs nothing new).
    func refreshLiveActivity(state: AudioRecorderService.State, elapsed: TimeInterval, highlightCount: Int) {
        lockScreen.update(state: state, elapsed: elapsed, highlightCount: highlightCount)
    }

    /// Capture ended: end the Live Activity and tell the Watch.
    func end() {
        lockScreen.end()
        PhoneSessionController.shared.notifyEnded()
    }
}
