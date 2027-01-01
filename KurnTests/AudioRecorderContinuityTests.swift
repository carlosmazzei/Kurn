//
//  AudioRecorderContinuityTests.swift
//  KurnTests
//
//  What happens after the system stops a capture's engine: the recorder tries
//  it again by itself with a growing wait, only for the pauses an engine
//  failure causes, and a stop or cancel ends the attempts.
//

import AVFoundation
import Foundation
import KurnCore
import Testing
@testable import Kurn

private final class SleepLog: @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [TimeInterval] = []

    func append(_ delay: TimeInterval) { lock.withLock { recorded.append(delay) } }
    var delays: [TimeInterval] { lock.withLock { recorded } }
}

@MainActor
@Suite("Automatic restart of a capture the system stopped")
struct AudioRecorderContinuityTests {
    @MainActor
    private struct Harness {
        let engine = FakeAudioCaptureEngine()
        let sink = FakeAudioSinkWriting()
        let recorder: AudioRecorderService
        let fileName = "continuity-test-\(UUID().uuidString).m4a"

        init() {
            recorder = AudioRecorderService(engine: engine, sink: sink, stallInterval: 3_600)
        }

        /// Waits return at once and are logged, so the attempts run back to back.
        func restartsImmediately(_ log: SleepLog) {
            recorder.restartSleep = { log.append($0) }
        }

        /// Waits never end, so a pause stays paused until the test acts.
        func neverRestartsOnItsOwn() {
            recorder.restartSleep = { _ in try? await Task.sleep(for: .seconds(3_600)) }
        }

        func start() async throws { try await recorder.start(fileName: fileName) }

        func cleanUp() {
            recorder.cancel()
            AudioFileStore.delete(fileName: fileName)
        }

        func settle(until done: () -> Bool) async {
            for _ in 0..<2_000 where !done() { await Task.yield() }
        }
    }

    @Test func aFailedResumeAfterAnInterruptionIsRetriedByItself() async throws {
        let harness = Harness()
        defer { harness.cleanUp() }
        let log = SleepLog()
        harness.restartsImmediately(log)
        try await harness.start()

        harness.recorder.handleCaptureEvent(.interruptionBegan)
        #expect(harness.recorder.pauseReason == .audioInterruption)
        harness.engine.stopBehindTheRecordersBack()
        harness.engine.failNextStarts(1)
        harness.recorder.handleCaptureEvent(.interruptionEnded(shouldResume: true))

        #expect(harness.recorder.state == .paused)
        #expect(harness.recorder.pauseReason == .engineRestartFailed)

        await harness.settle { harness.recorder.state == .recording }

        #expect(harness.recorder.state == .recording)
        #expect(harness.recorder.pauseReason == nil)
        #expect(log.delays == [1])
    }

    @Test func aSuccessfulResumeAfterAnInterruptionSchedulesNoRetry() async throws {
        let harness = Harness()
        defer { harness.cleanUp() }
        let log = SleepLog()
        harness.restartsImmediately(log)
        try await harness.start()

        harness.recorder.handleCaptureEvent(.interruptionBegan)
        harness.recorder.handleCaptureEvent(.interruptionEnded(shouldResume: true))
        await harness.settle { false }

        #expect(harness.recorder.state == .recording)
        #expect(log.delays.isEmpty)
    }

    @Test func theEngineIsRestartedByItselfAfterTheSystemStoppedIt() async throws {
        let harness = Harness()
        defer { harness.cleanUp() }
        let log = SleepLog()
        harness.restartsImmediately(log)
        try await harness.start()
        harness.engine.stopBehindTheRecordersBack()
        harness.engine.failNextStarts(1)

        harness.recorder.handleCaptureEvent(.configurationChanged)
        #expect(harness.recorder.state == .paused)
        #expect(harness.recorder.pauseReason == .engineRestartFailed)

        await harness.settle { harness.recorder.state == .recording }

        #expect(harness.recorder.state == .recording)
        #expect(harness.recorder.pauseReason == nil)
        #expect(harness.engine.isRunning)
        #expect(log.delays == [1])
    }

    @Test func aTapRefusedOnResumeLeavesTheCapturePausedUntilItInstalls() async throws {
        let harness = Harness()
        defer { harness.cleanUp() }
        harness.neverRestartsOnItsOwn()
        try await harness.start()
        harness.recorder.pause(reason: .userToggle)
        harness.engine.setInputFormats([FakeAudioCaptureEngine.bluetoothHFP])
        harness.engine.failNextTaps(1)

        harness.recorder.resume()

        #expect(harness.recorder.state == .paused)
        #expect(!harness.engine.isTapInstalled)
        #expect(harness.recorder.routeChangeMessage != nil)

        // The route settles back on the old format: the tap is still rebuilt.
        harness.engine.setInputFormats([FakeAudioCaptureEngine.builtInMic])
        harness.recorder.resume()

        #expect(harness.recorder.state == .recording)
        #expect(harness.engine.isTapInstalled)
    }

    @Test func aTapRefusedWhileRecoveringIsRetriedByItself() async throws {
        let harness = Harness()
        defer { harness.cleanUp() }
        let log = SleepLog()
        harness.restartsImmediately(log)
        try await harness.start()
        harness.engine.stopBehindTheRecordersBack()
        harness.engine.setInputFormats([FakeAudioCaptureEngine.bluetoothHFP])
        harness.engine.failNextTaps(2)

        harness.recorder.handleCaptureEvent(.configurationChanged)
        #expect(harness.recorder.pauseReason == .engineRecoveryFailed)

        await harness.settle { harness.recorder.state == .recording }

        #expect(harness.recorder.state == .recording)
        #expect(harness.engine.isTapInstalled)
        #expect(harness.engine.count(.activateSession) == 2)
        #expect(log.delays == [1, 3])
    }

    @Test func aTapRefusedAtStartFailsTheStart() async {
        let harness = Harness()
        defer { harness.cleanUp() }
        harness.engine.failNextTaps(1)

        await #expect(throws: AppError.self) { try await harness.start() }
        #expect(!harness.engine.isRunning)
    }

    @Test func attemptsGrowInWaitAndStopWhenTheyRunOut() async throws {
        let harness = Harness()
        defer { harness.cleanUp() }
        let log = SleepLog()
        harness.restartsImmediately(log)
        try await harness.start()
        harness.engine.stopBehindTheRecordersBack()
        harness.engine.failNextStarts(100)

        harness.recorder.handleCaptureEvent(.configurationChanged)
        await harness.recorder.restartTask?.value

        #expect(log.delays == CaptureContinuityPolicy.restartDelays)
        #expect(harness.recorder.state == .paused)
        #expect(harness.recorder.pauseReason == .engineRestartFailed)
    }

    @Test func aPauseThePersonAskedForIsNeverRestarted() async throws {
        let harness = Harness()
        defer { harness.cleanUp() }
        let log = SleepLog()
        harness.restartsImmediately(log)
        try await harness.start()

        harness.recorder.pause(reason: .userToggle)

        #expect(harness.recorder.restartTask == nil)
        #expect(!harness.recorder.resumeAfterSystemPause())
        #expect(harness.recorder.state == .paused)
        #expect(log.delays.isEmpty)
    }

    @Test func anInterruptionAndALostInputWaitForTheirOwnSignal() async throws {
        let harness = Harness()
        defer { harness.cleanUp() }
        try await harness.start()

        harness.recorder.pause(reason: .audioInterruption)
        #expect(harness.recorder.restartTask == nil)
        #expect(!harness.recorder.resumeAfterSystemPause())

        harness.recorder.resume()
        harness.recorder.pause(reason: .routeChanged)
        #expect(harness.recorder.restartTask == nil)
        #expect(!harness.recorder.resumeAfterSystemPause())
    }

    @Test func comingBackToTheForegroundRestartsAStoppedEngineNow() async throws {
        let harness = Harness()
        defer { harness.cleanUp() }
        harness.neverRestartsOnItsOwn()
        try await harness.start()
        harness.recorder.pause(reason: .engineRestartFailed)
        harness.engine.stopBehindTheRecordersBack()
        let before = harness.engine.count(.reactivateSession)

        #expect(harness.recorder.resumeAfterSystemPause())

        #expect(harness.recorder.state == .recording)
        #expect(harness.engine.isRunning)
        #expect(harness.engine.count(.reactivateSession) == before + 1)
    }

    @Test func aRestartThatStillFailsLeavesTheCaptureResumableByHand() async throws {
        let harness = Harness()
        defer { harness.cleanUp() }
        harness.neverRestartsOnItsOwn()
        try await harness.start()
        harness.recorder.pause(reason: .captureStalled)
        harness.engine.stopBehindTheRecordersBack()
        harness.engine.failNextStarts(1)

        #expect(!harness.recorder.resumeAfterSystemPause())
        #expect(harness.recorder.state == .paused)
    }

    @Test func stoppingEndsThePendingAttempts() async throws {
        let harness = Harness()
        defer { harness.cleanUp() }
        harness.neverRestartsOnItsOwn()
        try await harness.start()
        harness.recorder.pause(reason: .engineRestartFailed)
        #expect(harness.recorder.restartTask != nil)

        harness.recorder.stop()

        #expect(harness.recorder.restartTask == nil)
        #expect(harness.recorder.pauseReason == nil)
    }

    @Test func eachPauseReasonIsClassifiedByWhoCausedItAndWhetherItRestarts() {
        let restarting: Set<AudioRecorderPauseReason> = [.engineRecoveryFailed, .engineRestartFailed, .captureStalled]
        let byThePerson: Set<AudioRecorderPauseReason> = [.userToggle, .watchCommand]
        let all: [AudioRecorderPauseReason] = [
            .userToggle, .watchCommand, .audioInterruption, .engineRecoveryFailed,
            .engineRestartFailed, .routeChanged, .sinkFailure, .captureStalled
        ]
        for reason in all {
            #expect(reason.restartsAutomatically == restarting.contains(reason))
            #expect(reason.isSystemCaused == !byThePerson.contains(reason))
        }
    }
}
