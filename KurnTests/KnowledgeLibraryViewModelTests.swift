import Foundation
import KurnCore
import Testing
@testable import Kurn

@MainActor
struct KnowledgeLibraryViewModelTests {
    private func entity(_ name: String) -> KnowledgePageRows.LibraryEntity {
        .init(id: UUID(), name: name, kind: .project, claimCount: 2)
    }

    @Test func loadingPublishesPendingPagesThenReadsTheFirstPage() async {
        let model = KnowledgeLibraryViewModel()
        var order: [String] = []
        let first = [entity("Alpha"), entity("Beta")]
        await model.load(isEnabled: { true }, publish: { order.append("publish") },
                         list: { offset, _ in order.append("list \(offset)"); return (first, 5) })
        #expect(order == ["publish", "list 0"])
        #expect(model.state == .loaded)
        #expect(model.entities == first)
        #expect(model.total == 5)
        #expect(model.hasMore)
    }

    @Test func aFailedPublicationStillShowsWhatIsStored() async {
        struct Failure: Error {}
        let model = KnowledgeLibraryViewModel()
        await model.load(isEnabled: { true }, publish: { throw Failure() }, list: { _, _ in ([entity("Alpha")], 1) })
        #expect(model.state == .loaded)
        #expect(model.entities.count == 1)
    }

    @Test func aFailedReadIsUnavailableAndAFeatureTurnedOffStaysIdle() async {
        struct Failure: Error {}
        let model = KnowledgeLibraryViewModel()
        await model.load(isEnabled: { true }, publish: {}, list: { _, _ in throw Failure() })
        #expect(model.state == .unavailable)
        #expect(model.entities.isEmpty)

        await model.load(isEnabled: { false }, publish: {}, list: { _, _ in ([entity("Alpha")], 1) })
        #expect(model.state == .idle)
        #expect(model.entities.isEmpty)
    }

    @Test func aFeatureTurnedOffWhileReadingDropsTheResult() async {
        let model = KnowledgeLibraryViewModel()
        var enabled = true
        await model.load(isEnabled: { enabled }, publish: {}, list: { _, _ in enabled = false; return ([entity("Alpha")], 1) })
        #expect(model.state == .idle)
        #expect(model.entities.isEmpty)
    }

    @Test func moreAppendsTheNextPageWithoutRepeatingAnEntity() async {
        let model = KnowledgeLibraryViewModel()
        let alpha = entity("Alpha"), beta = entity("Beta"), gamma = entity("Gamma")
        await model.load(isEnabled: { true }, publish: {}, list: { _, _ in ([alpha, beta], 3) })
        var offsets: [Int] = []
        await model.loadMore(isEnabled: { true }, list: { offset, _ in offsets.append(offset); return ([beta, gamma], 3) })
        #expect(offsets == [2])
        #expect(model.entities == [alpha, beta, gamma])
        #expect(!model.hasMore)
        await model.loadMore(isEnabled: { true }, list: { _, _ in Issue.record("nothing left to read"); return ([], 3) })
    }

    @Test func aPageThatArrivesAfterInvalidationIsIgnored() async {
        let model = KnowledgeLibraryViewModel()
        await model.load(isEnabled: { true }, publish: {}, list: { _, _ in ([entity("Alpha"), entity("Beta")], 4) })
        await model.loadMore(isEnabled: { true }, list: { _, _ in model.invalidate(); return ([entity("Late")], 4) })
        #expect(model.state == .idle)
        #expect(model.entities.isEmpty)
    }

    /// A search reloads the first page with the query, never republishing; a stale answer is fenced out.
    @Test func aSearchReloadsWithoutPublishingAndDropsTheStaleAnswer() async {
        let model = KnowledgeLibraryViewModel()
        var published = 0
        await model.load(isEnabled: { true }, publish: { published += 1 },
                         list: { _, _ in ([entity("Alpha"), entity("Beta")], 2) })
        let alpha = entity("Alpha")
        var queries: [String] = []
        await model.reload(query: "alp", isEnabled: { true },
                           list: { _, query in queries.append(query); return ([alpha], 1) })
        #expect(published == 1)
        #expect(queries == ["alp"])
        #expect(model.state == .loaded)
        #expect(model.entities == [alpha])
        #expect(model.total == 1)

        // A result that finishes after a newer request started is dropped.
        await model.reload(query: "alp", isEnabled: { true },
                           list: { _, _ in model.invalidate(); return ([entity("Late")], 1) })
        #expect(model.state == .idle)
        #expect(model.entities.isEmpty)
    }

    @Test func loadingMoreKeepsTheQuery() async {
        let model = KnowledgeLibraryViewModel()
        let alpha = entity("Alpha"), alps = entity("Alps")
        await model.reload(query: "alp", isEnabled: { true }, list: { _, _ in ([alpha], 2) })
        var seen: [(offset: Int, query: String)] = []
        await model.loadMore(isEnabled: { true }, query: "alp",
                             list: { offset, query in seen.append((offset, query)); return ([alps], 2) })
        #expect(seen.count == 1 && seen[0].offset == 1 && seen[0].query == "alp")
        #expect(model.entities == [alpha, alps])
    }
}
