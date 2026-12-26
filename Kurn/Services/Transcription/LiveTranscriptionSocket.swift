//
//  LiveTranscriptionSocket.swift
//  Kurn
//
//  The WebSocket a cloud live transcription runs over, behind a protocol so the
//  engine is tested without a network.
//

import Foundation
import KurnCore

protocol LiveTranscriptionSocket: Sendable {
    func open()
    func send(_ message: String) async throws
    func receive() async throws -> String
    /// Ends the connection; a pending `receive` throws.
    func close()
}

/// One `URLSessionWebSocketTask`. The request comes from `CloudLiveTranscription`,
/// which validated its address and applied the network policy.
final class URLSessionLiveSocket: LiveTranscriptionSocket {
    private let task: URLSessionWebSocketTask

    init(request: URLRequest) {
        task = URLSession.shared.webSocketTask(with: request)
        task.delegate = RedirectRefusal()
    }

    func open() { task.resume() }

    func send(_ message: String) async throws { try await task.send(.string(message)) }

    func receive() async throws -> String {
        switch try await task.receive() {
        case .string(let text): return text
        case .data(let data): return String(bytes: data, encoding: .utf8) ?? ""
        @unknown default: return ""
        }
    }

    func close() {
        task.cancel(with: .normalClosure, reason: nil)
    }
}

/// The request carries the provider's key, so it goes only where it was addressed.
private final class RedirectRefusal: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
