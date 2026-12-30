//
//  RecorderMicChoiceTests.swift
//  KurnTests
//
//  H8 PR 18: `RecorderViewModel.prepareToRecord()` used to store a pending
//  mic-choice `CheckedContinuation` in a plain property with no protection
//  against a second concurrent request overwriting it — silently leaking
//  the first continuation, which nothing would ever resume, hanging that
//  earlier `prepareToRecord()` call forever. `storeMicChoiceContinuation(_:)`
//  now resolves any already-pending continuation (to `nil`, "use the system
//  default") before storing a new one.
//
//  The simulator has a single built-in mic, so the overlapping requests are
//  driven through `storeMicChoiceContinuation(_:)` and the chooser itself
//  through an injected input list.
//

import AVFoundation
import Foundation
import SwiftData
import Testing
@testable import Kurn

// Exercises DEBUG-only test hooks; the Release-configuration lane
// compiles KurnTests without DEBUG, so this suite is absent there.
#if DEBUG

@MainActor
struct RecorderMicChoiceTests {

    @Test func secondPendingMicChoiceResolvesTheFirstToTheDefaultInsteadOfLeakingIt() async throws {
        let container = TestModelContainer.make()
        let context = container.mainContext
        let meeting = Meeting(title: "Mic choice")
        context.insert(meeting)
        try context.save()
        let viewModel = RecorderViewModel(meeting: meeting, modelContext: context, defaultMode: .onDevice)

        let firstResultTask = Task { @MainActor () -> String? in
            await withCheckedContinuation { (continuation: CheckedContinuation<String?, Never>) in
                viewModel.storeMicChoiceContinuation(continuation)
            }
        }

        // Poll (bounded, no fixed sleep) until the first continuation is
        // actually stored before simulating a second concurrent request.
        var attempts = 0
        while !viewModel.hasPendingMicChoiceForTesting, attempts < 10_000 {
            await Task.yield()
            attempts += 1
        }
        #expect(viewModel.hasPendingMicChoiceForTesting)

        // A second mic-choice request arrives while the first is still
        // pending — storing it must resolve the first to `nil` rather than
        // silently overwriting and leaking it.
        let secondResult = await withCheckedContinuation { (continuation: CheckedContinuation<String?, Never>) in
            viewModel.storeMicChoiceContinuation(continuation)
            viewModel.chooseMic(uid: "second-choice")
        }

        let firstResult = await firstResultTask.value
        #expect(firstResult == nil) // auto-resolved to the default, never left hanging
        #expect(secondResult == "second-choice") // the second request still resolves normally
    }

    @Test func normalChooseMicResolvesTheOnlyPendingContinuation() async {
        let container = TestModelContainer.make()
        let context = container.mainContext
        let meeting = Meeting(title: "Mic choice")
        context.insert(meeting)
        try? context.save()
        let viewModel = RecorderViewModel(meeting: meeting, modelContext: context, defaultMode: .onDevice)

        let result = await withCheckedContinuation { (continuation: CheckedContinuation<String?, Never>) in
            viewModel.storeMicChoiceContinuation(continuation)
            viewModel.chooseMic(uid: "built-in")
        }

        #expect(result == "built-in")
        #expect(!viewModel.hasPendingMicChoiceForTesting)
    }

    /// Cancelling the chooser resolves a pending continuation but must not
    /// rewrite the stored preference or touch a live route — dismissing is
    /// not a choice.
    @Test func dismissMicChoicesResolvesTheContinuationWithoutChangingThePreference() async {
        let container = TestModelContainer.make()
        let context = container.mainContext
        let meeting = Meeting(title: "Mic choice")
        context.insert(meeting)
        try? context.save()
        let viewModel = RecorderViewModel(meeting: meeting, modelContext: context, defaultMode: .onDevice)
        viewModel.chooseMic(uid: "kept-choice")
        #expect(viewModel.recorder.preferredInputUID == "kept-choice")

        let result = await withCheckedContinuation { (continuation: CheckedContinuation<String?, Never>) in
            viewModel.storeMicChoiceContinuation(continuation)
            viewModel.dismissMicChoices()
        }

        #expect(result == nil)
        #expect(viewModel.recorder.preferredInputUID == "kept-choice")
        #expect(!viewModel.hasPendingMicChoiceForTesting)
    }

    /// `alwaysUseBuiltInMic` keeps the mic button inert: the picker never
    /// opens (and so never switches the session category or enumerates
    /// Bluetooth inputs) and the view can disable it via `micPickerDisabled`.
    @Test func alwaysUseBuiltInMicSkipsTheChooser() async {
        let container = TestModelContainer.make()
        let context = container.mainContext
        let meeting = Meeting(title: "Mic choice")
        context.insert(meeting)
        try? context.save()
        let viewModel = RecorderViewModel(
            meeting: meeting,
            modelContext: context,
            defaultMode: .onDevice,
            options: RecorderOptions(alwaysUseBuiltInMic: true)
        )

        #expect(viewModel.micPickerDisabled)
        await viewModel.presentMicChoices()
        #expect(viewModel.micChoices.isEmpty)
    }

    /// The mic button during a live capture asks for the inputs as a capture
    /// in progress, and shows them only when there is something to choose.
    @Test(arguments: [1, 2])
    func theMicButtonListsTheInputsOfALiveCapture(inputCount: Int) async throws {
        let container = TestModelContainer.make()
        let context = container.mainContext
        let meeting = Meeting(title: "Mic choice")
        context.insert(meeting)
        try context.save()
        let service = AudioRecorderService(engine: FakeAudioCaptureEngine(),
                                           sink: FakeAudioSinkWriting(), stallInterval: 3_600,
                                           microphonePermission: { true })
        try await service.start(fileName: "mic-list-\(UUID().uuidString).m4a")
        let inputs = (0..<inputCount).map { MicInputOption(id: "\($0)", name: "Mic \($0)", isBuiltIn: $0 == 0) }
        let viewModel = RecorderViewModel(
            meeting: meeting,
            modelContext: context,
            defaultMode: .onDevice,
            recorder: service,
            listMicInputs: { isCapturing in isCapturing ? inputs : [] }
        )

        await viewModel.presentMicChoices()

        #expect(viewModel.micChoices == (inputCount > 1 ? inputs : []))
        viewModel.dismissMicChoices()
        #expect(viewModel.micChoices.isEmpty)
        #expect(service.state == .recording)
        _ = service.stop()
    }

    /// Starting a recording with several inputs waits for the pick, which is
    /// stored before capture begins (the denied permission ends it there).
    @Test func startingWaitsForThePickBeforeCapture() async throws {
        let container = TestModelContainer.make()
        let viewModel = try makeUnpermittedViewModel(in: container.mainContext) { _ in Self.twoInputs }

        let start = Task { await viewModel.prepareToRecord() }
        var attempts = 0
        while !viewModel.hasPendingMicChoiceForTesting, attempts < 10_000 {
            try await Task.sleep(for: .milliseconds(1))
            attempts += 1
        }
        #expect(viewModel.micChoices == Self.twoInputs)
        #expect(!viewModel.permissionDenied)
        viewModel.chooseMic(uid: "1")
        await start.value

        #expect(viewModel.recorder.preferredInputUID == "1")
        #expect(viewModel.permissionDenied)
        #expect(!viewModel.isStarting)
    }

    /// A session discarded while the inputs are being read neither asks for a
    /// microphone nor goes on to start a capture.
    @Test func discardingWhileTheInputsAreReadStartsNothing() async throws {
        let container = TestModelContainer.make()
        let session = SessionReference()
        let viewModel = try makeUnpermittedViewModel(in: container.mainContext) { _ in
            await session.discard()
            return Self.twoInputs
        }
        session.viewModel = viewModel

        await viewModel.prepareToRecord()

        #expect(viewModel.micChoices.isEmpty)
        #expect(!viewModel.permissionDenied)
        #expect(viewModel.state == .idle)
    }

    private nonisolated static let twoInputs = [
        MicInputOption(id: "0", name: "Mic 0", isBuiltIn: true),
        MicInputOption(id: "1", name: "Mic 1", isBuiltIn: false)
    ]

    @MainActor
    private final class SessionReference {
        weak var viewModel: RecorderViewModel?
        func discard() { _ = viewModel?.cancel() }
    }

    /// A view model whose start ends at the permission check, so
    /// `permissionDenied` tells whether it got that far.
    private func makeUnpermittedViewModel(
        in context: ModelContext,
        listMicInputs: @escaping @Sendable (Bool) async -> [MicInputOption]
    ) throws -> RecorderViewModel {
        let meeting = Meeting(title: "Mic choice")
        context.insert(meeting)
        try context.save()
        return RecorderViewModel(
            meeting: meeting,
            modelContext: context,
            defaultMode: .onDevice,
            recorder: AudioRecorderService(engine: FakeAudioCaptureEngine(),
                                           sink: FakeAudioSinkWriting(), stallInterval: 3_600,
                                           microphonePermission: { false }),
            listMicInputs: listMicInputs
        )
    }

    @Test func dismissMicChoicesWithoutAPendingContinuationIsANoOp() {
        let container = TestModelContainer.make()
        let context = container.mainContext
        let meeting = Meeting(title: "Mic choice")
        context.insert(meeting)
        try? context.save()
        let viewModel = RecorderViewModel(meeting: meeting, modelContext: context, defaultMode: .onDevice)
        viewModel.recorder.preferredInputUID = "kept-choice"

        viewModel.dismissMicChoices()

        #expect(viewModel.recorder.preferredInputUID == "kept-choice")
        #expect(!viewModel.hasPendingMicChoiceForTesting)
    }

    /// Picking a mic while a capture is live routes it straight to the audio
    /// session (`applyPreferredInput`); the pick still lands on the service's
    /// stored preference for the next start.
    @Test func chooseMicDuringACaptureAppliesTheLiveRoute() async throws {
        let container = TestModelContainer.make()
        let context = container.mainContext
        let meeting = Meeting(title: "Mic choice")
        context.insert(meeting)
        try? context.save()
        let service = AudioRecorderService(engine: FakeAudioCaptureEngine(),
                                           sink: FakeAudioSinkWriting(), stallInterval: 3_600,
                                           microphonePermission: { true })
        try await service.start(fileName: "mic-live-\(UUID().uuidString).m4a")
        let viewModel = RecorderViewModel(meeting: meeting, modelContext: context,
                                        defaultMode: .onDevice, recorder: service)

        viewModel.chooseMic(uid: "live-choice")

        #expect(service.preferredInputUID == "live-choice")
        #expect(service.state == .recording)
        _ = service.stop()
    }

    @Test func localizedMicNameCoversEachPortType() {
        #expect(MicrophoneRouteName.localizedName(for: .builtInMic)?.isEmpty == false)
        #expect(MicrophoneRouteName.localizedName(for: .bluetoothHFP)?.isEmpty == false)
        #expect(MicrophoneRouteName.localizedName(for: .bluetoothLE)?.isEmpty == false)
        #expect(MicrophoneRouteName.localizedName(for: .headsetMic)?.isEmpty == false)
        #expect(MicrophoneRouteName.localizedName(for: .usbAudio)?.isEmpty == false)
        #expect(MicrophoneRouteName.localizedName(for: .lineIn) == nil)
    }

    /// Reads the routed input name off the shared session — on the simulator
    /// that's the built-in mic, whose raw `portName` is the type id and so
    /// falls back to the localized stand-in.
    @Test func currentMicNameReadsTheLiveSessionRoute() {
        let container = TestModelContainer.make()
        let context = container.mainContext
        let meeting = Meeting(title: "Mic choice")
        context.insert(meeting)
        try? context.save()
        let viewModel = RecorderViewModel(meeting: meeting, modelContext: context, defaultMode: .onDevice)

        if let name = viewModel.currentMicName {
            #expect(!name.isEmpty)
        }
    }
}
#endif
