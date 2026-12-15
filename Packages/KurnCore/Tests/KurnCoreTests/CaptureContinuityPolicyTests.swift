import Foundation
import Testing
@testable import KurnCore

@Suite("Capture continuity policy")
struct CaptureContinuityPolicyTests {
    @Test func restartDelaysGrowAndRunOut() {
        let delays = (0..<4).compactMap { CaptureContinuityPolicy.restartDelay(attempt: $0) }
        #expect(delays == [1, 3, 8, 20])
        #expect(delays == delays.sorted())
        #expect(CaptureContinuityPolicy.restartDelay(attempt: 4) == nil)
        #expect(CaptureContinuityPolicy.restartDelay(attempt: -1) == nil)
    }

    @Test func aStoppedEngineWhileRecordingIsSavedBeforeSuspension() {
        #expect(CaptureContinuityPolicy.windDown(
            isRecording: true, isPaused: false, engineRunning: false, pausedBySystem: false
        ) == .saveAndStop)
    }

    @Test func aRunningEngineIsNeverEndedOnTheSystemsWordAlone() {
        #expect(CaptureContinuityPolicy.windDown(
            isRecording: true, isPaused: false, engineRunning: true, pausedBySystem: false
        ) == .keepCapturing)
    }

    @Test func aSystemPauseIsSavedAndAUserPauseIsKept() {
        #expect(CaptureContinuityPolicy.windDown(
            isRecording: false, isPaused: true, engineRunning: false, pausedBySystem: true
        ) == .saveAndStop)
        #expect(CaptureContinuityPolicy.windDown(
            isRecording: false, isPaused: true, engineRunning: false, pausedBySystem: false
        ) == .keepCapturing)
    }

    @Test func nothingToSaveWhenIdle() {
        #expect(CaptureContinuityPolicy.windDown(
            isRecording: false, isPaused: false, engineRunning: false, pausedBySystem: true
        ) == .keepCapturing)
    }

    @Test func theHeartbeatIsTighterInTheBackground() {
        #expect(CaptureContinuityPolicy.heartbeatInterval(inBackground: true)
            < CaptureContinuityPolicy.heartbeatInterval(inBackground: false))
    }

    @Test func theActivityGoesStaleAfterItsWindowAndTheHeartbeatBeatsIt() {
        let now = Date(timeIntervalSince1970: 1_000)
        #expect(CaptureContinuityPolicy.activityStaleDate(from: now) == now.addingTimeInterval(120))
        #expect(CaptureContinuityPolicy.heartbeatInterval(inBackground: false)
            < CaptureContinuityPolicy.activityStaleInterval)
    }

    @Test func remainingTimeIsLabelledFiniteOrUnlimited() {
        #expect(CaptureContinuityPolicy.remainingBackgroundTimeLabel(12.9) == "12s")
        #expect(CaptureContinuityPolicy.remainingBackgroundTimeLabel(.greatestFiniteMagnitude) == "unlimited")
        #expect(CaptureContinuityPolicy.remainingBackgroundTimeLabel(.infinity) == "unlimited")
        #expect(CaptureContinuityPolicy.remainingBackgroundTimeLabel(-1) == "unlimited")
    }
}
