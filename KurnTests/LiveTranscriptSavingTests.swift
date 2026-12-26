//
//  LiveTranscriptSavingTests.swift
//  KurnTests
//
//  A live transcription becoming a recording's first transcript: the service
//  keeps only text that heard the whole recording, the recorder hands it over
//  only for a recording that was kept, and the coordinator only fills an absence.
//

import AVFoundation
import Foundation
import KurnCore
import SwiftData
import Testing
@testable import Kurn

#if canImport(FluidAudio)
import FluidAudio
#endif

@MainActor
struct LiveTranscriptSavingTests {
    private static func transcript(_ text: String = "Good morning everyone.") -> LiveTranscript {
        LiveTranscript(
            segments: [TranscriptSegment(speakerLabel: "Speaker 1", startTime: 0, endTime: 3, text: text)],
            language: .portuguese,
            engine: .onDevice(.automatic)
        )
    }

    private static func recording(in context: ModelContext) throws -> Recording {
        let meeting = Meeting(title: "Live")
        context.insert(meeting)
        let recording = Recording(meeting: meeting, fileName: "live-\(UUID().uuidString).m4a", duration: 4)
        context.insert(recording)
        try context.save()
        return recording
    }

    // MARK: - Coordinator

    @Test func theLiveTextBecomesTheFirstTranscript() throws {
        let context = ModelContext(TestModelContainer.make())
        let recording = try Self.recording(in: context)
        let coordinator = TranscriptionCoordinator(modelContext: context)

        #expect(coordinator.saveLiveTranscript(Self.transcript(), recordingID: recording.id))

        #expect(recording.transcriptionStatus == .done)
        #expect(recording.transcriptionMode == .onDevice)
        #expect(recording.transcript?.segments.map(\.text) == ["Good morning everyone."])
        #expect(recording.transcript?.language == "pt-BR")
        #expect(recording.transcript?.pipelineReport?.isLive == true)
        #expect(recording.transcript?.pipelineReport?.hasWarnings == false)
        #expect(recording.meeting?.speakers.map(\.label) == ["Speaker 1"])
    }

    @Test func aCloudTextIsMarkedAsMadeInTheCloud() throws {
        let context = ModelContext(TestModelContainer.make())
        let recording = try Self.recording(in: context)
        let live = LiveTranscript(segments: Self.transcript().segments, language: .english, engine: .cloud(.scribeV2Realtime))
        #expect(TranscriptionCoordinator(modelContext: context).saveLiveTranscript(live, recordingID: recording.id))
        #expect(recording.transcriptionMode == .whisperAPI)
        #expect(recording.transcript?.pipelineReport?.isLive == true)
    }

    @Test func anExistingTranscriptIsNeverReplaced() throws {
        let context = ModelContext(TestModelContainer.make())
        let recording = try Self.recording(in: context)
        let coordinator = TranscriptionCoordinator(modelContext: context)
        #expect(coordinator.saveLiveTranscript(Self.transcript("First"), recordingID: recording.id))

        #expect(!coordinator.saveLiveTranscript(Self.transcript("Second"), recordingID: recording.id))

        #expect(recording.transcript?.segments.map(\.text) == ["First"])
    }

    @Test(arguments: [TranscriptionStatus.pending, .inProgress, .failed])
    func aRunAlreadyAskedForWins(status: TranscriptionStatus) throws {
        let context = ModelContext(TestModelContainer.make())
        let recording = try Self.recording(in: context)
        recording.transcriptionStatus = status
        try context.save()

        #expect(!TranscriptionCoordinator(modelContext: context).saveLiveTranscript(Self.transcript(), recordingID: recording.id))

        #expect(recording.transcript == nil)
        #expect(recording.transcriptionStatus == status)
    }

    @Test func aMissingRecordingAndBrokenTimesSaveNothing() throws {
        let context = ModelContext(TestModelContainer.make())
        let recording = try Self.recording(in: context)
        let coordinator = TranscriptionCoordinator(modelContext: context)
        let broken = LiveTranscript(
            segments: [TranscriptSegment(speakerLabel: "Speaker 1", startTime: 900, endTime: 901, text: "Late")],
            language: .english, engine: .onDevice(.automatic)
        )

        #expect(!coordinator.saveLiveTranscript(Self.transcript(), recordingID: UUID()))
        #expect(!coordinator.saveLiveTranscript(broken, recordingID: recording.id))
        #expect(recording.transcript == nil)
        #expect(recording.transcriptionStatus == .none)
    }

    #if canImport(FluidAudio)
    // MARK: - Service

    private static func buffer(seconds: Double = 1) throws -> AVAudioPCMBuffer {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1))
        let frames = AVAudioFrameCount(16_000 * seconds)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
        buffer.frameLength = frames
        return buffer
    }

    @Test func finishingProcessesQueuedAudioAndKeepsTheText() async throws {
        let service = LiveTranscriptionService(engineFactory: { _, _ in ScriptedLiveEngine() })
        await service.start(language: .english, modelsConsented: true)
        for _ in 0..<10 { service.append(try Self.buffer()) }

        let transcript = try #require(await service.finish(recorded: 10))

        #expect(transcript.segments.map(\.text).joined(separator: " ") == (1...10).map { "w\($0)" }.joined(separator: " "))
        #expect(transcript.language == .english)
        #expect(!service.isActive)
        #expect(service.partialText.isEmpty)
    }

    @Test func audioHeardWhileTheModelLoadsIsNotLost() async throws {
        let (loaded, load) = AsyncStream<Void>.makeStream()
        let (entered, enter) = AsyncStream<Void>.makeStream()
        let service = LiveTranscriptionService(engineFactory: { _, _ in
            enter.finish()
            for await _ in loaded {}
            return ScriptedLiveEngine()
        })
        let starting = Task { await service.start(language: .english, modelsConsented: true) }
        for await _ in entered {}
        for _ in 0..<20 { service.append(try Self.buffer()) }
        #expect(service.queuedAudioDuration == 20)
        load.finish()
        await starting.value

        let transcript = try #require(await service.finish(recorded: 20))
        #expect(transcript.segments.last?.text.hasSuffix("w20") == true)
    }

    @Test func textWithAHoleInItIsNotKept() async throws {
        let service = LiveTranscriptionService(engineFactory: { _, _ in ScriptedLiveEngine(failingBuffers: 5...15) })
        await service.start(language: .english, modelsConsented: true)
        for _ in 0..<20 { service.append(try Self.buffer()) }
        #expect(await service.finish(recorded: 20) == nil)
        #expect(!service.isActive)
    }

    @Test func finishingWithoutAnEngineOrSpeechReturnsNothing() async throws {
        let idle = LiveTranscriptionService(engineFactory: { _, _ in throw CancellationError() })
        await idle.start(language: .english, modelsConsented: true)
        #expect(await idle.finish(recorded: 10) == nil)

        let silent = LiveTranscriptionService(engineFactory: { _, _ in ScriptedLiveEngine(isSilent: true) })
        await silent.start(language: .english, modelsConsented: true)
        silent.append(try Self.buffer())
        #expect(await silent.finish(recorded: 1) == nil)
    }

    // MARK: - Recorder

    @Test(arguments: [4.0, 0.2])
    func onlyAKeptRecordingHandsItsTextOver(duration: Double) async throws {
        let container = TestModelContainer.make()
        let context = container.mainContext
        let meeting = Meeting(title: "Recorder")
        context.insert(meeting)
        try context.save()
        let live = LiveTranscriptionService(engineFactory: { _, _ in ScriptedLiveEngine() })
        let (delivered, deliver) = AsyncStream<UUID>.makeStream()
        let viewModel = RecorderViewModel(
            meeting: meeting,
            modelContext: context,
            defaultMode: .onDevice,
            options: RecorderOptions(
                alwaysUseBuiltInMic: true, liveTranscriptionEnabled: true, liveTranscriptionModelsConsented: true
            ),
            recorder: AudioRecorderService(
                engine: FakeAudioCaptureEngine(), sink: FakeAudioSinkWriting(), stallInterval: 3_600,
                microphonePermission: { true }
            ),
            liveTranscription: live,
            fileFinalizer: StubRecordingFileFinalizer(result: FinalizedRecordingFile(duration: duration, fileSize: 2_048)),
            lifecycleSaver: ScriptedRecordingLifecycleSaver(failOnCall: nil),
            onLiveTranscript: { id, _ in deliver.yield(id) }
        )
        await viewModel.startRecording()
        #expect(live.isActive)
        for _ in 0..<4 { live.append(try Self.buffer()) }

        viewModel.stopAndSave()

        if duration > 1 {
            var ids = delivered.makeAsyncIterator()
            let id = await ids.next()
            #expect(id == (try context.fetch(FetchDescriptor<Recording>()).first?.id))
        } else {
            while live.isActive { await Task.yield() }
            deliver.finish()
            for await _ in delivered { Issue.record("A discarded recording has no transcript to save") }
        }
    }
    #endif
}

#if canImport(FluidAudio)
/// Writes one word per buffer it processes.
private actor ScriptedLiveEngine: StreamingAsrManager {
    private struct Failure: Error {}

    let displayName = "Scripted live engine"
    private let failingBuffers: ClosedRange<Int>?
    private let isSilent: Bool
    private var count = 0
    private var words: [String] = []
    private var callback: (@Sendable (String) -> Void)?

    init(failingBuffers: ClosedRange<Int>? = nil, isSilent: Bool = false) {
        self.failingBuffers = failingBuffers
        self.isSilent = isSilent
    }

    func loadModels() {}
    func appendAudio(_ buffer: AVAudioPCMBuffer) { count += 1 }
    func processBufferedAudio() throws {
        if failingBuffers?.contains(count) == true { throw Failure() }
        guard !isSilent else { return }
        words.append("w\(count)")
        callback?(words.joined(separator: " "))
    }
    func finish() -> String { words.joined(separator: " ") }
    func reset() {}
    func cleanup() {}
    func setPartialTranscriptCallback(_ callback: @escaping @Sendable (String) -> Void) { self.callback = callback }
    func getPartialTranscript() -> String { words.joined(separator: " ") }
}
#endif
