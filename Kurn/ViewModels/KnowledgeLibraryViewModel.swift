import Foundation
import Observation

/// State of the whole-library list (K8.5). Reads are fenced by a request identity so a late page of an older scope,
/// or one that finished after the feature was turned off, never reaches the screen.
@MainActor
@Observable
final class KnowledgeLibraryViewModel {
    enum LoadState: Equatable {
        case idle
        case loading
        case loaded
        case unavailable
    }

    typealias PublishPending = @MainActor () async throws -> Void
    typealias Lister = @MainActor (_ offset: Int, _ query: String) async throws
        -> (entities: [KnowledgePageRows.LibraryEntity], total: Int)

    private(set) var state: LoadState = .idle
    private(set) var entities: [KnowledgePageRows.LibraryEntity] = []
    private(set) var total = 0
    private(set) var isLoadingMore = false
    @ObservationIgnored private var requestID = UUID()

    var hasMore: Bool { entities.count < total }

    func invalidate() {
        requestID = UUID()
        state = .idle
        entities = []
        total = 0
        isLoadingMore = false
    }

    /// Publishes what is pending (a failure is not fatal: the stored list may already be current), then reads the first page.
    func load(isEnabled: () -> Bool, publish: PublishPending, list: Lister) async {
        invalidate()
        let request = requestID
        guard isEnabled(), !Task.isCancelled else { return }
        state = .loading
        try? await publish()
        await firstPage(request, query: "", isEnabled: isEnabled, list: list)
    }

    /// Re-reads the first page for a search. Opening publishes pending pages once; a changed query never republishes.
    func reload(query: String, isEnabled: () -> Bool, list: Lister) async {
        invalidate()
        let request = requestID
        guard isEnabled(), !Task.isCancelled else { return }
        state = .loading
        await firstPage(request, query: query, isEnabled: isEnabled, list: list)
    }

    private func firstPage(_ request: UUID, query: String, isEnabled: () -> Bool, list: Lister) async {
        do {
            let first = try await list(0, query)
            guard requestID == request, !Task.isCancelled, isEnabled() else { if requestID == request { invalidate() }; return }
            entities = first.entities
            total = first.total
            state = .loaded
        } catch is CancellationError {
            if requestID == request { invalidate() }
        } catch {
            if requestID == request { state = isEnabled() && !Task.isCancelled ? .unavailable : .idle }
        }
    }

    func loadMore(isEnabled: () -> Bool, query: String = "", list: Lister) async {
        guard state == .loaded, hasMore, !isLoadingMore, isEnabled() else { return }
        let request = requestID
        isLoadingMore = true
        defer { if requestID == request { isLoadingMore = false } }
        do {
            let next = try await list(entities.count, query)
            guard requestID == request, !Task.isCancelled, isEnabled() else { return }
            let known = Set(entities.map(\.id))
            entities += next.entities.filter { !known.contains($0.id) }
            total = next.total
        } catch {
            if requestID == request, !(error is CancellationError) { state = .unavailable }
        }
    }
}
