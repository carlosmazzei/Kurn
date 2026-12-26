//
//  CloudLiveTranscriber.swift
//  Kurn
//
//  Live transcription by a cloud provider, whichever it is: a `LiveSpeechWire` says
//  how to speak to it and `LiveSpeechSession` what to send, hold and show. This owns
//  the connection: opening it, sending the held audio again on a new one after a
//  drop, and giving up. A drop never reaches the recording, which goes on without it.
//

import AVFoundation
import Foundation
import KurnCore
import KurnProviders

actor CloudLiveTranscriber: LiveTranscriber {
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
    private static let messageDuration: TimeInterval = 0.25

    private let wire: any LiveSpeechWire
    private let messageBytes: Int
    private let timing: Timing
    private let makeSocket: @Sendable () throws -> any LiveTranscriptionSocket
    private let clock = ContinuousClock()
    private let converter: LiveAudioPCMConverter
    private var session: LiveSpeechSession
    private var waiting = Data()
    private var textHandler: (@Sendable (String) -> Void)?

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
        wire: any LiveSpeechWire,
        timing: Timing = Timing(),
        makeSocket: @escaping @Sendable () throws -> any LiveTranscriptionSocket
    ) {
        self.wire = wire
        messageBytes = Int(Double(wire.sampleRate) * Self.messageDuration) * 2
        converter = LiveAudioPCMConverter(sampleRate: wire.sampleRate)
        session = LiveSpeechSession(sampleRate: wire.sampleRate, limits: wire.limits)
        self.timing = timing
        self.makeSocket = makeSocket
        connectedAt = ContinuousClock().now
        nextAttempt = ContinuousClock().now
    }

    func onText(_ handler: @escaping @Sendable (String) -> Void) {
        textHandler = handler
    }

    func transcribe(_ buffer: sending AVAudioPCMBuffer) async throws {
        if let stopped { throw stopped }
        waiting.append(try converter.samples(from: buffer))
        while waiting.count >= messageBytes {
            let audio = Data(waiting.prefix(messageBytes))
            waiting = Data(waiting.dropFirst(messageBytes))
            try await transmit(session.append(audio))
        }
    }

    func finish() async throws -> String {
        defer { discard() }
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

    /// Unlike an on-device engine there is nothing to settle: what was not sent
    /// is not sent.
    func discard() {
        isClosed = true
        disconnect()
    }

    // MARK: - Sending

    /// Sends one message, or leaves its audio to the next connection's replay.
    private func transmit(_ message: LiveSpeechMessage) async throws {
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

    private func send(_ message: LiveSpeechMessage, over socket: any LiveTranscriptionSocket, connection id: Int) async {
        sentDuration += message.duration
        do {
            let ahead = sentDuration - (clock.now - connectedAt) / .seconds(1) * timing.catchUpSpeed
            if ahead > timing.catchUpSpeed { try await Task.sleep(for: .seconds(ahead / timing.catchUpSpeed - 1)) }
            for text in try wire.encode(message) { try await socket.send(text) }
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

    /// Opens a connection. The first one that cannot be opened is reported rather
    /// than retried: there is nothing to continue yet.
    func connect() async throws {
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
                switch wire.event(from: try await socket.receive()) {
                case .started:
                    for text in try wire.opening() { try await socket.send(text) }
                    break greeting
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
        AppLog.transcription.atNotice.notice("CloudLiveTranscriber: connected attempt=\(id, privacy: .public)")
        receiver = Task { [weak self, wire] in
            while !Task.isCancelled {
                do {
                    let message = try await socket.receive()
                    await self?.received(wire.event(from: message), connection: id)
                } catch {
                    await self?.dropped(id, code: error.publicLogCode)
                    return
                }
            }
        }
    }

    private func received(_ event: LiveSpeechEvent, connection id: Int) {
        guard id == connection, socket != nil else { return }
        if case .failed(let code, let isPermanent) = event {
            if isPermanent { stop(code: code) }
            dropped(id, code: code)
            return
        }
        guard let text = session.receive(event) else { return }
        failures = 0
        textHandler?(text)
    }

    private func dropped(_ id: Int, code: String) {
        guard id == connection, socket != nil else { return }
        disconnect()
        guard !isClosed, stopped == nil else { return }
        noteFailure(code: code)
    }

    private func noteFailure(code: String) {
        failures += 1
        AppLog.transcription.atError.error("CloudLiveTranscriber: connection lost code=\(code, privacy: .public) failures=\(self.failures, privacy: .public), held=\(self.session.heldDuration, privacy: .public)s; recording continues")
        guard failures < Self.maximumFailures else {
            stop(code: code)
            return
        }
        let doublings = Double(1 << min(failures - 1, 10))
        nextAttempt = clock.now + min(timing.firstRetry * doublings, timing.longestRetry)
    }

    private func stop(code: String) {
        guard stopped == nil else { return }
        AppLog.transcription.atError.error("CloudLiveTranscriber: stopped code=\(code, privacy: .public); recording continues without live text")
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
