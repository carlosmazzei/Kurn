import Foundation

/// Turns the closed code a Wiki / Knowledge job stopped with into a sentence a
/// person can act on. The codes come from the queue, the canonical writer and
/// the extraction pipeline (`KnowledgeJobDeferred.Reason`, `KnowledgeStoreError`,
/// `KnowledgeExtractionError`, …); every one of them is a fixed snake-case
/// word, never free text, so it is safe to show and to log.
///
/// A code this table does not know still reads as a failure *with its code*
/// (`.other`), never as an unexplained "deferred" or "failed": the person and a
/// log export both keep something to search for.
public enum KnowledgeFailureReason: Equatable, Sendable {
    /// A cloud request was already in flight when the run stopped, so it is
    /// never replayed on its own: the next attempt must be asked for.
    case retryRequired
    case interrupted
    case cancelling
    case sourceNotReady
    /// The meeting, provider, privacy settings or pipeline changed while the
    /// work was running, so the result was not used.
    case changedMeanwhile
    case sourceMissing
    /// The model answered, but its reply failed a validation step.
    case replyUnusable(code: String)
    /// The transcript does not fit the model, even in blocks.
    case tooLarge
    /// The result could not be saved.
    case storage(code: String)
    case other(code: String)

    public init(code: String) {
        switch code {
        case "explicit_retry_required": self = .retryRequired
        case "interrupted": self = .interrupted
        case "cancelled", "user_cancelled", "knowledge_cancelled_job", "queue_cancel_failed": self = .cancelling
        case "source_not_ready", "knowledge_source_not_ready": self = .sourceNotReady
        case "source_changed", "provider_changed", "policy_changed", "pipeline_changed",
             "knowledge_source_changed", "knowledge_policy_changed", "knowledge_stale_revision",
             "knowledge_obsolete_job", "stale_preview":
            self = .changedMeanwhile
        case "source_deleted", "knowledge_source_missing": self = .sourceMissing
        case "invalid_json", "invalid_schema", "unsupported_version", "duplicate_reference",
             "unknown_reference", "invalid_assertion", "invalid_evidence", "invalid_date",
             "invalid_coverage", "response_too_large", "incomplete_coverage",
             "knowledge_incomplete_coverage", "knowledge_invalid_compilation":
            self = .replyUnusable(code: code)
        case "segment_exceeds_budget", "request_limit": self = .tooLarge
        case "queue_storage_failed", "knowledge_queue_persistence_failed",
             "unreadable_knowledge_checkpoint", "unsupported_knowledge_checkpoint",
             "stale_knowledge_lease", "knowledge_corrupted_provenance",
             "knowledge_unsupported_provenance_version", "knowledge_invalid_job":
            self = .storage(code: code)
        default: self = .other(code: code)
        }
    }

    /// Whether trying again can plausibly work without changing a setting.
    public var isRetryable: Bool {
        switch self {
        case .retryRequired, .interrupted, .cancelling, .sourceNotReady, .changedMeanwhile,
             .replyUnusable, .storage:
            true
        case .sourceMissing, .tooLarge, .other:
            false
        }
    }

    /// The localization key and the code to substitute for its `%@`, if any.
    public var localization: (key: String, argument: String?) {
        switch self {
        case .retryRequired: ("knowledge.failure.retry_required", nil)
        case .interrupted: ("knowledge.failure.interrupted", nil)
        case .cancelling: ("knowledge.failure.cancelling", nil)
        case .sourceNotReady: ("knowledge.failure.source_not_ready", nil)
        case .changedMeanwhile: ("knowledge.failure.changed", nil)
        case .sourceMissing: ("knowledge.failure.source_missing", nil)
        case .replyUnusable(let code): ("knowledge.failure.reply_unusable", code)
        case .tooLarge: ("knowledge.failure.too_large", nil)
        case .storage(let code): ("knowledge.failure.storage", code)
        case .other(let code): ("knowledge.failure.other", code)
        }
    }

    public var message: String {
        let (key, argument) = localization
        let format = NSLocalizedString(key, comment: "Why a Wiki or Knowledge update stopped")
        guard let argument else { return format }
        return String(format: format, argument)
    }

    public static func message(forCode code: String) -> String {
        KnowledgeFailureReason(code: code).message
    }
}
