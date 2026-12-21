//
//  RecordingLauncherTests.swift
//  KurnTests
//
//  `RecordingLauncher` is built per store, so each test makes its own. They
//  still share `RecordingCommandRouter.shared` (and a launcher attaches itself
//  to it while listening), hence `.serialized`, and each test stops what it
//  started. A launcher that listens uses a private `NotificationCenter`, so a
//  test never reaches the app's own launcher in the test host.
//

import Foundation
import KurnCore
import SwiftData
import Testing
@testable import Kurn

@MainActor
@Suite(.serialized)
struct RecordingLauncherTests {

    private func makeLauncher(
        defaultLanguage: MeetingLanguage = .autoDetect,
        notifications: NotificationCenter = NotificationCenter()
    ) -> (RecordingLauncher, ModelContext) {
        let context = ModelContext(TestModelContainer.make())
        let settings = AppSettings()
        settings.defaultLanguage = defaultLanguage
        RecordingCommandRouter.shared.unregister()
        let launcher = RecordingLauncher(
            createMeeting: { () throws(AppError) -> Meeting in
                try MeetingLibrary(context: context).createMeeting(title: "", language: settings.defaultLanguage)
            },
            notifications: notifications
        )
        return (launcher, context)
    }

    @Test func requestAutoStartCreatesMeetingWithDefaultLanguage() throws {
        let (launcher, context) = makeLauncher(defaultLanguage: .portuguese)
        #expect(launcher.requestAutoStart())

        let meeting = try #require(launcher.pendingAutoStartMeeting)
        #expect(meeting.language == .portuguese)
        #expect(!meeting.title.isEmpty)

        let all = try context.fetch(FetchDescriptor<Meeting>())
        #expect(all.count == 1)
    }

    @Test func consumePendingAutoStartClearsPendingMeeting() {
        let (launcher, _) = makeLauncher()
        launcher.requestAutoStart()
        #expect(launcher.pendingAutoStartMeeting != nil)

        let consumed = launcher.consumePendingAutoStart()
        #expect(consumed != nil)
        #expect(launcher.pendingAutoStartMeeting == nil)
    }

    @Test func requestAutoStartIsNoOpWhileARecordingIsAlreadyInProgress() throws {
        let (launcher, context) = makeLauncher()
        RecordingCommandRouter.shared.register(
            onTogglePause: {}, onPause: {}, onResume: {}, onStop: { true }, onHighlight: {}
        )
        defer { RecordingCommandRouter.shared.unregister() }

        // Still "accepted" (H8 PR 20, item 8): a recording already in
        // progress is a legitimate outcome of a start request, not a
        // failure `StartRecordingIntent` should report to Siri/Shortcuts.
        #expect(launcher.requestAutoStart())

        #expect(launcher.pendingAutoStartMeeting == nil)
        let all = try context.fetch(FetchDescriptor<Meeting>())
        #expect(all.isEmpty)
    }

    @Test func aMeetingThatCannotBeSavedIsNotAccepted() {
        let launcher = RecordingLauncher(createMeeting: { () throws(AppError) -> Meeting in
            throw AppError.persistenceFailed("test")
        }, notifications: NotificationCenter())
        #expect(!launcher.requestAutoStart())
        #expect(launcher.pendingAutoStartMeeting == nil)
    }

    /// Two `.start` commands that arrive before the presenter consumes the
    /// first queued meeting (e.g. the app is still backgrounded) must reuse
    /// that meeting — each reply is `.queued`, and no second empty meeting
    /// is created.
    @Test func repeatedStartsBeforeConsumptionReuseThePendingMeeting() throws {
        let (launcher, context) = makeLauncher()
        launcher.startListening()
        defer { launcher.stopListening() }
        let router = RecordingCommandRouter.shared
        router.isForeground = { false }
        defer { router.unregister() }

        let first = router.handleWatchCommand(.start, commandID: "launcher-start-1")
        let second = router.handleWatchCommand(.start, commandID: "launcher-start-2")

        #expect(first.phase == .queued)
        #expect(second.phase == .queued)
        let all = try context.fetch(FetchDescriptor<Meeting>())
        #expect(all.count == 1)
    }

    /// A launcher that stopped listening (its store was replaced) no longer
    /// answers the Watch: the router has no launcher to ask.
    @Test func aStoppedLauncherNoLongerAnswersTheWatch() throws {
        let (launcher, context) = makeLauncher()
        launcher.startListening()
        #expect(launcher.isListening)
        launcher.stopListening()
        #expect(!launcher.isListening)
        defer { RecordingCommandRouter.shared.unregister() }

        let result = RecordingCommandRouter.shared.handleWatchCommand(.start, commandID: "launcher-stopped")

        #expect(!result.handled)
        #expect(try context.fetch(FetchDescriptor<Meeting>()).isEmpty)
    }

    /// Stopping an earlier launcher never detaches the one that replaced it.
    @Test func stoppingAnOlderLauncherKeepsTheNewerOneAttached() throws {
        let (older, _) = makeLauncher()
        let (newer, context) = makeLauncher()
        older.startListening()
        newer.startListening()
        older.stopListening()
        defer { newer.stopListening(); RecordingCommandRouter.shared.unregister() }
        RecordingCommandRouter.shared.isForeground = { false }

        let result = RecordingCommandRouter.shared.handleWatchCommand(.start, commandID: "launcher-newer")

        #expect(result.phase == .queued)
        #expect(try context.fetch(FetchDescriptor<Meeting>()).count == 1)
        _ = newer.consumePendingAutoStart()
    }

    /// The intent's request is answered with whether it was accepted.
    @Test func aRequestIsAnsweredWithItsOutcome() async throws {
        let notifications = NotificationCenter()
        let (launcher, _) = makeLauncher(notifications: notifications)
        let replies = ReplyBox()
        let observer = notifications.addObserver(forName: .kurnStartRecordingRequestHandled, object: nil, queue: nil) { note in
            replies.append((note.userInfo?["accepted"] as? Bool) ?? false)
        }
        defer { notifications.removeObserver(observer) }

        launcher.handleAutoStartRequest()

        #expect(replies.values == [true])
        #expect(launcher.consumePendingAutoStart() != nil)
    }
}

/// Collects the replies a synchronous observer receives on the posting thread.
private final class ReplyBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [Bool] = []
    var values: [Bool] { lock.withLock { stored } }
    func append(_ value: Bool) { lock.withLock { stored.append(value) } }
}
