import Foundation
import KurnCore
import KurnKnowledge
import SwiftData
import Testing
@testable import Kurn

extension SwiftDataConcurrencySensitiveTests.KnowledgeWikiProjectionTests {
    private struct Boom: Error {}

    private func scopeKey(_ f: Fixture, _ token: KnowledgeWikiProjectionSnapshot) throws -> String {
        try KnowledgePageRows.scopeKey(scope: token.scope, meetingIDs: f.ids, policyRevisionKey: token.policyRevisionKey)
    }

    private func publishPages(_ f: Fixture, _ token: KnowledgeWikiProjectionSnapshot, dirty: KnowledgeDirtySet = .everything,
                              beforeSave: @escaping @Sendable () throws -> Void = {}) async throws -> KnowledgePageRows.Receipt {
        let auth = f.auth
        return try await f.store.publishWikiPages(token, dirty: dirty, authorization: { auth }, beforeSave: beforeSave)
    }

    private func rows(_ f: Fixture, _ key: String) throws -> [KnowledgePageProjection] {
        try ModelContext(f.container).fetch(FetchDescriptor<KnowledgePageProjection>(predicate: #Predicate { $0.scopeKey == key }))
    }

    @Test func publishingEverythingStoresOnePageForEachEntityAndReadsItBack() async throws {
        let f = try fixture(count: 2)
        try await compile(f, meetingID: f.meetings[0].id, withAction: true, withBlock: true)
        try await compile(f, meetingID: f.meetings[1].id, withAction: true)
        let token = try await snapshot(f)
        let expected = try KnowledgeWikiProjector.project(token.wiki)
        let receipt = try await publishPages(f, token)
        #expect(receipt == KnowledgePageRows.Receipt(upserted: expected.count, deleted: 0, unchanged: 0))
        let key = try scopeKey(f, token)
        #expect(try rows(f, key).count == expected.count)
        let index = try KnowledgePageRows.index(scopeKey: key, in: ModelContext(f.container))
        #expect(index.digests.count == expected.count)
        let auth = f.auth
        for page in expected {
            let stored = try #require(await f.store.storedWikiPage(entityID: page.entity.id, meetingIDs: f.ids, scope: token.scope,
                                                                    authorization: { auth }))
            #expect(stored == page)
            #expect(index.digests[page.entity.id] == (try KnowledgePageDigest.of(page)))
        }
        #expect(try await publishPages(f, token) == KnowledgePageRows.Receipt(upserted: 0, deleted: 0, unchanged: expected.count))
    }

    @Test func aDirtySetRewritesOnlyItsEntitiesAndMatchesAFullRebuild() async throws {
        let f = try fixture(count: 2)
        try await compile(f, meetingID: f.meetings[0].id, withAction: true)
        _ = try await publishPages(f, try await snapshot(f))
        try await compile(f, meetingID: f.meetings[1].id, withAction: true, withBlock: true)
        let token = try await snapshot(f)
        let full = try KnowledgeWikiProjector.project(token.wiki)
        let key = try scopeKey(f, token)
        let before = try Dictionary(uniqueKeysWithValues: rows(f, key).map { ($0.entityID, $0.claimDigest) })
        let moved = try #require(full.first { before[$0.entity.id] != (try? KnowledgePageDigest.of($0)) })
        let receipt = try await publishPages(f, token, dirty: KnowledgeDirtySet(entities: [moved.entity.id]))
        #expect(receipt.upserted == 1 && receipt.deleted == 0)
        let untouched = try rows(f, key).filter { $0.entityID != moved.entity.id }
        #expect(untouched.allSatisfy { before[$0.entityID] == $0.claimDigest })
        // Naming every entity brings the rest to the full projection, page for page.
        _ = try await publishPages(f, token, dirty: KnowledgeDirtySet(entities: Set(full.map(\.entity.id))))
        let auth = f.auth
        for page in full {
            let stored = try #require(await f.store.storedWikiPage(entityID: page.entity.id, meetingIDs: f.ids, scope: token.scope,
                                                                    authorization: { auth }))
            // An unchanged page keeps the revision it was written at: it is not part of the digest.
            #expect(stored.entity == page.entity && stored.sections == page.sections)
        }
        #expect(try rows(f, key).count == full.count)
    }

    @Test func aFailedSaveKeepsThePreviousPages() async throws {
        let f = try fixture(count: 2)
        try await compile(f, meetingID: f.meetings[0].id, withAction: true)
        let first = try await snapshot(f)
        _ = try await publishPages(f, first)
        let key = try scopeKey(f, first)
        let before = try rows(f, key).map { "\($0.key) \($0.claimDigest) \($0.pageData.count)" }.sorted()
        try await compile(f, meetingID: f.meetings[1].id, withAction: true, withBlock: true)
        let second = try await snapshot(f)
        await #expect(throws: Boom.self) { try await publishPages(f, second) { throw Boom() } }
        #expect(try rows(f, key).map { "\($0.key) \($0.claimDigest) \($0.pageData.count)" }.sorted() == before)
        #expect(try await publishPages(f, second).upserted > 0)
    }

    @Test func aChangedSourceIsRefusedAndNothingChanges() async throws {
        let f = try fixture()
        try await compile(f)
        let token = try await snapshot(f)
        let transcript = try #require(f.meetings[0].recordings[0].transcript)
        var segments = transcript.segments
        segments[0].text = "A different synthetic passage."
        transcript.segments = segments
        try f.context.save()
        await #expect(throws: KnowledgeWikiStoreError.staleSnapshot) { try await publishPages(f, token) }
        #expect(try ModelContext(f.container).fetchCount(FetchDescriptor<KnowledgePageProjection>()) == 0)
    }

    @Test func anEntityWithNoVisibleClaimLosesItsRowAndAnOlderPolicyIsDropped() async throws {
        let f = try fixture()
        try await compile(f)
        let token = try await snapshot(f)
        let key = try scopeKey(f, token)
        let ghost = UUID()
        let other = UUID()
        let oldPolicy = String(key.dropLast(token.policyRevisionKey.count)) + "older-policy"
        f.context.insert(KnowledgePageProjection(scopeKey: key, entityID: ghost, claimDigest: "0123456789abcdef", pageData: Data([1])))
        f.context.insert(KnowledgePageProjection(scopeKey: oldPolicy, entityID: other, claimDigest: "0123456789abcdef", pageData: Data([1])))
        try f.context.save()
        let receipt = try await publishPages(f, token, dirty: KnowledgeDirtySet(entities: [ghost]))
        #expect(receipt == KnowledgePageRows.Receipt(upserted: 0, deleted: 1, unchanged: 0))
        let remaining = try ModelContext(f.container).fetch(FetchDescriptor<KnowledgePageProjection>())
        #expect(remaining.isEmpty)
    }

    @Test func aFuturePageVersionIsRefusedAndATamperedPageReadsAsMissing() async throws {
        let f = try fixture()
        try await compile(f)
        let token = try await snapshot(f)
        _ = try await publishPages(f, token)
        let key = try scopeKey(f, token)
        let row = try #require(f.context.fetch(FetchDescriptor<KnowledgePageProjection>(predicate: #Predicate { $0.scopeKey == key })).first)
        let id = row.entityID
        let auth = f.auth
        row.pageData = Data([0, 1, 2])
        try f.context.save()
        #expect(try await f.store.storedWikiPage(entityID: id, meetingIDs: f.ids, scope: token.scope, authorization: { auth }) == nil)
        row.schemaVersion = KnowledgePageRows.schemaVersion + 1
        try f.context.save()
        await #expect(throws: KnowledgeWikiStoreError.unsupportedProjection) {
            try await f.store.storedWikiPage(entityID: id, meetingIDs: f.ids, scope: token.scope, authorization: { auth })
        }
        await #expect(throws: KnowledgeWikiStoreError.unsupportedProjection) { try await publishPages(f, token) }
    }

    @Test func eachCommitRecordsTheEntitiesItTouchedAndLegacyRevisionsReadAsEverything() async throws {
        let f = try fixture(count: 2)
        try await compile(f, meetingID: f.meetings[0].id, withAction: true)
        try await compile(f, meetingID: f.meetings[1].id, withAction: true, withBlock: true)
        let read = ModelContext(f.container)
        let revisions = try read.fetch(FetchDescriptor<KnowledgeRevision>(sortBy: [SortDescriptor(\KnowledgeRevision.number)]))
        #expect(revisions.count == 2)
        let assertions = try read.fetch(FetchDescriptor<KnowledgeAssertion>())
        for revision in revisions {
            let named = try #require(KnowledgeDirtySet.decoding(revision.dirtyEntitiesData).entityIDs)
            let touched = Set(assertions.filter { $0.revisionID == revision.id }.flatMap { [$0.subjectEntityID, $0.objectEntityID].compactMap { $0 } })
            #expect(!named.isEmpty && named == touched)
        }
        // Another meeting's entities are not touched, so their pages are left alone.
        let first = try #require(KnowledgeDirtySet.decoding(revisions[0].dirtyEntitiesData).entityIDs)
        let second = try #require(KnowledgeDirtySet.decoding(revisions[1].dirtyEntitiesData).entityIDs)
        #expect(first.isDisjoint(with: second))
        let pending = try KnowledgeWikiOutboxRows.pendingDirtySet(in: read)
        #expect(pending.entityIDs == first.union(second))
        // A revision written before the field existed (or one that cannot name its entities) means everything.
        let legacy = try #require(try f.context.fetch(FetchDescriptor<KnowledgeRevision>()).first)
        legacy.dirtyEntitiesData = nil
        try f.context.save()
        #expect(try KnowledgeWikiOutboxRows.pendingDirtySet(in: ModelContext(f.container)).isEverything)
    }

    @Test func publishingThePendingSetRebuildsOnlyWhatChangedAndAcknowledgesExactlyThoseRevisions() async throws {
        let f = try fixture(count: 2)
        let auth = f.auth
        try await compile(f, meetingID: f.meetings[0].id, withAction: true)
        let first = try await snapshot(f)
        let firstReceipt = try await f.store.publishPendingWikiPages(first, authorization: { auth })
        #expect(firstReceipt.upserted == (try KnowledgeWikiProjector.project(first.wiki)).count)
        #expect(try await f.store.pendingProjection() == nil)
        try await compile(f, meetingID: f.meetings[1].id, withAction: true, withBlock: true)
        let second = try await snapshot(f)
        let full = try KnowledgeWikiProjector.project(second.wiki)
        let receipt = try await f.store.publishPendingWikiPages(second, authorization: { auth })
        // Only the second meeting's entities were rebuilt; the first meeting's pages were left as they were.
        #expect(receipt.upserted > 0 && receipt.upserted < full.count && receipt.deleted == 0)
        #expect(try await f.store.pendingProjection() == nil)
        for page in full {
            let stored = try #require(await f.store.storedWikiPage(entityID: page.entity.id, meetingIDs: f.ids, scope: second.scope,
                                                                    authorization: { auth }))
            #expect(stored.entity == page.entity && stored.sections == page.sections)
        }
        #expect(try await f.store.publishPendingWikiPages(second, authorization: { auth }).upserted == 0)
    }

    /// K8.3 "incremental equals full rebuild": publishing the pending set after every commit leaves the pages a fresh full
    /// projection would hold, however many compilations came in between.
    @Test func publishingAfterEachOfSeveralCommitsEndsAtTheFullProjection() async throws {
        let f = try fixture(count: 3)
        let auth = f.auth
        let steps: [(withAction: Bool, withBlock: Bool)] = [(true, false), (true, true), (false, true)]
        var last = try await snapshot(f)
        for (index, step) in steps.enumerated() {
            try await compile(f, meetingID: f.meetings[index].id, withAction: step.withAction, withBlock: step.withBlock)
            last = try await snapshot(f)
            _ = try await f.store.publishPendingWikiPages(last, authorization: { auth })
            #expect(try await f.store.pendingProjection() == nil)
        }
        let full = try KnowledgeWikiProjector.project(last.wiki)
        let key = try scopeKey(f, last)
        #expect(try rows(f, key).count == full.count)
        for page in full {
            let stored = try #require(await f.store.storedWikiPage(entityID: page.entity.id, meetingIDs: f.ids, scope: last.scope,
                                                                    authorization: { auth }))
            #expect(stored.entity == page.entity && stored.sections == page.sections)
        }
        // Nothing is left to do, and a full rewrite changes no page.
        #expect(try await f.store.publishPendingWikiPages(last, authorization: { auth }).upserted == 0)
        #expect(try await publishPages(f, last).upserted == 0)
    }

    /// K8.3: a merge folds the source's page into the target's and an undo restores it. The dirty set each one records is
    /// closed over the merge group, so publishing the pending set after either ends at what a fresh full projection holds.
    @Test func aMergeAndItsUndoPublishOnlyTheirGroupAndMatchTheFullProjection() async throws {
        let f = try fixture(count: 2)
        let auth = f.auth
        try await compile(f, meetingID: f.meetings[0].id, withAction: true, withBlock: true)
        try await compile(f, meetingID: f.meetings[1].id, withAction: true, withBlock: true)
        let first = try await snapshot(f)
        _ = try await f.store.publishPendingWikiPages(first, authorization: { auth })
        let before = try KnowledgeWikiProjector.project(first.wiki)
        let relation = try #require(first.wiki.facts.first { $0.objectID != nil })
        let target = try #require(relation.objectID)
        let merge = KnowledgeEntityResolutionAuthorization(extraction: auth.extraction, meetingIDs: f.ids)
        let mutation = try await f.store.entityMutationSnapshot(meetingIDs: f.ids, scope: first.scope, authorization: { merge })
        let operation = UUID()
        _ = try await f.store.mergeEntities(.init(operationID: operation, sourceID: relation.subjectID, targetID: target, snapshot: mutation),
                                            authorization: { merge })
        #expect(try await f.store.pendingProjection() != nil)

        func expectStoredEqualsFull(_ token: KnowledgeWikiProjectionSnapshot) async throws -> [KnowledgeWikiPage] {
            let full = try KnowledgeWikiProjector.project(token.wiki)
            #expect(try rows(f, try scopeKey(f, token)).count == full.count)
            for page in full {
                let stored = try #require(await f.store.storedWikiPage(entityID: page.entity.id, meetingIDs: f.ids, scope: token.scope,
                                                                        authorization: { auth }))
                #expect(stored.entity == page.entity && stored.sections == page.sections)
            }
            return full
        }

        let merged = try await snapshot(f)
        let afterMerge = try KnowledgeWikiProjector.project(merged.wiki)
        let mergeReceipt = try await f.store.publishPendingWikiPages(merged, authorization: { auth })
        // The source's own page is gone and the target's now holds both; the pages outside the group were not rewritten.
        #expect(mergeReceipt.deleted >= 1 && mergeReceipt.upserted >= 1)
        #expect(mergeReceipt.upserted < afterMerge.count || afterMerge.count <= 2)
        #expect(afterMerge.count < before.count)
        #expect(try await f.store.pendingProjection() == nil)
        _ = try await expectStoredEqualsFull(merged)

        let undoToken = try await f.store.entityMutationSnapshot(meetingIDs: f.ids, scope: first.scope, authorization: { merge })
        _ = try await f.store.undoEntityMerge(operationID: operation, snapshot: undoToken, authorization: { merge })
        let restored = try await snapshot(f)
        _ = try await f.store.publishPendingWikiPages(restored, authorization: { auth })
        #expect(try await f.store.pendingProjection() == nil)
        let afterUndo = try await expectStoredEqualsFull(restored)
        #expect(afterUndo.count == before.count)
        // Nothing is left to do, and a full rewrite changes no page.
        #expect(try await f.store.publishPendingWikiPages(restored, authorization: { auth }).upserted == 0)
        #expect(try await publishPages(f, restored).upserted == 0)
    }

    @Test func aFailedPendingPublicationKeepsTheRevisionsPending() async throws {
        let f = try fixture(count: 2)
        try await compile(f, meetingID: f.meetings[0].id, withAction: true)
        let token = try await snapshot(f)
        await #expect(throws: Boom.self) { try await publishPendingPages(f, token) { throw Boom() } }
        #expect(try await f.store.pendingProjection() != nil)
        #expect(try rows(f, try scopeKey(f, token)).isEmpty)
    }

    @Test func theCurrentPageFallsBackToTheClaimsWhenTheStoredRowIsMissingOrDamaged() async throws {
        let f = try fixture(count: 2)
        try await compile(f, meetingID: f.meetings[0].id, withAction: true)
        let token = try await snapshot(f)
        let auth = f.auth
        let expected = try #require(try KnowledgeWikiProjector.project(token.wiki).first)
        let id = expected.entity.id
        // Nothing stored yet: rebuilt.
        let rebuilt = try #require(await f.store.currentWikiPage(entityID: id, meetingIDs: f.ids, scope: token.scope, authorization: { auth }))
        #expect(rebuilt.entity == expected.entity && rebuilt.sections == expected.sections)
        _ = try await f.store.publishPendingWikiPages(token, authorization: { auth })
        let key = try scopeKey(f, token)
        let row = try #require(f.context.fetch(FetchDescriptor<KnowledgePageProjection>(predicate: #Predicate { $0.scopeKey == key && $0.entityID == id })).first)
        row.pageData = Data([9, 9])
        try f.context.save()
        let healed = try #require(await f.store.currentWikiPage(entityID: id, meetingIDs: f.ids, scope: token.scope, authorization: { auth }))
        #expect(healed.sections == expected.sections)
        // An entity the sources do not show is refused, never reported as empty.
        await #expect(throws: KnowledgeEntityStoreError.scopeDenied) {
            try await f.store.currentWikiPage(entityID: UUID(), meetingIDs: f.ids, scope: token.scope, authorization: { auth })
        }
    }

    private func publishPendingPages(_ f: Fixture, _ token: KnowledgeWikiProjectionSnapshot,
                                     beforeSave: @escaping @Sendable () throws -> Void) async throws -> KnowledgePageRows.Receipt {
        let auth = f.auth
        return try await f.store.publishPendingWikiPages(token, authorization: { auth }, beforeSave: beforeSave)
    }

    @Test func aLibraryPastSixteenMeetingsPublishesListsAndReadsPagesOneEntityAtATime() async throws {
        let count = KnowledgeSourceSet.maximumMeetings + 4
        let f = try fixture(count: count)
        let auth = f.auth
        try await compile(f, meetingID: f.meetings[0].id, withAction: true)
        try await compile(f, meetingID: f.meetings[count - 1].id, withAction: true, withBlock: true)
        // The whole-snapshot readers still refuse more than 16 meetings.
        await #expect(throws: KnowledgeWikiStoreError.scopeDenied) {
            try await f.store.wikiProjectionSnapshot(meetingIDs: f.ids, scope: "workspace", authorization: { auth })
        }
        // Page rows serve the library: named entities only, never the full snapshot.
        let waiting = try await f.store.libraryStatus(meetingIDs: f.ids, scope: "workspace", authorization: { auth })
        #expect(waiting.storedPages == 0 && waiting.pendingRevisions > 0)
        let token = try await librarySnapshot(f)
        let receipt = try await f.store.publishPendingWikiPages(token, authorization: { auth })
        #expect(receipt.upserted > 0)
        #expect(try await f.store.pendingProjection() == nil)
        let listed = try await f.store.libraryEntities(meetingIDs: f.ids, scope: "workspace", offset: 0, limit: 100, authorization: { auth })
        #expect(listed.total == receipt.upserted && listed.entities.count == listed.total)
        #expect(listed.entities.allSatisfy { $0.claimCount > 0 })
        let names = listed.entities.map { KnowledgeEntityResolver.normalizedName($0.name) }
        #expect(names == names.sorted())
        let paged = try await f.store.libraryEntities(meetingIDs: f.ids, scope: "workspace", offset: 1, limit: 2, authorization: { auth })
        #expect(paged.entities == Array(listed.entities.dropFirst().prefix(2)) && paged.total == listed.total)
        // A query narrows the list to its matches and the total counts them, keeping the sort.
        let portal = try await f.store.libraryEntities(meetingIDs: f.ids, scope: "workspace", offset: 0, limit: 100,
                                                      query: "port", authorization: { auth })
        #expect(portal.entities.allSatisfy { $0.name == "Example portal" } && !portal.entities.isEmpty)
        #expect(portal.total == portal.entities.count)
        let alias = try await f.store.libraryEntities(meetingIDs: f.ids, scope: "workspace", offset: 0, limit: 100,
                                                      query: "portal", authorization: { auth })
        #expect(alias == portal)
        let task = try await f.store.libraryEntities(meetingIDs: f.ids, scope: "workspace", offset: 0, limit: 100,
                                                     query: "task", authorization: { auth })
        #expect(task.entities.allSatisfy { $0.name == "Example task" } && task.total == task.entities.count)
        let none = try await f.store.libraryEntities(meetingIDs: f.ids, scope: "workspace", offset: 0, limit: 100,
                                                     query: "zzzz", authorization: { auth })
        #expect(none.entities.isEmpty && none.total == 0)
        let everything = try await f.store.libraryEntities(meetingIDs: f.ids, scope: "workspace", offset: 0, limit: 100,
                                                           query: "example", authorization: { auth })
        #expect(everything == listed)
        let target = try #require(listed.entities.first)
        let page = try #require(await f.store.currentWikiPage(entityID: target.id, meetingIDs: f.ids, scope: "workspace", authorization: { auth }))
        #expect(page.entity.id == target.id)
        // Settings reads the same counts without a claim: all pages stored, nothing waiting after publication.
        let settled = try await f.store.libraryStatus(meetingIDs: f.ids, scope: "workspace", authorization: { auth })
        #expect(settled == .init(storedPages: listed.total, pendingRevisions: 0, pendingIsEverything: false))
        // Past the library ceiling a set is refused, never truncated.
        let tooMany = Set((0...KnowledgeSourceSet.libraryMaximumMeetings).map { _ in UUID() })
        await #expect(throws: KnowledgeWikiStoreError.scopeDenied) {
            try await f.store.libraryEntities(meetingIDs: tooMany, scope: "workspace", authorization: { auth })
        }
    }

    /// The expected sources and policy of a library scope, without reading a claim (the page-row path needs no snapshot).
    private func librarySnapshot(_ f: Fixture) async throws -> KnowledgeWikiProjectionSnapshot {
        let auth = f.auth
        return try await f.store.libraryProjectionToken(meetingIDs: f.ids, scope: "workspace", authorization: { auth })
    }
}
