import Foundation
import KurnCore
import KurnKnowledge

/// The one-line state Settings → Knowledge leads with: whether Knowledge is working, waiting for the next transcription,
/// paused or off. Pure, so the wording a person reads first is decided and tested outside the view.
enum KnowledgeSettingsStatus: Equatable {
    case off
    case running(done: Int, total: Int)
    case paused
    case automatic
    case manual

    init(enabled: Bool, controls: KnowledgeControls?, progress: KnowledgeBackfillProgress?) {
        guard enabled, let controls else { self = .off; return }
        if let progress, progress.isRunning {
            self = .running(done: progress.completed + progress.deferred + progress.failed, total: progress.total)
        } else if controls.isPaused {
            self = .paused
        } else {
            self = controls.automaticCompilation ? .automatic : .manual
        }
    }

    /// Localization key under `knowledge.settings.`.
    var key: String {
        switch self {
        case .off: "status_off"
        case .running: "status_running"
        case .paused: "status_paused"
        case .automatic: "status_automatic"
        case .manual: "status_manual"
        }
    }

    var systemImage: String {
        switch self {
        case .off: "power"
        case .running: "arrow.triangle.2.circlepath"
        case .paused: "pause.circle"
        case .automatic, .manual: "checkmark.circle"
        }
    }

    var isRunning: Bool {
        if case .running = self { return true }
        return false
    }

    var text: String {
        let format = NSLocalizedString("knowledge.settings." + key, comment: "Knowledge settings status")
        if case let .running(done, total) = self { return String(format: format, done, total) }
        return format
    }
}
