//
//  RecordingSurfacePayloads.swift
//  Kurn
//
//  What the recorder publishes to its two glanceable surfaces, and how a
//  Watch command is read and answered. `LockScreenRecordingController`
//  (ActivityKit) and `PhoneSessionController` (WatchConnectivity) only hand
//  these values to their frameworks, which a test cannot drive; the wire
//  contract itself is decided here, where it can be tested.
//

import Foundation

/// The recorder at one moment, as both surfaces are told about it.
struct RecordingSurfaceState: Equatable {
    var state: AudioRecorderService.State
    var elapsed: TimeInterval = 0
    var highlightCount = 0
    var isInterrupted = false
}

extension RecordingSurfaceState {
    @MainActor
    init(_ recorder: AudioRecorderService) {
        self.init(
            state: recorder.state,
            elapsed: recorder.elapsed,
            highlightCount: recorder.highlights.count,
            isInterrupted: recorder.state == .paused && recorder.pauseReason?.isSystemCaused == true
        )
    }
}

enum RecordingSurfacePayloads {

    // MARK: - Live Activity

    /// Anything but an active recording reads as paused on the Lock Screen,
    /// including the final `idle` state an ending activity is given.
    static func activityState(
        for surface: RecordingSurfaceState,
        now: Date = Date()
    ) -> RecordingActivityAttributes.ContentState {
        RecordingActivityAttributes.ContentState(
            isPaused: surface.state != .recording,
            elapsed: surface.elapsed,
            referenceDate: now,
            highlightCount: surface.highlightCount,
            isInterrupted: surface.isInterrupted
        )
    }

    // MARK: - Watch application context

    static func watchState(_ state: AudioRecorderService.State) -> String {
        switch state {
        case .idle: return WatchSessionState.idle
        case .recording: return WatchSessionState.recording
        case .paused: return WatchSessionState.paused
        }
    }

    static func watchContext(
        for surface: RecordingSurfaceState,
        meetingTitle: String,
        now: Date = Date()
    ) -> [String: Any] {
        [
            WatchSessionKey.state: watchState(surface.state),
            WatchSessionKey.meetingTitle: meetingTitle,
            WatchSessionKey.referenceDate: now,
            WatchSessionKey.accumulatedElapsed: surface.elapsed,
            WatchSessionKey.isAvailable: surface.state != .idle,
            WatchSessionKey.highlightCount: surface.highlightCount,
            WatchSessionKey.isInterrupted: surface.isInterrupted
        ]
    }

    /// The context that tells the Watch no recording is running.
    static func endedWatchContext(now: Date = Date()) -> [String: Any] {
        watchContext(for: RecordingSurfaceState(state: .idle), meetingTitle: "", now: now)
    }

    // MARK: - Watch commands

    struct DecodedCommand: Equatable, Sendable {
        var command: WatchCommand
        var commandID: String
    }

    /// The command a Watch message carries, or `nil` when it names none this
    /// build knows. A message without a `commandID` can only come from an
    /// older paired Watch build; it gets a fresh ID — never a replay match —
    /// so dedup simply doesn't engage rather than failing closed.
    static func decodeCommand(
        _ message: [String: Any],
        freshID: () -> String = { UUID().uuidString }
    ) -> DecodedCommand? {
        guard let raw = message[WatchSessionKey.command] as? String,
              let command = WatchCommand(rawValue: raw) else { return nil }
        let commandID = (message[WatchSessionKey.commandID] as? String) ?? freshID()
        return DecodedCommand(command: command, commandID: commandID)
    }

    static func unknownCommandReply() -> [String: Any] {
        [
            WatchSessionKey.ok: false,
            WatchSessionKey.error: WatchSessionReplyError.unknownCommand,
            WatchSessionKey.ackPhase: WatchAckPhase.received.rawValue
        ]
    }

    static func commandReply(handled: Bool, phase: WatchAckPhase, error: String? = nil) -> [String: Any] {
        guard handled else {
            return [
                WatchSessionKey.ok: false,
                WatchSessionKey.error: error ?? WatchSessionReplyError.noActiveRecording,
                WatchSessionKey.ackPhase: phase.rawValue
            ]
        }
        return [WatchSessionKey.ok: true, WatchSessionKey.ackPhase: phase.rawValue]
    }

    /// A reply that also carries the recorder's state, so the answer itself
    /// confirms what the Watch shows instead of waiting for the next context.
    static func reply(_ reply: [String: Any], carrying context: [String: Any]) -> [String: Any] {
        reply.merging(context) { answer, _ in answer }
    }
}
