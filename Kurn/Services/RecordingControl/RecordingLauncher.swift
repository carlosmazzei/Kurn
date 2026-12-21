//
//  RecordingLauncher.swift
//  Kurn
//
//  App-wide entry point for starting a recording from outside any SwiftUI
//  view — an App Intent (Siri/Shortcuts), a Control Center control, the Action
//  Button or a Watch `.start`. It creates the `Meeting` the same way
//  `MeetingsListToolbar.startRecording()` does and hands it off to
//  `RecordingSessionPresenter`, which starts it on the app-wide
//  `RecordingSessionController`, so a start from outside reuses the exact same
//  recorder, mic-permission flow, Live Activity, and `RecordingCommandRouter`
//  registration as a manual tap on the record button.
//
//  One launcher per store, built with everything it needs by `AppComposition`
//  and held in `AppEnvironment`: it is not a singleton, and nothing configures
//  it after construction. `startListening()` connects it to the two ways a
//  request reaches it, `stopListening()` disconnects it when its store is
//  replaced, so only the current store's launcher ever creates a meeting.
//
//  `StartRecordingIntent.perform()` (`Kurn/AppIntents/StartRecordingIntent.swift`)
//  cannot call into this type directly: that file is compiled into both the
//  Kurn and KurnLiveActivityExtension targets, and this type's dependency
//  chain (`Meeting`, SwiftData, and the `MeetingLibrary` the app builds it
//  with) is not meant to exist in the widget extension. Instead the intent
//  posts a plain `Notification`, which a listening launcher observes inside
//  the app process — exactly where `openAppWhenRun` guarantees the intent's
//  `perform()` executes. A request posted before any launcher listens (a cold
//  launch still opening its store) gets no reply, and the intent reports it as
//  not accepted once its timeout passes.
//

import Foundation
import KurnCore
import Observation

@MainActor
@Observable
final class RecordingLauncher {
    /// Creates and saves the meeting a request records into. Supplied by the
    /// app (`RecordingLauncher(modelContext:settings:)`, Application/), so this
    /// Services type names no Application type such as `MeetingLibrary`.
    @ObservationIgnored private let createMeeting: @MainActor () throws(AppError) -> Meeting
    @ObservationIgnored private let router: RecordingCommandRouter
    @ObservationIgnored private let notifications: NotificationCenter
    @ObservationIgnored private var observer: NSObjectProtocol?

    /// Set by `requestAutoStart()`, observed by `RecordingSessionPresenter` to
    /// start the session exactly as it would for a manually created meeting.
    private(set) var pendingAutoStartMeeting: Meeting?

    init(
        createMeeting: @escaping @MainActor () throws(AppError) -> Meeting,
        router: RecordingCommandRouter = .shared,
        notifications: NotificationCenter = .default
    ) {
        self.createMeeting = createMeeting
        self.router = router
        self.notifications = notifications
    }

    /// Whether this launcher answers start requests (it is the current store's).
    var isListening: Bool { observer != nil }

    /// Answers `StartRecordingIntent`'s notification and the router's Watch
    /// `.start`. Idempotent.
    func startListening() {
        guard observer == nil else { return }
        observer = notifications.addObserver(
            forName: .kurnStartRecordingRequested,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.handleAutoStartRequest() }
        }
        router.attach(self)
    }

    /// Stops answering, for a launcher whose store was replaced. Idempotent.
    func stopListening() {
        if let observer { notifications.removeObserver(observer) }
        observer = nil
        router.detach(self)
    }

    /// H8 PR 20, item 8: replies to `StartRecordingIntent.perform()` with
    /// whether the request could actually be queued, so the intent reports
    /// that outcome truthfully instead of assuming success the instant it
    /// posted the request.
    func handleAutoStartRequest() {
        let accepted = requestAutoStart()
        notifications.post(
            name: .kurnStartRecordingRequestHandled,
            object: nil,
            userInfo: ["accepted": accepted]
        )
    }

    /// Create a meeting to record into and queue it for
    /// `RecordingSessionPresenter` to start. A no-op while a recording is already in progress, so a
    /// double-invocation (e.g. tapping the control twice) doesn't create a
    /// second `Meeting` — still a legitimate "accepted" outcome, not a
    /// failure, since the request's intent (a recording being in progress)
    /// already holds. A second request while the first meeting is still
    /// queued (the presenter only consumes it once the scene activates)
    /// reuses that meeting for the same reason. Returns `false` only when the
    /// new meeting could not be saved.
    @discardableResult
    func requestAutoStart() -> Bool {
        guard !router.hasActiveSession else { return true }
        if pendingAutoStartMeeting != nil { return true }
        do throws(AppError) {
            pendingAutoStartMeeting = try createMeeting()
            return true
        } catch {
            AppLog.recorderUI.atError.error("RecordingLauncher: could not save the new meeting code=\(error.logCode, privacy: .public)")
            return false
        }
    }

    /// Consumes the pending meeting so it is only presented once.
    func consumePendingAutoStart() -> Meeting? {
        defer { pendingAutoStartMeeting = nil }
        return pendingAutoStartMeeting
    }
}
