import Foundation
import KurnCore
import KurnKnowledge
import SwiftData

/// Discovery is bounded; mutation origin proofs are not a candidate page.
/// Audits pin exact origin jobs, so undo never depends on recent-job/UUID caps.
enum KnowledgeEntityOriginRows {
    /// The entities each compilation introduced, decoded once for the life of one read. A job with nothing to
    /// offer these sources (another scope or policy) is held as an empty set, which proves nothing.
    final class ProofCache {
        var jobEntities: [UUID: Set<UUID>] = [:]
        /// The extraction jobs a meeting was paged through, in fetch order, once the paging reached
        /// its end. A meeting paged only until `missing` emptied is not here, so the jobs past the
        /// first satisfied page are never skipped for a larger required set.
        var jobIDsByMeeting: [UUID: [UUID]] = [:]
    }

    static func entityIDs(_ job: KnowledgeJob, source: KnowledgeStoreSnapshot, historicalPolicies: Bool,
                          in context: ModelContext) throws -> Set<UUID>? {
        guard let identity = KnowledgeCompilationIdentity(idempotencyKey: job.idempotencyKey) else {
            throw KnowledgeEntityStoreError.unsupportedPayload
        }
        guard identity.scope == source.scope else { return nil }
        guard job.kindRaw == KnowledgeJobKind.extraction.rawValue, job.stateRaw == KnowledgeJobState.succeeded.rawValue,
              identity.meetingID == source.meetingID, job.meetingID == source.meetingID,
              identity.extractorVersion == job.pipelineVersion else { throw KnowledgeEntityStoreError.unreadablePayload }
        guard identity.schemaVersion == 1 else { throw KnowledgeEntityStoreError.unsupportedPayload }
        let id = job.id
        let revisions = try context.fetch(FetchDescriptor<KnowledgeRevision>(predicate: #Predicate { $0.jobID == id }))
        guard revisions.count == 1, let revision = revisions.first else { throw KnowledgeEntityStoreError.unreadablePayload }
        guard historicalPolicies || revision.policyRevisionKey == source.policyRevisionKey else { return nil }
        let provenance = try KnowledgeEntityResolutionRows.decode(KnowledgeCommitProvenance.self, job.checkpointData ?? Data())
        return Set(provenance.recordings.flatMap { $0.passes.flatMap { $0.entityIDs.values } })
    }

    static func prove(_ required: Set<UUID>, sources: [KnowledgeStoreSnapshot], historicalPolicies: Bool = false,
                      cache: ProofCache? = nil, in context: ModelContext) throws -> [KnowledgeEntityOrigin] {
        guard !required.isEmpty else { return [] }
        var pending = Pending(missing: required)
        for source in sources {
            let request = ProofRequest(source: source, historicalPolicies: historicalPolicies, cache: cache, context: context)
            try prove(&pending, request: request)
            if pending.missing.isEmpty { break }
        }
        guard pending.missing.isEmpty else { throw KnowledgeEntityStoreError.scopeDenied }
        return pending.origins.sorted { $0.entityID.uuidString < $1.entityID.uuidString }
    }

    /// The entities left to prove and the origins settled so far.
    private struct Pending {
        var missing: Set<UUID>
        var origins: [KnowledgeEntityOrigin] = []
    }

    /// One meeting's read: its snapshot, whether old policies count, the per-read cache and the context.
    private struct ProofRequest {
        let source: KnowledgeStoreSnapshot
        let historicalPolicies: Bool
        let cache: ProofCache?
        let context: ModelContext
    }

    /// What `job` introduced to the source, from the per-read cache or by decoding it, and the part of
    /// `missing` that settles. A nil job (one a cached ID no longer resolves to) proves nothing.
    private static func include(_ jobID: UUID, job: KnowledgeJob?, _ pending: inout Pending,
                                request: ProofRequest) throws {
        var ids = request.cache?.jobEntities[jobID]
        if ids == nil {
            ids = try job.flatMap {
                try entityIDs($0, source: request.source, historicalPolicies: request.historicalPolicies, in: request.context)
            } ?? []
            request.cache?.jobEntities[jobID] = ids ?? []
        }
        for id in pending.missing.intersection(ids ?? []) {
            pending.origins.append(KnowledgeEntityOrigin(entityID: id, meetingID: request.source.meetingID, jobID: jobID))
            pending.missing.remove(id)
        }
    }

    /// The entities one meeting proves: its cached job list when the paging reached the end before,
    /// else a fresh paging, recorded in the cache only when it reaches the end.
    private static func prove(_ pending: inout Pending, request: ProofRequest) throws {
        let meetingID = request.source.meetingID
        if let known = request.cache?.jobIDsByMeeting[meetingID] {
            for jobID in known where !pending.missing.isEmpty {
                // A cached entity set needs no row; one without it is fetched by ID (which a fully
                // paged meeting never reaches, kept for a cache that was filled another way).
                let job = request.cache?.jobEntities[jobID] == nil
                    ? try request.context.fetch(FetchDescriptor<KnowledgeJob>(predicate: #Predicate { $0.id == jobID })).first : nil
                try include(jobID, job: job, &pending, request: request)
            }
            return
        }
        let kind = KnowledgeJobKind.extraction.rawValue
        let succeeded = KnowledgeJobState.succeeded.rawValue
        var offset = 0
        var paged: [UUID] = []
        var complete = false
        while !pending.missing.isEmpty {
            try Task.checkCancellation()
            var descriptor = FetchDescriptor<KnowledgeJob>(predicate: #Predicate {
                $0.meetingID == meetingID && $0.kindRaw == kind && $0.stateRaw == succeeded
            }, sortBy: [SortDescriptor(\KnowledgeJob.createdAt, order: .reverse), SortDescriptor(\KnowledgeJob.idempotencyKey)])
            descriptor.fetchLimit = 128
            descriptor.fetchOffset = offset
            let jobs = try request.context.fetch(descriptor)
            paged += jobs.map(\.id)
            for job in jobs {
                try include(job.id, job: job, &pending, request: request)
                if pending.missing.isEmpty { break }
            }
            if jobs.count < 128 { complete = true; break }
            offset += jobs.count
        }
        if complete { request.cache?.jobIDsByMeeting[meetingID] = paged }
    }

    static func verify(_ origins: [KnowledgeEntityOrigin], sources: [KnowledgeStoreSnapshot], in context: ModelContext) throws {
        let byMeeting = Dictionary(uniqueKeysWithValues: sources.map { ($0.meetingID, $0) })
        var jobs: [UUID: (meetingID: UUID, entities: Set<UUID>)] = [:]
        for origin in origins {
            guard let source = byMeeting[origin.meetingID] else { throw KnowledgeEntityStoreError.scopeDenied }
            let jobID = origin.jobID
            if jobs[jobID] == nil {
                guard let job = try context.fetch(FetchDescriptor<KnowledgeJob>(predicate: #Predicate { $0.id == jobID })).first,
                      let ids = try entityIDs(job, source: source, historicalPolicies: true, in: context) else { throw KnowledgeEntityStoreError.scopeDenied }
                jobs[jobID] = (origin.meetingID, ids)
            }
            guard jobs[jobID]?.meetingID == origin.meetingID, jobs[jobID]?.entities.contains(origin.entityID) == true else { throw KnowledgeEntityStoreError.scopeDenied }
        }
    }

    static func entity(_ id: UUID, in context: ModelContext) throws -> KnowledgeEntity {
        guard let row = try context.fetch(FetchDescriptor<KnowledgeEntity>(predicate: #Predicate { $0.id == id })).first else {
            throw KnowledgeEntityStoreError.scopeDenied
        }
        return row
    }

    /// The identity `id` resolves to and every identity merged into it, directly or through others (K8.2): the set of
    /// subjects and objects whose claims one entity's page shows. Bounded; a larger group is refused, not truncated.
    static func mergeGroup(of id: UUID, in context: ModelContext) throws -> Set<UUID> {
        let path = try targetPath(id, in: context)
        guard let root = path.values.first(where: { $0.mergedIntoID == nil }) else { throw KnowledgeEntityResolutionError.redirectLimit }
        var group: Set<UUID> = [root.id]
        var frontier = [root.id]
        while let current = frontier.popLast() {
            let children = try context.fetch(FetchDescriptor<KnowledgeEntity>(predicate: #Predicate { $0.mergedIntoID == current }))
            for child in children where group.insert(child.id).inserted { frontier.append(child.id) }
            guard group.count <= 1_024 else { throw KnowledgeEntityResolutionError.redirectLimit }
        }
        return group
    }

    static func targetPath(_ start: UUID, in context: ModelContext) throws -> [UUID: KnowledgeEntity] {
        var rows: [UUID: KnowledgeEntity] = [:]
        var next: UUID? = start
        while let id = next {
            guard rows[id] == nil else { throw KnowledgeEntityResolutionError.redirectCycle }
            guard rows.count < 64 else { throw KnowledgeEntityResolutionError.redirectLimit }
            let row = try entity(id, in: context)
            rows[id] = row
            next = row.mergedIntoID
        }
        return rows
    }
}
