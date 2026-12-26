import Foundation
import KurnKnowledge

/// What Settings → Knowledge shows for the stored backfill: where it stands in words and which actions it offers.
/// Pure, so the wording and the choice of buttons are tested outside the view.
struct KnowledgeBackfillBatchStatus: Equatable {
    enum State: Equatable { case running, paused, finished, unreadable }
    enum Action: String, Equatable { case pause, resume, cancel, retry, dismiss }

    let state: State
    let processed: Int
    let total: Int
    /// Meetings a finished batch left undone.
    var retryCount = 0

    init?(batch: KnowledgeBackfillBatch?, storageFailed: Bool) {
        if storageFailed, batch?.isActive != false {
            self.init(state: .unreadable, processed: batch?.processed ?? 0, total: batch?.total ?? 0)
            return
        }
        guard let batch else { return nil }
        let state: State = switch batch.phase {
        case .running: .running
        case .paused: .paused
        case .finished: .finished
        }
        self.init(state: state, processed: batch.processed, total: batch.total)
        retryCount = batch.retryIDs.count
    }

    private init(state: State, processed: Int, total: Int) {
        self.state = state
        self.processed = processed
        self.total = total
    }

    /// The meetings are counted as they get a result, so a resend of the same meeting never moves the count back.
    var fraction: Double { total == 0 ? 0 : Double(processed) / Double(total) }

    var headline: String {
        switch state {
        case .running: String(format: Self.text("batch_running"), processed, total)
        case .paused: String(format: Self.text("batch_paused"), processed, total)
        case .finished: Self.text("batch_finished")
        case .unreadable: Self.text("batch_unreadable")
        }
    }

    /// "This meeting: 1:12 · about 35 min left"; nil while no meeting is being compiled. Once paused, only the meeting
    /// in progress still counts.
    func timing(_ pace: KnowledgeBatchPace, at now: Date) -> String? {
        guard state == .running || state == .paused, let elapsed = pace.elapsed(at: now) else { return nil }
        let meeting = String(format: Self.text("batch_elapsed"), elapsed.clockDisplay)
        guard state == .running, let left = pace.remaining(meetings: total - processed, at: now) else { return meeting }
        return meeting + " · " + String(format: Self.text("batch_remaining"), Self.approximate(left))
    }

    /// Whole minutes, in fives past ten: more would claim a precision the estimate does not have.
    static func approximate(_ seconds: TimeInterval) -> String {
        let minutes = max(1, (seconds / 60).rounded(.up))
        let shown = minutes <= 10 ? minutes : (minutes / 5).rounded(.up) * 5
        return Duration.seconds(shown * 60).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }

    /// While it runs, the person learns it does not need the screen open.
    var hint: String? { state == .running ? Self.text("batch_waiting") : nil }

    var actions: [Action] {
        switch state {
        case .running: [.pause, .cancel]
        case .paused: [.resume, .cancel]
        case .finished: retryCount > 0 ? [.retry, .dismiss] : [.dismiss]
        case .unreadable: [.dismiss]
        }
    }

    func title(_ action: Action) -> String {
        let title = Self.text("batch_" + action.rawValue)
        return action == .retry ? String(format: title, retryCount) : title
    }

    private static func text(_ key: String) -> String {
        NSLocalizedString("knowledge.settings." + key, comment: "Knowledge backfill status")
    }
}
