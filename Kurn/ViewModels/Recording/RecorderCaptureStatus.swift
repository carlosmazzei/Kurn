//
//  RecorderCaptureStatus.swift
//  Kurn
//
//  The state of a capture as the person reads it. The full recorder and the
//  mini bar both take their words from here, so they never disagree.
//

import Foundation

enum RecorderCaptureStatus: Equatable, CaseIterable {
    /// Nothing is being captured: before the start, or after the stop.
    case idle
    case starting
    case recording
    /// The person paused it.
    case paused
    /// The system or the audio device paused it.
    case interrupted
    case saving

    init(
        state: AudioRecorderService.State,
        pauseReason: AudioRecorderPauseReason?,
        isStarting: Bool,
        isSaving: Bool
    ) {
        if isSaving {
            self = .saving
            return
        }
        switch state {
        case .idle: self = isStarting ? .starting : .idle
        case .recording: self = .recording
        case .paused: self = pauseReason?.isSystemCaused == true ? .interrupted : .paused
        }
    }

    /// The state alone, as VoiceOver reads it in a longer phrase.
    var word: String {
        switch self {
        case .idle: NSLocalizedString("recorder.mini.stopped", comment: "Recording stopped")
        case .starting: NSLocalizedString("recorder.connecting", comment: "Setting up the microphone before recording starts")
        case .recording: NSLocalizedString("recorder.mini.recording", comment: "Recorder status: recording")
        case .paused: NSLocalizedString("recorder.mini.paused", comment: "Recorder status: paused")
        case .interrupted: NSLocalizedString("recorder.status.interrupted", comment: "Recorder status: paused by the system")
        case .saving: NSLocalizedString("recorder.status.saving", comment: "Recorder status: saving the recording")
        }
    }

    /// The full recorder's line: the state and the microphone in use.
    func line(microphone: String?) -> String {
        guard let microphone else { return word }
        switch self {
        case .recording:
            return String(
                format: NSLocalizedString("recorder.status.recording_with_mic", comment: "Recorder status with microphone name"),
                microphone
            )
        case .paused:
            return String(
                format: NSLocalizedString("recorder.status.paused_with_mic", comment: "Recorder status with microphone name"),
                microphone
            )
        case .idle, .starting, .interrupted, .saving:
            return word
        }
    }

    /// The mini bar's line: the state and the elapsed time.
    func line(elapsed: String) -> String {
        switch self {
        case .recording:
            String(
                format: NSLocalizedString("recorder.mini.recording_elapsed", comment: "Mini recorder bar: state with elapsed time"),
                elapsed
            )
        case .paused:
            String(
                format: NSLocalizedString("recorder.mini.paused_elapsed", comment: "Mini recorder bar: state with elapsed time"),
                elapsed
            )
        case .interrupted:
            String(
                format: NSLocalizedString("recorder.mini.interrupted_elapsed", comment: "Mini recorder bar: state with elapsed time"),
                elapsed
            )
        case .idle, .starting, .saving:
            word
        }
    }
}
