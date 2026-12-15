//
//  CaptureContinuityGuardTests.swift
//  KurnTests
//
//  The guard that holds a capture together once the app leaves the
//  foreground: the background window it holds and what it does when that
//  window is about to run out, the alert it posts, the retry on return to the
//  foreground and the heartbeat. A scripted engine, window and alert poster
//  stand in for the system.
//

import Foundation
import KurnCore
import Testing
@testable import Kurn

@MainActor
private final class FakeBackgroundWindow: BackgroundExecutionWindow {
    private(set) var began = 0
    private(set) var ended = 0
    private(set) var expiration: (@MainActor @Sendable () -> Void)?

    func begin(name: String, onExpiration: (@MainActor @Sendable () -> Void)?) {
        began += 1
        expiration = onExpiration
    }

    func end() { ended += 1 }
}

@MainActor
private final class FakeCaptureAlerts: CaptureAlertPosting {
    private(set) var prepared = 0
    private(set) var posted: [CaptureAlert] = []

    func prepare() { prepared += 1 }
    func post(_ alert: CaptureAlert) { posted.append(alert) }
}

@MainActor
private final class Counter {
    private(set) var value = 0
    func increment() { value += 1 }
}

@MainActor
@Suite("Capture continuity guard")
struct CaptureContinuityGuardTests {
    @MainActor
    private struct Harness {
        let engine = FakeAudioCaptureEngine()
        let sink = FakeAudioSinkWriting()
        let recorder: AudioRecorderService
        let window = FakeBackgroundWindow()
        let alerts = FakeCaptureAlerts()
        let saves = Counter()
        let refreshes = Counter()
        let background = BackgroundFlag()
        let fileName = "guard-test-\(UUID().uuidString).m4a"
        let guardian: CaptureContinuityGuard

        init() {
            let recorder = AudioRecorderService(engine: engine, sink: sink, stallInterval: 3_600)
            recorder.restartSleep = { _ in try? await Task.sleep(for: .seconds(3_600)) }
            self.recorder = recorder
            let window = self.window
            let alerts = self.alerts
            let saves = self.saves
            let refreshes = self.refreshes
            let background = self.background
            guardian = CaptureContinuityGuard(
                recorder: recorder,
                window: window,
                alerts: alerts,
                isInBackground: { background.isOn },
                backgroundTimeRemaining: { 5 },
                saveAndStop: {
                    saves.increment()
                    recorder.stop()
                    return true
                },
                refreshActivity: { refreshes.increment() },
                sleep: { _ in try? await Task.sleep(for: .seconds(3_600)) }
            )
        }

        func startCapture() async throws {
            try await recorder.start(fileName: fileName)
            guardian.begin()
        }

        func cleanUp() {
            guardian.end()
            recorder.cancel()
            AudioFileStore.delete(fileName: fileName)
        }
    }

    @MainActor
    final class BackgroundFlag {
        var isOn = false
    }

    @Test func holdsTheWindowWhileCapturingAndReleasesItAfterwards() async throws {
        let harness = Harness()
        defer { harness.cleanUp() }
        try await harness.startCapture()
        harness.guardian.begin()

        #expect(harness.window.began == 1)
        #expect(harness.alerts.prepared == 1)
        #expect(harness.guardian.isHolding)

        harness.guardian.end()
        harness.guardian.end()

        #expect(harness.window.ended == 1)
        #expect(!harness.guardian.isHolding)
    }

    @Test func aStoppedEngineIsSavedWhenTheSystemIsAboutToSuspend() async throws {
        let harness = Harness()
        defer { harness.cleanUp() }
        try await harness.startCapture()
        harness.engine.stopBehindTheRecordersBack()

        harness.window.expiration?()

        #expect(harness.saves.value == 1)
        #expect(harness.alerts.posted == [.savedBeforeSuspension])
    }

    @Test func aRunningEngineIsLeftAloneWhenTheWindowRunsLow() async throws {
        let harness = Harness()
        defer { harness.cleanUp() }
        try await harness.startCapture()

        harness.window.expiration?()

        #expect(harness.saves.value == 0)
        #expect(harness.alerts.posted.isEmpty)
        #expect(harness.recorder.state == .recording)
    }

    @Test func aPauseTheSystemForcedIsSavedAndOneThePersonAskedForIsKept() async throws {
        let forced = Harness()
        defer { forced.cleanUp() }
        try await forced.startCapture()
        forced.recorder.pause(reason: .engineRestartFailed)
        forced.window.expiration?()
        #expect(forced.saves.value == 1)

        let asked = Harness()
        defer { asked.cleanUp() }
        try await asked.startCapture()
        asked.recorder.pause(reason: .userToggle)
        asked.window.expiration?()
        #expect(asked.saves.value == 0)
        #expect(asked.recorder.state == .paused)
    }

    @Test func windingDownAfterTheCaptureEndedDoesNothing() async throws {
        let harness = Harness()
        defer { harness.cleanUp() }
        try await harness.startCapture()
        harness.guardian.end()
        harness.engine.stopBehindTheRecordersBack()

        harness.guardian.windDown()

        #expect(harness.saves.value == 0)
    }

    @Test func tellsThePersonOncePerPauseWhenTheSystemPausesInTheBackground() async throws {
        let harness = Harness()
        defer { harness.cleanUp() }
        try await harness.startCapture()
        harness.background.isOn = true

        harness.recorder.pause(reason: .audioInterruption)
        harness.guardian.recorderStateChanged(.paused)
        harness.guardian.recorderStateChanged(.paused)
        #expect(harness.alerts.posted == [.pausedBySystem])

        harness.recorder.resume()
        harness.guardian.recorderStateChanged(.recording)
        harness.recorder.pause(reason: .audioInterruption)
        harness.guardian.recorderStateChanged(.paused)
        #expect(harness.alerts.posted == [.pausedBySystem, .pausedBySystem])
    }

    @Test func staysQuietInTheForegroundAndForAPauseThePersonAskedFor() async throws {
        let harness = Harness()
        defer { harness.cleanUp() }
        try await harness.startCapture()

        harness.recorder.pause(reason: .audioInterruption)
        harness.guardian.recorderStateChanged(.paused)
        #expect(harness.alerts.posted.isEmpty)

        harness.recorder.resume()
        harness.background.isOn = true
        harness.recorder.pause(reason: .userToggle)
        harness.guardian.recorderStateChanged(.paused)
        #expect(harness.alerts.posted.isEmpty)
    }

    @Test func comingBackRestartsAnEngineTheSystemStopped() async throws {
        let harness = Harness()
        defer { harness.cleanUp() }
        try await harness.startCapture()
        harness.recorder.pause(reason: .engineRestartFailed)
        harness.engine.stopBehindTheRecordersBack()
        let refreshesBefore = harness.refreshes.value

        harness.guardian.appBecameActive()

        #expect(harness.recorder.state == .recording)
        #expect(harness.refreshes.value == refreshesBefore + 1)
    }

    @Test func comingBackLeavesAUserPauseAlone() async throws {
        let harness = Harness()
        defer { harness.cleanUp() }
        try await harness.startCapture()
        harness.recorder.pause(reason: .userToggle)

        harness.guardian.appBecameActive()

        #expect(harness.recorder.state == .paused)
    }

    @Test func theHeartbeatRefreshesTheLiveActivityWhileHolding() async throws {
        let harness = Harness()
        defer { harness.cleanUp() }
        try await harness.startCapture()

        for _ in 0..<2_000 where harness.refreshes.value == 0 { await Task.yield() }

        #expect(harness.refreshes.value >= 1)
    }
}
