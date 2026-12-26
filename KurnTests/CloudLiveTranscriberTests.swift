//
//  CloudLiveTranscriberTests.swift
//  KurnTests
//
//  The cloud live transcriber over a scripted socket: what it sends, that a dropped
//  connection neither loses nor repeats speech, and when it gives up.
//

import AVFoundation
import Foundation
import KurnCore
import KurnProviders
import Synchronization
import Testing
@testable import Kurn

struct CloudLiveTranscriberTests {
    private static let wire = ScribeLiveWire(model: .scribeV2Realtime, language: .english)
    private static let timing = CloudLiveTranscriber.Timing(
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

    private static func engine(_ server: ScriptedSpeechServer) -> CloudLiveTranscriber {
        CloudLiveTranscriber(wire: wire, timing: timing) { server.connect() }
    }

    @Test func aRecordingIsSentAndItsTextReturned() async throws {
        let server = ScriptedSpeechServer(commits: ["Good morning."])
        let engine = Self.engine(server)
        try await engine.connect()
        for _ in 0..<4 {
            try await engine.transcribe(Self.buffer())
        }
        #expect(try await engine.finish() == "Good morning.")

        // Four seconds resampled to 16 kHz, plus the closing silence.
        #expect(abs(server.receivedDuration(connection: 1) - 4.5) < 0.1)
        #expect(server.connectionCount == 1)
    }

    @Test func aDroppedConnectionIsContinuedWithTheHeldAudio() async throws {
        let server = ScriptedSpeechServer(commits: ["Everything."])
        let engine = Self.engine(server)
        try await engine.connect()
        try await engine.transcribe(Self.buffer(seconds: 3))
        server.dropConnection()
        try await engine.transcribe(Self.buffer(seconds: 2))

        #expect(try await engine.finish() == "Everything.")

        #expect(server.connectionCount == 2)
        #expect(abs(server.receivedDuration(connection: 2) - 5.5) < 0.1)
    }

    @Test func partialTextReachesTheCallback() async throws {
        let server = ScriptedSpeechServer(commits: ["Hello there."], partial: "Hello")
        let engine = Self.engine(server)
        let box = TextLog()
        await engine.onText { box.append($0) }
        try await engine.connect()
        try await engine.transcribe(Self.buffer())
        _ = try await engine.finish()
        #expect(box.texts.contains("Hello"))
        #expect(box.texts.last == "Hello there.")
    }

    @Test func aRefusedKeyStopsWithoutRetrying() async throws {
        let server = ScriptedSpeechServer(commits: [], greeting: #"{"message_type":"auth_error","error":"no"}"#)
        let engine = Self.engine(server)
        await #expect(throws: LiveTranscriptionStopped.self) { try await engine.connect() }
        await #expect(throws: LiveTranscriptionStopped.self) { try await engine.transcribe(Self.buffer()) }
        await #expect(throws: LiveTranscriptionStopped.self) { try await engine.finish() }
        #expect(server.connectionCount == 1)
    }

    @Test func aServerThatStaysAwayIsGivenUp() async throws {
        let server = ScriptedSpeechServer(commits: [])
        let engine = Self.engine(server)
        try await engine.connect()
        server.goAway()
        await #expect(throws: LiveTranscriptionStopped.self) {
            for _ in 0..<40 {
                try await engine.transcribe(Self.buffer())
            }
        }
        #expect(server.connectionCount <= CloudLiveTranscriber.maximumFailures + 1)
    }

    @Test func aServerThatNeverGreetsIsLeft() async throws {
        let server = ScriptedSpeechServer(commits: [], greeting: nil)
        var timing = Self.timing
        timing.greeting = .milliseconds(20)
        let engine = CloudLiveTranscriber(wire: Self.wire, timing: timing) { server.connect() }
        await #expect(throws: (any Error).self) { try await engine.connect() }
    }

    @Test func anotherProvidersWireNeedsNothingElse() async throws {
        let server = ScriptedSpeechServer(commits: ["Hello there."], greeting: "hello", partial: "Hello", reply: { "\($0):\($1)" })
        let texts = TextLog()
        let transcriber = CloudLiveTranscriber(wire: PlainWire(), timing: Self.timing) { server.connect() }
        await transcriber.onText { texts.append($0) }
        try await transcriber.connect()
        try await transcriber.transcribe(Self.buffer())
        #expect(try await transcriber.finish() == "Hello there.")
        #expect(texts.texts.first?.hasPrefix("Hello") == true)
        #expect(server.sentTexts.first == "configure")
        // One second and the closing silence, at this provider's 8 kHz.
        #expect(abs(server.receivedDuration(connection: 1) - 0.75) < 0.05)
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

    @Test func openAIsAddressCarriesNoKey() throws {
        let keychain = LiveKeychain([AIProvider.openAI.keychainAccount: "secret"])
        let cloud = CloudLiveTranscription(provider: .openAI, model: .gptLiveTranscribe, transferPolicy: .wifiOnly)
        let request = try cloud.request(language: .portuguese, keychain: keychain)
        #expect(request.url?.absoluteString == "wss://api.openai.com/v1/realtime?intent=transcription")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer secret")
    }

    // MARK: - Through the service

    @MainActor
    @Test func theServiceKeepsTheCloudTextAndNamesItsEngine() async throws {
        let server = ScriptedSpeechServer(commits: ["Olá a todos."])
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
        let server = ScriptedSpeechServer(commits: [])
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
        let server = ScriptedSpeechServer(commits: ["Never."])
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
    private static func service(_ server: ScriptedSpeechServer) -> LiveTranscriptionService {
        LiveTranscriptionService(makeTranscriber: { _, _ in
            let engine = engine(server)
            try await engine.connect()
            return engine
        })
    }
}

/// A made-up provider: plain text messages, a session to configure, text sent in
/// pieces and another sample rate.
private struct PlainWire: LiveSpeechWire {
    let path = "live"
    let sampleRate = 8_000

    func headers(apiKey: String) -> [String: String] { ["Authorization": "Bearer \(apiKey)"] }
    func opening() -> [String] { ["configure"] }

    func encode(_ message: LiveSpeechMessage) throws -> [String] {
        let body: [String: Any] = ["audio_base_64": message.audio.base64EncodedString(), "commit": message.commit]
        return [String(bytes: try JSONSerialization.data(withJSONObject: body), encoding: .utf8) ?? ""]
    }

    func event(from message: String) -> LiveSpeechEvent {
        if message == "hello" { return .started }
        let parts = message.split(separator: ":", maxSplits: 1).map(String.init)
        switch parts.first {
        case "partial_transcript": return .addition(parts.last ?? "")
        case "committed_transcript": return .committed(parts.last ?? "")
        default: return .other
        }
    }
}

private final class TextLog: Sendable {
    private let state = Mutex<[String]>([])
    var texts: [String] { state.withLock { $0 } }
    func append(_ text: String) { state.withLock { $0.append(text) } }
}

/// Answers each commit with the next scripted text, across connections.
private final class ScriptedSpeechServer: Sendable {
    private struct State {
        var commits: [String]
        var sockets: [ScriptedSpeechSocket] = []
        var isAway = false
    }

    private let state: Mutex<State>
    private let greeting: String?
    private let partial: String?
    private let reply: @Sendable (String, String) -> String

    init(
        commits: [String],
        greeting: String? = #"{"message_type":"session_started","session_id":"s","config":{}}"#,
        partial: String? = nil,
        reply: @escaping @Sendable (String, String) -> String = { #"{"message_type":"\#($0)","text":"\#($1)"}"# }
    ) {
        state = Mutex(State(commits: commits))
        self.greeting = greeting
        self.partial = partial
        self.reply = reply
    }

    var connectionCount: Int { state.withLock { $0.sockets.count } }
    var sentTexts: [String] { state.withLock { $0.sockets }.flatMap(\.texts) }
    var receivedCommit: Bool { state.withLock { $0.sockets }.contains { $0.messages.contains(where: \.commit) } }

    func receivedDuration(connection: Int) -> TimeInterval {
        let socket = state.withLock { $0.sockets[connection - 1] }
        return Double(socket.messages.reduce(0) { $0 + $1.byteCount }) / 32_000
    }

    func connect() -> ScriptedSpeechSocket {
        let socket = ScriptedSpeechSocket(server: self)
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

    fileprivate func received(_ message: ScriptedSpeechSocket.Message, on socket: ScriptedSpeechSocket) {
        if let partial, !message.commit { socket.deliver(reply("partial_transcript", partial)) }
        guard message.commit else { return }
        let text = state.withLock { $0.commits.isEmpty ? "" : $0.commits.removeFirst() }
        socket.deliver(reply("committed_transcript", text))
    }
}

private final class ScriptedSpeechSocket: LiveTranscriptionSocket {
    struct Message: Sendable {
        let byteCount: Int
        let commit: Bool
    }

    private struct Closed: Error {}
    private struct State {
        var messages: [Message] = []
        var texts: [String] = []
        var inbox: [String] = []
        var waiter: CheckedContinuation<String, any Error>?
        var isClosed = false
    }

    private let state = Mutex(State())
    private let server: ScriptedSpeechServer

    init(server: ScriptedSpeechServer) { self.server = server }

    var messages: [Message] { state.withLock { $0.messages } }
    var texts: [String] { state.withLock { $0.texts } }

    func open() {}

    func send(_ text: String) async throws {
        state.withLock { $0.texts.append(text) }
        guard let body = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else { return }
        let audio = Data(base64Encoded: body["audio_base_64"] as? String ?? "") ?? Data()
        let message = Message(byteCount: audio.count, commit: body["commit"] as? Bool ?? false)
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
