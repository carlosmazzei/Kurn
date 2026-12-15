import Foundation
import KurnCore
import KurnKnowledge
import SwiftData

/// Completed projection jobs hold rebuildable, checksummed pages in the same
/// protected store as their canonical sources; no schema migration is needed.
enum KnowledgeWikiProjectionRows {
    static let pipeline = "knowledge-wiki-v1"
    static let byteLimit = 8 * 1_024 * 1_024

    static func key(scope: String, meetingIDs: Set<UUID>) throws -> String {
        let fields = [scope] + meetingIDs.map { $0.uuidString.lowercased() }.sorted()
        return pipeline + ":" + KnowledgeStoreRows.digest(try JSONEncoder().encode(fields))
    }

    static func payload(_ row: KnowledgeJob) throws -> KnowledgeWikiProjection {
        var value = try envelope(row)
        guard value.pages == (try KnowledgeWikiProjector.project(value.snapshot, narratives: value.pages.compactMap(\.narrative))) else {
            throw KnowledgeWikiStoreError.unreadableProjection
        }
        // Events are derived from the pages and nothing else, so what was stored is only a cache: reading always
        // replaces it with a fresh derivation. A later change to the derivation therefore never makes an older
        // payload unreadable, and never blocks republishing over it.
        value.events = KnowledgeEventDerivation.events(from: value.pages)
        value.communityNarratives = currentCommunityNarratives(value.communityNarratives, pages: value.pages)
        return value
    }

    /// The stored community narratives that still describe a community the pages detect now (same members, same
    /// schema, every cited claim still inside); anything else, or a library the detection refuses, keeps none.
    static func currentCommunityNarratives(_ stored: [KnowledgeCommunityNarrative.Narrative]?,
                                           pages: [KnowledgeWikiPage]) -> [KnowledgeCommunityNarrative.Narrative] {
        guard let stored, !stored.isEmpty, let partition = try? KnowledgeCommunities.detect(pages: pages) else { return [] }
        return KnowledgeCommunityNarrative.plan(stored: stored, partition: partition).keep
    }

    /// Maintenance may inspect well-formed but structurally broken pages. The
    /// normal read/publication path still requires complete page validation.
    static func envelope(_ row: KnowledgeJob) throws -> KnowledgeWikiProjection {
        guard row.kindRaw == KnowledgeJobKind.projection.rawValue, row.stateRaw == KnowledgeJobState.succeeded.rawValue,
              row.pipelineVersion == pipeline, row.meetingID == nil, let bytes = row.checkpointData else {
            throw KnowledgeWikiStoreError.unreadableProjection
        }
        guard bytes.count <= byteLimit else { throw KnowledgeWikiProjectionError.projectionLimit }
        let result = JSONStorage.decodeAuthoritative(KnowledgeWikiProjection.self, from: bytes)
        if case .unsupportedVersion = result { throw KnowledgeWikiStoreError.unsupportedProjection }
        guard let value = result.decodedValue else { throw KnowledgeWikiStoreError.unreadableProjection }
        guard value.version == 1 else { throw KnowledgeWikiStoreError.unsupportedProjection }
        guard !value.sources.isEmpty, Set(value.sources.map(\.meetingID)).count == value.sources.count,
              row.idempotencyKey == (try key(scope: value.scope, meetingIDs: Set(value.sources.map(\.meetingID)))) else {
            throw KnowledgeWikiStoreError.unreadableProjection
        }
        return value
    }

    static func publish(_ expected: KnowledgeWikiProjectionSnapshot, narratives: [KnowledgeWikiNarrative],
                        communityNarratives: [KnowledgeCommunityNarrative.Narrative] = [], auth: KnowledgeWikiAuthorization,
                        container: ModelContainer, beforeSave: () throws -> Void) throws -> KnowledgeWikiProjection {
        let context = ModelContext(container)
        context.autosaveEnabled = false
        do {
            var published: KnowledgeWikiProjection?
            try context.transaction {
                let sources = try KnowledgeWikiSourceRows.sources(meetingIDs: Set(expected.sources.map(\.meetingID)),
                    scope: expected.scope, auth: auth, in: context)
                let current = try KnowledgeWikiSourceRows.snapshot(sources: sources, in: context)
                guard current.sources == expected.sources, current.policyRevisionKey == expected.policyRevisionKey,
                      current.wiki == expected.wiki else { throw KnowledgeWikiStoreError.staleSnapshot }
                let pages = try KnowledgeWikiProjector.project(current.wiki, narratives: narratives)
                let result = KnowledgeWikiProjection(scope: current.scope, policyRevisionKey: current.policyRevisionKey,
                    sources: current.sources, snapshot: current.wiki, pages: pages,
                    events: KnowledgeEventDerivation.events(from: pages),
                    communityNarratives: currentCommunityNarratives(communityNarratives, pages: pages))
                let key = try key(scope: current.scope, meetingIDs: Set(current.sources.map(\.meetingID)))
                let old = try context.fetch(FetchDescriptor<KnowledgeJob>(predicate: #Predicate { $0.idempotencyKey == key })).first
                if let old { _ = try payload(old) } // Never replace unreadable/future bytes.
                let bytes = try KnowledgeStoreRows.authoritativeData(result)
                guard bytes.count <= byteLimit else { throw KnowledgeWikiProjectionError.projectionLimit }
                let job = old ?? KnowledgeJob(idempotencyKey: key, kind: .projection, pipelineVersion: pipeline)
                if old == nil { context.insert(job) }
                job.checkpointData = bytes
                job.stateRaw = KnowledgeJobState.succeeded.rawValue
                job.updatedAt = Date()
                try KnowledgeWikiOutboxRows.acknowledgeCovered(sources: sources, in: context)
                try Task.checkCancellation()
                try beforeSave()
                try context.save()
                published = result
            }
            guard let published else { throw KnowledgeWikiStoreError.invalidCanonical }
            return published
        } catch {
            context.rollback()
            throw error
        }
    }

    /// The community narratives stored for this scope, whatever the canonical revision: the caller checks each against
    /// the communities it detects now (`plan(stored:partition:)`), so a stale one is regenerated and never trusted.
    static func storedCommunityNarratives(meetingIDs: Set<UUID>, scope: String, auth: KnowledgeWikiAuthorization,
                                          container: ModelContainer) throws -> [KnowledgeCommunityNarrative.Narrative] {
        let context = ModelContext(container)
        context.autosaveEnabled = false
        _ = try KnowledgeWikiSourceRows.sources(meetingIDs: meetingIDs, scope: scope, auth: auth, in: context)
        let key = try key(scope: scope, meetingIDs: meetingIDs)
        guard let row = try context.fetch(FetchDescriptor<KnowledgeJob>(predicate: #Predicate { $0.idempotencyKey == key })).first,
              let stored = try? payload(row) else { return [] }
        return stored.communityNarratives ?? []
    }

    /// The stored community narratives for a reader: authorized sources and the policy they were published under must
    /// still match, but not the global canonical revision, which any meeting's compilation advances. A narrative is a
    /// cache that the reader checks claim by claim against the communities its fresh pages detect (`isCurrent`), so a
    /// compilation of an unrelated meeting does not hide it.
    static func readableCommunityNarratives(meetingIDs: Set<UUID>, scope: String, auth: KnowledgeWikiAuthorization,
                                            container: ModelContainer) throws -> [KnowledgeCommunityNarrative.Narrative] {
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let sources = try KnowledgeWikiSourceRows.sources(meetingIDs: meetingIDs, scope: scope, auth: auth, in: context)
        let key = try key(scope: scope, meetingIDs: meetingIDs)
        guard let row = try context.fetch(FetchDescriptor<KnowledgeJob>(predicate: #Predicate { $0.idempotencyKey == key })).first,
              let stored = try? payload(row), stored.policyRevisionKey == sources.first?.policyRevisionKey else { return [] }
        return stored.communityNarratives ?? []
    }

    static func read(meetingIDs: Set<UUID>, scope: String, auth: KnowledgeWikiAuthorization,
                     container: ModelContainer) throws -> KnowledgeWikiProjection? {
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let sources = try KnowledgeWikiSourceRows.sources(meetingIDs: meetingIDs, scope: scope, auth: auth, in: context)
        let key = try key(scope: scope, meetingIDs: meetingIDs)
        guard let row = try context.fetch(FetchDescriptor<KnowledgeJob>(predicate: #Predicate { $0.idempotencyKey == key })).first else { return nil }
        let stored = try payload(row)
        guard stored.sources == KnowledgeEntityResolutionRows.tokens(sources), stored.policyRevisionKey == sources.first?.policyRevisionKey,
              stored.snapshot.revision == (try KnowledgeStoreRows.latestRevision(in: context)) else { return nil }
        let current = try KnowledgeWikiSourceRows.snapshot(sources: sources, in: context)
        guard stored.snapshot == current.wiki else { return nil }
        return stored
    }

}
