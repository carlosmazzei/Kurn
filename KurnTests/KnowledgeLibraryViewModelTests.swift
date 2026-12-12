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
                         list: { offset in order.append("list \(offset)"); return (first, 5) })
        #expect(order == ["publish", "list 0"])
        #expect(model.state == .loaded)
        #expect(model.entities == first)
        #expect(model.total == 5)
        #expect(model.hasMore)
    }

    @Test func aFailedPublicationStillShowsWhatIsStored() async {
        struct Failure: Error {}
        let model = KnowledgeLibraryViewModel()
        await model.load(isEnabled: { true }, publish: { throw Failure() }, list: { _ in ([entity("Alpha")], 1) })
        #expect(model.state == .loaded)
        #expect(model.entities.count == 1)
    }

    @Test func aFailedReadIsUnavailableAndAFeatureTurnedOffStaysIdle() async {
        struct Failure: Error {}
        let model = KnowledgeLibraryViewModel()
        await model.load(isEnabled: { true }, publish: {}, list: { _ in throw Failure() })
        #expect(model.state == .unavailable)
        #expect(model.entities.isEmpty)

        await model.load(isEnabled: { false }, publish: {}, list: { _ in ([entity("Alpha")], 1) })
        #expect(model.state == .idle)
        #expect(model.entities.isEmpty)
    }

    @Test func aFeatureTurnedOffWhileReadingDropsTheResult() async {
        let model = KnowledgeLibraryViewModel()
        var enabled = true
        await model.load(isEnabled: { enabled }, publish: {}, list: { _ in enabled = false; return ([entity("Alpha")], 1) })
        #expect(model.state == .idle)
        #expect(model.entities.isEmpty)
    }

    @Test func moreAppendsTheNextPageWithoutRepeatingAnEntity() async {
        let model = KnowledgeLibraryViewModel()
        let alpha = entity("Alpha"), beta = entity("Beta"), gamma = entity("Gamma")
        await model.load(isEnabled: { true }, publish: {}, list: { _ in ([alpha, beta], 3) })
        var offsets: [Int] = []
        await model.loadMore(isEnabled: { true }, list: { offset in offsets.append(offset); return ([beta, gamma], 3) })
        #expect(offsets == [2])
        #expect(model.entities == [alpha, beta, gamma])
        #expect(!model.hasMore)
        await model.loadMore(isEnabled: { true }, list: { _ in Issue.record("nothing left to read"); return ([], 3) })
    }

    @Test func aPageThatArrivesAfterInvalidationIsIgnored() async {
        let model = KnowledgeLibraryViewModel()
        await model.load(isEnabled: { true }, publish: {}, list: { _ in ([entity("Alpha"), entity("Beta")], 4) })
        await model.loadMore(isEnabled: { true }, list: { _ in model.invalidate(); return ([entity("Late")], 4) })
        #expect(model.state == .idle)
        #expect(model.entities.isEmpty)
    }
}
