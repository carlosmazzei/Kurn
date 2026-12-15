import Foundation
import KurnCore
import KurnKnowledge

/// K7.5: what the reader's Communities page and community page show, derived on read from the same authorized
/// `KnowledgeBrowserRead` as every other knowledge destination. Nothing is stored and no provider is called: the
/// partition is detected once per scope by `KnowledgeGraphQueryService.partition(in:)`, so a retracted claim
/// changes the next partition. A community is orientation, never evidence — its claims are read through the
/// reader's evidence routes.
enum KnowledgeCommunityPresentation {
    /// The home/list projection: one row per community, largest first (the partition's own order).
    struct Overview: Equatable, Sendable {
        struct Row: Equatable, Sendable, Identifiable {
            var id: String { memberHash }
            let memberHash: String
            /// Up to three leader names joined by " · ", falling back to member names.
            let title: String
            let memberCount: Int
            let claimCount: Int
            let leaderIDs: [UUID]
        }

        let rows: [Row]
        /// Linked identities are exactly the communities' members, so the header can count them from the rows.
        var linkedCount: Int { rows.reduce(0) { $0 + $1.memberCount } }
        /// Identities the pages show that no strong claim ties to another.
        let isolatedCount: Int
        /// False when the propagation did not settle; the partition is still deterministic.
        let converged: Bool
    }

    /// One community's page: its members, the claims between them and the still-current generated overview.
    struct Detail: Equatable, Sendable {
        struct Member: Equatable, Sendable, Identifiable {
            let id: UUID
            let name: String
            let kind: KnowledgeEntityKind?
            /// Claims inside the community that touch this member (as subject or object).
            let claimsInside: Int
            let isLeader: Bool
        }

        let community: KnowledgeCommunities.Community
        /// Leaders first (in the partition's leader order), then the rest by claims inside and name.
        let members: [Member]
        /// The claims stated between members, resolved against the read's pages in `claimIDs` order.
        let claims: [KnowledgeWikiPage.Entry]
        /// The generated overview only while it still describes the community detected now.
        let overview: KnowledgeCommunityNarrative.Narrative?
        /// Where the graph opens for this community: the first leader, else the first member.
        let graphEntityID: UUID
    }

    /// nil when the partition is empty.
    static func overview(read: KnowledgeBrowserRead, partition: KnowledgeCommunities.Partition) -> Overview? {
        guard !partition.isEmpty else { return nil }
        let names = names(read.pages)
        let rows = partition.communities.map { community in
            let leaders = community.leaders.compactMap { names[$0] }.prefix(3)
            let fallback = community.members.compactMap { names[$0] }.prefix(3)
            let shown = leaders.isEmpty ? fallback : leaders
            return Overview.Row(memberHash: community.memberHash, title: shown.joined(separator: " · "),
                                memberCount: community.members.count, claimCount: community.claimIDs.count,
                                leaderIDs: community.leaders)
        }
        return Overview(rows: rows, isolatedCount: partition.isolatedCount, converged: partition.converged)
    }

    /// nil when `memberHash` names no community of the partition — an unknown hash resolves to the reader's
    /// unavailable state like every other route whose target is gone.
    static func detail(read: KnowledgeBrowserRead, memberHash: String,
                       partition: KnowledgeCommunities.Partition) -> Detail? {
        guard let community = partition.communities.first(where: { $0.memberHash == memberHash }),
              let graphEntityID = community.leaders.first ?? community.members.first else { return nil }
        let names = names(read.pages)
        let kinds = Dictionary(read.pages.map { ($0.entity.id, $0.entity.kind) }, uniquingKeysWith: { first, _ in first })
        let entries = Dictionary(read.pages.flatMap { $0.sections.flatMap(\.entries) }.map { ($0.fact.id, $0) },
                                 uniquingKeysWith: { first, _ in first })
        let claims = community.claimIDs.compactMap { entries[$0] }
        var claimsOf: [UUID: Int] = [:]
        for entry in claims {
            claimsOf[entry.subject.id, default: 0] += 1
            if let object = entry.object { claimsOf[object.id, default: 0] += 1 }
        }
        let leaders = Set(community.leaders)
        let leaderRank = Dictionary(community.leaders.enumerated().map { ($0.element, $0.offset) },
                                    uniquingKeysWith: { first, _ in first })
        let members = community.members
            .map { Detail.Member(id: $0, name: names[$0] ?? "", kind: kinds[$0],
                                 claimsInside: claimsOf[$0] ?? 0, isLeader: leaders.contains($0)) }
            .sorted { lhs, rhs in
                let leftRank = leaderRank[lhs.id] ?? Int.max, rightRank = leaderRank[rhs.id] ?? Int.max
                if leftRank != rightRank { return leftRank < rightRank }
                if lhs.claimsInside != rhs.claimsInside { return lhs.claimsInside > rhs.claimsInside }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) != .orderedDescending
            }
        let overview = read.communityNarratives.first { KnowledgeCommunityNarrative.isCurrent($0, for: community) }
        return Detail(community: community, members: members, claims: claims, overview: overview,
                      graphEntityID: graphEntityID)
    }

    /// The community's claims a narrative paragraph cites, in citation order; IDs the community does not hold are skipped.
    static func entries(citedBy paragraph: KnowledgeCommunityNarrative.Narrative.Paragraph,
                        in detail: Detail) -> [KnowledgeWikiPage.Entry] {
        paragraph.claimIDs.compactMap { id in detail.claims.first { $0.fact.id == id } }
    }

    /// Every name the pages give an identity (page, subject and object), first win — the rule the Ask tool uses.
    private static func names(_ pages: [KnowledgeWikiPage]) -> [UUID: String] {
        Dictionary(pages.flatMap { page in
            [(page.entity.id, page.entity.name)] + page.sections.flatMap(\.entries).flatMap { entry in
                [(entry.subject.id, entry.subject.name)] + (entry.object.map { [($0.id, $0.name)] } ?? [])
            }
        }, uniquingKeysWith: { first, _ in first })
    }
}
