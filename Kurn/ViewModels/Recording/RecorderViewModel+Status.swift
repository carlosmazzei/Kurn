//
//  RecorderViewModel+Status.swift
//  Kurn
//
//  What the recorder and the mini bar say about the capture, and the stop they
//  share, which shows "Saving…" before it does the work.
//

import Foundation

extension RecorderViewModel {
    var captureStatus: RecorderCaptureStatus {
        RecorderCaptureStatus(
            state: recorder.state,
            pauseReason: recorder.pauseReason,
            isStarting: isStarting,
            isSaving: isSaving
        )
    }

    /// Why the capture is paused and what to do, or a storage warning while it
    /// runs. `nil` outside a capture, when storage has not been measured yet.
    var statusDetail: String? {
        guard recorder.state != .idle else { return nil }
        if let message = recorder.routeChangeMessage { return message }
        if recorder.pauseReason == .audioInterruption {
            return NSLocalizedString(
                "recorder.interrupted",
                comment: "Recording paused because a call or another app took the microphone"
            )
        }
        return recorder.storageState.userMessage
    }

    /// Whether pause, highlight, photo and stop apply now.
    var acceptsControls: Bool { recorder.state != .idle && !isSaving }

    /// The screen's stop. `stopAndSave()` closes the file on the main actor, so
    /// the screen needs a moment to draw "Saving…" first. Capture goes on
    /// during that moment, so nothing said in it is lost. The Watch, the Live
    /// Activity and the continuity guard call `stopAndSave()` directly.
    func finishFromScreen() async {
        guard acceptsControls else { return }
        isSaving = true
        defer { isSaving = false }
        try? await Task.sleep(for: .milliseconds(50))
        // Another surface may have stopped it meanwhile.
        guard recorder.state != .idle else { return }
        stopAndSave()
    }
}
