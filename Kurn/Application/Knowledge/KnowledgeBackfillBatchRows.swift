import Foundation
import KurnCore
import KurnKnowledge
import SwiftData

/// The one stored backfill (`KnowledgeBackfillBatch`): a `KnowledgeJob` row of kind `backfill` in the protected store,
/// so "Delete Knowledge" and "Delete all data" remove it with every other job. The queue never runs it (no handler
/// claims the kind); the settings coordinator's runner reads and writes it here. Unreadable or newer bytes are
/// refused and never overwritten, except by an explicit clear.
enum KnowledgeBackfillBatchRows {
    static let key = "knowledge.backfill.v1"
    static let pipelineVersion = "knowledge-backfill-v1"

    enum Failure: String, Error {
        /// Another batch is still active; it must finish or be cancelled first.
        case anotherBatchActive = "knowledge_backfill_active"
    }

    private static func context(_ container: ModelContainer) -> ModelContext {
        let context = ModelContext(container)
        context.autosaveEnabled = false
        return context
    }

    private static func row(in context: ModelContext) throws -> KnowledgeJob? {
        let key = key
        return try context.fetch(FetchDescriptor<KnowledgeJob>(predicate: #Predicate { $0.idempotencyKey == key })).first
    }

    static func decode(_ job: KnowledgeJob) throws -> KnowledgeBackfillBatch {
        guard job.kindRaw == KnowledgeJobKind.backfill.rawValue, let data = job.checkpointData else {
            throw KnowledgeQueueError.unreadableCheckpoint
        }
        let decoded = JSONStorage.decodeAuthoritative(KnowledgeBackfillBatch.self, from: data)
        if case .unsupportedVersion = decoded { throw KnowledgeQueueError.unsupportedCheckpoint }
        guard let value = decoded.decodedValue else { throw KnowledgeQueueError.unreadableCheckpoint }
        do { return try value.validated() } catch KnowledgeBackfillBatch.Failure.unsupportedVersion {
            throw KnowledgeQueueError.unsupportedCheckpoint
        } catch {
            throw KnowledgeQueueError.unreadableCheckpoint
        }
    }

    static func load(container: ModelContainer) throws -> KnowledgeBackfillBatch? {
        guard let job = try row(in: context(container)) else { return nil }
        return try decode(job)
    }

    /// Saves `batch`, replacing a finished batch but never another active one or bytes that cannot be read.
    static func save(_ batch: KnowledgeBackfillBatch, container: ModelContainer) throws {
        let context = context(container)
        let data = try KnowledgeStoreRows.authoritativeData(try batch.validated())
        let job: KnowledgeJob
        if let existing = try row(in: context) {
            let stored = try decode(existing)
            guard stored.id == batch.id || !stored.isActive else { throw Failure.anotherBatchActive }
            job = existing
        } else {
            job = KnowledgeJob(idempotencyKey: key, kind: .backfill, pipelineVersion: pipelineVersion)
            context.insert(job)
        }
        job.stateRaw = (batch.isActive ? KnowledgeJobState.pending : .succeeded).rawValue
        job.lastErrorCode = nil
        job.checkpointData = data
        job.updatedAt = Date()
        try context.save()
    }

    /// Removes the stored batch, readable or not. The meetings it already compiled keep their Knowledge.
    static func clear(container: ModelContainer) throws {
        let context = context(container)
        guard let job = try row(in: context) else { return }
        context.delete(job)
        try context.save()
    }
}

extension KnowledgeStore {
    func backfillBatch() throws -> KnowledgeBackfillBatch? { try KnowledgeBackfillBatchRows.load(container: modelContainer) }
    func saveBackfillBatch(_ batch: KnowledgeBackfillBatch) throws { try KnowledgeBackfillBatchRows.save(batch, container: modelContainer) }
    func clearBackfillBatch() throws { try KnowledgeBackfillBatchRows.clear(container: modelContainer) }
}

/// Where the settings coordinator keeps its batch: the protected store in the app, a fake that fails on demand in the
/// fault-injection tests.
struct KnowledgeBackfillBatchStorage: Sendable {
    var load: @Sendable () async throws -> KnowledgeBackfillBatch?
    var save: @Sendable (KnowledgeBackfillBatch) async throws -> Void
    var clear: @Sendable () async throws -> Void

    static func store(_ host: KnowledgeStoreHost) -> Self {
        Self(load: { try await host.writer().backfillBatch() },
             save: { try await host.writer().saveBackfillBatch($0) },
             clear: { try await host.writer().clearBackfillBatch() })
    }
}
