import Foundation
import KurnCore
import KurnKnowledge

/// Host-authored intent. Source text and intermediate notes stay in the
/// protected store, never preferences or a loose task file.
struct KnowledgeQueuedWork: Codable, Sendable, Equatable {
    let key: String
    let kind: KnowledgeJobKind
    let meetingID: UUID
    let pipelineVersion: String
    let provider: AIProvider
    let model: String
    let sourceFingerprint: String
    let force: Bool
    let explicitlyRequested: Bool
    let generation: String
    var compilation: KnowledgeCompilationWork?
    /// The confirmed backfill (`KnowledgeBackfillBatch`) this work belongs to. Only such work may use a cloud provider
    /// in a background window, and it never counts against the automatic allowance. Optional, so rows written before
    /// it existed decode as work outside any batch.
    var batchID: UUID?

    static func extraction(snapshot: KnowledgeStoreSnapshot, provider: AIProvider, model: String,
                           rebuildGeneration: String? = nil, batchID: UUID? = nil) throws -> Self {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let configuration = try encoder.encode(provider)
        let generation = KnowledgeStoreRows.digest(try encoder.encode([
            KnowledgeStoreRows.digest(configuration), model, snapshot.policyRevisionKey, rebuildGeneration ?? "", "UTC"
        ]))
        let identity = try KnowledgeCompilationIdentity(scope: snapshot.scope, meetingID: snapshot.meetingID,
            transcriptFingerprint: snapshot.transcriptFingerprint, extractorVersion: KnowledgeCompilationWork.extractorVersion,
            generation: generation)
        return Self(key: try identity.idempotencyKey(), kind: .extraction, meetingID: snapshot.meetingID,
            pipelineVersion: identity.extractorVersion, provider: provider, model: model, sourceFingerprint: snapshot.transcriptFingerprint,
            force: rebuildGeneration != nil, explicitlyRequested: false, generation: generation,
            compilation: KnowledgeCompilationWork(scope: snapshot.scope, policyRevisionKey: snapshot.policyRevisionKey, timeZone: "UTC"),
            batchID: batchID)
    }
}

struct KnowledgeQueueEnvelope: Codable, Sendable {
    var version = 1
    var work: KnowledgeQueuedWork
    var leaseID: UUID?
    var failures = 0
    var hasStarted = false
    var progress: Data?
}

struct KnowledgeJobHandle: Sendable {
    let id: UUID
    let leaseID: UUID
    let work: KnowledgeQueuedWork
    let isExplicit: Bool
}

struct KnowledgeQueuedRecord: Sendable {
    let id: UUID
    let state: KnowledgeJobState
    let code: String?
    let envelope: KnowledgeQueueEnvelope?
}

enum KnowledgeQueueError: String, Error {
    case unreadableCheckpoint = "unreadable_knowledge_checkpoint"
    case unsupportedCheckpoint = "unsupported_knowledge_checkpoint"
    case staleLease = "stale_knowledge_lease"
    case persistenceFailed = "knowledge_queue_persistence_failed"
    case workFailed = "knowledge_work_failed"
}

/// A deferral is not a failure and never consumes the retry allowance.
struct KnowledgeJobDeferred: Error {
    enum Reason: String {
        case featureDisabled = "feature_disabled"
        case providerUnavailable = "provider_unavailable"
        case providerBlocked = "provider_blocked"
        case policyDenied = "policy_denied"
        case cloudReviewRequired = "cloud_review_required"
        case paused = "knowledge_paused"
        case automaticDisabled = "knowledge_automatic_disabled"
        case background, recording
    }
    let reason: Reason
}

enum KnowledgeWorkObsolete: String, Error { case sourceChanged = "source_changed", providerChanged = "provider_changed", sourceDeleted = "source_deleted", policyChanged = "policy_changed", pipelineChanged = "pipeline_changed" }
