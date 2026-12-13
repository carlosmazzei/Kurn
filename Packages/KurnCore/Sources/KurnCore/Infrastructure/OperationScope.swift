//
//  OperationScope.swift
//  KurnCore
//
//  OF1: one call for "this operation started, reached a step, ended". It owns
//  the `OperationID`, so the unified log, the durable operation log and the
//  reliability store all show the same run under the same ID (they are the
//  sinks of `ReliabilityLog`), and it measures the elapsed time, so a call site
//  cannot forget either. Content-free like `ReliabilityEvent`: the operation and
//  stage names are fixed strings, `subject` an opaque reference and `code` a
//  fixed diagnostic code.
//

import Foundation

public struct OperationScope: Sendable {
    public let operation: String
    public let id: OperationID
    public let subject: String?
    private let startedAt: Date
    private let clock: @Sendable () -> Date

    /// Records the `started` event and returns the scope to step and end.
    public static func begin(
        _ operation: String, id: OperationID = OperationID(), subject: String? = nil,
        clock: @escaping @Sendable () -> Date = { Date() }
    ) -> OperationScope {
        let scope = OperationScope(operation: operation, id: id, subject: subject, startedAt: clock(), clock: clock)
        scope.emit(.started, stage: "", code: nil, elapsed: nil)
        return scope
    }

    private init(operation: String, id: OperationID, subject: String?, startedAt: Date, clock: @escaping @Sendable () -> Date) {
        self.operation = operation
        self.id = id
        self.subject = subject
        self.startedAt = startedAt
        self.clock = clock
    }

    /// Seconds since `begin`.
    public var elapsed: TimeInterval { max(0, clock().timeIntervalSince(startedAt)) }

    /// A named stage reached (`started` with a stage), e.g. `provider`.
    public func step(_ stage: String) {
        emit(.started, stage: stage, code: nil, elapsed: elapsed)
    }

    public func succeed(stage: String = "") {
        emit(.succeeded, stage: stage, code: nil, elapsed: elapsed)
    }

    /// `code` is a fixed diagnostic code (`AppError.logCode`, `publicLogCode`).
    public func fail(code: String, stage: String = "") {
        emit(.failed, stage: stage, code: code, elapsed: elapsed)
    }

    public func cancel(code: String? = nil, stage: String = "") {
        emit(.cancelled, stage: stage, code: code, elapsed: elapsed)
    }

    /// A deferral or a skipped run (nothing to do, not allowed now): it ended
    /// cleanly but did not do the work, and `code` says why.
    public func skip(code: String, stage: String = "") {
        emit(.cancelled, stage: stage, code: code, elapsed: elapsed)
    }

    private func emit(_ outcome: ReliabilityEvent.Outcome, stage: String, code: String?, elapsed: TimeInterval?) {
        ReliabilityLog.record(ReliabilityEvent(
            operationID: id, operation: operation, stage: stage, outcome: outcome,
            elapsedSeconds: elapsed, code: code, recordedAt: clock(), subject: subject
        ))
    }
}
