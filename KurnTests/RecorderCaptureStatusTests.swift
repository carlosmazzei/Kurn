//
//  RecorderCaptureStatusTests.swift
//  KurnTests
//
//  The words the full recorder and the mini bar share for the capture's state.
//

import Foundation
import Testing
@testable import Kurn

@MainActor
@Suite("RecorderCaptureStatus")
struct RecorderCaptureStatusTests {
    private func status(
        _ state: AudioRecorderService.State,
        reason: AudioRecorderPauseReason? = nil,
        isStarting: Bool = false,
        isSaving: Bool = false
    ) -> RecorderCaptureStatus {
        RecorderCaptureStatus(state: state, pauseReason: reason, isStarting: isStarting, isSaving: isSaving)
    }

    private func text(_ key: String) -> String { NSLocalizedString(key, comment: "") }

    @Test func eachCaptureStateHasItsStatus() {
        #expect(status(.idle) == .idle)
        #expect(status(.idle, isStarting: true) == .starting)
        #expect(status(.recording) == .recording)
        #expect(status(.recording, isStarting: true) == .recording)
        #expect(status(.recording, isSaving: true) == .saving)
        #expect(status(.paused, reason: .userToggle, isSaving: true) == .saving)
    }

    @Test func onlyAPauseThePersonDidNotAskForIsAnInterruption() {
        #expect(status(.paused, reason: .userToggle) == .paused)
        #expect(status(.paused, reason: .watchCommand) == .paused)
        #expect(status(.paused) == .paused)
        let bySystem: [AudioRecorderPauseReason] = [
            .audioInterruption, .engineRecoveryFailed, .engineRestartFailed, .routeChanged, .sinkFailure, .captureStalled
        ]
        for reason in bySystem {
            #expect(status(.paused, reason: reason) == .interrupted)
        }
    }

    @Test func everyStatusHasAWordOfItsOwn() {
        let words = RecorderCaptureStatus.allCases.map(\.word)
        #expect(Set(words).count == words.count)
        #expect(words.allSatisfy { !$0.hasPrefix("recorder.") })
    }

    @Test func theRecorderNamesTheMicrophoneOnlyForARunningOrPausedCapture() {
        #expect(RecorderCaptureStatus.recording.line(microphone: "Desk")
            == String(format: text("recorder.status.recording_with_mic"), "Desk"))
        #expect(RecorderCaptureStatus.paused.line(microphone: "Desk")
            == String(format: text("recorder.status.paused_with_mic"), "Desk"))
        #expect(RecorderCaptureStatus.recording.line(microphone: nil) == RecorderCaptureStatus.recording.word)
        for status in [RecorderCaptureStatus.idle, .starting, .interrupted, .saving] {
            #expect(status.line(microphone: "Desk") == status.word)
        }
    }

    @Test func theMiniBarAddsTheElapsedTimeWhileThereIsACapture() {
        #expect(RecorderCaptureStatus.recording.line(elapsed: "04:13")
            == String(format: text("recorder.mini.recording_elapsed"), "04:13"))
        #expect(RecorderCaptureStatus.paused.line(elapsed: "04:13")
            == String(format: text("recorder.mini.paused_elapsed"), "04:13"))
        #expect(RecorderCaptureStatus.interrupted.line(elapsed: "04:13")
            == String(format: text("recorder.mini.interrupted_elapsed"), "04:13"))
        for status in [RecorderCaptureStatus.idle, .starting, .saving] {
            #expect(status.line(elapsed: "04:13") == status.word)
        }
    }
}
