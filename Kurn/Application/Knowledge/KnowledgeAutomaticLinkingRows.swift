import Foundation
import KurnCore
import KurnKnowledge
import SwiftData

/// The links a finished commit may apply and the scope they were computed
/// under. `snapshot` is the same resolution read the review inbox performs.
struct KnowledgeAutomaticLinkRead: Sendable {
    let links: [KnowledgeAutomaticLinking.Link]
    let meetingIDs: Set<UUID>
    let snapshot: KnowledgeEntityResolutionSnapshot
}

enum KnowledgeAutomaticLinkingRows {
    /// How many recent extraction jobs are scanned for candidate meetings —
    /// the same bound the known-entities read uses.
    static let jobScanLimit = 512

    /// The resolution read is capped at `KnowledgeSourceSet.maximumMeetings`
    /// sources, the same bound the review inbox works under; the just-committed
    /// meeting takes one of the slots, so at most `maximumMeetings - 1` other
    /// compiled meetings are considered, newest first. The bound is not raised.
    static func scopeMeetings(meetingID: UUID, scope: String, allows: (UUID) -> Bool,
                              in context: ModelContext) throws -> Set<UUID> {
        let kind = KnowledgeJobKind.extraction.rawValue
        let succeeded = KnowledgeJobState.succeeded.rawValue
        var descriptor = FetchDescriptor<KnowledgeJob>(predicate: #Predicate {
            $0.kindRaw == kind && $0.stateRaw == succeeded && $0.meetingID != meetingID
        }, sortBy: [SortDescriptor(\KnowledgeJob.createdAt, order: .reverse)])
        descriptor.fetchLimit = jobScanLimit
        var meetings: Set<UUID> = [meetingID]
        for job in try context.fetch(descriptor) {
            guard let id = job.meetingID, !meetings.contains(id), allows(id),
                  KnowledgeCompilationIdentity(idempotencyKey: job.idempotencyKey)?.scope == scope else { continue }
            meetings.insert(id)
            if meetings.count == KnowledgeSourceSet.maximumMeetings { break }
        }
        return meetings
    }

    /// The exact-name links M's latest commit may apply: entities its job
    /// introduced (provenance IDs no other scoped meeting introduced) against
    /// the rest of the resolution snapshot. Every source is authorized the way
    /// the review merge authorizes it; a source the policy refuses fails the
    /// whole read rather than linking under a partial one.
    static func read(meetingID: UUID, scope: String, auth: KnowledgeEntityResolutionAuthorization,
                     in context: ModelContext) throws -> KnowledgeAutomaticLinkRead? {
        let meetingIDs = auth.meetingIDs
        guard meetingIDs.contains(meetingID), meetingIDs.count > 1 else { return nil }
        let sources = try KnowledgeEntityResolutionRows.sources(meetingIDs: meetingIDs, scope: scope, auth: auth, in: context)
        let pool = try KnowledgeEntityResolutionRows.pool(sources: sources, in: context)
        let snapshot = try KnowledgeEntityResolutionRows.snapshot(sources: sources, pool: pool, in: context)
        let kind = KnowledgeJobKind.extraction.rawValue
        let succeeded = KnowledgeJobState.succeeded.rawValue
        var introduced: Set<UUID> = []
        var earlier: Set<UUID> = []
        for source in sources {
            let id = source.meetingID
            var descriptor = FetchDescriptor<KnowledgeJob>(predicate: #Predicate {
                $0.meetingID == id && $0.kindRaw == kind && $0.stateRaw == succeeded
            }, sortBy: [SortDescriptor(\KnowledgeJob.createdAt, order: .reverse)])
            descriptor.fetchLimit = KnowledgeEntityResolutionRows.historyLimit
            let jobs = try context.fetch(descriptor)
            if id == meetingID {
                // "Introduced by this commit": the provenance of M's newest
                // succeeded job — the commit this run just wrote.
                if let latest = jobs.first {
                    introduced = try KnowledgeEntityOriginRows.entityIDs(latest, source: source, historicalPolicies: false, in: context) ?? []
                }
            } else {
                for job in jobs {
                    if let ids = try KnowledgeEntityOriginRows.entityIDs(job, source: source, historicalPolicies: false, in: context) {
                        earlier.formUnion(ids)
                    }
                }
            }
        }
        let introducedIDs = introduced.subtracting(earlier)
        let new = snapshot.entities.filter { introducedIDs.contains($0.id) }
        let existing = snapshot.entities.filter { !introducedIDs.contains($0.id) }
        let links = KnowledgeAutomaticLinking.links(new: new, existing: existing)
        return KnowledgeAutomaticLinkRead(links: links, meetingIDs: meetingIDs, snapshot: snapshot)
    }
}

extension KnowledgeStore {
    /// The meetingIDs are computed inside the store's serial context (a job
    /// scan); `authorization` then supplies the live proof for exactly that set.
    func automaticLinkingRead(meetingID: UUID, scope: String, allows: @Sendable (UUID) -> Bool,
                              authorization: @Sendable (Set<UUID>) async -> KnowledgeEntityResolutionAuthorization
    ) async throws -> KnowledgeAutomaticLinkRead? {
        let context = ModelContext(modelContainer)
        context.autosaveEnabled = false
        let meetingIDs = try KnowledgeAutomaticLinkingRows.scopeMeetings(meetingID: meetingID, scope: scope,
                                                                       allows: allows, in: context)
        let auth = await authorization(meetingIDs)
        try Task.checkCancellation()
        return try KnowledgeAutomaticLinkingRows.read(meetingID: meetingID, scope: scope, auth: auth, in: context)
    }
}
