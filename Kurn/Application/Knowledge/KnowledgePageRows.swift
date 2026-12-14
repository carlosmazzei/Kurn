import Foundation
import KurnCore
import KurnKnowledge
import SwiftData

/// The stored entity pages of a scope (K8.3, `KnowledgePageProjection`). A page is a rebuildable cache of the claims one
/// entity shows: it is valid while its digest equals the digest of the page the claims project to now, never by the
/// global canonical revision, so compiling an unrelated meeting leaves it alone. Nothing here is evidence, and nothing
/// reads it yet: the dirty set (outbox) and the read path come in later steps. Page rows are only written for the
/// meetings `KnowledgeWikiSourceRows.sources` accepts (today at most 16), so a larger scope stays on the stored blob.
enum KnowledgePageRows {
    static let schemaVersion = 1
    static let pageByteLimit = 8 * 1_024 * 1_024
    /// Page rows serve library-scale scopes (K8.5): one entity is read at a time, so the whole-snapshot bound is lifted.
    static let libraryLimit = KnowledgeSourceSet.libraryMaximumMeetings

    struct Receipt: Equatable, Sendable {
        let upserted: Int
        let deleted: Int
        let unchanged: Int
    }

    /// One scope under one policy revision. The policy is part of the key so a changed policy never reads a page built
    /// under another; rows of an older policy are removed by the next publication.
    static func scopeKey(scope: String, meetingIDs: Set<UUID>, policyRevisionKey: String) throws -> String {
        try prefix(scope: scope, meetingIDs: meetingIDs) + policyRevisionKey
    }

    private static func prefix(scope: String, meetingIDs: Set<UUID>) throws -> String {
        try KnowledgeWikiProjectionRows.key(scope: scope, meetingIDs: meetingIDs) + "@"
    }

    /// The digests of the pages stored for `scopeKey`, as an index. A row that is not version 1 or whose digest is
    /// malformed is refused rather than skipped, because the index is what decides which pages to rewrite.
    static func index(scopeKey: String, in context: ModelContext) throws -> KnowledgePageIndex {
        let rows = try context.fetch(FetchDescriptor<KnowledgePageProjection>(predicate: #Predicate { $0.scopeKey == scopeKey }))
        var digests: [UUID: String] = [:]
        for row in rows {
            guard row.schemaVersion == schemaVersion, KnowledgePageDigest.isWellFormed(row.claimDigest) else {
                throw KnowledgeWikiStoreError.unsupportedProjection
            }
            digests[row.entityID] = row.claimDigest
        }
        return try KnowledgePageIndex(scopeKey: scopeKey, canonicalRevision: 0, digests: digests)
    }

    /// The stored page of one entity, or nil when none is stored or its bytes no longer say what its digest says.
    static func page(entityID: UUID, scopeKey: String, in context: ModelContext) throws -> KnowledgeWikiPage? {
        let key = KnowledgePageProjection.key(scopeKey: scopeKey, entityID: entityID)
        guard let row = try context.fetch(FetchDescriptor<KnowledgePageProjection>(predicate: #Predicate { $0.key == key })).first else {
            return nil
        }
        guard row.schemaVersion == schemaVersion else { throw KnowledgeWikiStoreError.unsupportedProjection }
        guard row.pageData.count <= pageByteLimit else { throw KnowledgeWikiProjectionError.projectionLimit }
        let result = JSONStorage.decodeAuthoritative(KnowledgeWikiPage.self, from: row.pageData)
        if case .unsupportedVersion = result { throw KnowledgeWikiStoreError.unsupportedProjection }
        guard let page = result.decodedValue, page.entity.id == entityID,
              (try? KnowledgePageDigest.of(page)) == row.claimDigest else { return nil }
        return page
    }

    /// The stored page of one entity for a reader: the scope's sources must still be authorized under the policy the
    /// pages were built under.
    static func read(entityID: UUID, meetingIDs: Set<UUID>, scope: String, auth: KnowledgeWikiAuthorization,
                     container: ModelContainer) throws -> KnowledgeWikiPage? {
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let sources = try KnowledgeWikiSourceRows.sources(meetingIDs: meetingIDs, scope: scope, auth: auth, limit: libraryLimit, in: context)
        guard let policy = sources.first?.policyRevisionKey else { throw KnowledgeWikiStoreError.scopeDenied }
        return try page(entityID: entityID, scopeKey: try scopeKey(scope: scope, meetingIDs: meetingIDs, policyRevisionKey: policy),
                        in: context)
    }

    /// What a publication must still find true: the scope's sources and policy, read without any claim. The snapshot's
    /// wiki is empty because the page-row path projects the dirty entities itself.
    static func expectation(meetingIDs: Set<UUID>, scope: String, auth: KnowledgeWikiAuthorization,
                            container: ModelContainer) throws -> KnowledgeWikiProjectionSnapshot {
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let sources = try KnowledgeWikiSourceRows.sources(meetingIDs: meetingIDs, scope: scope, auth: auth, limit: libraryLimit, in: context)
        guard let policy = sources.first?.policyRevisionKey else { throw KnowledgeWikiStoreError.scopeDenied }
        return KnowledgeWikiProjectionSnapshot(scope: scope, policyRevisionKey: policy, sources: KnowledgeEntityResolutionRows.tokens(sources),
                                               wiki: KnowledgeWikiSnapshot(revision: try KnowledgeStoreRows.latestRevision(in: context),
                                                                           entities: [], facts: []))
    }

    /// How the library's entities are listed: by normalized name, or the busiest first (name breaks ties).
    enum LibraryOrder: Sendable { case name, claims }

    /// One line of the library's entity list, read from the stored pages without loading any claim.
    struct LibraryEntity: Equatable, Sendable {
        let id: UUID
        let name: String
        let kind: KnowledgeEntityKind
        let claimCount: Int
    }

    /// A decoded page's header plus what a query may match on, so the fields a listing never shows stay
    /// out of `LibraryEntity`.
    private struct LibraryHeader: Sendable {
        let entity: LibraryEntity
        let aliases: [String]
    }

    /// The decoded headers of a scope's stored pages, so a session's repeated listings decode each page once.
    /// The key is the scope plus the stored row count and the newest `updatedAt`, so a publication, a deletion
    /// or a rebuilt page replaces the entry instead of serving stale names. Bounded to the last eight scopes.
    private static let headerCache = HeaderCache()

    private final class HeaderCache: @unchecked Sendable {
        private let lock = NSLock()
        private var entries: [(key: String, headers: [LibraryHeader])] = []

        func headers(for key: String, decode: () -> [LibraryHeader]) -> [LibraryHeader] {
            lock.withLock {
                if let index = entries.firstIndex(where: { $0.key == key }) {
                    let hit = entries.remove(at: index)
                    entries.append(hit)
                    return hit.headers
                }
                let headers = decode()
                entries.append((key, headers))
                if entries.count > 8 { entries.removeFirst() }
                return headers
            }
        }
    }

    /// The scope's stored entities, by normalized name then ID, `limit` from `offset`, and how many are stored in all.
    /// Only the entity header and its claim count of each page are used, so listing never touches the canonical claims;
    /// a row that is damaged or from another version is left out of the list (it is rebuilt by the page read).
    /// `query` keeps only the entities `KnowledgeLibraryNameMatch` selects; `total` is the matched count.
    static func entities(meetingIDs: Set<UUID>, scope: String, offset: Int, limit: Int, query: String? = nil,
                         order: LibraryOrder = .name, auth: KnowledgeWikiAuthorization,
                         container: ModelContainer) throws -> (entities: [LibraryEntity], total: Int) {
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let sources = try KnowledgeWikiSourceRows.sources(meetingIDs: meetingIDs, scope: scope, auth: auth, limit: libraryLimit, in: context)
        guard let policy = sources.first?.policyRevisionKey else { throw KnowledgeWikiStoreError.scopeDenied }
        let key = try scopeKey(scope: scope, meetingIDs: meetingIDs, policyRevisionKey: policy)
        let rows = try context.fetch(FetchDescriptor<KnowledgePageProjection>(predicate: #Predicate { $0.scopeKey == key }))
        let stamp = rows.map(\.updatedAt).max() ?? .distantPast
        let cacheKey = "\(key)#\(rows.count)#\(stamp.timeIntervalSince1970.bitPattern)"
        let headers = headerCache.headers(for: cacheKey) {
            rows.compactMap { row -> LibraryHeader? in
                guard row.schemaVersion == schemaVersion, row.pageData.count <= pageByteLimit,
                      let page = JSONStorage.decodeAuthoritative(KnowledgeWikiPage.self, from: row.pageData).decodedValue,
                      page.entity.id == row.entityID else { return nil }
                return LibraryHeader(entity: LibraryEntity(id: page.entity.id, name: page.entity.name,
                                                           kind: page.entity.kind, claimCount: page.claimCount),
                                     aliases: page.entity.aliases)
            }
        }
        var all = headers.map(\.entity)
        if let query {
            all = headers.compactMap { header in
                KnowledgeLibraryNameMatch.matches(query: query, name: header.entity.name,
                                                  aliases: header.aliases) ? header.entity : nil
            }
        }
        all.sort {
            if order == .claims, $0.claimCount != $1.claimCount { return $0.claimCount > $1.claimCount }
            let left = KnowledgeEntityResolver.normalizedName($0.name)
            let right = KnowledgeEntityResolver.normalizedName($1.name)
            return left == right ? $0.id.uuidString < $1.id.uuidString : left < right
        }
        return (Array(all.dropFirst(max(0, offset)).prefix(max(0, limit))), all.count)
    }

    /// How many pages are stored for the scope and how many outbox revisions still wait for projection (K8.5 Settings).
    /// `pendingIsEverything` says a waiting revision names no entity set, so the next publication rebuilds every page.
    struct Status: Equatable, Sendable {
        let storedPages: Int
        let pendingRevisions: Int
        let pendingIsEverything: Bool
    }

    static func status(meetingIDs: Set<UUID>, scope: String, auth: KnowledgeWikiAuthorization, container: ModelContainer) throws -> Status {
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let sources = try KnowledgeWikiSourceRows.sources(meetingIDs: meetingIDs, scope: scope, auth: auth, limit: libraryLimit, in: context)
        guard let policy = sources.first?.policyRevisionKey else { throw KnowledgeWikiStoreError.scopeDenied }
        let key = try scopeKey(scope: scope, meetingIDs: meetingIDs, policyRevisionKey: policy)
        let stored = try context.fetchCount(FetchDescriptor<KnowledgePageProjection>(predicate: #Predicate { $0.scopeKey == key }))
        let pending = try context.fetchCount(FetchDescriptor<KnowledgeRevision>(predicate: #Predicate { $0.projectionPending }))
        let dirty = pending == 0 ? KnowledgeDirtySet.none : try KnowledgeWikiOutboxRows.pendingDirtySet(in: context)
        return Status(storedPages: stored, pendingRevisions: pending, pendingIsEverything: dirty == .everything)
    }

    /// Brings the stored pages of `dirty` entities to the claims the sources hold now, in one transaction: pages whose
    /// digest moved are rewritten, those of an entity with no visible claim (or merged into another) are removed, the
    /// rest are left as they are. The expected sources and policy must still be the live ones, else `staleSnapshot`
    /// and nothing changes; a failed save rolls everything back, keeping the previous pages.
    /// With `dirty` nil the set is the union of the pending revisions' sets, read in this same transaction, and the
    /// revisions the sources cover are acknowledged with the pages (so a stale worker cannot acknowledge newer work:
    /// anything committed after the transaction opened is not pending in it).
    static func publish(expectedSources: [KnowledgeEntityResolutionSnapshot.Source], expectedPolicyRevisionKey: String,
                        scope: String, dirty explicitDirty: KnowledgeDirtySet?, auth: KnowledgeWikiAuthorization,
                        container: ModelContainer, beforeSave: () throws -> Void) throws -> Receipt {
        let context = ModelContext(container)
        context.autosaveEnabled = false
        do {
            var receipt = Receipt(upserted: 0, deleted: 0, unchanged: 0)
            try context.transaction {
                let meetingIDs = Set(expectedSources.map(\.meetingID))
                let sources = try KnowledgeWikiSourceRows.sources(meetingIDs: meetingIDs, scope: scope, auth: auth, limit: libraryLimit, in: context)
                guard KnowledgeEntityResolutionRows.tokens(sources) == expectedSources,
                      sources.first?.policyRevisionKey == expectedPolicyRevisionKey else { throw KnowledgeWikiStoreError.staleSnapshot }
                let key = try scopeKey(scope: scope, meetingIDs: meetingIDs, policyRevisionKey: expectedPolicyRevisionKey)
                let dirty = try explicitDirty ?? KnowledgeWikiOutboxRows.pendingDirtySet(in: context)
                let projected = try project(dirty: dirty, sources: sources, in: context)
                let stored = try index(scopeKey: key, in: context)
                let forms = try projected.mapValues { try storedForm($0) }
                let digests = try forms.mapValues { try KnowledgePageDigest.of($0.page) }
                let plan = stored.plan(dirty: dirty, projected: digests)
                _ = try stored.applying(plan, projected: digests, canonicalRevision: 0) // refuses past the entity limit
                try removeOlderPolicies(than: key, prefix: try prefix(scope: scope, meetingIDs: meetingIDs), in: context)
                let now = Date()
                for id in plan.upserts {
                    guard let form = forms[id], let digest = digests[id] else { throw KnowledgeWikiStoreError.invalidCanonical }
                    let bytes = form.data
                    let rowKey = KnowledgePageProjection.key(scopeKey: key, entityID: id)
                    if let row = try context.fetch(FetchDescriptor<KnowledgePageProjection>(predicate: #Predicate { $0.key == rowKey })).first {
                        row.claimDigest = digest
                        row.schemaVersion = schemaVersion
                        row.pageData = bytes
                        row.updatedAt = now
                    } else {
                        context.insert(KnowledgePageProjection(scopeKey: key, entityID: id, claimDigest: digest,
                                                               schemaVersion: schemaVersion, pageData: bytes, updatedAt: now))
                    }
                }
                for id in plan.deletes {
                    let rowKey = KnowledgePageProjection.key(scopeKey: key, entityID: id)
                    for row in try context.fetch(FetchDescriptor<KnowledgePageProjection>(predicate: #Predicate { $0.key == rowKey })) {
                        context.delete(row)
                    }
                }
                if explicitDirty == nil { try KnowledgeWikiOutboxRows.acknowledgeCovered(sources: sources, in: context) }
                try Task.checkCancellation()
                try beforeSave()
                try context.save()
                receipt = Receipt(upserted: plan.upserts.count, deleted: plan.deletes.count, unchanged: plan.unchanged.count)
            }
            return receipt
        } catch {
            context.rollback()
            throw error
        }
    }

    /// A page as it is stored (K8.3): the page itself when it fits, else a bounded copy that keeps its first claims and
    /// counts the rest (`KnowledgeWikiPage.bounded`), so one huge entity never stops the other pages from being published.
    /// The row's digest is the stored form's own (it includes the omitted count), and the read path compares it with the
    /// stored form of the freshly projected page, which is deterministic. Refused (`projectionLimit`) only when not even
    /// one claim fits.
    struct StoredForm {
        let page: KnowledgeWikiPage
        let data: Data
    }

    static func storedForm(_ page: KnowledgeWikiPage) throws -> StoredForm {
        var limit = KnowledgeWikiPage.storedEntryLimit
        while true {
            let bounded = page.bounded(entries: limit)
            let bytes = try KnowledgeStoreRows.authoritativeData(bounded)
            if bytes.count <= pageByteLimit { return StoredForm(page: bounded, data: bytes) }
            guard limit > 1 else { throw KnowledgeWikiProjectionError.projectionLimit }
            limit /= 2
        }
    }

    /// The page of one entity as the claims hold it now (K8.3 read path). The stored page is returned only when its
    /// digest equals the digest of the page the entity read projects to; otherwise (none stored, stale, tampered) the
    /// freshly projected page is returned, so a missing or damaged row costs time, never an answer. Nil when the
    /// entity has no visible claim.
    static func current(entityID: UUID, meetingIDs: Set<UUID>, scope: String, auth: KnowledgeWikiAuthorization,
                        container: ModelContainer) throws -> (page: KnowledgeWikiPage, wasStored: Bool)? {
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let sources = try KnowledgeWikiSourceRows.sources(meetingIDs: meetingIDs, scope: scope, auth: auth, limit: libraryLimit, in: context)
        guard let policy = sources.first?.policyRevisionKey else { throw KnowledgeWikiStoreError.scopeDenied }
        let snapshot = try KnowledgeWikiSourceRows.entitySnapshot(entityID: entityID, sources: sources, in: context)
        guard let fresh = try KnowledgeWikiProjector.project(snapshot.wiki).first(where: { $0.entity.id == entityID }) else { return nil }
        let key = try scopeKey(scope: scope, meetingIDs: meetingIDs, policyRevisionKey: policy)
        if let stored = try? page(entityID: entityID, scopeKey: key, in: context),
           let expected = try? storedForm(fresh).page,
           (try? KnowledgePageDigest.of(stored)) == (try? KnowledgePageDigest.of(expected)) { return (stored, true) }
        return (fresh, false)
    }

    /// The pages `dirty` entities project to now. For named entities each one is read through its own merge group, and
    /// only the page of the entity itself is taken: a neighbour's page from that read is missing the claims outside the
    /// group, so keeping it would store an incomplete page. A merged-away identity projects no page of its own.
    private static func project(dirty: KnowledgeDirtySet, sources: [KnowledgeStoreSnapshot],
                                in context: ModelContext) throws -> [UUID: KnowledgeWikiPage] {
        guard let named = dirty.entityIDs else {
            let snapshot = try KnowledgeWikiSourceRows.snapshot(sources: sources, in: context)
            return Dictionary(uniqueKeysWithValues: try KnowledgeWikiProjector.project(snapshot.wiki).map { ($0.entity.id, $0) })
        }
        var pages: [UUID: KnowledgeWikiPage] = [:]
        for id in named.sorted(by: { $0.uuidString < $1.uuidString }) {
            try Task.checkCancellation()
            // A purged identity (a deleted meeting's) has nothing to read; its stored row is simply removed.
            guard try context.fetchCount(FetchDescriptor<KnowledgeEntity>(predicate: #Predicate { $0.id == id })) > 0 else { continue }
            let snapshot = try KnowledgeWikiSourceRows.entitySnapshot(entityID: id, sources: sources, in: context)
            if let page = try KnowledgeWikiProjector.project(snapshot.wiki).first(where: { $0.entity.id == id }) { pages[id] = page }
        }
        return pages
    }

    /// Rows of the same sources under another policy revision can never be read again: drop them with this write.
    private static func removeOlderPolicies(than current: String, prefix: String, in context: ModelContext) throws {
        let rows = try context.fetch(FetchDescriptor<KnowledgePageProjection>(predicate: #Predicate { $0.scopeKey.starts(with: prefix) }))
        for row in rows where row.scopeKey != current { context.delete(row) }
    }
}
