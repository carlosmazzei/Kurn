import AgentHarness
import Foundation
import KurnCore
import Synchronization

actor ChatAgentModel: AgentModel {
    enum Failure: Error { case provider, exhausted }
    let responses: [AgentTurnResponse]
    let pauseAt: Int?
    let appError: AppError?
    let fails: Bool
    private(set) var requests: [AgentTurnRequest] = []
    private(set) var wasCancelled = false

    init(_ responses: [AgentTurnResponse] = [], pauseAt: Int? = nil, appError: AppError? = nil, fails: Bool = false) {
        self.responses = responses
        self.pauseAt = pauseAt
        self.appError = appError
        self.fails = fails
    }

    func streamTurn(_ request: AgentTurnRequest,
                    onEvent: @escaping @Sendable (AgentModelEvent) -> Void) async throws -> AgentTurnResponse {
        let index = requests.count
        requests.append(request)
        if let appError { throw appError }
        if fails { throw Failure.provider }
        guard responses.indices.contains(index) else { throw Failure.exhausted }
        let response = responses[index]
        onEvent(.textDelta(response.text))
        if pauseAt == index {
            do { try await ChatAgentCancellationPause().wait() }
            catch { wasCancelled = true; throw error }
        }
        return response
    }
}

/// A paused provider must remain pending until the test's cancellation action.
/// A wall-clock sleep can expire while the general suite starves the main
/// actor, turning a cancellation/recovery test into an unrelated success.
///
/// Tests that need the task to be parked first use `waitUntilRegistered()`: the
/// registration itself resumes them, so they neither poll nor race a deadline
/// that a starved runner can miss.
final class ChatAgentCancellationPause: Sendable {
    private struct Storage {
        var continuation: CheckedContinuation<Void, Error>?
        var cancelled = false
        var registrationWaiters: [CheckedContinuation<Void, Never>] = []
    }
    private let storage = Mutex(Storage())

    var hasWaiter: Bool { storage.withLock { $0.continuation != nil } }

    /// Returns once a task is parked in `wait()`, or at once when it already is or the pause was cancelled.
    /// Cancelling the caller releases it too, so a test that is cancelled (its time limit) never stays
    /// suspended here; this releases every pending registration waiter, which only tests use.
    /// `onEnqueued` runs once the caller is actually queued (not when it returns at once), so a test can
    /// order the next step after the waiter exists instead of racing it.
    func waitUntilRegistered(onEnqueued: (@Sendable () -> Void)? = nil) async {
        await withTaskCancellationHandler {
            await withCheckedContinuation { (waiter: CheckedContinuation<Void, Never>) in
                let ready = storage.withLock { value -> Bool in
                    if value.continuation != nil || value.cancelled { return true }
                    value.registrationWaiters.append(waiter)
                    return false
                }
                if ready { waiter.resume(); return }
                onEnqueued?()
                // A cancel that landed before the waiter was queued found nobody to release.
                if Task.isCancelled { releaseRegistrationWaiters() }
            }
        } onCancel: {
            releaseRegistrationWaiters()
        }
    }

    private func releaseRegistrationWaiters() {
        let waiters = storage.withLock { value -> [CheckedContinuation<Void, Never>] in
            let pending = value.registrationWaiters
            value.registrationWaiters = []
            return pending
        }
        for waiter in waiters { waiter.resume() }
    }

    func wait() async throws {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let (cancelled, waiters) = storage.withLock { value -> (Bool, [CheckedContinuation<Void, Never>]) in
                    if value.cancelled { return (true, []) }
                    value.continuation = continuation
                    let waiters = value.registrationWaiters
                    value.registrationWaiters = []
                    return (false, waiters)
                }
                if cancelled { continuation.resume(throwing: CancellationError()) }
                for waiter in waiters { waiter.resume() }
            }
        } onCancel: {
            cancel()
        }
    }

    func cancel() {
        let (continuation, waiters) = storage.withLock { value -> (CheckedContinuation<Void, Error>?, [CheckedContinuation<Void, Never>]) in
            value.cancelled = true
            let result = (value.continuation, value.registrationWaiters)
            value.continuation = nil
            value.registrationWaiters = []
            return result
        }
        continuation?.resume(throwing: CancellationError())
        for waiter in waiters { waiter.resume() }
    }
}

func chatAgentCall(_ name: String, arguments: JSONValue = .object([:]), id: String = UUID().uuidString) throws -> AgentToolCall {
    AgentToolCall(id: id, name: name, arguments: .null, rawArguments: try arguments.encodedString())
}
