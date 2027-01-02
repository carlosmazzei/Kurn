//
//  RecorderViewModelStateMachineTests.swift
//  KurnTests
//
//  `RecorderViewModel` driven through a real `AudioRecorderService` whose
//  capture engine, sink and microphone permission are scripted fakes
//  (`FakeAudioCaptureEngine`, `FakeAudioSinkWriting`), with the two
//  persistence seams (`RecordingFileFinalizing`, `RecordingLifecycleSaving`)
//  doubled as well. Covers the paths only a device used to exercise: start
//  (permission denied, engine failure, already active), pause/resume for every
//  `PauseReason`, stop with a ready / partial / too-short / unreadable file,
//  stop when nothing is active, cancel, and error dismissal that completes the
//  sheet. The view no longer owns the session (`RecordingSessionController`
//  does), so there is no abandoned-view teardown left to cover.
//

import AVFoundation
import Foundation
import KurnCore
import SwiftData
import Testing
@testable import Kurn

@MainActor
@Suite("RecorderViewModel state machine")
struct RecorderViewModelStateMachineTests {

    @MainActor
    private struct Harness {
        let container: ModelContainer
        let context: ModelContext
        let meeting: Meeting
        let engine: FakeAudioCaptureEngine
        let sink: FakeAudioSinkWriting
        let recorder: AudioRecorderService
        let saver: ScriptedRecordingLifecycleSaver
        let viewModel: RecorderViewModel
        private let savedCount: Counter

        init(
            permissionGranted: Bool = true,
            finalizer: any RecordingFileFinalizing = StubRecordingFileFinalizer(
                result: FinalizedRecordingFile(duration: 4, fileSize: 2_048)
            ),
            failSaveOnCall: Int? = nil
        ) throws {
            container = TestModelContainer.make()
            context = container.mainContext
            meeting = Meeting(title: "Recorder")
            context.insert(meeting)
            try context.save()
            engine = FakeAudioCaptureEngine()
            sink = FakeAudioSinkWriting()
            recorder = AudioRecorderService(
                engine: engine,
                sink: sink,
                stallInterval: 3_600,
                microphonePermission: { permissionGranted }
            )
            saver = ScriptedRecordingLifecycleSaver(failOnCall: failSaveOnCall)
            let counter = Counter()
            savedCount = counter
            viewModel = RecorderViewModel(
                meeting: meeting,
                modelContext: context,
                defaultMode: .onDevice,
                options: RecorderOptions(alwaysUseBuiltInMic: true),
                recorder: recorder,
                fileFinalizer: finalizer,
                lifecycleSaver: saver,
                onRecordingSaved: { counter.increment() }
            )
        }

        var recordingsSaved: Int { savedCount.value }

        func recordings() throws -> [Recording] {
            try context.fetch(FetchDescriptor<Recording>())
        }

        func cleanUp() {
            viewModel.cancel()
        }
    }

    @MainActor
    private final class Counter {
        private(set) var value = 0
        func increment() { value += 1 }
    }

    // MARK: - Start

    @Test func startRecordsAndPersistsTheRecordingAsCapturing() async throws {
        let harness = try Harness()
        defer { harness.cleanUp() }

        await harness.viewModel.startRecording()

        #expect(harness.viewModel.state == .recording)
        #expect(!harness.viewModel.isStarting)
        #expect(harness.viewModel.error == nil)
        #expect(!harness.viewModel.permissionDenied)
        let recording = try #require(try harness.recordings().first)
        #expect(recording.captureState == .recording)
        #expect(recording.meeting?.id == harness.meeting.id)
        #expect(recording.transcriptionMode == .onDevice)
        #expect(harness.engine.isRunning)
    }

    @Test func deniedMicrophonePermissionNeverTouchesTheEngineOrTheStore() async throws {
        let harness = try Harness(permissionGranted: false)

        await harness.viewModel.startRecording()

        #expect(harness.viewModel.permissionDenied)
        #expect(harness.viewModel.state == .idle)
        #expect(harness.engine.calls.isEmpty)
        #expect(try harness.recordings().isEmpty)
    }

    @Test func engineStartFailureRemovesTheEmptyRecordingAndSurfacesTheError() async throws {
        let harness = try Harness()
        harness.engine.failSessionConfiguration()

        await harness.viewModel.startRecording()

        #expect(harness.viewModel.state == .idle)
        #expect(harness.viewModel.error != nil)
        #expect(!harness.viewModel.didSaveRecording)
        #expect(try harness.recordings().isEmpty)
        #expect(!harness.engine.isRunning)
    }

    @Test func provisionalSaveFailureStopsBeforeTheEngineStarts() async throws {
        let harness = try Harness(failSaveOnCall: 1)

        await harness.viewModel.startRecording()

        guard case .persistenceFailed = harness.viewModel.error else {
            Issue.record("expected a persistence error")
            return
        }
        #expect(harness.viewModel.state == .idle)
        #expect(harness.engine.count(.start) == 0)
        #expect(try harness.recordings().isEmpty)
    }

    @Test func secondStartWhileActiveIsRejectedWithoutDisturbingTheFirst() async throws {
        let harness = try Harness()
        defer { harness.cleanUp() }
        await harness.viewModel.startRecording()

        await harness.viewModel.startRecording()

        guard case .audioError = harness.viewModel.error else {
            Issue.record("expected the already-active error")
            return
        }
        #expect(harness.viewModel.state == .recording)
        #expect(try harness.recordings().count == 1)
        #expect(harness.engine.count(.start) == 1)
    }

    // MARK: - Pause / resume

    @Test func togglePauseAlternatesBetweenRecordingAndPaused() async throws {
        let harness = try Harness()
        defer { harness.cleanUp() }
        await harness.viewModel.startRecording()

        harness.viewModel.togglePause()
        #expect(harness.viewModel.state == .paused)
        #expect(harness.sink.isPaused)

        harness.viewModel.togglePause()
        #expect(harness.viewModel.state == .recording)
        #expect(!harness.sink.isPaused)
    }

    @Test func togglePauseWhileIdleIsANoOp() throws {
        let harness = try Harness()

        harness.viewModel.togglePause()

        #expect(harness.viewModel.state == .idle)
        #expect(harness.engine.calls.isEmpty)
    }

    @Test(arguments: [
        AudioRecorderPauseReason.userToggle,
        .watchCommand,
        .audioInterruption,
        .engineRecoveryFailed,
        .engineRestartFailed,
        .routeChanged,
        .sinkFailure,
        .captureStalled
    ])
    func everyPauseReasonPausesAndResumeContinuesTheSameRecording(reason: AudioRecorderPauseReason) async throws {
        let harness = try Harness()
        defer { harness.cleanUp() }
        await harness.viewModel.startRecording()

        harness.recorder.pause(reason: reason)
        #expect(harness.viewModel.state == .paused)
        #expect(try harness.recordings().count == 1)

        harness.viewModel.togglePause()
        #expect(harness.viewModel.state == .recording)
        #expect(harness.engine.isRunning)
    }

    @Test func highlightsAreCountedOnlyWhileRecording() async throws {
        let harness = try Harness()
        defer { harness.cleanUp() }
        harness.viewModel.markHighlight()
        #expect(harness.viewModel.highlightCount == 0)

        await harness.viewModel.startRecording()
        harness.viewModel.markHighlight()
        harness.viewModel.togglePause()
        harness.viewModel.markHighlight()

        #expect(harness.viewModel.highlightCount == 1)
    }

    // MARK: - What the screen says

    @Test func aCallInterruptingTheCaptureSaysWhyAndClearsOnResume() async throws {
        let harness = try Harness()
        defer { harness.cleanUp() }
        #expect(harness.viewModel.captureStatus == .idle)
        #expect(harness.viewModel.statusDetail == nil)
        await harness.viewModel.startRecording()
        #expect(harness.viewModel.captureStatus == .recording)

        harness.recorder.handleCaptureEvent(.interruptionBegan)

        #expect(harness.viewModel.captureStatus == .interrupted)
        #expect(harness.viewModel.statusDetail == NSLocalizedString("recorder.interrupted", comment: ""))

        harness.viewModel.togglePause()
        #expect(harness.viewModel.captureStatus == .recording)
        #expect(harness.viewModel.statusDetail != NSLocalizedString("recorder.interrupted", comment: ""))
    }

    @Test func aResumeTheEngineRefusesSaysSoInsteadOfStayingSilent() async throws {
        let harness = try Harness()
        defer { harness.cleanUp() }
        await harness.viewModel.startRecording()
        harness.viewModel.togglePause()
        #expect(harness.viewModel.captureStatus == .paused)
        harness.engine.stopBehindTheRecordersBack()
        harness.engine.failNextStarts(1)

        harness.viewModel.togglePause()

        #expect(harness.viewModel.state == .paused)
        #expect(harness.viewModel.statusDetail == NSLocalizedString("recorder.engine_stalled", comment: ""))
    }

    @Test func stoppingFromTheScreenShowsSavingBeforeTheRecordingIsKept() async throws {
        let harness = try Harness()
        await harness.viewModel.startRecording()

        let finish = Task { await harness.viewModel.finishFromScreen() }
        var attempts = 0
        while !harness.viewModel.isSaving, attempts < 10_000 {
            await Task.yield()
            attempts += 1
        }
        #expect(harness.viewModel.captureStatus == .saving)
        #expect(!harness.viewModel.acceptsControls)
        #expect(!harness.viewModel.didSaveRecording)
        // A second tap meanwhile does nothing.
        await harness.viewModel.finishFromScreen()
        #expect(!harness.viewModel.didSaveRecording)

        await finish.value
        #expect(harness.viewModel.didSaveRecording)
        #expect(!harness.viewModel.isSaving)
        #expect(harness.recordingsSaved == 1)
        #expect(try harness.recordings().first?.captureState == .ready)
    }

    @Test func aStopFromTheWatchWhileTheScreenIsSavingKeepsOneRecording() async throws {
        let harness = try Harness()
        await harness.viewModel.startRecording()
        let finish = Task { await harness.viewModel.finishFromScreen() }
        var attempts = 0
        while !harness.viewModel.isSaving, attempts < 10_000 {
            await Task.yield()
            attempts += 1
        }

        #expect(harness.viewModel.stopAndSave())
        await finish.value

        #expect(harness.recordingsSaved == 1)
        #expect(try harness.recordings().count == 1)
    }

    // MARK: - Stop

    @Test func stopAndSaveFinalizesAReadyRecordingAndReportsIt() async throws {
        let harness = try Harness()
        await harness.viewModel.startRecording()
        harness.viewModel.markHighlight()

        let finalized = harness.viewModel.stopAndSave()

        #expect(finalized)
        #expect(harness.viewModel.state == .idle)
        #expect(harness.viewModel.didSaveRecording)
        #expect(harness.viewModel.error == nil)
        #expect(harness.recordingsSaved == 1)
        let recording = try #require(try harness.recordings().first)
        #expect(recording.captureState == .ready)
        #expect(recording.captureRecoveryReason == nil)
        #expect(recording.duration == 4)
        #expect(recording.fileSize == 2_048)
        #expect(recording.highlights.count == 1)
        #expect(!harness.engine.isRunning)
    }

    @Test func stopAndSaveWithNothingActiveIsALegitimateNoOp() throws {
        let harness = try Harness()

        #expect(harness.viewModel.stopAndSave())
        #expect(!harness.viewModel.didSaveRecording)
        #expect(harness.viewModel.error == nil)
        #expect(try harness.recordings().isEmpty)
    }

    @Test func sinkFailureDuringCaptureKeepsThePartialRecordingForRecovery() async throws {
        let harness = try Harness()
        harness.sink.failOnClose()
        await harness.viewModel.startRecording()

        let finalized = harness.viewModel.stopAndSave()

        #expect(!finalized)
        #expect(!harness.viewModel.didSaveRecording)
        guard case .audioError = harness.viewModel.error else {
            Issue.record("expected the partial-saved notice")
            return
        }
        let recording = try #require(try harness.recordings().first)
        #expect(recording.captureState == .recoveryNeeded)
        #expect(recording.captureRecoveryReason == .finalDrainFailed)
        #expect(recording.duration == 4)
        #expect(harness.recordingsSaved == 1)

        harness.viewModel.dismissError()
        #expect(harness.viewModel.error == nil)
        #expect(harness.viewModel.didSaveRecording)
    }

    @Test func unreadableFileIsKeptAsRecoveryNeededNotDeleted() async throws {
        let harness = try Harness(
            finalizer: StubRecordingFileFinalizer(failure: RecordingFileFinalizationError.unreadable)
        )
        await harness.viewModel.startRecording()

        let finalized = harness.viewModel.stopAndSave()

        #expect(!finalized)
        let recording = try #require(try harness.recordings().first)
        #expect(recording.captureState == .recoveryNeeded)
        #expect(recording.captureRecoveryReason == .unreadableFile)
        #expect(harness.recordingsSaved == 0)
    }

    @Test func unreadableFileNoticeDoesNotBlameStorageSpace() async throws {
        let harness = try Harness(
            finalizer: StubRecordingFileFinalizer(failure: RecordingFileFinalizationError.unreadable)
        )
        await harness.viewModel.startRecording()

        _ = harness.viewModel.stopAndSave()

        let expected = NSLocalizedString("recorder.partial_saved.recoverable", comment: "")
        guard case .audioError(let message) = harness.viewModel.error else {
            Issue.record("expected the partial-saved notice")
            return
        }
        #expect(message == expected)
        #expect(message != NSLocalizedString("recorder.partial_saved", comment: ""))
    }

    @Test func partialSavedMessageMentionsSpaceOnlyForDiskShapedFailures() {
        let spaceKey = "recorder.partial_saved"
        let recoverKey = "recorder.partial_saved.recoverable"
        #expect(CaptureRecoveryReason.writeFailed.partialSavedMessageKey == spaceKey)
        #expect(CaptureRecoveryReason.finalDrainFailed.partialSavedMessageKey == spaceKey)
        #expect(CaptureRecoveryReason.unreadableFile.partialSavedMessageKey == recoverKey)
        #expect(CaptureRecoveryReason.protectionFailed.partialSavedMessageKey == recoverKey)
        #expect(CaptureRecoveryReason.interruptedDuringCapture.partialSavedMessageKey == recoverKey)
    }

    @Test func tooShortRecordingIsDiscardedButStillCompletesTheSheet() async throws {
        let harness = try Harness(
            finalizer: StubRecordingFileFinalizer(result: FinalizedRecordingFile(duration: 0.2, fileSize: 64))
        )
        await harness.viewModel.startRecording()
        let fileName = try #require(try harness.recordings().first?.fileName)
        let audioURL = AudioFileStore.recordingsDirectoryURL.appendingPathComponent(fileName)
        try FileManager.default.createDirectory(
            at: AudioFileStore.recordingsDirectoryURL, withIntermediateDirectories: true
        )
        try Data([1, 2, 3]).write(to: audioURL)
        defer { try? FileManager.default.removeItem(at: audioURL) }

        let finalized = harness.viewModel.stopAndSave()

        #expect(finalized)
        #expect(harness.viewModel.didSaveRecording)
        #expect(harness.viewModel.error == nil)
        #expect(try harness.recordings().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: audioURL.path))
        #expect(harness.recordingsSaved == 0)
    }

    @Test func tooShortDiscardKeepsTheAudioWhenTheDeleteCannotBeSaved() async throws {
        let harness = try Harness(
            finalizer: StubRecordingFileFinalizer(result: FinalizedRecordingFile(duration: 0.2, fileSize: 64)),
            failSaveOnCall: 4
        )
        await harness.viewModel.startRecording()
        let fileName = try #require(try harness.recordings().first?.fileName)
        let audioURL = AudioFileStore.recordingsDirectoryURL.appendingPathComponent(fileName)
        try FileManager.default.createDirectory(
            at: AudioFileStore.recordingsDirectoryURL, withIntermediateDirectories: true
        )
        try Data([1, 2, 3]).write(to: audioURL)
        defer { try? FileManager.default.removeItem(at: audioURL) }

        let finalized = harness.viewModel.stopAndSave()

        #expect(!finalized)
        #expect(!harness.viewModel.didSaveRecording)
        guard case .persistenceFailed = harness.viewModel.error else {
            Issue.record("expected a persistence error")
            return
        }
        #expect(try Data(contentsOf: audioURL) == Data([1, 2, 3]))
    }

    @Test func finalSaveFailureSurfacesAPersistenceErrorAndDoesNotComplete() async throws {
        let harness = try Harness(failSaveOnCall: 4)
        await harness.viewModel.startRecording()

        let finalized = harness.viewModel.stopAndSave()

        #expect(!finalized)
        #expect(!harness.viewModel.didSaveRecording)
        guard case .persistenceFailed = harness.viewModel.error else {
            Issue.record("expected a persistence error")
            return
        }
        #expect(harness.recordingsSaved == 0)
        #expect(harness.viewModel.state == .idle)

        harness.viewModel.dismissError()
        #expect(!harness.viewModel.didSaveRecording)
    }

    @Test func stopWhilePausedStillFinalizes() async throws {
        let harness = try Harness()
        await harness.viewModel.startRecording()
        harness.viewModel.togglePause()

        #expect(harness.viewModel.stopAndSave())
        #expect(harness.viewModel.didSaveRecording)
        #expect(try harness.recordings().first?.captureState == .ready)
    }

    // MARK: - Cancel / teardown

    @Test func cancelDeletesTheRecordingAndStopsTheEngine() async throws {
        let harness = try Harness()
        await harness.viewModel.startRecording()

        harness.viewModel.cancel()

        #expect(harness.viewModel.state == .idle)
        #expect(!harness.viewModel.didSaveRecording)
        #expect(harness.viewModel.error == nil)
        #expect(try harness.recordings().isEmpty)
        #expect(!harness.engine.isRunning)
        #expect(harness.recordingsSaved == 0)
    }

    @Test func cancelWithNothingActiveIsANoOp() throws {
        let harness = try Harness()

        harness.viewModel.cancel()

        #expect(harness.viewModel.state == .idle)
        #expect(harness.viewModel.error == nil)
        #expect(harness.engine.calls.isEmpty)
    }

    @Test func failedDiscardKeepsTheCapturedAudioAndOpensRecoveryAfterTheError() async throws {
        let harness = try Harness(failSaveOnCall: 4)
        await harness.viewModel.startRecording()
        let fileName = try #require(try harness.recordings().first?.fileName)
        let url = AudioFileStore.recordingsDirectoryURL.appendingPathComponent(fileName)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data([1, 2, 3]).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        harness.viewModel.meetingTitle = "Recovery session"

        #expect(!harness.viewModel.cancel())
        #expect(harness.viewModel.state == .idle)
        #expect(harness.viewModel.error?.logCode == AppError.persistenceFailed("").logCode)
        #expect(try Data(contentsOf: url) == Data([1, 2, 3]))
        #expect(try harness.recordings().first?.captureState == .recoveryNeeded)
        #expect(harness.meeting.title == "Recovery session")
        #expect(!harness.viewModel.didSaveRecording)

        harness.viewModel.dismissError()
        #expect(harness.viewModel.didSaveRecording)
        #expect(harness.viewModel.recordingNeedsRecovery)
    }

    @Test func meetingTitleEditsWriteThroughToTheMeeting() throws {
        let harness = try Harness()

        harness.viewModel.meetingTitle = "Renamed"

        #expect(harness.meeting.title == "Renamed")
        #expect(harness.viewModel.meetingTitle == "Renamed")
    }

    /// The title field reads empty while the meeting carries the generated
    /// default (so the field shows the "Meeting at <time>" prompt), and
    /// clearing it again restores the placeholder instead of a blank title.
    @Test func meetingTitleHidesAndRestoresTheGeneratedDefault() throws {
        let harness = try Harness()
        harness.meeting.title = Meeting.generatedTitle(for: harness.meeting.createdAt)

        #expect(harness.viewModel.meetingTitle.isEmpty)

        harness.viewModel.meetingTitle = "Sprint review"
        #expect(harness.viewModel.meetingTitle == "Sprint review")

        harness.viewModel.meetingTitle = "   "
        #expect(harness.meeting.isDefaultTitle)
        #expect(harness.viewModel.meetingTitle.isEmpty)
    }

    /// Before the user names the meeting, the mini bar falls back to the
    /// "Meeting at <time>" provisional title stamped with `createdAt`.
    @Test func titleOrProvisionalFallsBackToTheStartTime() throws {
        let harness = try Harness()
        harness.meeting.title = Meeting.generatedTitle(for: harness.meeting.createdAt)

        let provisional = harness.viewModel.provisionalTitle
        #expect(!provisional.isEmpty)
        #expect(harness.viewModel.titleOrProvisional == provisional)
        #expect(harness.viewModel.recordingStartDate == harness.meeting.createdAt)

        harness.viewModel.meetingTitle = "Sprint review"
        #expect(harness.viewModel.titleOrProvisional == "Sprint review")
    }
}
