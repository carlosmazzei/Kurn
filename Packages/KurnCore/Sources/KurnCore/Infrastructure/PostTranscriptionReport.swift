//
//  PostTranscriptionReport.swift
//  KurnCore
//
//  OF2.3: what the best-effort work after a transcription did, one result per
//  step, so the recording can show "Title ✓ Indexed ✓ Page ✗" and keep it until
//  the person has seen it, instead of a spinner that disappears. Pure and
//  content-free: steps are a closed vocabulary and reasons are fixed codes.
//

import Foundation

/// The enrichment steps that follow a transcript, in the order they run.
public enum PostTranscriptionStep: String, CaseIterable, Sendable {
    case title
    case index
    case page
    case knowledge
}

/// One step's result. A step the person never turned on has no entry at all.
public enum PostTranscriptionResult: Equatable, Sendable {
    case running
    case done
    case upToDate
    /// Did not run, for a closed reason (`OperationSkipReason.code`).
    case skipped(code: String)
    case failed(code: String)
    case cancelled

    /// True when the person has something to read or do about it.
    public var needsAttention: Bool {
        switch self {
        case .failed: true
        case .skipped(let code): !OperationSkipReason(code: code).isBenign
        default: false
        }
    }

    public var isFinished: Bool {
        if case .running = self { return false }
        return true
    }
}

/// The per-recording result line. A value type: the coordinator replaces it as
/// steps finish and the view only renders it.
public struct PostTranscriptionReport: Equatable, Sendable {
    public static let operation = "post_transcription"

    public private(set) var results: [PostTranscriptionStep: PostTranscriptionResult]
    /// Set once the person has opened or dismissed the line; a report with
    /// something to read is kept until then.
    public private(set) var isSeen: Bool
    /// Set once a failure reached the completion capsule, so it appears once.
    public private(set) var announcedFailures: Bool

    public init(
        results: [PostTranscriptionStep: PostTranscriptionResult] = [:],
        isSeen: Bool = false,
        announcedFailures: Bool = false
    ) {
        self.results = results
        self.isSeen = isSeen
        self.announcedFailures = announcedFailures
    }

    public mutating func record(_ result: PostTranscriptionResult, for step: PostTranscriptionStep) {
        results[step] = result
        // New work after the person looked is news again.
        if result.needsAttention || !result.isFinished { isSeen = false }
    }

    public mutating func markSeen() { isSeen = true }

    /// Entries in running order, only the steps that were attempted.
    public var entries: [(step: PostTranscriptionStep, result: PostTranscriptionResult)] {
        PostTranscriptionStep.allCases.compactMap { step in results[step].map { (step, $0) } }
    }

    public var isRunning: Bool { results.values.contains { !$0.isFinished } }

    public var failures: [(step: PostTranscriptionStep, code: String)] {
        entries.compactMap { entry in
            switch entry.result {
            case .failed(let code): (entry.step, code)
            case .skipped(let code) where entry.result.needsAttention: (entry.step, code)
            default: nil
            }
        }
    }

    public var needsAttention: Bool { entries.contains { $0.result.needsAttention } }

    /// The line stays while something runs, or has something to read that the
    /// person has not seen. Nothing attempted shows no line.
    public var isVisible: Bool {
        if entries.isEmpty { return false }
        return isRunning || (needsAttention && !isSeen)
    }

    /// True once, when every step has finished and a failure has not yet been
    /// shown in the capsule. Calling `claimAnnouncement()` consumes it.
    public var hasUnannouncedFailure: Bool {
        !isRunning && needsAttention && !announcedFailures
    }

    public mutating func claimAnnouncement() -> Bool {
        guard hasUnannouncedFailure else { return false }
        announcedFailures = true
        return true
    }

    /// The report as one outcome for the shared banner and the logs: nothing
    /// attempted is `nil`; all done reads as succeeded; all current as up to
    /// date; failures with some success as partial.
    public func outcome(operationID: OperationID? = nil, finishedAt: Date? = nil) -> OperationOutcome? {
        guard !entries.isEmpty else { return nil }
        if let running = entries.first(where: { !$0.result.isFinished }) {
            let finished = entries.filter { $0.result.isFinished }.count
            return OperationOutcome(
                operation: Self.operation,
                state: .running(step: running.step.rawValue, completed: finished, total: entries.count),
                operationID: operationID, finishedAt: finishedAt
            )
        }
        var tally = OperationOutcome.Tally()
        for entry in entries {
            switch entry.result {
            case .done: tally.done += 1
            case .upToDate: break
            case .cancelled: tally.skipped += 1
            case .skipped(let code):
                if OperationSkipReason(code: code).isBenign { break }
                tally.skipped += 1
                tally.addReason(code)
            case .failed(let code):
                tally.failed += 1
                tally.addReason(code)
            case .running: break
            }
        }
        return .batch(Self.operation, tally: tally, operationID: operationID, finishedAt: finishedAt)
    }
}
