//
//  LiveTranscriptionService.swift
//  Kurn
//
//  Opt-in live transcription shown while recording, by whichever `LiveTranscriber`
//  the settings chose: a model on the device or a cloud provider. `finish` hands back the whole text with approximate times, which
//  the recorder saves as the recording's first transcript when the live pass
//  heard all of it; TranscriptionService can replace it at any time.
//

import AVFoundation
import Foundation
import KurnCore
import Observation
import Synchronization

@MainActor
@Observable
final class LiveTranscriptionService {
    typealias TranscriberFactory = @MainActor @Sendable (LiveTranscriptionSource, MeetingLanguage) async throws -> any LiveTranscriber

    private(set) var partialText = ""
    /// `partialText` cut at the pauses, as it will be saved.
    private(set) var paragraphs: [String] = []
    private(set) var isActive = false
    private(set) var isLoading = false
    private(set) var isUnavailable = false

    private var transcriber: (any LiveTranscriber)?
    private let makeTranscriber: TranscriberFactory
    @ObservationIgnored private var pumpTask: Task<Void, Never>?
    @ObservationIgnored private var recorder: LiveTranscriptRecorder?
    @ObservationIgnored private var language: MeetingLanguage = .autoDetect
    @ObservationIgnored private var engine: LiveTranscriptionEngine = .onDevice(.default)

    init(makeTranscriber: @escaping TranscriberFactory = { try await $0.makeTranscriber(language: $1) }) {
        self.makeTranscriber = makeTranscriber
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
        guard transcriber == nil, !isLoading else { return }
        guard modelsConsented || cloud != nil else {
            isUnavailable = true
            return
        }
        let source = cloud.map(LiveTranscriptionSource.cloud) ?? .onDevice(model)
        let session = audioQueue.begin()
        audioQueue.activate(session)
        let recorder = LiveTranscriptRecorder()
        self.recorder = recorder
        self.language = language
        engine = source.engine
        isLoading = true
        isUnavailable = false
        partialText = ""
        paragraphs = []
        defer { if audioQueue.isCurrent(session) { isLoading = false } }
        let candidate: any LiveTranscriber
        AppLog.transcription.atInfo.info("LiveTranscriptionService: starting engine=\(source.engine.id, privacy: .public) for language=\(language.rawValue, privacy: .public)…")
        do {
            candidate = try await makeTranscriber(source, language)
        } catch {
            guard audioQueue.isCurrent(session) else { return }
            let code = (error as? LiveTranscriptionStopped)?.code ?? error.publicLogCode
            AppLog.transcription.atError.error("LiveTranscriptionService: start failed code=\(code, privacy: .public)")
            isUnavailable = true
            isLoading = false
            audioQueue.invalidate(session)
            return
        }
        guard audioQueue.isCurrent(session) else {
            await candidate.discard()
            return
        }
        AppLog.transcription.atNotice.notice("LiveTranscriptionService: ready, activating live text")
        // Wire the callback BEFORE flipping `isActive`, so the very first
        // chunk processed after activation can update the UI. (Previously the
        // callback was set after, racing with the pump and occasionally dropping the first partial emission.)
        await candidate.onText { [weak self] text in
            let paragraphs = recorder.observe(text)
            Task { @MainActor in
                guard let self, self.audioQueue.isCurrent(session), self.isActive else { return }
                self.partialText = text
                self.paragraphs = paragraphs
            }
        }
        guard audioQueue.isCurrent(session) else {
            await candidate.discard()
            return
        }
        transcriber = candidate
        isActive = true
        startPump(transcriber: candidate, session: session, recorder: recorder)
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
        transcriber: any LiveTranscriber,
        session: LiveAudioQueue.Token,
        recorder: LiveTranscriptRecorder
    ) {
        let queue = audioQueue
        pumpTask = Task { @MainActor [weak self] in
            while let box = await queue.next(for: session) {
                guard queue.isCurrent(session), !Task.isCancelled else { return }
                let duration = box.duration
                recorder.willProcess(upTo: box.end)
                if await self?.process(box.buffer, transcriber: transcriber, session: session) == true {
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
        guard let transcriber, let recorder, let session = audioQueue.receivingToken else {
            await stop()
            return nil
        }
        // From here this call owns the transcriber; `stop` only interrupts it.
        self.transcriber = nil
        let language = self.language
        let engine = self.engine
        audioQueue.close(session)
        await pumpTask?.value
        var transcript: LiveTranscript?
        if audioQueue.isCurrent(session) {
            do {
                let text = try await transcriber.finish()
                let processed = recorder.processed
                let segments = recorder.segments(finalText: text, recorded: recorded)
                if !LiveTranscriptTimeline.covers(processed: processed, recorded: recorded) {
                    AppLog.transcription.atNotice.notice("LiveTranscriptionService: transcript not kept, heard \(processed, privacy: .public)s of \(recorded, privacy: .public)s")
                } else if !segments.isEmpty {
                    transcript = LiveTranscript(segments: segments, language: language, engine: engine)
                }
            } catch {
                AppLog.transcription.atError.error("LiveTranscriptionService: transcript not kept, finish failed code=\(error.publicLogCode, privacy: .public) detail=\(error.localizedDescription, privacy: .private)")
            }
        } else {
            await transcriber.discard()
        }
        guard audioQueue.isCurrent(session) else { return nil }
        await stop()
        return transcript
    }

    func stop() async {
        audioQueue.invalidate()
        received.withLock { $0 = 0 }
        recorder = nil
        let transcriber = self.transcriber
        self.transcriber = nil
        let pump = pumpTask
        pumpTask = nil
        isActive = false
        isLoading = false
        partialText = ""
        paragraphs = []
        pump?.cancel()
        await pump?.value
        await transcriber?.discard()
    }

    private func process(
        _ buffer: sending AVAudioPCMBuffer,
        transcriber: any LiveTranscriber,
        session: LiveAudioQueue.Token
    ) async -> Bool {
        guard audioQueue.isCurrent(session), isActive else { return false }
        do {
            try await transcriber.transcribe(buffer)
            return true
        } catch let stopped as LiveTranscriptionStopped {
            guard audioQueue.isCurrent(session) else { return false }
            // The recorder ends the transcriber when the recording ends.
            AppLog.transcription.atError.error("LiveTranscriptionService: live text ended code=\(stopped.code, privacy: .public)")
            isUnavailable = true
            audioQueue.invalidate(session)
            return false
        } catch {
            // Best effort: drop the buffer and keep listening. It counts as
            // unheard, so too many of these keep the text from being saved.
            guard audioQueue.isCurrent(session) else { return false }
            AppLog.transcription.atError.error("LiveTranscriptionService: transcribe failed code=\(error.publicLogCode, privacy: .public) detail=\(error.localizedDescription, privacy: .private)")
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

    func observe(_ text: String) -> [String] {
        let timeline = state.withLock { state in
            state.timeline.observe(text, at: state.position)
            return state.timeline
        }
        return timeline.paragraphs(of: text)
    }

    func segments(finalText: String, recorded: TimeInterval) -> [TranscriptSegment] {
        state.withLock { $0.timeline }.segments(finalText: finalText, recorded: recorded)
    }
}

/// Bounded session queue, safe to feed from the audio render thread
/// (`append`) and drain from the `@MainActor` pump across model awaits.
private typealias LiveAudioQueue = BoundedSessionQueue<UncheckedBufferBox>
