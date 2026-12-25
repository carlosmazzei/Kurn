//
//  LiveTranscriptionService.swift
//  Kurn
//
//  Opt-in live transcription shown while recording: FluidAudio's streaming ASR on
//  the device, or a cloud provider (`ScribeLiveEngine`) when one was chosen and
//  allowed. The on-device model is picked from the meeting language: English uses the
//  lightweight English-only Parakeet EOU; every other language (and auto-detect)
//  uses the multilingual streaming model so e.g. Portuguese is transcribed
//  correctly. `finish` hands back the whole text with approximate times, which
//  the recorder saves as the recording's first transcript when the live pass
//  heard all of it; TranscriptionService can replace it at any time.
//

import AVFoundation
import Foundation
import KurnCore
import Observation
import Synchronization

#if canImport(FluidAudio)
import FluidAudio

@MainActor
@Observable
final class LiveTranscriptionService {
    typealias EngineFactory = @MainActor @Sendable (MeetingLanguage, FluidAudioLiveModel) async throws -> any StreamingAsrManager
    typealias CloudEngineFactory = @MainActor @Sendable (MeetingLanguage, CloudLiveTranscription) async throws -> any StreamingAsrManager

    private(set) var partialText = ""
    private(set) var isActive = false
    private(set) var isLoading = false
    private(set) var isUnavailable = false

    private var engine: (any StreamingAsrManager)?
    private let isUnifiedInstalled: () -> Bool
    private let engineFactory: EngineFactory
    private let cloudEngineFactory: CloudEngineFactory
    @ObservationIgnored private var pumpTask: Task<Void, Never>?
    @ObservationIgnored private var recorder: LiveTranscriptRecorder?
    @ObservationIgnored private var language: MeetingLanguage = .autoDetect
    @ObservationIgnored private var engineKind: LiveTranscriptionEngine = .onDevice(.default)

    init(
        isUnifiedInstalled: @escaping () -> Bool = { FluidAudioASRModelRuntime.isUnifiedStreamingInstalled },
        engineFactory: @escaping EngineFactory = LiveTranscriptionService.makeEngine,
        cloudEngineFactory: @escaping CloudEngineFactory = LiveTranscriptionService.makeCloudEngine
    ) {
        self.isUnifiedInstalled = isUnifiedInstalled
        self.engineFactory = engineFactory
        self.cloudEngineFactory = cloudEngineFactory
    }

    deinit {
        audioQueue.invalidate()
        pumpTask?.cancel()
    }

    var droppedAudioBufferCount: Int { audioQueue.snapshot.droppedCount }
    var queuedAudioDuration: TimeInterval { audioQueue.snapshot.cost }

    /// Bounds queued audio while a single session pump awaits the model, so
    /// incoming buffers remain available when processing resumes, and holds
    /// what is said while the model loads. Only backlog beyond two minutes (about
    /// 12 MB of samples) drops oldest buffers; append never creates Tasks.
    private nonisolated let audioQueue = LiveAudioQueue(maximumCost: 120)
    /// Audio received since the last session ended, dropped or not: a buffer's
    /// place in the recording.
    private nonisolated let received = Mutex<TimeInterval>(0)

    func start(
        language: MeetingLanguage,
        modelsConsented: Bool = false,
        policy: LargeTransferPolicy = .wifiOnly,
        model: FluidAudioLiveModel = .default,
        cloud: CloudLiveTranscription? = nil
    ) async {
        guard engine == nil, !isLoading else { return }
        guard modelsConsented || cloud != nil else {
            isUnavailable = true
            return
        }
        if cloud == nil && model == .nemotronUnified && (!model.supports(language) || !isUnifiedInstalled()) {
            isUnavailable = true
            return
        }
        let session = audioQueue.begin()
        audioQueue.activate(session)
        let recorder = LiveTranscriptRecorder()
        self.recorder = recorder
        self.language = language
        engineKind = cloud.map { .cloud($0.model) } ?? .onDevice(model)
        isLoading = true
        isUnavailable = false
        partialText = ""
        defer { if audioQueue.isCurrent(session) { isLoading = false } }
        let candidate: any StreamingAsrManager
        AppLog.transcription.atInfo.info("LiveTranscriptionService: loading streaming model for language=\(language.rawValue, privacy: .public)…")
        do {
            if let cloud {
                candidate = try await cloudEngineFactory(language, cloud)
            } else {
                candidate = try await engineFactory(language, model)
            }
        } catch {
            guard audioQueue.isCurrent(session) else { return }
            let code = (error as? LiveTranscriptionStopped)?.code ?? error.publicLogCode
            AppLog.transcription.atError.error("LiveTranscriptionService: model load failed code=\(code, privacy: .public)")
            isUnavailable = true
            isLoading = false
            audioQueue.invalidate(session)
            return
        }
        guard audioQueue.isCurrent(session) else {
            await candidate.cleanup()
            return
        }
        AppLog.transcription.atNotice.notice("LiveTranscriptionService: model loaded, activating live preview")
        // Wire the callback BEFORE flipping `isActive`, so the very first
        // chunk processed after activation can update the UI. (Previously the
        // callback was set after, racing with `processBufferedAudio` callers
        // and occasionally dropping the first partial emission.)
        await candidate.setPartialTranscriptCallback { [weak self] text in
            recorder.observe(text)
            Task { @MainActor in
                guard let self, self.audioQueue.isCurrent(session), self.isActive else { return }
                self.partialText = text
            }
        }
        guard audioQueue.isCurrent(session) else {
            await candidate.cleanup()
            return
        }
        engine = candidate
        isActive = true
        startPump(engine: candidate, session: session, recorder: recorder)
    }

    static func makeEngine(language: MeetingLanguage, model: FluidAudioLiveModel) async throws -> any StreamingAsrManager {
        if model == .nemotronUnified {
            let unified = FluidAudioUnifiedStreamingManager(language: language)
            try await unified.loadModels()
            return unified
        }
        return try await FluidAudioAutomaticStreamingRuntime.load(language: language)
    }

    static func makeCloudEngine(language: MeetingLanguage, cloud: CloudLiveTranscription) async throws -> any StreamingAsrManager {
        let request = try cloud.request(language: language)
        let engine = ScribeLiveEngine(displayName: cloud.model.displayName) { URLSessionLiveSocket(request: request) }
        try await engine.loadModels()
        return engine
    }

    /// Called from the audio render thread via `AudioRecorderService.onAudioBuffer`.
    /// Copies the buffer synchronously before dispatching, since the engine may
    /// recycle the original before an async task can read it. Queues audio while
    /// the session pump awaits the model, discarding only oldest overflow.
    nonisolated func append(_ buffer: AVAudioPCMBuffer) {
        let duration = Double(buffer.frameLength) / buffer.format.sampleRate
        guard duration.isFinite, duration > 0 else { return }
        let end = received.withLock { total in
            total += duration
            return total
        }
        guard let session = audioQueue.receivingToken, let copy = Self.copy(buffer) else { return }
        // AVAudioPCMBuffer isn't Sendable; box it so the compiler doesn't have
        // to prove this freshly-allocated, never-aliased copy is safe to hand
        // off to the Task below.
        let box = UncheckedBufferBox(buffer: copy, duration: duration, end: end)
        audioQueue.enqueue(box, cost: duration, for: session)
    }

    private func startPump(
        engine: any StreamingAsrManager,
        session: LiveAudioQueue.Token,
        recorder: LiveTranscriptRecorder
    ) {
        let queue = audioQueue
        pumpTask = Task { @MainActor [weak self] in
            while let box = await queue.next(for: session) {
                guard queue.isCurrent(session), !Task.isCancelled else { return }
                let duration = box.duration
                recorder.willProcess(upTo: box.end)
                if await self?.process(box.buffer, engine: engine, session: session) == true {
                    recorder.didProcess(duration)
                }
            }
        }
    }

    /// Ends the session keeping its text: processes the audio still queued and
    /// returns the transcript, or nil when there is none worth saving — no
    /// engine, no speech, a failure, a `stop` meanwhile, or audio of the
    /// `recorded` seconds that the live pass never heard.
    func finish(recorded: TimeInterval) async -> LiveTranscript? {
        guard let engine, let recorder, let session = audioQueue.receivingToken else {
            await stop()
            return nil
        }
        // From here this call owns the engine; `stop` only interrupts it.
        self.engine = nil
        let language = self.language
        let engineKind = self.engineKind
        audioQueue.close(session)
        await pumpTask?.value
        var transcript: LiveTranscript?
        if audioQueue.isCurrent(session) {
            do {
                let text = try await engine.finish()
                let processed = recorder.processed
                let segments = recorder.segments(finalText: text, recorded: recorded)
                if !LiveTranscriptTimeline.covers(processed: processed, recorded: recorded) {
                    AppLog.transcription.atNotice.notice("LiveTranscriptionService: transcript not kept, heard \(processed, privacy: .public)s of \(recorded, privacy: .public)s")
                } else if !segments.isEmpty {
                    transcript = LiveTranscript(segments: segments, language: language, engine: engineKind)
                }
            } catch {
                AppLog.transcription.atError.error("LiveTranscriptionService: transcript not kept, finish failed code=\(error.publicLogCode, privacy: .public) detail=\(error.localizedDescription, privacy: .private)")
            }
        }
        await engine.cleanup()
        guard audioQueue.isCurrent(session) else { return nil }
        await stop()
        return transcript
    }

    func stop() async {
        audioQueue.invalidate()
        received.withLock { $0 = 0 }
        recorder = nil
        let engine = self.engine
        self.engine = nil
        let pump = pumpTask
        pumpTask = nil
        isActive = false
        isLoading = false
        partialText = ""
        pump?.cancel()
        await pump?.value
        guard let engine else { return }
        // Finishing a cloud engine would send and wait for text nobody keeps.
        guard !(engine is ScribeLiveEngine) else {
            await engine.cleanup()
            return
        }
        do {
            _ = try await engine.finish()
        } catch {
            AppLog.transcription.atError.error("LiveTranscriptionService: finish failed code=\(error.publicLogCode, privacy: .public) detail=\(error.localizedDescription, privacy: .private)")
        }
        await engine.cleanup()
    }

    private func process(
        _ buffer: sending AVAudioPCMBuffer,
        engine: any StreamingAsrManager,
        session: LiveAudioQueue.Token
    ) async -> Bool {
        guard audioQueue.isCurrent(session), isActive else { return false }
        do {
            try await engine.appendAudio(buffer)
            guard audioQueue.isCurrent(session) else { return false }
            try await engine.processBufferedAudio()
            return true
        } catch let stopped as LiveTranscriptionStopped {
            guard audioQueue.isCurrent(session) else { return false }
            // The recorder ends the engine when the recording ends.
            AppLog.transcription.atError.error("LiveTranscriptionService: live text ended code=\(stopped.code, privacy: .public)")
            isUnavailable = true
            audioQueue.invalidate(session)
            return false
        } catch {
            // Best effort: drop the buffer and keep listening. It counts as
            // unheard, so too many of these keep the text from being saved.
            guard audioQueue.isCurrent(session) else { return false }
            AppLog.transcription.atError.error("LiveTranscriptionService: append/process failed code=\(error.publicLogCode, privacy: .public) detail=\(error.localizedDescription, privacy: .private)")
            return false
        }
    }

    /// Pure transform with no actor state — `nonisolated` so `append` (called
    /// from the audio render thread) can use it without hopping to the main actor.
    private nonisolated static func copy(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let copy = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: buffer.frameCapacity) else {
            return nil
        }
        copy.frameLength = buffer.frameLength
        let frames = Int(buffer.frameLength)
        guard frames > 0 else { return copy }
        let channelCount = Int(buffer.format.channelCount)
        if let src = buffer.floatChannelData, let dst = copy.floatChannelData {
            for channel in 0..<channelCount {
                dst[channel].update(from: src[channel], count: frames)
            }
        }
        return copy
    }
}

/// Carries a freshly-copied, never-aliased `AVAudioPCMBuffer` across the
/// `append` → `Task` handoff without requiring `AVAudioPCMBuffer` itself to
/// be `Sendable`.
private struct UncheckedBufferBox: @unchecked Sendable {
    let buffer: AVAudioPCMBuffer
    let duration: TimeInterval
    /// Where the buffer ends in the recording.
    let end: TimeInterval
}

/// What one session heard and when its text appeared. Engines call back from
/// their own executor, so the state is behind a lock.
private final class LiveTranscriptRecorder: Sendable {
    private struct State {
        var timeline = LiveTranscriptTimeline()
        var position: TimeInterval = 0
        var processed: TimeInterval = 0
    }

    private let state = Mutex(State())

    var processed: TimeInterval { state.withLock { $0.processed } }

    func willProcess(upTo position: TimeInterval) {
        state.withLock { $0.position = position }
    }

    func didProcess(_ duration: TimeInterval) {
        state.withLock { $0.processed += duration }
    }

    func observe(_ text: String) {
        state.withLock { $0.timeline.observe(text, at: $0.position) }
    }

    func segments(finalText: String, recorded: TimeInterval) -> [TranscriptSegment] {
        state.withLock { $0.timeline }.segments(finalText: finalText, recorded: recorded)
    }
}

/// Bounded session queue, safe to feed from the audio render thread
/// (`append`) and drain from the `@MainActor` pump across model awaits.
private typealias LiveAudioQueue = BoundedSessionQueue<UncheckedBufferBox>

extension MeetingLanguage {
    /// English uses the lighter English-only Parakeet EOU streaming model;
    /// everything else — including auto-detect, so a Portuguese speaker who
    /// leaves the meeting on "Auto" still gets sensible output — uses the
    /// multilingual streaming model via `FluidAudioMultilingualStreamingManager`.
    var usesEnglishOnlyStreamingModel: Bool {
        self == .english
    }
}

#else

/// Built without the FluidAudio package linked: the preview stays unavailable
/// until the package is added, but the recorder UI keeps working.
@MainActor
@Observable
final class LiveTranscriptionService {
    private(set) var partialText = ""
    private(set) var isActive = false
    private(set) var isLoading = false
    private(set) var isUnavailable = false

    var droppedAudioBufferCount: Int { 0 }
    var queuedAudioDuration: TimeInterval { 0 }

    func start(
        language: MeetingLanguage,
        modelsConsented: Bool = false,
        policy: LargeTransferPolicy = .wifiOnly,
        model: FluidAudioLiveModel = .default,
        cloud: CloudLiveTranscription? = nil
    ) async {
        isUnavailable = true
    }

    nonisolated func append(_ buffer: AVAudioPCMBuffer) {}

    func finish(recorded: TimeInterval) async -> LiveTranscript? { nil }

    func stop() async {
        isActive = false
        isLoading = false
        partialText = ""
    }
}

#endif
