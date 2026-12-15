import Foundation
import KurnCore
import KurnKnowledge

/// The whole-library reader's access to stored entity pages (K8.5). Every call authorizes the explicit meeting set
/// under the live Knowledge controls, like the scoped reader, and reads only what the stored rows say: names, kinds and
/// claim counts for the list, one entity's page for the page.
@MainActor
struct KnowledgeLibraryCoordinator {
    static let scope = "workspace"
    static let pageSize = 50
    let compilation: KnowledgeCompilationCoordinator

    private func authorization(_ meetingIDs: Set<UUID>) -> @Sendable () async -> KnowledgeSourceAuthorization {
        { [weak compilation] in
            await compilation?.browserReadAuthorization(meetingIDs: meetingIDs)
                ?? KnowledgeSourceAuthorization(featureEnabled: false, meetingIDs: [], policies: [], sourceClassifications: [])
        }
    }

    /// Brings the stored pages up to the pending revisions. Safe to call on every open: with nothing pending it
    /// publishes nothing and acknowledges nothing.
    @discardableResult
    func publishPending(meetingIDs: Set<UUID>) async throws -> KnowledgePageRows.Receipt {
        let store = await compilation.jobQueue.writer()
        let auth = authorization(meetingIDs)
        let token = try await store.libraryProjectionToken(meetingIDs: meetingIDs, scope: Self.scope, authorization: auth)
        return try await store.publishPendingWikiPages(token, authorization: auth)
    }

    func entities(meetingIDs: Set<UUID>, offset: Int, limit: Int = KnowledgeLibraryCoordinator.pageSize, query: String? = nil,
                  order: KnowledgePageRows.LibraryOrder = .name) async throws
        -> (entities: [KnowledgePageRows.LibraryEntity], total: Int) {
        let store = await compilation.jobQueue.writer()
        return try await store.libraryEntities(meetingIDs: meetingIDs, scope: Self.scope, offset: offset, limit: limit,
                                               query: query, order: order, authorization: authorization(meetingIDs))
    }

    func page(entityID: UUID, meetingIDs: Set<UUID>) async throws -> KnowledgeWikiPage? {
        let store = await compilation.jobQueue.writer()
        return try await store.currentWikiPage(entityID: entityID, meetingIDs: meetingIDs, scope: Self.scope,
                                               authorization: authorization(meetingIDs))
    }

    func status(meetingIDs: Set<UUID>) async throws -> KnowledgePageRows.Status {
        let store = await compilation.jobQueue.writer()
        return try await store.libraryStatus(meetingIDs: meetingIDs, scope: Self.scope, authorization: authorization(meetingIDs))
    }
}
