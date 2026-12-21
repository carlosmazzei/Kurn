import Foundation
import KurnKnowledge

/// What Settings → Knowledge shows for the stored backfill: where it stands in words and which actions it offers.
/// Pure, so the wording and the choice of buttons are tested outside the view.
struct KnowledgeBackfillBatchStatus: Equatable {
    enum State: Equatable { case running, paused, finished, unreadable }
    enum Action: String, Equatable { case pause, resume, cancel, dismiss }

    let state: State
    let processed: Int
    let total: Int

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

    /// While it runs, the person learns it does not need the screen open.
    var hint: String? { state == .running ? Self.text("batch_waiting") : nil }

    var actions: [Action] {
        switch state {
        case .running: [.pause, .cancel]
        case .paused: [.resume, .cancel]
        case .finished, .unreadable: [.dismiss]
        }
    }

    static func title(_ action: Action) -> String { text("batch_" + action.rawValue) }

    private static func text(_ key: String) -> String {
        NSLocalizedString("knowledge.settings." + key, comment: "Knowledge backfill status")
    }
}
