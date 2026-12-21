//
//  WikiGenerationOutcome.swift
//  Kurn
//
//  How one wiki generation ended, split out of `WikiCoordinator` (which names
//  it `WikiCoordinator.GenerationOutcome`), with what it means for the
//  post-transcription line and the person-facing outcome.
//

import Foundation
import KurnCore

/// How one `generate` call ended (OF0). `skipped` used to cover four different
/// things; the closed cases say whether nothing was needed, nothing was
/// eligible, the queue held the work, or it failed.
enum WikiGenerationOutcome: Equatable {
    case generated
    /// The article already matches its transcript and generator.
    case upToDate
    case notEligible(OperationSkipReason)
    /// The queue holds the work for a closed reason (`KnowledgeJobDeferred.Reason`).
    case deferred(code: String)
    case failed(code: String)

    /// The enrichment line's result for this outcome (OF2.3).
    var postTranscriptionResult: PostTranscriptionResult {
        switch self {
        case .generated: .done
        case .upToDate: .upToDate
        case .notEligible(let reason): .skipped(code: reason.code)
        case .deferred(let code): .skipped(code: code)
        case .failed(let code): .failed(code: code)
        }
    }

    var isFailure: Bool {
        if case .failed = self { return true }
        return false
    }

    /// The person-facing result, for the presentation layer.
    func operationOutcome(operation: String, operationID: OperationID? = nil, at date: Date = Date()) -> OperationOutcome {
        switch self {
        case .generated: OperationOutcome(operation: operation, state: .succeeded, operationID: operationID, finishedAt: date)
        case .upToDate: OperationOutcome(operation: operation, state: .upToDate, operationID: operationID, finishedAt: date)
        case .notEligible(let reason):
            OperationOutcome.skipped(operation, reason: reason, operationID: operationID, finishedAt: date)
        case .deferred(let code): OperationOutcome(operation: operation, state: .skipped(code: code), operationID: operationID, finishedAt: date)
        case .failed(let code): OperationOutcome(operation: operation, state: .failed(code: code), operationID: operationID, finishedAt: date)
        }
    }
}
