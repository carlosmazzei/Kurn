//
//  OperationBatchReport.swift
//  KurnCore
//
//  OF2: what a run over many items did, item by item, so the person can see
//  which ones worked, which did not and why, and retry only those. Pure and
//  content-free: items are opaque IDs and the reasons fixed codes; a title the
//  screen shows is looked up from the ID by the view, never stored here.
//  Codable so a durable batch (the Knowledge backfill) can keep its report
//  across launches; it holds nothing but those IDs and codes.
//

import Foundation

public struct OperationBatchReport: Codable, Equatable, Sendable {
    public enum Result: Codable, Equatable, Sendable {
        /// The item was processed and changed.
        case done
        /// The item already matched its source; nothing was needed.
        case upToDate
        /// Not processed, for a closed reason (`OperationSkipReason.code`).
        case skipped(code: String)
        case failed(code: String)
    }

    public struct Item: Codable, Equatable, Sendable {
        public let id: UUID
        public let result: Result
    }

    public enum Stop: Codable, Equatable, Sendable {
        case failure(code: String)
        case cancelled
    }

    public let operation: String
    public let planned: [UUID]
    public private(set) var items: [Item] = []
    public private(set) var stop: Stop?

    public init(operation: String, planned: [UUID]) {
        self.operation = operation
        self.planned = planned
    }

    public mutating func record(_ result: Result, for id: UUID) {
        items.append(Item(id: id, result: result))
    }

    /// An item the run left undone was finished later by other work: it counts as done and is no longer one to retry.
    public mutating func settle(_ id: UUID) {
        guard retryIDs.contains(id) else { return }
        items.removeAll { $0.id == id }
        items.append(Item(id: id, result: .done))
    }

    /// The run ended before reaching every planned item.
    public mutating func stop(_ reason: Stop) {
        stop = reason
    }

    public var processed: Int { items.count }

    public var notReached: [UUID] {
        let seen = Set(items.map(\.id))
        return planned.filter { !seen.contains($0) }
    }

    public var failures: [Item] {
        items.filter { if case .failed = $0.result { true } else { false } }
    }

    public var doneCount: Int { items.filter { $0.result == .done }.count }
    public var upToDateCount: Int { items.filter { $0.result == .upToDate }.count }

    public var skipped: [Item] {
        items.filter { if case .skipped = $0.result { true } else { false } }
    }

    /// What to try again: the failures, the items left for a reason the person
    /// can act on, and the ones never reached, in the order they were planned.
    public var retryIDs: [UUID] {
        let again = Set(failures.map(\.id))
            .union(skipped.filter { item in
                guard case .skipped(let code) = item.result else { return false }
                return !OperationSkipReason(code: code).isBenign
            }.map(\.id))
            .union(notReached)
        return planned.filter { again.contains($0) }
    }

    /// "Stopped after 4 of 12" when the run did not reach every item.
    public var stoppedAfter: (processed: Int, total: Int)? {
        guard stop != nil, !notReached.isEmpty else { return nil }
        return (processed, planned.count)
    }

    public var tally: OperationOutcome.Tally {
        var tally = OperationOutcome.Tally(done: doneCount, skipped: skipped.count + (stop == nil ? 0 : notReached.count),
                                           failed: failures.count)
        for item in items {
            switch item.result {
            case .failed(let code), .skipped(let code): tally.addReason(code)
            case .done, .upToDate: break
            }
        }
        return tally
    }

    /// One state for the whole run. A run the person stopped before anything
    /// happened is `cancelled`; one that stopped on a failure after some work
    /// is `partial`, and says how far it got through `stoppedAfter`.
    public func outcome(operationID: OperationID? = nil, finishedAt: Date? = nil) -> OperationOutcome {
        if case .cancelled? = stop, doneCount == 0, failures.isEmpty {
            return OperationOutcome(operation: operation, state: .cancelled, operationID: operationID, finishedAt: finishedAt)
        }
        return OperationOutcome.batch(operation, tally: tally, operationID: operationID, finishedAt: finishedAt)
    }
}
