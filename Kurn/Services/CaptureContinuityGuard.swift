//
//  CaptureContinuityGuard.swift
//  Kurn
//
//  Keeps a live capture from dying silently once the app leaves the
//  foreground. While a recording is running it holds a background-execution
//  window, so the system's warning that it is about to suspend the app arrives
//  while there is still time to close the audio file; it asks the engine to
//  start again when the app returns; it leaves a heartbeat in the operation log
//  (the only trace a suspended or killed process keeps) and keeps the Live
//  Activity fresh, so a dead recorder shows as stale instead of "recording";
//  and it tells the person, with a local notification, when the capture stopped
//  while they were not looking. The rules live in `CaptureContinuityPolicy`.
//

import Foundation
import KurnCore
import UIKit

/// What a capture tells the person while the app is in the background.
enum CaptureAlert: Equatable, Sendable {
    /// The system stopped the engine and it could not be restarted yet.
    case pausedBySystem
    /// The system was about to suspend the app, so the recording was saved.
    case savedBeforeSuspension

    var identifier: String {
        switch self {
        case .pausedBySystem: "ai.kurn.capture.paused"
        case .savedBeforeSuspension: "ai.kurn.capture.saved"
        }
    }

    var titleKey: String {
        switch self {
        case .pausedBySystem: "recorder.alert.paused.title"
        case .savedBeforeSuspension: "recorder.alert.saved.title"
        }
    }

    var bodyKey: String {
        switch self {
        case .pausedBySystem: "recorder.alert.paused.body"
        case .savedBeforeSuspension: "recorder.alert.saved.body"
        }
    }
}

/// Seam over the system notification centre, so the guard is tested without one.
@MainActor
protocol CaptureAlertPosting: AnyObject {
    /// Ask for the right to post, once a capture begins. Quiet: never a prompt.
    func prepare()
    func post(_ alert: CaptureAlert)
}

@MainActor
final class CaptureContinuityGuard {
    private let recorder: AudioRecorderService
    private let window: any BackgroundExecutionWindow
    private let alerts: any CaptureAlertPosting
    private let isInBackground: @MainActor () -> Bool
    private let backgroundTimeRemaining: @MainActor () -> TimeInterval
    private let saveAndStop: @MainActor () -> Bool
    private let refreshActivity: @MainActor () -> Void
    private let sleep: @Sendable (TimeInterval) async -> Void
    private var heartbeatTask: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []
    private var alertedForThisPause = false
    private(set) var isHolding = false

    init(
        recorder: AudioRecorderService,
        window: any BackgroundExecutionWindow = BackgroundActivity(),
        alerts: any CaptureAlertPosting = UserNotificationCaptureAlerts(),
        isInBackground: @escaping @MainActor () -> Bool = { UIApplication.shared.applicationState != .active },
        backgroundTimeRemaining: @escaping @MainActor () -> TimeInterval = { UIApplication.shared.backgroundTimeRemaining },
        saveAndStop: @escaping @MainActor () -> Bool,
        refreshActivity: @escaping @MainActor () -> Void,
        sleep: @escaping @Sendable (TimeInterval) async -> Void = { seconds in
            try? await Task.sleep(for: .seconds(seconds))
        }
    ) {
        self.recorder = recorder
        self.window = window
        self.alerts = alerts
        self.isInBackground = isInBackground
        self.backgroundTimeRemaining = backgroundTimeRemaining
        self.saveAndStop = saveAndStop
        self.refreshActivity = refreshActivity
        self.sleep = sleep
    }

    /// A capture is running: hold the window, watch the app's lifecycle and
    /// start the heartbeat. Idempotent.
    func begin() {
        guard !isHolding else { return }
        isHolding = true
        alertedForThisPause = false
        window.begin(name: "recording-capture") { [weak self] in self?.windDown() }
        alerts.prepare()
        observeActivation()
        startHeartbeat()
        OperationLogStore.note("Recorder", "continuity guard begin")
    }

    /// The capture is over (saved, cancelled or failed): release everything.
    func end() {
        guard isHolding else { return }
        isHolding = false
        heartbeatTask?.cancel()
        heartbeatTask = nil
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers.removeAll()
        window.end()
        OperationLogStore.note("Recorder", "continuity guard end")
    }

    /// The recorder changed state: tell the person once when the system, not
    /// they, paused it while the app is out of sight.
    func recorderStateChanged(_ state: AudioRecorderState) {
        guard isHolding else { return }
        switch state {
        case .paused:
            guard recorder.pauseReason?.isSystemCaused == true, !alertedForThisPause, isInBackground() else { return }
            alertedForThisPause = true
            alerts.post(.pausedBySystem)
        case .recording:
            alertedForThisPause = false
        case .idle:
            break
        }
    }

    /// The system is about to suspend the app. A capture that cannot keep going
    /// is saved now, as a complete file, instead of being left open for the
    /// capture journal to rebuild after the process is gone.
    func windDown() {
        guard isHolding else { return }
        let decision = CaptureContinuityPolicy.windDown(
            isRecording: recorder.state == .recording,
            isPaused: recorder.state == .paused,
            engineRunning: recorder.engine.isRunning,
            pausedBySystem: recorder.pauseReason?.isSystemCaused ?? false
        )
        OperationLogStore.note("Recorder", "wind down decision=\(decision) state=\(recorder.state)")
        guard decision == .saveAndStop else { return }
        let saved = saveAndStop()
        OperationLogStore.note("Recorder", "wound down saved=\(saved)", level: saved ? .notice : .error)
        alerts.post(.savedBeforeSuspension)
    }

    /// The app is active again, or protected data is readable again: give an
    /// engine the system stopped one more try now that a start can succeed.
    func appBecameActive() {
        guard isHolding, recorder.state == .paused else { return }
        let resumed = recorder.resumeAfterSystemPause()
        OperationLogStore.note("Recorder", "foreground restart attempt resumed=\(resumed)")
        refreshActivity()
    }

    private func observeActivation() {
        let center = NotificationCenter.default
        for name in [UIApplication.didBecomeActiveNotification, UIApplication.protectedDataDidBecomeAvailableNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.appBecameActive() }
            })
        }
    }

    private func startHeartbeat() {
        heartbeatTask?.cancel()
        let sleep = self.sleep
        heartbeatTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let interval = self?.beat() else { return }
                await sleep(interval)
            }
        }
    }

    /// Write one heartbeat line, refresh the Live Activity and return how long
    /// to wait for the next one.
    private func beat() -> TimeInterval {
        let background = isInBackground()
        let remaining = CaptureContinuityPolicy.remainingBackgroundTimeLabel(backgroundTimeRemaining())
        let frames = recorder.sink.snapshot.writtenOutputFrames
        OperationLogStore.note(
            "Recorder",
            "heartbeat state=\(recorder.state) engine=\(recorder.engine.isRunning) app=\(background ? "background" : "foreground") remaining=\(remaining) elapsed=\(Int(recorder.elapsed))s frames=\(frames)"
        )
        refreshActivity()
        return CaptureContinuityPolicy.heartbeatInterval(inBackground: background)
    }
}
