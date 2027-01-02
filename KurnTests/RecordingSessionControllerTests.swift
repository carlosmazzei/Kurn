//
//  RecordingSessionControllerTests.swift
//  KurnTests
//
//  `RecordingSessionController` owns the live recording session so the
//  recorder can be minimized into the mini bar. Each test builds the session's
//  `RecorderViewModel` over the same scripted fakes as
//  `RecorderViewModelStateMachineTests` (no microphone, no audio session) and
//  replaces the production start with a recorder of calls, driving
//  `startRecording()` itself so every transition is deterministic.
//

import Foundation
import KurnCore
import os
import SwiftData
import Testing
@testable import Kurn

@MainActor
@Suite("RecordingSessionController")
struct RecordingSessionControllerTests {

    /// The permission as the system reports it, read off the main actor.
    private final class MicrophoneAccess: Sendable {
        private let granted = OSAllocatedUnfairLock(initialState: false)
        var isGranted: Bool {
            get { granted.withLock { $0 } }
            set { granted.withLock { $0 = newValue } }
        }
    }

    /// The view models the controller asked to start, in order.
    @MainActor
    private final class PrepareLog {
        var calls: [RecorderViewModel] = []
        var permissionGranted: Bool

        init(permissionGranted: Bool) {
            self.permissionGranted = permissionGranted
        }
    }

    @MainActor
    private struct Harness {
        let container: ModelContainer
        let context: ModelContext
        let meeting: Meeting
        let log: PrepareLog
        let access: MicrophoneAccess
        let controller: RecordingSessionController

        var prepared: [RecorderViewModel] { log.calls }

        init(
            permissionGranted: Bool = true,
            finalizer: StubRecordingFileFinalizer = .init(result: FinalizedRecordingFile(duration: 4, fileSize: 2_048))
        ) throws {
            let container = TestModelContainer.make()
            let context = container.mainContext
            let meeting = Meeting(title: "Session")
            context.insert(meeting)
            try context.save()
            let log = PrepareLog(permissionGranted: permissionGranted)
            let microphonePermission: @Sendable () async -> Bool = { [weak log] in
                await log?.permissionGranted ?? false
            }
            let access = MicrophoneAccess()
            self.access = access
            self.container = container
            self.context = context
            self.meeting = meeting
            self.log = log
            controller = RecordingSessionController(
                modelContext: context,
                settings: AppSettings(),
                makeViewModel: { meeting, context in
                    RecorderViewModel(
                        meeting: meeting,
                        modelContext: context,
                        defaultMode: .onDevice,
                        options: RecorderOptions(alwaysUseBuiltInMic: true),
                        recorder: AudioRecorderService(
                            engine: FakeAudioCaptureEngine(),
                            sink: FakeAudioSinkWriting(),
                            stallInterval: 3_600,
                            microphonePermission: microphonePermission,
                            hasMicrophoneAccess: { access.isGranted }
                        ),
                        fileFinalizer: finalizer,
                        lifecycleSaver: ScriptedRecordingLifecycleSaver()
                    )
                },
                prepare: { viewModel in log.calls.append(viewModel) }
            )
        }

        /// Begins a session into `meeting` and starts capture.
        func beginRecording() async throws -> RecorderViewModel {
            controller.begin(meeting: meeting)
            let viewModel = try #require(controller.viewModel)
            await viewModel.startRecording()
            return viewModel
        }

        func recordings() throws -> [Recording] {
            try context.fetch(FetchDescriptor<Recording>())
        }

        func cleanUp() {
            controller.discard()
        }
    }

    // MARK: - Begin

    @Test func beginStartsAnExpandedSessionAndRunsTheStart() async throws {
        let harness = try Harness()
        defer { harness.cleanUp() }

        let started = harness.controller.begin(meeting: harness.meeting)

        #expect(started)
        #expect(harness.controller.isActive)
        #expect(harness.controller.isExpanded)
        #expect(harness.controller.isRecording(into: harness.meeting))
        var attempts = 0
        while harness.prepared.isEmpty, attempts < 10_000 {
            await Task.yield()
            attempts += 1
        }
        #expect(harness.prepared.count == 1)
        #expect(harness.prepared.first === harness.controller.viewModel)
    }

    @Test func beginWhileASessionIsActiveReopensItInsteadOfStartingAnother() async throws {
        let harness = try Harness()
        defer { harness.cleanUp() }
        let viewModel = try await harness.beginRecording()
        harness.controller.minimize()
        let other = Meeting(title: "Other")
        harness.context.insert(other)

        let started = harness.controller.begin(meeting: other)

        #expect(!started)
        #expect(harness.controller.isExpanded)
        #expect(harness.controller.viewModel === viewModel)
        #expect(harness.controller.isRecording(into: harness.meeting))
        #expect(!harness.controller.isRecording(into: other))
    }

    // MARK: - Minimize / expand

    @Test func cannotMinimizeBeforeCaptureIsRunning() throws {
        let harness = try Harness()
        defer { harness.cleanUp() }
        harness.controller.begin(meeting: harness.meeting)

        #expect(!harness.controller.canMinimize)
        harness.controller.minimize()
        harness.controller.setPresented(false)

        #expect(harness.controller.isExpanded)
    }

    @Test func minimizeAndExpandKeepTheCaptureRunning() async throws {
        let harness = try Harness()
        defer { harness.cleanUp() }
        let viewModel = try await harness.beginRecording()
        #expect(harness.controller.canMinimize)

        harness.controller.minimize()
        #expect(!harness.controller.isExpanded)
        #expect(harness.controller.isActive)
        #expect(viewModel.state == .recording)

        harness.controller.expand()
        #expect(harness.controller.isExpanded)
        #expect(viewModel.state == .recording)
    }

    @Test func swipingTheRecorderAwayMinimizesInsteadOfDiscarding() async throws {
        let harness = try Harness()
        defer { harness.cleanUp() }
        let viewModel = try await harness.beginRecording()

        harness.controller.setPresented(false)

        #expect(!harness.controller.isExpanded)
        #expect(viewModel.state == .recording)
        #expect(try harness.recordings().count == 1)

        harness.controller.setPresented(true)
        #expect(harness.controller.isExpanded)
    }

    @Test func expandWithoutASessionIsANoOp() throws {
        let harness = try Harness()

        harness.controller.expand()
        harness.controller.surfaceIfNeeded()

        #expect(!harness.controller.isExpanded)
        #expect(!harness.controller.canMinimize)
    }

    @Test func isPausedFollowsTheLiveSession() async throws {
        let harness = try Harness()
        defer { harness.cleanUp() }
        #expect(!harness.controller.isPaused)
        let viewModel = try await harness.beginRecording()
        #expect(!harness.controller.isPaused)

        viewModel.togglePause()
        #expect(harness.controller.isPaused)

        viewModel.togglePause()
        #expect(!harness.controller.isPaused)
    }

    // MARK: - Attention

    @Test func anErrorBringsAMinimizedRecorderBack() async throws {
        let harness = try Harness()
        defer { harness.cleanUp() }
        let viewModel = try await harness.beginRecording()
        harness.controller.minimize()

        harness.controller.surfaceIfNeeded()
        #expect(!harness.controller.isExpanded)

        viewModel.error = .audioError("capture failed")
        harness.controller.surfaceIfNeeded()
        #expect(harness.controller.isExpanded)
    }

    @Test func aPermissionDenialKeepsTheRecorderPresented() async throws {
        let harness = try Harness(permissionGranted: false)
        harness.controller.begin(meeting: harness.meeting)
        let viewModel = try #require(harness.controller.viewModel)

        await viewModel.startRecording()
        harness.controller.surfaceIfNeeded()

        #expect(viewModel.permissionDenied)
        #expect(harness.controller.isExpanded)
        #expect(!harness.controller.canMinimize)

        harness.controller.discard()
        #expect(!harness.controller.isActive)
        #expect(try harness.recordings().isEmpty)
    }

    @Test func retryUsesTheExistingMeetingAfterMicrophonePermissionIsGranted() async throws {
        let harness = try Harness(permissionGranted: false)
        defer { harness.cleanUp() }
        let viewModel = try await harness.beginRecording()
        #expect(viewModel.permissionDenied)
        #expect(try harness.recordings().isEmpty)

        harness.log.permissionGranted = true
        await viewModel.startRecording()

        #expect(!viewModel.permissionDenied)
        #expect(harness.controller.isRecording(into: harness.meeting))
        #expect(try harness.recordings().count == 1)
    }

    @Test func comingBackWithTheMicrophoneAllowedStartsAgainOnItsOwn() async throws {
        let harness = try Harness(permissionGranted: false)
        defer { harness.cleanUp() }
        _ = try await harness.beginRecording()
        await waitForPrepare(harness, count: 1)

        // Still denied: the system prompt itself makes the scene active again.
        harness.controller.resumeAfterMicrophoneAccess()
        await Task.yield()
        #expect(harness.prepared.count == 1)

        harness.access.isGranted = true
        harness.controller.resumeAfterMicrophoneAccess()
        await waitForPrepare(harness, count: 2)
        #expect(harness.prepared.count == 2)
    }

    @Test func allowingTheMicrophoneDoesNotRestartARunningCapture() async throws {
        let harness = try Harness()
        defer { harness.cleanUp() }
        _ = try await harness.beginRecording()
        await waitForPrepare(harness, count: 1)
        harness.access.isGranted = true

        harness.controller.resumeAfterMicrophoneAccess()
        await Task.yield()

        #expect(harness.prepared.count == 1)
    }

    private func waitForPrepare(_ harness: Harness, count: Int) async {
        var attempts = 0
        while harness.prepared.count < count, attempts < 10_000 {
            await Task.yield()
            attempts += 1
        }
    }

    // MARK: - End

    @Test func stoppingFromTheMiniBarEndsTheSessionOnceSaved() async throws {
        let harness = try Harness()
        let viewModel = try await harness.beginRecording()
        harness.controller.minimize()

        harness.controller.finishIfSaved()
        #expect(harness.controller.isActive)

        viewModel.stopAndSave()
        harness.controller.finishIfSaved()

        #expect(!harness.controller.isActive)
        #expect(!harness.controller.isExpanded)
        #expect(harness.controller.meeting == nil)
        #expect(try harness.recordings().first?.captureState == .ready)
        let destination = try #require(harness.controller.consumeLastCapture())
        #expect(destination.meeting.id == harness.meeting.id)
        #expect(!destination.needsRecovery)
        #expect(harness.controller.consumeLastCapture() == nil)
    }

    @Test func acknowledgingCaptureFailureOpensTheMeetingForRecovery() async throws {
        let harness = try Harness(finalizer: .init(failure: RecordingFileFinalizationError.unreadable))
        let viewModel = try await harness.beginRecording()

        #expect(!viewModel.stopAndSave())
        harness.controller.finishIfSaved()
        #expect(harness.controller.lastCapture == nil)
        #expect(harness.controller.isActive)

        viewModel.dismissError()
        harness.controller.finishIfSaved()
        let destination = try #require(harness.controller.consumeLastCapture())
        #expect(destination.meeting.id == harness.meeting.id)
        #expect(destination.needsRecovery)
        #expect(try harness.recordings().first?.captureState == .recoveryNeeded)
    }

    @Test func discardDeletesTheInProgressRecordingAndEndsTheSession() async throws {
        let harness = try Harness()
        _ = try await harness.beginRecording()
        #expect(try harness.recordings().count == 1)

        harness.controller.discard()

        #expect(!harness.controller.isActive)
        #expect(!harness.controller.isExpanded)
        #expect(try harness.recordings().isEmpty)
    }

    @Test func theProductionFactoryBuildsTheSessionFromSettings() throws {
        let container = TestModelContainer.make()
        let context = container.mainContext
        let meeting = Meeting(title: "Defaults")
        context.insert(meeting)
        try context.save()
        let controller = RecordingSessionController(
            modelContext: context,
            settings: AppSettings(),
            prepare: { _ in }
        )

        controller.begin(meeting: meeting)

        let viewModel = try #require(controller.viewModel)
        #expect(viewModel.state == .idle)
        #expect(viewModel.meetingTitle == "Defaults")
        controller.discard()
        #expect(!controller.isActive)
    }
}
