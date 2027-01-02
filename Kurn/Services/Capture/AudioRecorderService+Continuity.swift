//
//  AudioRecorderService+Continuity.swift
//  Kurn
//
//  Getting a capture going again after the system stopped its engine: a few
//  automatic attempts with a growing wait, and one explicit retry the app makes
//  when it comes back to the foreground. A pause the person asked for, or one
//  that needs a decision (a lost input, a failed write), is never resumed here.
//

import Foundation
import KurnCore

extension AudioRecorderService {
    /// Resume a capture paused because the engine stopped, reactivating the
    /// session first (a restart from the background fails on a deactivated
    /// one). Returns whether the capture is recording again.
    @discardableResult
    func resumeAfterSystemPause() -> Bool {
        guard state == .paused, pauseReason?.restartsAutomatically == true else { return false }
        if !engine.isRunning {
            engine.reactivateSession()
            engine.prepare()
        }
        resume()
        return state == .recording
    }

    /// Try the engine again after each delay of the policy, stopping as soon as
    /// the capture is recording, no longer paused for an engine reason, or the
    /// attempts run out.
    func scheduleAutomaticRestart() {
        restartTask?.cancel()
        restartTask = Task { @MainActor [weak self] in
            var attempt = 0
            while let delay = CaptureContinuityPolicy.restartDelay(attempt: attempt) {
                guard let waiting = self else { return }
                let sleep = waiting.restartSleep
                await sleep(delay)
                guard !Task.isCancelled, let recorder = self, recorder.state == .paused,
                      recorder.pauseReason?.restartsAutomatically == true else { return }
                // Wait for the session before reading the input format.
                if !recorder.engine.isRunning { await recorder.engine.activateSession() }
                guard !Task.isCancelled, recorder.state == .paused,
                      recorder.pauseReason?.restartsAutomatically == true else { return }
                recorder.isAutomaticRestartInFlight = true
                let resumed = recorder.resumeAfterSystemPause()
                recorder.isAutomaticRestartInFlight = false
                OperationLogStore.note("Recorder", "capture restart attempt \(attempt + 1) resumed=\(resumed)")
                if resumed { return }
                attempt += 1
            }
            OperationLogStore.note("Recorder", "capture restart attempts used up", level: .error)
        }
    }
}
