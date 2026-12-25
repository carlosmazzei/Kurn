//
//  ScribeLiveEngine.swift
//  Kurn
//
//  Live transcription by ElevenLabs Scribe, in the shape of the on-device
//  streaming engines so `LiveTranscriptionService` drives either. What to send,
//  hold and show is `ScribeRealtimeSession`'s; this owns the connection: opening
//  it, sending the held audio again on a new one after a drop, and giving up.
//  A drop never reaches the recording, which goes on without it.
//

#if canImport(FluidAudio)
import AVFoundation
import FluidAudio
import Foundation
import KurnCore
import KurnProviders

actor ScribeLiveEngine: StreamingAsrManager {
    struct Timing: Sendable {
        var greeting: Duration = .seconds(15)
        /// How long the last text may take to arrive after the recording stops.
        var settling: Duration = .seconds(10)
        var firstRetry: Duration = .milliseconds(500)
        var longestRetry: Duration = .seconds(10)
        /// Audio held from a wait or an earlier connection is sent at most this
        /// much faster than it was spoken, which the provider's queue keeps up with.
        var catchUpSpeed = 8.0
    }

    /// Consecutive failures, with no text in between, before giving up.
    static let maximumFailures = 12
    /// Unconfirmed audio kept for a new connection (about 10 MB).
    static let maximumHeldDuration: TimeInterval = 300
    private static let messageBytes = ScribeRealtime.bytesPerSecond / 4

    let displayName: String

    private let timing: Timing
    private let makeSocket: @Sendable () throws -> any LiveTranscriptionSocket
    private let clock = ContinuousClock()
    private let converter = LiveAudioPCMConverter()
    private var session = ScribeRealtimeSession()
    private var waiting = Data()
    private var callback: (@Sendable (String) -> Void)?

    private var socket: (any LiveTranscriptionSocket)?
    private var receiver: Task<Void, Never>?
    /// Tells a late event of an earlier connection from one of this.
    private var connection = 0
    private var connectedAt: ContinuousClock.Instant
    private var sentDuration: TimeInterval = 0
    private var failures = 0
    private var nextAttempt: ContinuousClock.Instant
    private var stopped: LiveTranscriptionStopped?
    private var isClosed = false

    init(
        displayName: String,
        timing: Timing = Timing(),
        makeSocket: @escaping @Sendable () throws -> any LiveTranscriptionSocket
    ) {
        self.displayName = displayName
        self.timing = timing
        self.makeSocket = makeSocket
        connectedAt = ContinuousClock().now
        nextAttempt = ContinuousClock().now
    }

    /// Opens the first connection. One that cannot be opened now is reported
    /// rather than retried: there is nothing to continue yet.
    func loadModels() async throws {
        try await connect()
    }

    func appendAudio(_ buffer: AVAudioPCMBuffer) throws {
        if let stopped { throw stopped }
        waiting.append(try converter.samples(from: buffer))
    }

    func processBufferedAudio() async throws {
        while waiting.count >= Self.messageBytes {
            let audio = Data(waiting.prefix(Self.messageBytes))
            waiting = Data(waiting.dropFirst(Self.messageBytes))
            try await transmit(session.append(audio))
        }
    }

    func finish() async throws -> String {
        if let stopped { throw stopped }
        if !waiting.isEmpty {
            let rest = waiting
            waiting = Data()
            try await transmit(session.append(rest))
        }
        if let closing = session.close() { try await transmit(closing) }

        var deadline = clock.now + timing.settling
        // Reconnections may move the deadline, never past this.
        let limit = clock.now + timing.settling * 2
        while !session.isSettled, clock.now < min(deadline, limit) {
            if socket == nil, try await reconnectIfDue() { deadline = clock.now + timing.settling }
            if let stopped { throw stopped }
            try await Task.sleep(for: .milliseconds(20))
        }
        // Connected but unanswered: a commit over silence may get no reply, and
        // any speech in it is in the partial text. Disconnected, speech is missing.
        guard session.isSettled || socket != nil else { throw LiveTranscriptionStopped(code: "disconnected") }
        return session.text
    }

    func reset() {
        session = ScribeRealtimeSession()
        waiting = Data()
    }

    func cleanup() {
        isClosed = true
        disconnect()
    }

    func setPartialTranscriptCallback(_ callback: @escaping @Sendable (String) -> Void) {
        self.callback = callback
    }

    func getPartialTranscript() -> String { session.text }

    // MARK: - Sending

    /// Sends one message, or leaves its audio to the next connection's replay.
    private func transmit(_ message: ScribeRealtime.Message) async throws {
        if let stopped { throw stopped }
        guard session.heldDuration <= Self.maximumHeldDuration else {
            stop(code: "backlog")
            throw LiveTranscriptionStopped(code: "backlog")
        }
        if let socket {
            await send(message, over: socket, connection: connection)
        } else {
            _ = try await reconnectIfDue()
        }
        if let stopped { throw stopped }
    }

    private func send(_ message: ScribeRealtime.Message, over socket: any LiveTranscriptionSocket, connection id: Int) async {
        sentDuration += message.duration
        do {
            let ahead = sentDuration - (clock.now - connectedAt) / .seconds(1) * timing.catchUpSpeed
            if ahead > timing.catchUpSpeed { try await Task.sleep(for: .seconds(ahead / timing.catchUpSpeed - 1)) }
            try await socket.send(message.encoded())
        } catch {
            dropped(id, code: error.publicLogCode)
        }
    }

    // MARK: - Connection

    /// Returns whether a new connection is up with the held audio sent.
    private func reconnectIfDue() async throws -> Bool {
        guard clock.now >= nextAttempt else { return false }
        do {
            try await connect()
        } catch {
            if isClosed { throw CancellationError() }
            noteFailure(code: (error as? LiveTranscriptionStopped)?.code ?? error.publicLogCode)
            return false
        }
        guard let socket else { return false }
        let id = connection
        for message in session.replay() {
            await send(message, over: socket, connection: id)
            guard id == connection, self.socket != nil else { return false }
        }
        return true
    }

    private func connect() async throws {
        let socket = try makeSocket()
        connection += 1
        let id = connection
        socket.open()
        let limit = Task { [timing] in
            try await Task.sleep(for: timing.greeting)
            socket.close()
        }
        defer { limit.cancel() }
        greeting: while true {
            do {
                switch ScribeRealtime.Event(try await socket.receive()) {
                case .started: break greeting
                case .failed(let code, let isPermanent):
                    if isPermanent { stop(code: code) }
                    throw LiveTranscriptionStopped(code: code)
                default: continue
                }
            } catch {
                socket.close()
                throw error
            }
        }
        guard !isClosed else {
            socket.close()
            throw CancellationError()
        }
        self.socket = socket
        connectedAt = clock.now
        sentDuration = 0
        AppLog.transcription.atNotice.notice("ScribeLiveEngine: connected attempt=\(id, privacy: .public)")
        receiver = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    let message = try await socket.receive()
                    await self?.received(ScribeRealtime.Event(message), connection: id)
                } catch {
                    await self?.dropped(id, code: error.publicLogCode)
                    return
                }
            }
        }
    }

    private func received(_ event: ScribeRealtime.Event, connection id: Int) {
        guard id == connection, socket != nil else { return }
        if case .failed(let code, let isPermanent) = event {
            if isPermanent { stop(code: code) }
            dropped(id, code: code)
            return
        }
        guard let text = session.receive(event) else { return }
        failures = 0
        callback?(text)
    }

    private func dropped(_ id: Int, code: String) {
        guard id == connection, socket != nil else { return }
        disconnect()
        guard !isClosed, stopped == nil else { return }
        noteFailure(code: code)
    }

    private func noteFailure(code: String) {
        failures += 1
        AppLog.transcription.atError.error("ScribeLiveEngine: connection lost code=\(code, privacy: .public) failures=\(self.failures, privacy: .public), held=\(self.session.heldDuration, privacy: .public)s; recording continues")
        guard failures < Self.maximumFailures else {
            stop(code: code)
            return
        }
        let doublings = Double(1 << min(failures - 1, 10))
        nextAttempt = clock.now + min(timing.firstRetry * doublings, timing.longestRetry)
    }

    private func stop(code: String) {
        guard stopped == nil else { return }
        AppLog.transcription.atError.error("ScribeLiveEngine: stopped code=\(code, privacy: .public); recording continues without live text")
        stopped = LiveTranscriptionStopped(code: code)
        disconnect()
    }

    private func disconnect() {
        receiver?.cancel()
        receiver = nil
        socket?.close()
        socket = nil
    }
}
#endif
