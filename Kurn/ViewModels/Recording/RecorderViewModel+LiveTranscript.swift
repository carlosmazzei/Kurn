//
//  RecorderViewModel+LiveTranscript.swift
//  Kurn
//
//  How a capture ends its live transcription: a recording that was kept hands
//  its live text over to be saved as the first transcript, any other ending
//  throws the text away.
//

import Foundation
import KurnCore

/// Receives a recording's ID and the transcript made while it was captured.
typealias LiveTranscriptHandler = @MainActor (UUID, LiveTranscript) -> Void

extension RecorderViewModel {
    /// Fired from the synchronous teardown paths (`stopAndSave`/`cancel`), which
    /// the Watch / Live Activity command router invokes through a non-async
    /// closure, so it can't be awaited there. It captures the service, not
    /// `self`, so finishing the engine never keeps the view model alive.
    func stopLiveTranscription() {
        guard liveTranscriptionEnabled else { return }
        let live = liveTranscription
        Task { await live.stop() }
    }

    /// Finishes the live pass over `recording` and hands its text over. It may
    /// still have queued audio to go through, and a stop from the Lock Screen or
    /// the Watch leaves nothing else keeping the app awake, so it holds a
    /// background window; if that runs out nothing is saved and the recording
    /// simply stays untranscribed.
    func finishLiveTranscription(of recording: Recording) {
        guard liveTranscriptionEnabled else { return }
        let live = liveTranscription
        let loading = liveStartTask
        let deliver = onLiveTranscript
        let recordingID = recording.id
        let duration = recording.duration
        let window = BackgroundActivity()
        window.begin(name: "ai.kurn.live-transcript") {
            Task { await live.stop() }
        }
        Task {
            await loading?.value
            if let transcript = await live.finish(recorded: duration) {
                deliver(recordingID, transcript)
            }
            window.end()
        }
    }
}
