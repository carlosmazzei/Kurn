//
//  WatchConnectivityManager.swift
//  KurnWatch
//
//  Watch side of the remote control: receives recorder state pushed from the
//  iPhone via WCSession application context, sends commands back, and asks for
//  the state again while it is on screen. What those answers mean is decided by
//  `WatchRemoteSession`. Mirrors PhoneSessionController on the iOS target.
//

import Foundation
import Observation
import WatchConnectivity

/// Resumes a `WatchCommand` reply continuation exactly once, whichever of
/// `WCSession`'s replyHandler/errorHandler or the local timeout fires first.
/// Mirrors the resume-exactly-once shape
/// `RecorderViewModel.storeMicChoiceContinuation` established for the same
/// class of problem: multiple independent completion sources racing to
/// settle one continuation, with a lock (not actor isolation) guarding it
/// since the callbacks arrive off the main actor.
private final class WatchCommandReplyBox: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<WatchCommandOutcome, Never>?

    func store(_ continuation: CheckedContinuation<WatchCommandOutcome, Never>) {
        lock.lock()
        self.continuation = continuation
        lock.unlock()
    }

    func resume(with result: WatchCommandOutcome) {
        lock.lock()
        let toResume = continuation
        continuation = nil
        lock.unlock()
        toResume?.resume(returning: result)
    }
}

@MainActor
@Observable
final class WatchConnectivityManager: NSObject {
    private(set) var session = WatchRemoteSession()
    /// A screenshot run has no phone to ask.
    private var isSeeded = false

    override init() {
        super.init()
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("UI-Testing-Screenshots") {
            seedForScreenshot()
            return
        }
        #endif
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    #if DEBUG
    /// Mock "recording in progress" state for App Store screenshot automation
    /// (`KurnWatchUITests`, run via `bundle exec fastlane screenshots`). There is
    /// no paired iPhone during a UI test run, so this bypasses WatchConnectivity
    /// entirely rather than waiting on a session that will never activate.
    private func seedForScreenshot() {
        isSeeded = true
        session.receive(WatchRecordingSnapshot(
            phase: .recording,
            meetingTitle: Self.screenshotMeetingTitle(),
            referenceDate: Date().addingTimeInterval(-642),
            highlightCount: 2
        ))
    }

    /// The hero meeting's title in the launch language, matching the iPhone
    /// screenshots' `ScreenshotSeedText.roadmapTitle` (the Watch target does
    /// not share source files with the app, so the titles are repeated here).
    private static func screenshotMeetingTitle(
        preferredLanguages: [String] = Locale.preferredLanguages
    ) -> String {
        let titles = [
            "pt": "Alinhamento do roadmap",
            "es": "Revisión del roadmap",
            "fr": "Point roadmap produit",
            "it": "Allineamento roadmap",
            "de": "Produkt-Roadmap-Abstimmung",
            "zh": "产品路线图同步会"
        ]
        for identifier in preferredLanguages {
            let code = identifier.split(separator: "-").first.map { String($0).lowercased() } ?? ""
            if code == "en" { break }
            if let title = titles[code] { return title }
        }
        return "Product Roadmap Sync"
    }
    #endif

    /// How long to wait for the phone's reply before giving up locally. `WCSession.sendMessage`'s own
    /// replyHandler/errorHandler contract isn't a hard guarantee that one of
    /// them always fires promptly — without a local bound, a remote-control
    /// button could spin forever waiting on a phone that never answers.
    private static let commandTimeout: Duration = .seconds(10)

    /// How often the state is asked for while a recording is on screen.
    private static let checkInterval: Duration = .seconds(15)

    func send(_ command: WatchCommand) async {
        guard !isSeeded, session.begin(command) else { return }
        let sentAt = session.revision
        session.finish(command, outcome: await deliver(command), sentAt: sentAt)
        guard session.notice == .starting else { return }
        try? await Task.sleep(for: Self.commandTimeout)
        session.startDidNotBegin()
    }

    /// Keeps the state on screen honest until the task is cancelled, which the
    /// view does when the wrist goes down. Asking also wakes an app the system
    /// ended on the phone, whose answer is that nothing is being recorded.
    func checkWhileVisible() async {
        while !Task.isCancelled {
            await check()
            try? await Task.sleep(for: Self.checkInterval)
        }
    }

    private func check() async {
        // An idle remote needs no check: a context the phone pushed while the
        // Watch slept is delivered when this app runs again.
        guard !isSeeded, session.snapshot.phase != .idle, session.pending == nil else { return }
        let sentAt = session.revision
        session.finishCheck(await deliver(.status), sentAt: sentAt)
    }

    private func deliver(_ command: WatchCommand) async -> WatchCommandOutcome {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return .unreachable }
        let box = WatchCommandReplyBox()
        return await withCheckedContinuation { (continuation: CheckedContinuation<WatchCommandOutcome, Never>) in
            box.store(continuation)
            WCSession.default.sendMessage(
                [WatchSessionKey.command: command.rawValue, WatchSessionKey.commandID: UUID().uuidString],
                replyHandler: { @Sendable reply in
                    box.resume(with: WatchCommandOutcome(reply: reply))
                },
                errorHandler: { @Sendable _ in
                    box.resume(with: .unreachable)
                }
            )
            Task {
                try? await Task.sleep(for: Self.commandTimeout)
                box.resume(with: .unreachable)
            }
        }
    }

    private func receive(_ snapshot: WatchRecordingSnapshot?) {
        guard let snapshot else { return }
        session.receive(snapshot)
    }
}

extension WatchConnectivityManager: WCSessionDelegate {
    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        guard activationState == .activated else { return }
        let snapshot = WatchRecordingSnapshot(session.receivedApplicationContext)
        Task { @MainActor in
            self.receive(snapshot)
            // That context may be hours old.
            await self.check()
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let snapshot = WatchRecordingSnapshot(applicationContext)
        Task { @MainActor in
            self.receive(snapshot)
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in
            await self.check()
        }
    }
}
