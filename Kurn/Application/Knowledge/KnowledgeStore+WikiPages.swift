import Foundation
import KurnCore
import KurnKnowledge
import SwiftData

extension KnowledgeStore {
    /// Brings the stored entity pages of `dirty` to the claims the scope holds now (K8.3). Revalidates the expected
    /// sources and policy against the live ones without any await between authorization and the save.
    func publishWikiPages(_ snapshot: KnowledgeWikiProjectionSnapshot, dirty: KnowledgeDirtySet?,
                          authorization: @Sendable () async -> KnowledgeWikiAuthorization,
                          beforeSave: @Sendable () throws -> Void = {}) async throws -> KnowledgePageRows.Receipt {
        let auth = await authorization()
        try Task.checkCancellation()
        return try KnowledgePageRows.publish(expectedSources: snapshot.sources, expectedPolicyRevisionKey: snapshot.policyRevisionKey,
            scope: snapshot.scope, dirty: dirty, auth: auth, container: modelContainer, beforeSave: beforeSave)
    }

    /// Publishes the pages the pending revisions dirtied and acknowledges those revisions in the same transaction.
    func publishPendingWikiPages(_ snapshot: KnowledgeWikiProjectionSnapshot,
                                 authorization: @Sendable () async -> KnowledgeWikiAuthorization,
                                 beforeSave: @Sendable () throws -> Void = {}) async throws -> KnowledgePageRows.Receipt {
        try await publishWikiPages(snapshot, dirty: nil, authorization: authorization, beforeSave: beforeSave)
    }

    /// The sources and policy a library publication will recheck, without reading a claim.
    func libraryProjectionToken(meetingIDs: Set<UUID>, scope: String,
                                authorization: @Sendable () async -> KnowledgeWikiAuthorization) async throws -> KnowledgeWikiProjectionSnapshot {
        let auth = await authorization()
        try Task.checkCancellation()
        return try KnowledgePageRows.expectation(meetingIDs: meetingIDs, scope: scope, auth: auth, container: modelContainer)
    }

    /// A page of the library's stored entity list (K8.5): names, kinds and claim counts only, up to
    /// `KnowledgeSourceSet.libraryMaximumMeetings` meetings. Empty until pages are published for the scope.
    func libraryEntities(meetingIDs: Set<UUID>, scope: String, offset: Int = 0, limit: Int = 50, query: String? = nil,
                         order: KnowledgePageRows.LibraryOrder = .name,
                         authorization: @Sendable () async -> KnowledgeWikiAuthorization) async throws
        -> (entities: [KnowledgePageRows.LibraryEntity], total: Int) {
        let auth = await authorization()
        try Task.checkCancellation()
        return try KnowledgePageRows.entities(meetingIDs: meetingIDs, scope: scope, offset: offset, limit: limit,
                                              query: query, order: order, auth: auth, container: modelContainer)
    }

    func libraryStatus(meetingIDs: Set<UUID>, scope: String,
                       authorization: @Sendable () async -> KnowledgeWikiAuthorization) async throws -> KnowledgePageRows.Status {
        let auth = await authorization()
        try Task.checkCancellation()
        return try KnowledgePageRows.status(meetingIDs: meetingIDs, scope: scope, auth: auth, container: modelContainer)
    }

    /// One entity's page, stored when still valid and rebuilt from its claims otherwise (K8.3).
    func currentWikiPage(entityID: UUID, meetingIDs: Set<UUID>, scope: String,
                         authorization: @Sendable () async -> KnowledgeWikiAuthorization) async throws -> KnowledgeWikiPage? {
        let auth = await authorization()
        try Task.checkCancellation()
        return try KnowledgePageRows.current(entityID: entityID, meetingIDs: meetingIDs, scope: scope, auth: auth,
                                             container: modelContainer)?.page
    }

    /// The stored page of one entity under the scope's current policy, or nil when none is stored or it no longer
    /// matches its own digest. It is not compared with the claims: the reader that uses it does that.
    func storedWikiPage(entityID: UUID, meetingIDs: Set<UUID>, scope: String,
                        authorization: @Sendable () async -> KnowledgeWikiAuthorization) async throws -> KnowledgeWikiPage? {
        let auth = await authorization()
        try Task.checkCancellation()
        return try KnowledgePageRows.read(entityID: entityID, meetingIDs: meetingIDs, scope: scope, auth: auth, container: modelContainer)
    }
}
