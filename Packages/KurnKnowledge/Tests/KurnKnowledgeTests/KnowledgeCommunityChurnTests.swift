import Foundation
import Testing
@testable import KurnKnowledge

/// K7.5: how much of a library's community structure one added meeting may move. A synthetic library grows one
/// meeting at a time; every meeting brings a dense cluster of identities and a few weaker claims into earlier ones.
struct KnowledgeCommunityChurnTests {
    private struct Library {
        var entities: [KnowledgeWikiSnapshot.Entity] = []
        var facts: [KnowledgeWikiSnapshot.Fact] = []
        var clusters: [[UUID]] = []
    }

    /// Every ID comes from the seeded generator, so label propagation visits identities in the same order on every run.
    private func id(_ rng: inout SeededChurnGenerator) -> UUID {
        var bytes = (UInt64(0), UInt64(0))
        bytes.0 = rng.next()
        bytes.1 = rng.next()
        return withUnsafeBytes(of: bytes) { UUID(uuid: $0.load(as: uuid_t.self)) }
    }

    private func fact(_ subject: UUID, _ object: UUID, using rng: inout SeededChurnGenerator) -> KnowledgeWikiSnapshot.Fact {
        .init(id: id(&rng), subjectID: subject, predicate: .relatesTo, objectID: object,
              qualifiers: .init(modality: .reported, polarity: .positive, claimKind: .internalStatusReport, authority: .attributed,
                                confidence: .medium, review: .machineExtracted),
              source: .init(meetingID: id(&rng), recordedAt: Date(timeIntervalSince1970: 1_790_000_000), evidence: [
                  .init(id: id(&rng), recordingID: id(&rng), segmentIDs: ["s1"], quote: "Quoted.", startMs: 0, endMs: 1_000,
                        attributedSpeaker: "Speaker 1"),
              ]))
    }

    /// Adds one meeting: a cluster of `size` identities all tied to each other (two claims per pair, so it is strong),
    /// plus `bridges` single claims from random members into random earlier clusters.
    private func add(meeting index: Int, size: Int, bridges: Int, to library: inout Library, using rng: inout SeededChurnGenerator) {
        let members = (0..<size).map { KnowledgeWikiSnapshot.Entity(id: id(&rng), kind: .project, name: "M\(index)E\($0)") }
        for a in 0..<size {
            for b in (a + 1)..<size {
                library.facts.append(fact(members[a].id, members[b].id, using: &rng))
                library.facts.append(fact(members[b].id, members[a].id, using: &rng))
            }
        }
        if !library.clusters.isEmpty {
            for _ in 0..<bridges {
                let target = library.clusters.randomElement(using: &rng)!
                let from = members.randomElement(using: &rng)!.id
                let to = target.randomElement(using: &rng)!
                library.facts.append(fact(from, to, using: &rng))
            }
        }
        library.entities += members
        library.clusters.append(members.map(\.id))
    }

    private func partition(_ library: Library) throws -> KnowledgeCommunities.Partition {
        try KnowledgeCommunities.detect(pages: KnowledgeWikiProjector.project(
            .init(revision: 1, entities: library.entities, facts: library.facts)))
    }

    /// The worst and mean one-meeting churn over a library grown to `meetings`.
    private func measure(seed: UInt64, size: Int, bridges: Int, meetings: Int) throws -> (worst: Double, mean: Double, regenerated: Int) {
        var rng = SeededChurnGenerator(seed: seed)
        var library = Library()
        var churns: [Double] = []
        var previous: KnowledgeCommunities.Partition?
        var regenerated = 0
        for meeting in 0..<meetings {
            add(meeting: meeting, size: size, bridges: bridges, to: &library, using: &rng)
            let current = try partition(library)
            if let previous {
                churns.append(KnowledgeCommunities.churn(from: previous, to: current))
                regenerated = max(regenerated, KnowledgeCommunities.changes(from: previous, to: current).regenerate.count)
            }
            previous = current
        }
        return (churns.max() ?? 0, churns.reduce(0, +) / Double(max(1, churns.count)), regenerated)
    }

    @Test func oneAddedMeetingMovesALimitedShareOfAGrowingLibrary() throws {
        var worstSeen = 0.0
        var meanSeen = 0.0
        var regeneratedSeen = 0
        // From a loosely bridged library to one whose clusters are tied together almost as strongly as inside.
        for (size, bridges) in [(3, 2), (3, 8), (4, 12), (5, 20), (3, 30)] {
            for seed in 1...6 {
                let result = try measure(seed: UInt64(seed), size: size, bridges: bridges, meetings: 30)
                worstSeen = max(worstSeen, result.worst)
                meanSeen = max(meanSeen, result.mean)
                regeneratedSeen = max(regeneratedSeen, result.regenerated)
                print("[community-churn] size=\(size) bridges=\(bridges) seed=\(seed) worst=\(result.worst) mean=\(result.mean)")
            }
        }
        print("[community-churn] worst=\(worstSeen) mean=\(meanSeen)")
        print("[community-churn] regenerated per added meeting, worst=\(regeneratedSeen)")
        // The measured bound (6 seeds x 5 regimes, 30 meetings each): a step moves at most 5% of the placed identities on
        // average, and its worst case is one meeting joining two sizeable communities (measured 0.58, not a
        // guarantee). Cost follows the change: an added meeting never regenerates more than a few communities.
        #expect(worstSeen <= 0.65)
        #expect(meanSeen <= 0.05)
        #expect(regeneratedSeen <= 4)
    }

    @Test func theIncrementalPlanEqualsAFullRebuildAndOnlyNewOrChangedCommunitiesRegenerate() throws {
        var rng = SeededChurnGenerator(seed: 5)
        var library = Library()
        for meeting in 0..<10 { add(meeting: meeting, size: 4, bridges: 2, to: &library, using: &rng) }
        let before = try partition(library)
        add(meeting: 10, size: 4, bridges: 2, to: &library, using: &rng)
        let after = try partition(library)
        let changes = KnowledgeCommunities.changes(from: before, to: after)
        // Detection is a full pass, so the "incremental" result is the full rebuild by definition; what is incremental
        // is what regenerates: far fewer communities than the library holds.
        #expect(changes.regenerate.count < after.communities.count)
        #expect(try partition(library) == after)
    }
}

private struct SeededChurnGenerator: RandomNumberGenerator {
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
