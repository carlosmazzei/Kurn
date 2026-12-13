//
//  OperationOutcome.swift
//  KurnCore
//
//  OF0: what a person is told about an operation that ran, as one value. A
//  coordinator publishes it; one presentation layer renders it (status row,
//  completion capsule, haptic, VoiceOver announcement), so a new operation
//  cannot forget any of them. Pure and content-free: operation and step names
//  are fixed vocabulary, reasons are closed codes, nothing here is meeting text.
//

import Foundation

/// Why an operation did not run (or did not need to), as a closed vocabulary.
/// `WikiCoordinator.GenerationOutcome.skipped` used to cover all of these, so a
/// caller could not tell "nothing to do" from "you have to act".
public enum OperationSkipReason: Equatable, Sendable {
    /// The result already matches its source; nothing was sent anywhere.
    case upToDate
    case featureOff
    case noTranscript
    /// A cloud send needs a permission the person has not given.
    case cloudReviewRequired
    /// Only on-device work was asked for and the provider is not on-device.
    case localOnlyMismatch
    case alreadyRunning
    /// Anything else, kept with its fixed code so it stays searchable.
    case other(code: String)

    public init(code: String) {
        switch code {
        case "up_to_date": self = .upToDate
        case "feature_disabled", "feature_off": self = .featureOff
        case "no_transcript": self = .noTranscript
        case "cloud_review_required": self = .cloudReviewRequired
        case "local_only_mismatch": self = .localOnlyMismatch
        case "already_running": self = .alreadyRunning
        default: self = .other(code: code)
        }
    }

    public var code: String {
        switch self {
        case .upToDate: "up_to_date"
        case .featureOff: "feature_disabled"
        case .noTranscript: "no_transcript"
        case .cloudReviewRequired: "cloud_review_required"
        case .localOnlyMismatch: "local_only_mismatch"
        case .alreadyRunning: "already_running"
        case .other(let code): code
        }
    }

    /// True when nothing is wrong and nothing is asked of the person.
    public var isBenign: Bool {
        switch self {
        case .upToDate, .alreadyRunning: true
        default: false
        }
    }
}

/// The result of one run, or its progress while it runs.
public struct OperationOutcome: Equatable, Sendable {
    /// What a batch did, kept so a partial result can say how much worked.
    public struct Tally: Equatable, Sendable {
        public var done: Int
        public var skipped: Int
        public var failed: Int
        /// Distinct reason codes, in first-seen order, at most `maximumReasons`.
        public private(set) var reasons: [String]

        public static let maximumReasons = 5

        public init(done: Int = 0, skipped: Int = 0, failed: Int = 0, reasons: [String] = []) {
            self.done = max(0, done)
            self.skipped = max(0, skipped)
            self.failed = max(0, failed)
            self.reasons = []
            for code in reasons { addReason(code) }
        }

        public var total: Int { done + skipped + failed }

        public mutating func addReason(_ code: String) {
            let cleaned = OperationLogRecord.sanitize(code, limit: 64)
            guard !cleaned.isEmpty, !reasons.contains(cleaned), reasons.count < Self.maximumReasons else { return }
            reasons.append(cleaned)
        }
    }

    public enum State: Equatable, Sendable {
        case running(step: String?, completed: Int?, total: Int?)
        case succeeded
        case upToDate
        case partial(Tally)
        /// Nothing ran, for a closed reason (`OperationSkipReason.code`).
        case skipped(code: String)
        case failed(code: String)
        case cancelled
    }

    public let operation: String
    public let state: State
    public let operationID: OperationID?
    public let finishedAt: Date?

    public init(operation: String, state: State, operationID: OperationID? = nil, finishedAt: Date? = nil) {
        self.operation = operation
        self.state = state
        self.operationID = operationID
        self.finishedAt = finishedAt
    }

    public var isRunning: Bool {
        if case .running = state { return true }
        return false
    }

    /// A finished batch is `succeeded` when nothing failed or was left out,
    /// `failed` when nothing worked and something failed, `partial` otherwise.
    /// A batch with nothing to do reads as up to date, not as a success.
    public static func batch(
        _ operation: String, tally: Tally, operationID: OperationID? = nil, finishedAt: Date? = nil
    ) -> OperationOutcome {
        let state: State
        if tally.failed == 0, tally.skipped == 0 {
            state = tally.done == 0 ? .upToDate : .succeeded
        } else if tally.done == 0, tally.failed > 0 {
            state = .failed(code: tally.reasons.first ?? "items_failed")
        } else {
            state = .partial(tally)
        }
        return OperationOutcome(operation: operation, state: state, operationID: operationID, finishedAt: finishedAt)
    }

    /// A single operation that did not run: "already current" reads as up to
    /// date, any other reason as a stop the person may need to act on.
    public static func skipped(
        _ operation: String, reason: OperationSkipReason, operationID: OperationID? = nil, finishedAt: Date? = nil
    ) -> OperationOutcome {
        let state: State = reason == .upToDate ? .upToDate : .skipped(code: reason.code)
        return OperationOutcome(operation: operation, state: state, operationID: operationID, finishedAt: finishedAt)
    }
}

/// How an outcome is worded and shown, with no view code: the app binds it.
public struct OperationOutcomePresentation: Sendable {
    public enum Tone: Equatable, Sendable { case progress, success, neutral, warning, error }

    public let tone: Tone
    /// Localization key of the headline; `argument` fills its `%@` if any.
    public let titleKey: String
    public let titleArgument: String?
    /// The first reason code worth explaining, if any (a view maps it with
    /// `OperationSkipReason`/`KnowledgeFailureReason`).
    public let detailCode: String?
    /// A warning or error stays on screen until dismissed and offers Details.
    public let staysOnScreen: Bool
    /// Success gets a haptic; warnings and errors get their own.
    public let hapticTone: Tone?
    public let progressFraction: Double?
    /// "N of M" for a running operation that knows both.
    public let progressCounts: (completed: Int, total: Int)?

    public init(_ outcome: OperationOutcome) {
        switch outcome.state {
        case .running(let step, let completed, let total):
            tone = .progress
            titleKey = step.map { "operation.step.\($0)" } ?? "operation.running"
            titleArgument = nil
            detailCode = nil
            staysOnScreen = false
            hapticTone = nil
            if let completed, let total, total > 0 {
                progressFraction = min(1, max(0, Double(completed) / Double(total)))
                progressCounts = (min(max(0, completed), total), total)
            } else {
                progressFraction = nil
                progressCounts = nil
            }
        case .succeeded:
            tone = .success
            titleKey = "operation.outcome.succeeded"
            titleArgument = nil
            detailCode = nil
            staysOnScreen = false
            hapticTone = .success
            progressFraction = nil
            progressCounts = nil
        case .upToDate:
            tone = .neutral
            titleKey = "operation.outcome.up_to_date"
            titleArgument = nil
            detailCode = nil
            staysOnScreen = false
            hapticTone = nil
            progressFraction = nil
            progressCounts = nil
        case .partial(let tally):
            tone = .warning
            titleKey = "operation.outcome.partial"
            titleArgument = "\(tally.done)/\(tally.total)"
            detailCode = tally.reasons.first
            staysOnScreen = true
            hapticTone = .warning
            progressFraction = nil
            progressCounts = nil
        case .skipped(let code):
            let benign = OperationSkipReason(code: code).isBenign
            tone = benign ? .neutral : .warning
            titleKey = "operation.outcome.not_run"
            titleArgument = nil
            detailCode = code
            staysOnScreen = !benign
            hapticTone = benign ? nil : .warning
            progressFraction = nil
            progressCounts = nil
        case .failed(let code):
            tone = .error
            titleKey = "operation.outcome.failed"
            titleArgument = nil
            detailCode = code
            staysOnScreen = true
            hapticTone = .error
            progressFraction = nil
            progressCounts = nil
        case .cancelled:
            tone = .neutral
            titleKey = "operation.outcome.cancelled"
            titleArgument = nil
            detailCode = nil
            staysOnScreen = false
            hapticTone = nil
            progressFraction = nil
            progressCounts = nil
        }
    }

    /// The seconds a transient capsule stays up; zero when it stays.
    public var displaySeconds: TimeInterval { staysOnScreen ? 0 : 4 }
}
