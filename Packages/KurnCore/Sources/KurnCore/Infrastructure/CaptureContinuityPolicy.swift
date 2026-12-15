//
//  CaptureContinuityPolicy.swift
//  KurnCore
//
//  The decisions that keep a live capture from dying silently when the system
//  takes the audio engine or the app's execution time away: how often to try
//  the engine again, what to do when the system is about to suspend the app,
//  how often to leave a trace, and when a Live Activity should admit its
//  recorder may be gone. Pure and Foundation-only so each rule is tested on
//  Linux; the recorder, the Live Activity and the notification adapter only
//  apply them.
//

import Foundation

public enum CaptureContinuityPolicy {
    /// Seconds to wait before each automatic attempt to restart an engine the
    /// system stopped, in order. After the last one the capture stays paused
    /// for the person (or the next foreground activation) to resume.
    public static let restartDelays: [TimeInterval] = [1, 3, 8, 20]

    /// The wait before restart attempt `attempt` (0-based), or `nil` once the
    /// attempts are used up.
    public static func restartDelay(attempt: Int) -> TimeInterval? {
        guard restartDelays.indices.contains(attempt) else { return nil }
        return restartDelays[attempt]
    }

    /// What to do when the system is about to suspend the app while it holds a
    /// capture.
    public enum WindDown: Equatable, Sendable {
        /// Leave the capture as it is.
        case keepCapturing
        /// Close the audio file now, so it is a complete, readable recording
        /// instead of one that only the capture journal can rebuild.
        case saveAndStop
    }

    /// A capture whose engine is not delivering audio, or one the system (not
    /// the person) paused, is not going to keep running once the app is
    /// suspended, so its file is closed while there is still time to do it.
    /// A running engine is left alone even when the system says time is short:
    /// ending a healthy recording on a wrong reading costs more than the
    /// journal's rebuild. A pause the person asked for is theirs to resume.
    public static func windDown(isRecording: Bool, isPaused: Bool, engineRunning: Bool, pausedBySystem: Bool) -> WindDown {
        if isRecording { return engineRunning ? .keepCapturing : .saveAndStop }
        if isPaused, pausedBySystem { return .saveAndStop }
        return .keepCapturing
    }

    /// Seconds between the capture's heartbeat lines: tighter in the
    /// background, where the capture is most likely to be taken away.
    public static func heartbeatInterval(inBackground: Bool) -> TimeInterval {
        inBackground ? 15 : 60
    }

    /// How long a Live Activity stays current without an update from a living
    /// recorder. The heartbeat refreshes it well inside this window, so only a
    /// dead or suspended process lets it lapse into the stale state.
    public static let activityStaleInterval: TimeInterval = 120

    /// The date after which the Live Activity reads as stale.
    public static func activityStaleDate(from now: Date) -> Date {
        now.addingTimeInterval(activityStaleInterval)
    }

    /// The remaining background time as a log value: finite seconds, or
    /// `unlimited` for the huge reading a foreground or audio-holding app gets.
    public static func remainingBackgroundTimeLabel(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0, seconds < 1_000_000 else { return "unlimited" }
        return "\(Int(seconds))s"
    }
}
