//
//  WatchRemoteSession.swift
//  Kurn
//
//  What the Watch remote knows about the iPhone's recording: the last state
//  the phone confirmed, the command still waiting for an answer, and whether
//  that state can still be trusted. Plain values with no WCSession, so the
//  rules are tested in `KurnTests`; `WatchConnectivityManager` drives them.
//  Compiled into `Kurn` and `KurnWatch`, like `WatchSessionProtocol.swift`.
//

import Foundation

/// The recorder's state as the phone last described it, read from an
/// application context or from the state a command reply carries.
struct WatchRecordingSnapshot: Equatable, Sendable {
    enum Phase: Equatable, Sendable {
        case idle
        case recording
        /// The person paused it.
        case paused
        /// The system or the audio device paused it.
        case interrupted
    }

    var phase: Phase = .idle
    var meetingTitle = ""
    var referenceDate = Date.distantPast
    var accumulatedElapsed: TimeInterval = 0
    var highlightCount = 0

    static let idle = WatchRecordingSnapshot()

    /// The moment a running timer counts from.
    var timerOrigin: Date { referenceDate.addingTimeInterval(-accumulatedElapsed) }
}

extension WatchRecordingSnapshot {
    /// `nil` when the dictionary describes no state: an empty context, or a
    /// reply from a phone build that did not send it.
    init?(_ values: [String: Any]) {
        guard let rawState = values[WatchSessionKey.state] as? String else { return nil }
        switch rawState {
        case WatchSessionState.recording:
            phase = .recording
        case WatchSessionState.paused:
            phase = (values[WatchSessionKey.isInterrupted] as? Bool) == true ? .interrupted : .paused
        default:
            self = .idle
            return
        }
        meetingTitle = (values[WatchSessionKey.meetingTitle] as? String) ?? ""
        referenceDate = (values[WatchSessionKey.referenceDate] as? Date) ?? Date()
        accumulatedElapsed = (values[WatchSessionKey.accumulatedElapsed] as? TimeInterval) ?? 0
        highlightCount = (values[WatchSessionKey.highlightCount] as? Int) ?? 0
    }
}

/// How a message to the phone ended. Built inside the `sendMessage` reply
/// handler, because the raw `[String: Any]` reply isn't `Sendable`.
enum WatchCommandOutcome: Equatable, Sendable {
    /// Nothing came back: whether the phone acted is unknown.
    case unreachable
    case accepted(phase: WatchAckPhase?, snapshot: WatchRecordingSnapshot?)
    case refused(error: String?, snapshot: WatchRecordingSnapshot?)

    init(reply: [String: Any]) {
        let snapshot = WatchRecordingSnapshot(reply)
        if (reply[WatchSessionKey.ok] as? Bool) == true {
            let phase = (reply[WatchSessionKey.ackPhase] as? String).flatMap(WatchAckPhase.init(rawValue:))
            self = .accepted(phase: phase, snapshot: snapshot)
        } else {
            self = .refused(error: reply[WatchSessionKey.error] as? String, snapshot: snapshot)
        }
    }

    var snapshot: WatchRecordingSnapshot? {
        switch self {
        case .unreachable: nil
        case .accepted(_, let snapshot), .refused(_, let snapshot): snapshot
        }
    }
}

struct WatchRemoteSession: Equatable, Sendable {
    /// What the last command led to, when the state alone does not say it.
    enum Notice: Equatable, Sendable, CaseIterable {
        /// The phone took `.start`; its first recording state has not arrived.
        case starting
        /// Recording begins once the person opens the app on the phone.
        case startQueued
        case saved
        /// The recording ended but its file needs attention on the phone.
        case needsPhone
        /// The command found no recording to act on.
        case alreadyEnded
        /// The phone answered that it could not do it.
        case refused
        case unreachable
    }

    private(set) var snapshot = WatchRecordingSnapshot.idle
    private(set) var pending: WatchCommand?
    private(set) var notice: Notice?
    /// False once the phone failed to answer, until it is heard from again.
    private(set) var isConfirmed = true
    /// Counts the states received, so a reply never overwrites one that
    /// arrived while it was on its way.
    private(set) var revision = 0

    /// A live recording is on screen but the phone stopped answering.
    var isOutOfDate: Bool { snapshot.phase != .idle && !isConfirmed }

    /// One command at a time: a second tap waits for the first one's answer.
    var acceptsCommands: Bool { pending == nil && notice != .starting }

    /// The phone described its state.
    mutating func receive(_ new: WatchRecordingSnapshot) {
        let phaseChanged = new.phase != snapshot.phase
        snapshot = new
        revision += 1
        isConfirmed = true
        if phaseChanged || notice == .unreachable { notice = nil }
    }

    /// Returns false when a command is already waiting.
    mutating func begin(_ command: WatchCommand) -> Bool {
        guard acceptsCommands else { return false }
        pending = command
        notice = nil
        return true
    }

    /// `sentAt` is the `revision` read when the command left.
    mutating func finish(_ command: WatchCommand, outcome: WatchCommandOutcome, sentAt: Int) {
        pending = nil
        apply(outcome, sentAt: sentAt)
        notice = notice(after: command, outcome: outcome)
    }

    /// A state query ended. One that crossed a command describes the state from
    /// before it, so the command's own answer decides instead.
    mutating func finishCheck(_ outcome: WatchCommandOutcome, sentAt: Int) {
        guard pending == nil else { return }
        apply(outcome, sentAt: sentAt)
    }

    /// The phone accepted `.start` but never reported a recording: it may be
    /// waiting for a microphone choice or a permission.
    mutating func startDidNotBegin() {
        if notice == .starting { notice = .startQueued }
    }

    private mutating func apply(_ outcome: WatchCommandOutcome, sentAt: Int) {
        // A state that arrived meanwhile already proved the phone is there.
        guard revision == sentAt else { return }
        if outcome == .unreachable {
            isConfirmed = false
        } else if let snapshot = outcome.snapshot {
            receive(snapshot)
        } else {
            isConfirmed = true
        }
    }

    private func notice(after command: WatchCommand, outcome: WatchCommandOutcome) -> Notice? {
        switch outcome {
        case .unreachable:
            return isConfirmed ? nil : .unreachable
        case .refused(WatchSessionReplyError.recordingAlreadyActive?, _):
            // Its state is on screen, or on its way.
            return nil
        case .refused(WatchSessionReplyError.noActiveRecording?, _):
            return command == .start ? .refused : .alreadyEnded
        case .refused:
            return .refused
        case .accepted(let phase, _):
            switch command {
            case .start:
                guard snapshot.phase == .idle else { return nil }
                return phase == .queued ? .startQueued : .starting
            case .stop:
                return phase == .finalized ? .saved : .needsPhone
            case .pause, .resume, .highlight, .status:
                return nil
            }
        }
    }
}
