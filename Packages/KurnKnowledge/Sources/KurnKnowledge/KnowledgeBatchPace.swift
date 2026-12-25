import Foundation

/// How long a running backfill has spent on its meeting, and how long the rest may take. It lives with the runner and
/// is never stored: after a relaunch the estimate returns once a meeting has been compiled again.
public struct KnowledgeBatchPace: Equatable, Sendable {
    /// When the meeting being compiled was taken; nil while the runner has none.
    public private(set) var meetingStartedAt: Date?
    private var compiled = 0
    private var compiledSeconds: TimeInterval = 0

    public init() {}

    public mutating func begin(at now: Date) { meetingStartedAt = now }

    /// Only a compiled meeting says how long one takes: a current one is passed over at once, and a failed or
    /// interrupted one was cut short.
    public mutating func end(_ attempt: KnowledgeBackfillBatch.Attempt, at now: Date) {
        guard let start = meetingStartedAt else { return }
        meetingStartedAt = nil
        guard attempt == .completed else { return }
        compiled += 1
        compiledSeconds += max(0, now.timeIntervalSince(start))
    }

    /// Time on the current meeting, or nil when none is being compiled.
    public func elapsed(at now: Date) -> TimeInterval? {
        meetingStartedAt.map { max(0, now.timeIntervalSince($0)) }
    }

    /// The average compiled meeting times the ones left, the current one included; nil until one was compiled. It is
    /// high when some of those left turn out to be current already.
    public func remaining(meetings: Int, at now: Date) -> TimeInterval? {
        guard compiled > 0, meetings > 0, let elapsed = elapsed(at: now) else { return nil }
        let average = compiledSeconds / Double(compiled)
        return average * Double(meetings) - min(elapsed, average)
    }
}
