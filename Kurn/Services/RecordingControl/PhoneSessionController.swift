//
//  PhoneSessionController.swift
//  Kurn
//
//  iPhone side of the Watch remote control. Pushes recorder state to the
//  paired Watch via WCSession's application context (survives disconnects)
//  and forwards Watch-issued commands to RecordingCommandRouter, the same
//  dispatcher the Lock Screen Live Activity already uses.
//

import Foundation
import WatchConnectivity

private struct WatchCommandReplyHandler: @unchecked Sendable {
    let reply: ([String: Any]) -> Void

    func call(_ response: [String: Any]) {
        reply(response)
    }
}

@MainActor
final class PhoneSessionController: NSObject {
    static let shared = PhoneSessionController()

    /// The last state pushed in this process, whether or not a Watch was there
    /// to take it. Every command reply carries it.
    private var latestContext: [String: Any]?

    private override init() {
        super.init()
    }

    func activate() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    func pushState(_ surface: RecordingSurfaceState, meetingTitle: String) {
        push(RecordingSurfacePayloads.watchContext(for: surface, meetingTitle: meetingTitle))
    }

    func notifyEnded() {
        push(RecordingSurfacePayloads.endedWatchContext())
    }

    /// Runs a Watch command and answers it with the state it led to. A process
    /// that never recorded has no state to report but "nothing is running".
    func answer(_ command: WatchCommand, commandID: String) -> [String: Any] {
        let result = RecordingCommandRouter.shared.handleWatchCommand(command, commandID: commandID)
        return RecordingSurfacePayloads.reply(
            RecordingSurfacePayloads.commandReply(handled: result.handled, phase: result.phase, error: result.error),
            carrying: latestContext ?? RecordingSurfacePayloads.endedWatchContext()
        )
    }

    private func push(_ context: [String: Any]) {
        latestContext = context
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return }
        try? session.updateApplicationContext(context)
    }
}

extension PhoneSessionController: WCSessionDelegate {
    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        // H8 PR 20, item 7's "reconcile from application context after
        // reconnect": if this phone process has no live recorder session
        // registered, any "recording"/"paused" context WCSession is still
        // holding from before is stale — a live session never survives
        // process termination, so a fresh launch (including one after a kill
        // mid-recording) always starts with `hasActiveSession == false`.
        // Correcting the Watch's picture here, right on (re)activation,
        // rather than waiting for the next real state change (which may
        // never come if the user doesn't start another recording) is what
        // keeps a phantom "still recording" from persisting on the Watch
        // indefinitely.
        guard activationState == .activated else { return }
        Task { @MainActor in
            guard !RecordingCommandRouter.shared.hasActiveSession else { return }
            PhoneSessionController.shared.notifyEnded()
        }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveMessage message: [String: Any],
        replyHandler: @escaping ([String: Any]) -> Void
    ) {
        guard let decoded = RecordingSurfacePayloads.decodeCommand(message) else {
            AppLog.recorderUI.atError.error("PhoneSessionController: received unrecognized Watch command")
            replyHandler(RecordingSurfacePayloads.unknownCommandReply())
            return
        }
        let reply = WatchCommandReplyHandler(reply: replyHandler)
        Task { @MainActor in
            reply.call(PhoneSessionController.shared.answer(decoded.command, commandID: decoded.commandID))
        }
    }
}
