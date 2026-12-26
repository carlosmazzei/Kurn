import Foundation
import KurnCore

/// A Knowledge backfill the person confirmed, kept durably so that it survives the app leaving, being killed and being
/// opened again (CLAUDE.md, "Knowledge settings and explicit backfill"). It holds meeting IDs, closed codes and counts
/// only, never a title or source text. Pure: the app's runner asks it which meeting comes next and tells it what each
/// attempt came back with; the decisions (record, retry once, wait for a better moment, finish) are made here.
public struct KnowledgeBackfillBatch: Codable, Equatable, Sendable {
    public static let currentVersion = 1
    /// The operation name its report and log lines use.
    public static let operation = "knowledge_backfill"
    /// How many times one meeting's interrupted cloud request is sent again on its own. The request may already have
    /// reached the provider, so a second send can cost a second call; after this the meeting waits for Retry.
    public static let automaticCloudRetries = 1
    /// An interrupted on-device run sent nothing, so it is resumed more often, still bounded so a run that is always
    /// cut short ends instead of looping.
    public static let automaticLocalRetries = 3
    /// The most meetings one batch covers: a library's worth, never an unbounded list.
    public static let maximumMeetings = 2_000

    public enum Phase: String, Codable, Sendable {
        /// The runner takes the next meeting whenever the app may run Knowledge work.
        case running
        /// The person paused it; nothing is taken until they resume.
        case paused
        /// Every meeting has a result, or the batch was stopped or cancelled.
        case finished
    }

    public enum Selection: String, Codable, Sendable {
        /// Meetings the person picked after a preview.
        case selected
        /// Every meeting in the Knowledge scope with a transcript; those already current are passed over.
        case allMissing
    }

    /// The parts of the Knowledge controls a batch was confirmed under. Pausing or turning automatic updates on or off
    /// leaves it alone; another provider, another meeting scope or a reset ends it, because the person confirmed the
    /// batch (and its cost) for these.
    public struct Scope: Codable, Equatable, Sendable {
        public let providerID: String
        public let generation: String
        public let includedMeetingIDs: Set<UUID>?
        public let excludedMeetingIDs: Set<UUID>

        public init(_ controls: KnowledgeControls) {
            providerID = controls.providerID
            generation = controls.generation
            includedMeetingIDs = controls.includedMeetingIDs
            excludedMeetingIDs = controls.excludedMeetingIDs
        }
    }

    /// What one attempt at a meeting came back with, in the queue's closed codes.
    public enum Attempt: Equatable, Sendable {
        case completed
        case upToDate
        case deferred(code: String)
        case failed(code: String)
    }

    /// What the runner does after an attempt.
    public enum Step: Equatable, Sendable {
        /// Take the next meeting.
        case next
        /// Send the same meeting again now.
        case retry
        /// Stop for now: the app cannot run Knowledge work at the moment (in the background without a window, during
        /// a recording, while paused). The meeting stays first and is taken again at the next opportunity.
        case suspend
        /// Every meeting has a result.
        case finished
    }

    /// A deferral that means the request was cut short, not refused.
    public static let interruptionCodes: Set<String> = ["interrupted", "explicit_retry_required"]
    /// A deferral that says "not now": the meeting is kept for a better moment instead of being reported as skipped.
    public static let waitingCodes: Set<String> = ["background", "recording", "cancelled", "knowledge_paused", "provider_blocked"]

    public private(set) var version: Int
    public let id: UUID
    public let mode: Selection
    /// The explicit rebuild identity (`KnowledgeCompilationIdentity`) this batch compiles under, kept across retries.
    public let rebuildGeneration: UUID?
    public let scope: Scope
    /// Whether the provider is a cloud one, so a background window must ask for the network.
    public let usesNetwork: Bool
    public let createdAt: Date
    public private(set) var phase: Phase
    public private(set) var report: OperationBatchReport
    /// Automatic resends per meeting, bounded by `automaticCloudRetries` / `automaticLocalRetries`.
    public private(set) var interruptions: [UUID: Int]

    public enum Failure: Error, Equatable, Sendable { case empty, tooLarge, duplicate, unsupportedVersion, invalid }

    public init(id: UUID = UUID(), mode: Selection, meetingIDs: [UUID], rebuildGeneration: UUID?, controls: KnowledgeControls,
                usesNetwork: Bool, createdAt: Date = Date()) throws {
        guard !meetingIDs.isEmpty else { throw Failure.empty }
        guard meetingIDs.count <= Self.maximumMeetings else { throw Failure.tooLarge }
        guard Set(meetingIDs).count == meetingIDs.count else { throw Failure.duplicate }
        version = Self.currentVersion
        self.id = id
        self.mode = mode
        self.rebuildGeneration = rebuildGeneration
        scope = Scope(controls)
        self.usesNetwork = usesNetwork
        self.createdAt = createdAt
        phase = .running
        report = OperationBatchReport(operation: Self.operation, planned: meetingIDs)
        interruptions = [:]
    }

    public var meetingIDs: [UUID] { report.planned }
    public var total: Int { meetingIDs.count }
    public var processed: Int { report.processed }
    public var remaining: [UUID] { report.notReached }
    public var isActive: Bool { phase != .finished }
    /// The meeting the runner takes now, or nil when it should not take one.
    public var next: UUID? { phase == .running ? remaining.first : nil }

    /// Whether the controls still describe what the person confirmed.
    public func matches(_ controls: KnowledgeControls) -> Bool { Scope(controls) == scope }

    /// Records an attempt at `meetingID` and says what to do next. `canContinue` is whether the app may run Knowledge
    /// work right now; an interruption while it may not (the app went to the background) is resumed at the next
    /// opportunity rather than reported.
    public mutating func apply(_ attempt: Attempt, for meetingID: UUID, canContinue: Bool) -> Step {
        guard phase != .finished else { return .finished }
        guard remaining.contains(meetingID) else { return remaining.isEmpty ? finish() : .next }
        switch attempt {
        case .completed:
            report.record(.done, for: meetingID)
        case .upToDate:
            report.record(.upToDate, for: meetingID)
        case .failed(let code):
            report.record(.failed(code: code), for: meetingID)
        case .deferred(let code) where Self.interruptionCodes.contains(code):
            let limit = code == "explicit_retry_required" ? Self.automaticCloudRetries : Self.automaticLocalRetries
            let used = interruptions[meetingID, default: 0]
            if used < limit {
                interruptions[meetingID] = used + 1
                return canContinue ? .retry : .suspend
            }
            report.record(.skipped(code: code), for: meetingID)
        case .deferred(let code):
            if !canContinue || Self.waitingCodes.contains(code) { return .suspend }
            report.record(.skipped(code: code), for: meetingID)
        }
        return remaining.isEmpty ? finish() : .next
    }

    public mutating func pause() { if phase == .running { phase = .paused } }
    public mutating func resume() { if phase == .paused { phase = .running } }

    /// Ends the batch before every meeting was reached, for a closed reason.
    public mutating func stop(code: String) {
        guard phase != .finished else { return }
        report.stop(.failure(code: code))
        phase = .finished
    }

    public mutating func cancel() {
        guard phase != .finished else { return }
        report.stop(.cancelled)
        phase = .finished
    }

    /// What "Try again" takes: nothing while the batch can still reach a meeting by itself.
    public var retryIDs: [UUID] { phase == .finished ? report.retryIDs : [] }

    /// A meeting a finished batch left undone was compiled afterwards (the queue tries a failed job again on its own).
    public mutating func settle(_ meetingID: UUID) {
        guard phase == .finished else { return }
        report.settle(meetingID)
    }

    /// The batch as stored, refused when it is from a newer version or does not hold together.
    public func validated() throws -> Self {
        guard version == Self.currentVersion else { throw Failure.unsupportedVersion }
        let planned = Set(meetingIDs)
        guard !meetingIDs.isEmpty, meetingIDs.count <= Self.maximumMeetings, planned.count == meetingIDs.count,
              report.operation == Self.operation, report.items.allSatisfy({ planned.contains($0.id) }),
              Set(report.items.map(\.id)).count == report.items.count,
              interruptions.keys.allSatisfy(planned.contains), interruptions.values.allSatisfy({ $0 >= 0 && $0 <= 16 }),
              phase == .finished || report.stop == nil else {
            throw Failure.invalid
        }
        return self
    }

    private mutating func finish() -> Step {
        phase = .finished
        return .finished
    }
}
