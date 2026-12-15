import Foundation
import KurnCore
import KurnKnowledge
import Testing
@testable import Kurn

/// K7.5: the Communities list and community page project the same authorized read the Ask community tools use.
struct KnowledgeCommunityPresentationTests {
    private nonisolated static let meeting = UUID(), recording = UUID()
    private nonisolated static let alpha = UUID(), beta = UUID(), gamma = UUID(), sam = UUID(), riley = UUID()

    private nonisolated static func fact(_ subject: UUID, _ predicate: KnowledgePredicate, object: UUID) -> KnowledgeWikiSnapshot.Fact {
        .init(id: UUID(), subjectID: subject, predicate: predicate, objectID: object,
              qualifiers: .init(modality: .reported, polarity: .positive, claimKind: .internalStatusReport, authority: .attributed,
                                confidence: .medium, review: .machineExtracted),
              source: .init(meetingID: meeting, recordedAt: Date(timeIntervalSince1970: 1_790_000_000), evidence: [
                  .init(id: UUID(), recordingID: recording, segmentIDs: ["s1"], quote: "Quoted.", startMs: 0, endMs: 1_000,
                        attributedSpeaker: "Speaker 1")
              ]))
    }

    /// A chain of three projects (the larger community) and two people.
    private nonisolated static let entities: [KnowledgeWikiSnapshot.Entity] = [
        .init(id: alpha, kind: .project, name: "Alpha"), .init(id: beta, kind: .project, name: "Beta"),
        .init(id: gamma, kind: .project, name: "Gamma"), .init(id: sam, kind: .person, name: "Sam Rivera"),
        .init(id: riley, kind: .person, name: "Riley Chen")
    ]

    /// Fixed once, so every read of the fixture holds the same claim IDs.
    private nonisolated static let facts = [
        fact(alpha, .blocks, object: beta), fact(beta, .blocks, object: gamma), fact(sam, .relatesTo, object: riley)
    ]

    private nonisolated static func read(overviews: [KnowledgeCommunityNarrative.Narrative] = [],
                                         facts: [KnowledgeWikiSnapshot.Fact] = facts) throws -> KnowledgeBrowserRead {
        try KnowledgeBrowserRead(meetingIDs: [meeting], wiki: .init(revision: 3, entities: entities, facts: facts),
                                 meetingTitles: [meeting: "Weekly review"], communityNarratives: overviews)
    }

    private func partition(read: KnowledgeBrowserRead? = nil) throws -> KnowledgeCommunities.Partition {
        try KnowledgeCommunities.detect(pages: (read ?? Self.read()).pages)
    }

    @Test func anEmptyReadHasNoOverview() throws {
        let read = try Self.read(facts: [])
        #expect(KnowledgeCommunityPresentation.overview(read: read, partition: try partition(read: read)) == nil)
    }

    @Test func rowsAreLargestFirstAndTitledByTheirLeaders() throws {
        let read = try Self.read()
        let overview = try #require(KnowledgeCommunityPresentation.overview(read: read, partition: try partition(read: read)))
        let partition = try partition()
        #expect(overview.rows.count == 2)
        #expect(overview.rows.map(\.memberHash) == partition.communities.map(\.memberHash))
        #expect(overview.rows[0].memberCount == 3 && overview.rows[0].claimCount == 2)
        #expect(overview.rows[1].memberCount == 2 && overview.rows[1].claimCount == 1)
        // Beta has the most claims inside the chain, so it leads; the title joins up to three leader names.
        #expect(partition.communities[0].leaders.first == Self.beta)
        let names = Dictionary(try Self.read().pages.map { ($0.entity.id, $0.entity.name) }, uniquingKeysWith: { first, _ in first })
        let expectedTitle = partition.communities[0].leaders.prefix(3).compactMap { names[$0] }.joined(separator: " · ")
        #expect(overview.rows[0].title == expectedTitle)
        #expect(overview.rows[0].title.hasPrefix("Beta"))
        #expect(overview.linkedCount == 5)
        #expect(overview.isolatedCount == 0 && overview.converged)
    }

    /// The members' claims-inside counts are computed exactly as `get_community` reports them: each claim inside the
    /// community counts once for its subject and once for its object.
    @Test func membersAreLeadersFirstWithTheToolClaimsInside() throws {
        let community = try #require(try partition().community(of: Self.alpha))
        let detail = try #require(KnowledgeCommunityPresentation.detail(read: Self.read(), memberHash: community.memberHash,
                                                                      partition: try partition()))
        // Every member of the three-project community is a leader (leaderCount is 5), so the order is the leader order.
        #expect(detail.members.map(\.id) == community.leaders)
        #expect(detail.members.allSatisfy { $0.isLeader })
        var expected: [UUID: Int] = [:]
        let entries = Dictionary(try Self.read().pages.flatMap { $0.sections.flatMap(\.entries) }.map { ($0.fact.id, $0) },
                                 uniquingKeysWith: { first, _ in first })
        let inside = community.claimIDs.compactMap { entries[$0] }
        for entry in inside {
            expected[entry.subject.id, default: 0] += 1
            if let object = entry.object { expected[object.id, default: 0] += 1 }
        }
        for member in detail.members { #expect(member.claimsInside == expected[member.id]) }
        #expect(detail.members.first { $0.id == Self.beta }?.kind == .project)
        #expect(detail.claims.map(\.fact.id) == community.claimIDs)
    }

    @Test func aMemberListPutsNonLeaderMembersAfterTheLeaders() throws {
        // Extend the chain to six members so the largest community has a non-leader (leaderCount is 5).
        let delta = UUID(), epsilon = UUID(), zeta = UUID()
        var entities = Self.entities
        entities += [.init(id: delta, kind: .project, name: "Delta"), .init(id: epsilon, kind: .project, name: "Epsilon"),
                     .init(id: zeta, kind: .project, name: "Zeta")]
        let facts = Self.facts + [Self.fact(Self.gamma, .blocks, object: delta), Self.fact(delta, .blocks, object: epsilon),
                                  Self.fact(epsilon, .blocks, object: zeta)]
        let read = try KnowledgeBrowserRead(meetingIDs: [Self.meeting],
                                            wiki: .init(revision: 3, entities: entities, facts: facts),
                                            meetingTitles: [Self.meeting: "Weekly review"])
        let community = try #require(try KnowledgeCommunities.detect(pages: read.pages).community(of: Self.alpha))
        let detail = try #require(KnowledgeCommunityPresentation.detail(read: read, memberHash: community.memberHash,
                                                                    partition: try partition(read: read)))
        let leaders = detail.members.prefix(while: { $0.isLeader })
        #expect(leaders.map(\.id) == community.leaders)
        #expect(detail.members.dropFirst(leaders.count).allSatisfy { !$0.isLeader })
        #expect(leaders.first?.id == community.leaders.first)
    }

    @Test func aCurrentOverviewIsShownAndAStaleOneIsNot() throws {
        let community = try #require(try partition().community(of: Self.alpha))
        let cited = try #require(community.claimIDs.first)
        let current = KnowledgeCommunityNarrative.Narrative(memberHash: community.memberHash, paragraphs: [
            .init(text: "Alpha blocks Beta, which blocks Gamma.", claimIDs: [cited])
        ])
        let shown = try #require(KnowledgeCommunityPresentation.detail(read: Self.read(overviews: [current]),
                                                                       memberHash: community.memberHash,
                                                                       partition: try partition()))
        #expect(shown.overview == current)
        let stale = try #require(KnowledgeCommunityPresentation.detail(
            read: Self.read(overviews: [.init(memberHash: community.memberHash, paragraphs: [
                .init(text: "Cites a claim it lost.", claimIDs: [UUID()])
            ])]), memberHash: community.memberHash, partition: try partition()))
        #expect(stale.overview == nil)
        let foreign = try #require(KnowledgeCommunityPresentation.detail(
            read: Self.read(overviews: [.init(memberHash: "0123456789abcdef", paragraphs: [
                .init(text: "Another community's overview.", claimIDs: [cited])
            ])]), memberHash: community.memberHash, partition: try partition()))
        #expect(foreign.overview == nil)
    }

    @Test func graphOpensOnTheFirstLeader() throws {
        let community = try #require(try partition().community(of: Self.alpha))
        let detail = try #require(KnowledgeCommunityPresentation.detail(read: Self.read(), memberHash: community.memberHash,
                                                                      partition: try partition()))
        #expect(detail.graphEntityID == community.leaders[0])
        #expect(detail.graphEntityID == Self.beta)
    }

    @Test func citedEntriesResolveInCitationOrder() throws {
        let community = try #require(try partition().community(of: Self.alpha))
        let detail = try #require(KnowledgeCommunityPresentation.detail(read: Self.read(), memberHash: community.memberHash,
                                                                      partition: try partition()))
        let cited = community.claimIDs.reversed()
        let entries = KnowledgeCommunityPresentation.entries(
            citedBy: .init(text: "Both claims.", claimIDs: Array(cited)), in: detail)
        #expect(entries.map(\.fact.id) == Array(cited))
    }

    @Test func anUnknownHashHasNoDetail() throws {
        #expect(try KnowledgeCommunityPresentation.detail(read: Self.read(), memberHash: "0123456789abcdef",
                                                          partition: partition()) == nil)
    }
}
