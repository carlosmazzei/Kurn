import Foundation
import Testing
@testable import KurnCore

struct KnowledgeCommunitiesTests {
    private let meeting = UUID()

    private func entity(_ name: String) -> KnowledgeWikiSnapshot.Entity { .init(id: UUID(), kind: .project, name: name) }

    private func fact(_ subject: UUID, _ object: UUID, modality: KnowledgeModality = .reported,
                      polarity: KnowledgePolarity = .positive) -> KnowledgeWikiSnapshot.Fact {
        .init(id: UUID(), subjectID: subject, predicate: .relatesTo, objectID: object,
              qualifiers: .init(modality: modality, polarity: polarity, claimKind: .internalStatusReport, authority: .attributed,
                                confidence: .medium, review: .machineExtracted),
              source: .init(meetingID: meeting, recordedAt: Date(timeIntervalSince1970: 1_790_000_000), evidence: [
                  .init(id: UUID(), recordingID: UUID(), segmentIDs: ["s1"], quote: "Quoted.", startMs: 0, endMs: 1_000,
                        attributedSpeaker: "Speaker 1"),
              ]))
    }

    private func pages(_ entities: [KnowledgeWikiSnapshot.Entity], _ facts: [KnowledgeWikiSnapshot.Fact]) throws -> [KnowledgeWikiPage] {
        try KnowledgeWikiProjector.project(.init(revision: 1, entities: entities, facts: facts))
    }

    /// Three identities all tied to each other: a triangle always settles into one community.
    private func triangle(_ names: [String]) -> (entities: [KnowledgeWikiSnapshot.Entity], facts: [KnowledgeWikiSnapshot.Fact]) {
        let members = names.map(entity)
        return (members, [fact(members[0].id, members[1].id), fact(members[1].id, members[2].id), fact(members[0].id, members[2].id)])
    }

    @Test func separateGroupsOfClaimsAreSeparateCommunities() throws {
        let left = triangle(["A1", "A2", "A3"]), right = triangle(["B1", "B2", "B3"])
        let partition = try KnowledgeCommunities.detect(pages: pages(left.entities + right.entities, left.facts + right.facts))
        #expect(partition.communities.count == 2 && partition.linkedCount == 6 && partition.isolatedCount == 0 && partition.converged)
        let members = Set(partition.communities.map { Set($0.members) })
        #expect(members == [Set(left.entities.map(\.id)), Set(right.entities.map(\.id))])
        // Each community lists exactly its own three claims and a leader among its members.
        for community in partition.communities {
            #expect(community.claimIDs.count == 3 && Set(community.claimIDs).isSubset(of: Set((left.facts + right.facts).map(\.id))))
            #expect(community.leaders.count == 3 && Set(community.leaders) == Set(community.members))
        }
    }

    @Test func theResultDoesNotDependOnTheOrderOfThePagesOrTheClaims() throws {
        let left = triangle(["A1", "A2", "A3"]), right = triangle(["B1", "B2", "B3"])
        let entities = left.entities + right.entities, facts = left.facts + right.facts
        let reference = try KnowledgeCommunities.detect(pages: pages(entities, facts))
        for seed in 0..<6 {
            var generator = SeededGenerator(seed: UInt64(seed + 1))
            let shuffled = try pages(entities.shuffled(using: &generator), facts.shuffled(using: &generator))
            #expect(try KnowledgeCommunities.detect(pages: shuffled.shuffled(using: &generator)) == reference)
        }
    }

    @Test func onlyStrongClaimsTieIdentitiesTogether() throws {
        let members = ["P", "Q", "R", "S", "T"].map(entity)
        let facts = [fact(members[0].id, members[1].id, modality: .proposed), fact(members[1].id, members[2].id, polarity: .negative),
                     fact(members[2].id, members[3].id, modality: .hypothetical), fact(members[3].id, members[4].id, modality: .disputed)]
        let partition = try KnowledgeCommunities.detect(pages: pages(members, facts))
        #expect(partition.isEmpty && partition.linkedCount == 0 && partition.isolatedCount == 5)
        // One established claim between two of them is enough for a community of those two.
        let linked = try KnowledgeCommunities.detect(pages: pages(members, facts + [fact(members[0].id, members[1].id)]))
        #expect(linked.communities.count == 1 && Set(linked.communities[0].members) == [members[0].id, members[1].id])
        #expect(linked.isolatedCount == 3 && linked.community(of: members[4].id) == nil)
    }

    @Test func moreThanOneClaimBetweenAPairStillMakesOneCommunity() throws {
        let pair = ["U", "V"].map(entity)
        let partition = try KnowledgeCommunities.detect(pages: pages(pair, [fact(pair[0].id, pair[1].id), fact(pair[1].id, pair[0].id)]))
        #expect(partition.communities.count == 1 && !partition.communities[0].claimIDs.isEmpty)
    }

    @Test func aCommunityThatGrowsIsRegeneratedAndTheOthersAreKept() throws {
        let left = triangle(["A1", "A2", "A3"]), right = triangle(["B1", "B2", "B3"])
        let before = try KnowledgeCommunities.detect(pages: pages(left.entities + right.entities, left.facts + right.facts))
        // A new identity tied to the first triangle only.
        let extra = entity("A4")
        let after = try KnowledgeCommunities.detect(pages: pages(left.entities + right.entities + [extra],
                                                               left.facts + right.facts + [fact(left.entities[0].id, extra.id)]))
        let changes = KnowledgeCommunities.changes(from: before, to: after)
        let grown = try #require(after.community(of: extra.id))
        #expect(Set(grown.members) == Set(left.entities.map(\.id) + [extra.id]))
        #expect(changes.regenerate == [grown])
        let untouched = try #require(before.community(of: right.entities[0].id))
        #expect(changes.kept == [untouched.memberHash])
        let shrunk = try #require(before.community(of: left.entities[0].id))
        #expect(changes.removed == [shrunk.memberHash])
        // An unchanged read regenerates nothing.
        let same = KnowledgeCommunities.changes(from: before, to: before)
        #expect(same.regenerate.isEmpty && same.removed.isEmpty && Set(same.kept) == Set(before.communities.map(\.memberHash)))
    }

    @Test func theMemberHashNamesAMembershipAndNothingElse() throws {
        let left = triangle(["A1", "A2", "A3"]), right = triangle(["B1", "B2", "B3"])
        let partition = try KnowledgeCommunities.detect(pages: pages(left.entities + right.entities, left.facts + right.facts))
        let hashes = partition.communities.map(\.memberHash)
        #expect(Set(hashes).count == 2 && hashes.allSatisfy { $0.count == 16 && $0.allSatisfy(\.isHexDigit) })
        // The same members hash the same whatever the claims between them.
        let again = try KnowledgeCommunities.detect(pages: pages(left.entities, left.facts + [fact(left.entities[0].id, left.entities[1].id)]))
        let original = try #require(partition.community(of: left.entities[0].id))
        #expect(again.communities.map(\.memberHash) == [original.memberHash])
    }

    @Test func churnCountsASplitAndAMergeButNotAGrowth() {
        let ids = (0..<5).map { _ in UUID() }
        func community(_ members: [UUID]) -> KnowledgeCommunities.Community {
            let sorted = members.sorted { $0.uuidString < $1.uuidString }
            return .init(memberHash: KnowledgeCommunities.hash(of: sorted), members: sorted, claimIDs: [], leaders: [])
        }
        func partition(_ groups: [[UUID]]) -> KnowledgeCommunities.Partition {
            .init(communities: groups.map(community), linkedCount: groups.flatMap { $0 }.count, isolatedCount: 0, converged: true)
        }
        let whole = partition([Array(ids[0..<4])])
        let halves = partition([Array(ids[0..<2]), Array(ids[2..<4])])
        #expect(KnowledgeCommunities.churn(from: whole, to: whole) == 0)
        // A split and the matching merge move half of the identities, either way round.
        #expect(KnowledgeCommunities.churn(from: whole, to: halves) == 0.5)
        #expect(KnowledgeCommunities.churn(from: halves, to: whole) == 0.5)
        // A newcomer is not in both partitions, so it moves nobody.
        #expect(KnowledgeCommunities.churn(from: whole, to: partition([Array(ids[0..<5])])) == 0)
        #expect(KnowledgeCommunities.churn(from: partition([]), to: whole) == 0)
    }

    @Test func aLibraryPastTheBoundIsRefusedNotPartitionedFromAPrefix() throws {
        let count = KnowledgeCommunities.maximumNodes + 2
        let members = (0..<count).map { entity("N\($0)") }
        // A chain ties every identity to the next, past the bound.
        let facts = (0..<count - 1).map { fact(members[$0].id, members[$0 + 1].id) }
        // The projector refuses this many entities itself; build the pages the bound sees directly.
        let pages = members.enumerated().map { index, member in
            KnowledgeWikiPage(entity: member, revision: 1, sections: index < facts.count
                ? [.init(kind: .claims, entries: [.init(fact: facts[index], subject: member, object: members[index + 1])])] : [],
                              narrative: nil)
        }
        #expect(throws: KnowledgeCommunities.Failure.tooLarge) { try KnowledgeCommunities.detect(pages: pages) }
    }
}

/// A fixed-seed generator, so a shuffle in a test is the same on every run.
private struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state = state &+ 0x9e37_79b9_7f4a_7c15
        var value = state
        value = (value ^ (value >> 30)) &* 0xbf58_476d_1ce4_e5b9
        value = (value ^ (value >> 27)) &* 0x94d0_49bb_1331_11eb
        return value ^ (value >> 31)
    }
}
