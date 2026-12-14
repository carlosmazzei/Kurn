import Foundation
import Testing
@testable import KurnKnowledge

struct KnowledgePageStorageTests {
    private let a = UUID(uuidString: "00000000-0000-0000-0000-00000000000A")!
    private let b = UUID(uuidString: "00000000-0000-0000-0000-00000000000B")!
    private let c = UUID(uuidString: "00000000-0000-0000-0000-00000000000C")!
    private let digestOne = "0123456789abcdef"
    private let digestTwo = "fedcba9876543210"

    // MARK: - Digest

    @Test func aDigestIsSixteenLowercaseHexDigitsAndIgnoresTheRevision() throws {
        let fixture = KnowledgeSearchEntityCacheTests.Fixture()
        let first = try fixture.pages(revision: 1)[0]
        let later = try fixture.pages(revision: 9)[0]
        let changed = try fixture.pages(quote: "Different wording.")[0]
        let digest = try KnowledgePageDigest.of(first)
        #expect(KnowledgePageDigest.isWellFormed(digest))
        #expect(try KnowledgePageDigest.of(later) == digest)
        #expect(try KnowledgePageDigest.of(changed) != digest)
        #expect(try KnowledgeSearchEntityCache.digest(of: first) == digest)
    }

    @Test func onlyTheDigestShapeIsWellFormed() {
        #expect(KnowledgePageDigest.isWellFormed("0123456789abcdef"))
        #expect(!KnowledgePageDigest.isWellFormed("0123456789ABCDEF"))
        #expect(!KnowledgePageDigest.isWellFormed("0123456789abcde"))
        #expect(!KnowledgePageDigest.isWellFormed("0123456789abcdeg"))
        #expect(!KnowledgePageDigest.isWellFormed(""))
    }

    // MARK: - Dirty set

    @Test func theSubjectsAndObjectsOfChangedClaimsAreDirty() {
        let set = KnowledgeDirtySet(touching: [(subject: a, object: b), (subject: c, object: nil)])
        #expect(set.entityIDs == [a, b, c])
        #expect(set.contains(a) && !set.isEverything && !set.isEmpty)
        #expect(KnowledgeDirtySet.none.isEmpty && !KnowledgeDirtySet.none.contains(a))
    }

    @Test func everythingAbsorbsAndContainsAll() {
        let some = KnowledgeDirtySet(entities: [a])
        #expect(some.union(.everything).isEverything && KnowledgeDirtySet.everything.union(some).isEverything)
        #expect(KnowledgeDirtySet.everything.contains(a) && KnowledgeDirtySet.everything.entityIDs == nil)
        #expect(some.union(KnowledgeDirtySet(entities: [b])).entityIDs == [a, b])
    }

    @Test func aSetPastTheLimitReadsAsEverythingNeverTruncated() {
        let ids = Set((0...KnowledgeDirtySet.limit).map { _ in UUID() })
        #expect(KnowledgeDirtySet(entities: ids).isEverything)
        let atLimit = Set(ids.prefix(KnowledgeDirtySet.limit))
        #expect(KnowledgeDirtySet(entities: atLimit).entityIDs == atLimit)
    }

    @Test func closingOverMergeGroupsReachesBothSidesOfAMerge() {
        let groups: [UUID: Set<UUID>] = [a: [a, b], b: [a, b]]
        #expect(KnowledgeDirtySet(entities: [b]).closing(over: groups).entityIDs == [a, b])
        #expect(KnowledgeDirtySet(entities: [c]).closing(over: groups).entityIDs == [c])
        #expect(KnowledgeDirtySet.everything.closing(over: groups).isEverything)
    }

    @Test func aDirtySetRoundTripsWithCanonicalBytes() throws {
        let set = KnowledgeDirtySet(entities: [c, a, b])
        let bytes = try set.encoded()
        #expect(try KnowledgeDirtySet(entities: [a, b, c]).encoded() == bytes)
        #expect(KnowledgeDirtySet.decoding(bytes) == set)
        #expect(KnowledgeDirtySet.decoding(try KnowledgeDirtySet.everything.encoded()).isEverything)
        #expect(KnowledgeDirtySet.decoding(try KnowledgeDirtySet.none.encoded()).isEmpty)
    }

    @Test func unknownOrUnreadableDirtySetsReadAsEverythingNeverEmpty() {
        #expect(KnowledgeDirtySet.decoding(nil).isEverything)
        #expect(KnowledgeDirtySet.decoding(Data("not json".utf8)).isEverything)
        #expect(KnowledgeDirtySet.decoding(Data(#"{"version":2,"everything":false,"entities":[]}"#.utf8)).isEverything)
        #expect(KnowledgeDirtySet.decoding(Data(#"{"version":1,"everything":true,"entities":["00000000-0000-0000-0000-00000000000a"]}"#.utf8)).isEverything)
        #expect(KnowledgeDirtySet.decoding(Data(#"{"version":1,"everything":false,"entities":["NOT-A-UUID"]}"#.utf8)).isEverything)
        #expect(KnowledgeDirtySet.decoding(Data(#"{"version":1,"everything":false,"entities":["00000000-0000-0000-0000-00000000000A"]}"#.utf8)).isEverything)
        let twice = #"{"version":1,"everything":false,"entities":["00000000-0000-0000-0000-00000000000a","00000000-0000-0000-0000-00000000000a"]}"#
        #expect(KnowledgeDirtySet.decoding(Data(twice.utf8)).isEverything)
    }

    // MARK: - Index

    @Test func anIndexRefusesWhatItCannotHoldInsteadOfTruncating() throws {
        #expect(throws: KnowledgePageIndex.Failure.invalidScope) { try KnowledgePageIndex(scopeKey: "", canonicalRevision: 1) }
        #expect(throws: KnowledgePageIndex.Failure.invalidDigest) {
            try KnowledgePageIndex(scopeKey: "s", canonicalRevision: 1, digests: [self.a: "short"])
        }
        let many = Dictionary(uniqueKeysWithValues: (0...KnowledgePageIndex.entityLimit).map { _ in (UUID(), digestOne) })
        #expect(throws: KnowledgePageIndex.Failure.tooManyEntities) {
            try KnowledgePageIndex(scopeKey: "s", canonicalRevision: 1, digests: many)
        }
    }

    @Test func aPlanUpsertsWhatMovedDeletesWhatLostItsClaimsAndKeepsTheRest() throws {
        let index = try KnowledgePageIndex(scopeKey: "s", canonicalRevision: 1, digests: [a: digestOne, b: digestOne, c: digestOne])
        let plan = index.plan(dirty: KnowledgeDirtySet(entities: [a, b, c]), projected: [a: digestTwo, c: digestOne])
        #expect(plan.upserts == [a] && plan.deletes == [b] && plan.unchanged == [c] && !plan.isEmpty)
    }

    @Test func aNewEntityIsUpsertedAndAnUnknownOneWithNoClaimsIsIgnored() throws {
        let index = try KnowledgePageIndex(scopeKey: "s", canonicalRevision: 1)
        let plan = index.plan(dirty: KnowledgeDirtySet(entities: [a, b]), projected: [a: digestOne])
        #expect(plan.upserts == [a] && plan.deletes.isEmpty && plan.unchanged.isEmpty)
    }

    @Test func aPlanOnlyLooksAtTheDirtyEntities() throws {
        let index = try KnowledgePageIndex(scopeKey: "s", canonicalRevision: 1, digests: [a: digestOne, b: digestOne])
        let plan = index.plan(dirty: KnowledgeDirtySet(entities: [a]), projected: [a: digestOne, b: digestTwo, c: digestTwo])
        #expect(plan.unchanged == [a] && plan.upserts.isEmpty && plan.deletes.isEmpty && plan.isEmpty)
    }

    @Test func everythingTreatsTheProjectionAsTheWholeLibrary() throws {
        let index = try KnowledgePageIndex(scopeKey: "s", canonicalRevision: 1, digests: [a: digestOne, b: digestOne])
        let plan = index.plan(dirty: .everything, projected: [a: digestOne, c: digestTwo])
        #expect(plan.unchanged == [a] && plan.upserts == [c] && plan.deletes == [b])
    }

    @Test func applyingAPlanGivesTheProjectedDigestsAtTheNewRevision() throws {
        let index = try KnowledgePageIndex(scopeKey: "s", canonicalRevision: 1, digests: [a: digestOne, b: digestOne])
        let projected = [a: digestTwo, c: digestOne]
        let plan = index.plan(dirty: .everything, projected: projected)
        let next = try index.applying(plan, projected: projected, canonicalRevision: 4)
        #expect(next.digests == projected && next.canonicalRevision == 4 && next.scopeKey == "s")
        #expect(index.digests[b] == digestOne)
        #expect(throws: KnowledgePageIndex.Failure.invalidDigest) {
            try index.applying(plan, projected: [:], canonicalRevision: 4)
        }
    }

    @Test func incrementalPlansReachTheSameIndexAsAFullRebuild() throws {
        // Start from a library, change two entities, remove one, add one: the dirty plan and the full plan agree.
        let start = try KnowledgePageIndex(scopeKey: "s", canonicalRevision: 1, digests: [a: digestOne, b: digestOne, c: digestOne])
        let d = UUID()
        let projected = [a: digestTwo, b: digestOne, d: digestOne]
        let dirty = KnowledgeDirtySet(entities: [a, c, d])
        let incremental = try start.applying(start.plan(dirty: dirty, projected: projected.filter { dirty.contains($0.key) }),
            projected: projected, canonicalRevision: 2)
        let full = try start.applying(start.plan(dirty: .everything, projected: projected), projected: projected, canonicalRevision: 2)
        #expect(incremental.digests == full.digests)
        #expect(incremental.digests.keys.contains(c) == false)
    }

    @Test func anIndexRoundTripsWithCanonicalBytesAndRefusesMalformedOnes() throws {
        let index = try KnowledgePageIndex(scopeKey: "scope", canonicalRevision: 7, digests: [b: digestTwo, a: digestOne])
        let bytes = try index.encoded()
        #expect(try JSONDecoder().decode(KnowledgePageIndex.self, from: bytes) == index)
        #expect(try KnowledgePageIndex(scopeKey: "scope", canonicalRevision: 7, digests: [a: digestOne, b: digestTwo]).encoded() == bytes)
        let bad = #"{"version":2,"scopeKey":"s","canonicalRevision":1,"pages":[]}"#
        #expect(throws: KnowledgePageIndex.Failure.unsupportedVersion) {
            try JSONDecoder().decode(KnowledgePageIndex.self, from: Data(bad.utf8))
        }
        let upper = #"{"version":1,"scopeKey":"s","canonicalRevision":1,"pages":[{"entity":"00000000-0000-0000-0000-00000000000A","digest":"0123456789abcdef"}]}"#
        #expect(throws: KnowledgePageIndex.Failure.invalidDigest) {
            try JSONDecoder().decode(KnowledgePageIndex.self, from: Data(upper.utf8))
        }
    }
}
