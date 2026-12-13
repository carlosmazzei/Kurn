//
//  RecordingCompactionResult.swift
//  KurnCore
//
//  OF2.6: what a "Compact recordings" run did, as one value. The Storage
//  screen used to say "Recordings compacted — freed X" however the run ended,
//  including after a stop or a failure part-way. Pure and content-free.
//

import Foundation

public struct RecordingCompactionResult: Equatable, Sendable {
    public static let operation = "recording_compaction"

    public enum Stop: Equatable, Sendable {
        case none
        case cancelled
        case failed(code: String)
    }

    public enum Kind: Equatable, Sendable {
        /// No recording was above the target.
        case nothingToDo
        case complete
        /// Some were re-encoded and the run stopped before the rest.
        case stoppedEarly
        /// The run stopped before anything was re-encoded.
        case stoppedWithNothingDone
    }

    public let total: Int
    public let compacted: Int
    public let bytesFreed: Int64
    public let stop: Stop

    public init(total: Int, compacted: Int, bytesFreed: Int64, stop: Stop) {
        self.total = max(0, total)
        self.compacted = min(max(0, compacted), self.total)
        self.bytesFreed = max(0, bytesFreed)
        self.stop = stop
    }

    public var kind: Kind {
        if total == 0 { return .nothingToDo }
        if stop == .none, compacted == total { return .complete }
        return compacted == 0 ? .stoppedWithNothingDone : .stoppedEarly
    }

    /// The failure code to log and show, when the run ended on one.
    public var failureCode: String? {
        if case .failed(let code) = stop { return code }
        return nil
    }

    public func outcome(operationID: OperationID? = nil, finishedAt: Date? = nil) -> OperationOutcome {
        switch kind {
        case .nothingToDo:
            return OperationOutcome(operation: Self.operation, state: .upToDate, operationID: operationID, finishedAt: finishedAt)
        case .complete:
            return OperationOutcome(operation: Self.operation, state: .succeeded, operationID: operationID, finishedAt: finishedAt)
        case .stoppedWithNothingDone:
            let state: OperationOutcome.State = failureCode.map { .failed(code: $0) } ?? .cancelled
            return OperationOutcome(operation: Self.operation, state: state, operationID: operationID, finishedAt: finishedAt)
        case .stoppedEarly:
            var tally = OperationOutcome.Tally(done: compacted, skipped: total - compacted - (failureCode == nil ? 0 : 1))
            if let code = failureCode {
                tally.failed = 1
                tally.addReason(code)
            }
            return .batch(Self.operation, tally: tally, operationID: operationID, finishedAt: finishedAt)
        }
    }
}
