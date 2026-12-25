//
//  ScribeLiveEngineTests.swift
//  KurnTests
//
//  The cloud live engine over a scripted socket: what it sends, that a dropped
//  connection neither loses nor repeats speech, and when it gives up.
//

#if canImport(FluidAudio)
import AVFoundation
import Foundation
import KurnCore
import KurnProviders
import Synchronization
import Testing
@testable import Kurn

struct ScribeLiveEngineTests {
    private static let timing = ScribeLiveEngine.Timing(
        greeting: .seconds(30), settling: .seconds(30), firstRetry: .zero, longestRetry: .zero, catchUpSpeed: 100_000
    )

    private static func buffer(seconds: Double = 1, rate: Double = 24_000) throws -> AVAudioPCMBuffer {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1))
        let frames = AVAudioFrameCount(rate * seconds)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
        buffer.frameLength = frames
        let samples = try #require(buffer.floatChannelData)[0]
        for index in 0..<Int(frames) { samples[index] = index.isMultiple(of: 20) ? 0.5 : -0.1 }
        return buffer
    }

    private static func engine(_ server: ScriptedScribeServer) -> ScribeLiveEngine {
        ScribeLiveEngine(displayName: "Scripted", timing: timing) { server.connect() }
    }

    @Test func aRecordingIsSentAndItsTextReturned() async throws {
        let server = ScriptedScribeServer(commits: ["Good morning."])
        let engine = Self.engine(server)
        try await engine.loadModels()
        for _ in 0..<4 {
            try await engine.appendAudio(Self.buffer())
            try await engine.processBufferedAudio()
        }
        #expect(try await engine.finish() == "Good morning.")
        await engine.cleanup()

        // Four seconds resampled to 16 kHz, plus the closing silence.
        #expect(abs(server.receivedDuration(connection: 1) - 4.5) < 0.1)
        #expect(server.connectionCount == 1)
    }

    @Test func aDroppedConnectionIsContinuedWithTheHeldAudio() async throws {
        let server = ScriptedScribeServer(commits: ["Everything."])
        let engine = Self.engine(server)
        try await engine.loadModels()
        try await engine.appendAudio(Self.buffer(seconds: 3))
        try await engine.processBufferedAudio()
        server.dropConnection()
        try await engine.appendAudio(Self.buffer(seconds: 2))
        try await engine.processBufferedAudio()

        #expect(try await engine.finish() == "Everything.")
        await engine.cleanup()

        #expect(server.connectionCount == 2)
        #expect(abs(server.receivedDuration(connection: 2) - 5.5) < 0.1)
    }

    @Test func partialTextReachesTheCallback() async throws {
        let server = ScriptedScribeServer(commits: ["Hello there."], partial: "Hello")
        let engine = Self.engine(server)
        let box = TextLog()
        await engine.setPartialTranscriptCallback { box.append($0) }
        try await engine.loadModels()
        try await engine.appendAudio(Self.buffer())
        try await engine.processBufferedAudio()
        _ = try await engine.finish()
        #expect(box.texts.contains("Hello"))
        #expect(box.texts.last == "Hello there.")
        #expect(await engine.getPartialTranscript() == "Hello there.")
        await engine.cleanup()
    }

    @Test func aRefusedKeyStopsWithoutRetrying() async throws {
        let server = ScriptedScribeServer(commits: [], greeting: #"{"message_type":"auth_error","error":"no"}"#)
        let engine = Self.engine(server)
        await #expect(throws: LiveTranscriptionStopped.self) { try await engine.loadModels() }
        await #expect(throws: LiveTranscriptionStopped.self) { try await engine.appendAudio(Self.buffer()) }
        await #expect(throws: LiveTranscriptionStopped.self) { try await engine.finish() }
        #expect(server.connectionCount == 1)
    }

    @Test func aServerThatStaysAwayIsGivenUp() async throws {
        let server = ScriptedScribeServer(commits: [])
        let engine = Self.engine(server)
        try await engine.loadModels()
        server.goAway()
        await #expect(throws: LiveTranscriptionStopped.self) {
            for _ in 0..<40 {
                try await engine.appendAudio(Self.buffer())
                try await engine.processBufferedAudio()
            }
        }
        #expect(server.connectionCount <= ScribeLiveEngine.maximumFailures + 1)
    }

    @Test func aServerThatNeverGreetsIsLeft() async throws {
        let server = ScriptedScribeServer(commits: [], greeting: nil)
        var timing = Self.timing
        timing.greeting = .milliseconds(20)
        let engine = ScribeLiveEngine(displayName: "Silent", timing: timing) { server.connect() }
        await #expect(throws: (any Error).self) { try await engine.loadModels() }
    }

    @Test func resettingForgetsTheText() async throws {
        let server = ScriptedScribeServer(commits: ["Old."])
        let engine = Self.engine(server)
        try await engine.loadModels()
        try await engine.appendAudio(Self.buffer())
        try await engine.processBufferedAudio()
        _ = try await engine.finish()
        await engine.reset()
        #expect(await engine.getPartialTranscript().isEmpty)
        await engine.cleanup()
    }

    @Test func theRequestCarriesTheKeyOnlyInItsHeader() throws {
        let keychain = LiveKeychain([AIProvider.elevenLabs.keychainAccount: "secret"])
        let cloud = CloudLiveTranscription(provider: .elevenLabs, model: .scribeV2Realtime, transferPolicy: .wifiOnly)
        let request = try cloud.request(language: .portuguese, keychain: keychain)
        let url = try #require(request.url)
        #expect(url.scheme == "wss")
        #expect(url.host() == "api.elevenlabs.io")
        #expect(url.path() == "/v1/speech-to-text/realtime")
        #expect(url.query()?.contains("language_code=pt") == true)
        #expect(!url.absoluteString.contains("secret"))
        #expect(request.value(forHTTPHeaderField: "xi-api-key") == "secret")
        #expect(!request.allowsExpensiveNetworkAccess)
        #expect(throws: AppError.self) { try cloud.request(language: .english, keychain: LiveKeychain([:])) }
    }

    // MARK: - Through the service

    @MainActor
    @Test func theServiceKeepsTheCloudTextAndNamesItsEngine() async throws {
        let server = ScriptedScribeServer(commits: ["Olá a todos."])
        let service = Self.service(server)
        await service.start(language: .portuguese, cloud: Self.cloud)
        #expect(service.isActive)
        for _ in 0..<3 { service.append(try Self.buffer()) }
        let transcript = try #require(await service.finish(recorded: 3))
        #expect(transcript.engine == .cloud(.scribeV2Realtime))
        #expect(transcript.segments.map(\.text) == ["Olá a todos."])
    }

    @MainActor
    @Test func theServiceSaysWhenTheProviderRefusesMidRecording() async throws {
        let server = ScriptedScribeServer(commits: [])
        let service = Self.service(server)
        await service.start(language: .english, cloud: Self.cloud)
        server.say(#"{"message_type":"quota_exceeded","error":"no"}"#)
        let deadline = Date().addingTimeInterval(60)
        while !service.isUnavailable, Date() < deadline {
            service.append(try Self.buffer())
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(service.isUnavailable)
        #expect(await service.finish(recorded: 3) == nil)
        #expect(!service.isActive)
    }

    @MainActor
    @Test func discardingARecordingSendsNoClosingCommit() async throws {
        let server = ScriptedScribeServer(commits: ["Never."])
        let service = Self.service(server)
        await service.start(language: .english, cloud: Self.cloud)
        service.append(try Self.buffer())
        await service.stop()
        #expect(!server.receivedCommit)
        #expect(!service.isActive)
    }

    private static let cloud = CloudLiveTranscription(
        provider: .elevenLabs, model: .scribeV2Realtime, transferPolicy: .wifiOnly
    )

    @MainActor
    private static func service(_ server: ScriptedScribeServer) -> LiveTranscriptionService {
        LiveTranscriptionService(cloudEngineFactory: { _, _ in
            let engine = engine(server)
            try await engine.loadModels()
            return engine
        })
    }
}

private final class TextLog: Sendable {
    private let state = Mutex<[String]>([])
    var texts: [String] { state.withLock { $0 } }
    func append(_ text: String) { state.withLock { $0.append(text) } }
}

/// Answers each commit with the next scripted text, across connections.
private final class ScriptedScribeServer: Sendable {
    private struct State {
        var commits: [String]
        var sockets: [ScriptedScribeSocket] = []
        var isAway = false
    }

    private let state: Mutex<State>
    private let greeting: String?
    private let partial: String?

    init(
        commits: [String],
        greeting: String? = #"{"message_type":"session_started","session_id":"s","config":{}}"#,
        partial: String? = nil
    ) {
        state = Mutex(State(commits: commits))
        self.greeting = greeting
        self.partial = partial
    }

    var connectionCount: Int { state.withLock { $0.sockets.count } }
    var receivedCommit: Bool { state.withLock { $0.sockets }.contains { $0.messages.contains(where: \.commit) } }

    func receivedDuration(connection: Int) -> TimeInterval {
        let socket = state.withLock { $0.sockets[connection - 1] }
        return Double(socket.messages.reduce(0) { $0 + $1.byteCount }) / 32_000
    }

    func connect() -> ScriptedScribeSocket {
        let socket = ScriptedScribeSocket(server: self)
        let isAway = state.withLock { state in
            state.sockets.append(socket)
            return state.isAway
        }
        if isAway { socket.close() } else if let greeting { socket.deliver(greeting) }
        return socket
    }

    func say(_ message: String) { state.withLock { $0.sockets.last }?.deliver(message) }
    func dropConnection() { state.withLock { $0.sockets.last }?.close() }

    func goAway() {
        state.withLock { $0.isAway = true }
        dropConnection()
    }

    fileprivate func received(_ message: ScriptedScribeSocket.Message, on socket: ScriptedScribeSocket) {
        if let partial, !message.commit { socket.deliver(#"{"message_type":"partial_transcript","text":"\#(partial)"}"#) }
        guard message.commit else { return }
        let text = state.withLock { $0.commits.isEmpty ? "" : $0.commits.removeFirst() }
        socket.deliver(#"{"message_type":"committed_transcript","text":"\#(text)"}"#)
    }
}

private final class ScriptedScribeSocket: LiveTranscriptionSocket {
    struct Message: Sendable {
        let byteCount: Int
        let commit: Bool
    }

    private struct Closed: Error {}
    private struct State {
        var messages: [Message] = []
        var inbox: [String] = []
        var waiter: CheckedContinuation<String, any Error>?
        var isClosed = false
    }

    private let state = Mutex(State())
    private let server: ScriptedScribeServer

    init(server: ScriptedScribeServer) { self.server = server }

    var messages: [Message] { state.withLock { $0.messages } }

    func open() {}

    func send(_ text: String) async throws {
        let body = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any]
        let audio = Data(base64Encoded: body?["audio_base_64"] as? String ?? "") ?? Data()
        let message = Message(byteCount: audio.count, commit: body?["commit"] as? Bool ?? false)
        let isClosed = state.withLock { state in
            if !state.isClosed { state.messages.append(message) }
            return state.isClosed
        }
        if isClosed { throw Closed() }
        server.received(message, on: self)
    }

    func receive() async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            let result: Result<String, any Error>? = state.withLock { state in
                if !state.inbox.isEmpty { return .success(state.inbox.removeFirst()) }
                if state.isClosed { return .failure(Closed()) }
                state.waiter = continuation
                return nil
            }
            if let result { continuation.resume(with: result) }
        }
    }

    func deliver(_ message: String) {
        let waiter = state.withLock { state -> CheckedContinuation<String, any Error>? in
            guard !state.isClosed else { return nil }
            defer { state.waiter = nil }
            if state.waiter == nil { state.inbox.append(message) }
            return state.waiter
        }
        waiter?.resume(returning: message)
    }

    func close() {
        let waiter = state.withLock { state -> CheckedContinuation<String, any Error>? in
            state.isClosed = true
            defer { state.waiter = nil }
            return state.waiter
        }
        waiter?.resume(throwing: Closed())
    }
}
#endif
