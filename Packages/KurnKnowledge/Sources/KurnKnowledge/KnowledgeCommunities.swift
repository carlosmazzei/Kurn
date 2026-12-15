import Foundation

/// K7.5: communities of the knowledge graph, found from the pages of one authorized read. A community is a set of
/// identities that stated claims tie together more than they tie anything else; it is a way to orient a question
/// ("what is this part of the library about"), never evidence. Pure, Foundation-only, computed on read and never
/// stored, so a retracted claim changes the next partition and nothing has to be invalidated.
///
/// Detection is a **full pass every time**: weighted label propagation in a fixed order over at most
/// `maximumNodes` identities, which costs microseconds next to a model call. What is incremental is what costs
/// money: every community carries a hash of its members, so a narrative is regenerated only where
/// `changes(from:to:)` reports a community whose members changed. A full rebuild is the definition of the result, so
/// an "incremental equals full rebuild" guarantee needs no local-update algorithm to prove.
public enum KnowledgeCommunities {
    /// A community: its members, the stated claims inside it and who leads it. Its members are connected: every one
    /// reaches every other through `claimIDs`. The member hash names the membership only, so a narrative kept
    /// because its hash is unchanged must still be checked against `claimIDs`: a claim it cites that the community no
    /// longer holds (retracted, or no longer strong) makes it stale even when the members are the same.
    public struct Community: Equatable, Sendable, Identifiable {
        /// The member hash: the identity of this exact membership. A community whose members change is another one.
        public var id: String { memberHash }
        public let memberHash: String
        /// Member identities, in UUID order.
        public let members: [UUID]
        /// The stated claims between two members, in UUID order: the premises a narrative about it may cite.
        public let claimIDs: [UUID]
        /// Up to `leaderCount` members with the most claims inside the community, most first (ties by ID).
        public let leaders: [UUID]
    }

    /// The partition of one read.
    public struct Partition: Equatable, Sendable {
        /// Communities, largest first (ties by member hash).
        public let communities: [Community]
        /// Identities with at least one stated claim to another identity, so every one is in a community.
        public let linkedCount: Int
        /// Identities the pages show that no strong claim ties to another: they belong to no community.
        public let isolatedCount: Int
        /// The propagation settled before `maximumIterations`; when false the partition is still deterministic.
        public let converged: Bool

        public var isEmpty: Bool { communities.isEmpty }

        /// The community `id` belongs to, if any.
        public func community(of id: UUID) -> Community? { communities.first { $0.members.contains(id) } }
    }

    public enum Failure: Error, Equatable, Sendable {
        /// More identities than `maximumNodes`: refused rather than partitioned from a prefix.
        case tooLarge
    }

    public static let maximumNodes = 4_096
    public static let maximumIterations = 20
    public static let leaderCount = 5

    /// Partitions the identities the `pages` tie together. Only strong premises count, as for derived edges: a
    /// positive, established (not proposed, hypothetical or disputed), not inferred claim between two different
    /// identities; each such claim adds one to the weight between them. Identical for any page order.
    public static func detect(pages: [KnowledgeWikiPage]) throws -> Partition {
        var entityIDs = Set<UUID>()
        var seen = Set<UUID>()
        var claims: [(id: UUID, a: UUID, b: UUID)] = []
        for page in pages {
            entityIDs.insert(page.entity.id)
            for entry in page.sections.flatMap(\.entries) {
                entityIDs.insert(entry.subject.id)
                guard let object = entry.object else { continue }
                entityIDs.insert(object.id)
                let fact = entry.fact
                guard seen.insert(fact.id).inserted, entry.subject.id != object.id, fact.qualifiers.polarity == .positive,
                      fact.qualifiers.modality != .inferred, !KnowledgeTemporalReducer.tentative.contains(fact.qualifiers.modality)
                else { continue }
                claims.append((fact.id, entry.subject.id, object.id))
            }
        }
        var weights: [UUID: [UUID: Int]] = [:]
        for claim in claims {
            weights[claim.a, default: [:]][claim.b, default: 0] += 1
            weights[claim.b, default: [:]][claim.a, default: 0] += 1
        }
        let nodes = weights.keys.sorted { $0.uuidString < $1.uuidString }
        guard nodes.count <= maximumNodes else { throw Failure.tooLarge }

        var labels = Dictionary(uniqueKeysWithValues: nodes.map { ($0, $0) })
        var converged = false
        for _ in 0..<maximumIterations {
            var changed = false
            for node in nodes {
                let next = bestLabel(for: node, neighbours: weights[node] ?? [:], labels: labels)
                if next != labels[node] {
                    labels[node] = next
                    changed = true
                }
            }
            if !changed {
                converged = true
                break
            }
        }

        var groups: [UUID: [UUID]] = [:]
        for node in nodes { groups[labels[node] ?? node, default: []].append(node) }
        // A label can outlive the path that spread it: two groups may keep one label after the identity between them
        // moved to another, so a label's members are split into the groups claims actually connect.
        let connected = groups.values.flatMap { members in components(of: members, weights: weights) }
        let communities = connected.map { members in community(members, claims: claims) }.sorted { lhs, rhs in
            lhs.members.count != rhs.members.count ? lhs.members.count > rhs.members.count : lhs.memberHash < rhs.memberHash
        }
        return Partition(communities: communities, linkedCount: nodes.count, isolatedCount: max(0, entityIDs.count - nodes.count),
                         converged: converged)
    }

    /// `members` split into the groups the claims between them connect; two members with no claim path inside
    /// `members` are in different groups. Deterministic: groups are sorted by their callers.
    private static func components(of members: [UUID], weights: [UUID: [UUID: Int]]) -> [[UUID]] {
        let inside = Set(members)
        var seen = Set<UUID>()
        var result: [[UUID]] = []
        for start in members.sorted(by: { $0.uuidString < $1.uuidString }) where seen.insert(start).inserted {
            var group: [UUID] = []
            var pending = [start]
            while let node = pending.popLast() {
                group.append(node)
                for neighbour in (weights[node] ?? [:]).keys where inside.contains(neighbour) && seen.insert(neighbour).inserted {
                    pending.append(neighbour)
                }
            }
            result.append(group)
        }
        return result
    }

    /// The label with the most claim weight among `node`'s neighbours; the node's own label wins a tie, otherwise the
    /// smallest label, so the order of a tie never depends on dictionary iteration.
    private static func bestLabel(for node: UUID, neighbours: [UUID: Int], labels: [UUID: UUID]) -> UUID {
        var weightByLabel: [UUID: Int] = [:]
        for (neighbour, weight) in neighbours { weightByLabel[labels[neighbour] ?? neighbour, default: 0] += weight }
        let best = weightByLabel.values.max() ?? 0
        let candidates = weightByLabel.filter { $0.value == best }.keys
        let current = labels[node] ?? node
        if candidates.contains(current) { return current }
        return candidates.min { $0.uuidString < $1.uuidString } ?? current
    }

    private static func community(_ members: [UUID], claims: [(id: UUID, a: UUID, b: UUID)]) -> Community {
        let sortedMembers = members.sorted { $0.uuidString < $1.uuidString }
        let set = Set(sortedMembers)
        let inside = claims.filter { set.contains($0.a) && set.contains($0.b) }
        var degree: [UUID: Int] = [:]
        for claim in inside {
            degree[claim.a, default: 0] += 1
            degree[claim.b, default: 0] += 1
        }
        let leaders = sortedMembers.sorted { lhs, rhs in
            let left = degree[lhs] ?? 0, right = degree[rhs] ?? 0
            return left != right ? left > right : lhs.uuidString < rhs.uuidString
        }.prefix(leaderCount)
        return Community(memberHash: hash(of: sortedMembers), members: sortedMembers,
                         claimIDs: inside.map(\.id).sorted { $0.uuidString < $1.uuidString }, leaders: Array(leaders))
    }

    /// FNV-1a over the members' lowercase UUID strings, 16 hex digits. An identity for a membership, not a security
    /// property: a collision would only skip regenerating one narrative.
    static func hash(of members: [UUID]) -> String {
        var value: UInt64 = 0xcbf2_9ce4_8422_2325
        for member in members {
            for byte in member.uuidString.lowercased().utf8 {
                value ^= UInt64(byte)
                value = value &* 0x100_0000_01b3
            }
            value ^= 0x2c
            value = value &* 0x100_0000_01b3
        }
        let digits = String(value, radix: 16)
        return String(repeating: "0", count: 16 - digits.count) + digits
    }

    /// What changed between two partitions where a narrative is concerned.
    public struct Changes: Equatable, Sendable {
        /// Communities of `to` whose member hash `from` did not have: their narratives are regenerated.
        public let regenerate: [Community]
        /// Member hashes of `from` that `to` no longer has: their narratives are dropped.
        public let removed: [String]
        /// Member hashes both have: the composition is unchanged, so their narratives may stay. This confirms the
        /// members only, not the citations: each kept narrative must still be checked against the community's
        /// `claimIDs` and regenerated when a claim it cites is gone.
        public let kept: [String]
    }

    /// The communities whose narrative must be regenerated, dropped or kept. A changed membership always costs a call;
    /// a kept one (same members) costs none unless a claim its narrative cites is no longer in `claimIDs`, which the
    /// caller checks, because the member hash does not name the claims.
    public static func changes(from old: Partition, to new: Partition) -> Changes {
        let before = Set(old.communities.map(\.memberHash)), after = Set(new.communities.map(\.memberHash))
        return Changes(regenerate: new.communities.filter { !before.contains($0.memberHash) },
                       removed: before.subtracting(after).sorted(),
                       kept: before.intersection(after).sorted())
    }

    /// How much of the library moved between two partitions, from 0 (every identity kept its community) to 1: of the
    /// identities both partitions place, the share that is not in the best-matching community of the other. A merge of
    /// two communities and a split of one both count, so it is symmetric. It is the larger of the two one-sided
    /// shares, not their sum, so one reorganisation seen from both sides is not counted twice: a split in one place
    /// and a merge in another read as the larger of the two, and a bound per added meeting is set against that
    /// reading. The stated bound is the caller's to check.
    public static func churn(from old: Partition, to new: Partition) -> Double {
        let common = Set(old.communities.flatMap(\.members)).intersection(new.communities.flatMap(\.members))
        guard !common.isEmpty else { return 0 }
        return max(moved(old, against: new, common: common), moved(new, against: old, common: common))
    }

    private static func moved(_ lhs: Partition, against rhs: Partition, common: Set<UUID>) -> Double {
        var kept = 0
        for community in lhs.communities {
            let members = Set(community.members).intersection(common)
            kept += rhs.communities.map { members.intersection($0.members).count }.max() ?? 0
        }
        return Double(common.count - kept) / Double(common.count)
    }
}
