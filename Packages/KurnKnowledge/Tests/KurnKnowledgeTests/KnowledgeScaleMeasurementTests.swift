import Foundation
import Testing
@testable import KurnKnowledge

/// K6.3: what the pure knowledge layers cost on libraries of 100 and about 600 meetings, and where the projector's
/// own bounds stop a library. Timings are printed as `[knowledge-scale]` lines to be compared between runs, like the
/// pipeline evaluation: no threshold is asserted, because a budget invented here would have no provenance. What is
/// asserted is correctness at that size and that a library past a bound is refused, never truncated.
struct KnowledgeScaleMeasurementTests {
    private struct Library {
        var entities: [KnowledgeWikiSnapshot.Entity] = []
        var facts: [KnowledgeWikiSnapshot.Fact] = []
        var meetings = 0
    }

    private struct Generator: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &+ 0x9e37_79b9_7f4a_7c15
            var value = state
            value = (value ^ (value >> 30)) &* 0xbf58_476d_1ce4_e5b9
            value = (value ^ (value >> 27)) &* 0x94d0_49bb_1331_11eb
            return value ^ (value >> 31)
        }
    }

    private static func id(_ rng: inout Generator) -> UUID {
        let bytes = (rng.next(), rng.next())
        return withUnsafeBytes(of: bytes) { UUID(uuid: $0.load(as: uuid_t.self)) }
    }

    private static func fact(_ subject: UUID, _ predicate: KnowledgePredicate, _ object: UUID, meeting: UUID, day: Int,
                             using rng: inout Generator) -> KnowledgeWikiSnapshot.Fact {
        .init(id: id(&rng), subjectID: subject, predicate: predicate, objectID: object,
              qualifiers: .init(modality: .reported, polarity: .positive, claimKind: .internalStatusReport, authority: .attributed,
                                confidence: .medium, review: .machineExtracted),
              source: .init(meetingID: meeting, recordedAt: Date(timeIntervalSince1970: 1_780_000_000 + Double(day) * 86_400),
                            evidence: [.init(id: id(&rng), recordingID: id(&rng), segmentIDs: ["s1"], quote: "Quoted.",
                                             startMs: 0, endMs: 1_000, attributedSpeaker: "Speaker 1")]))
    }

    /// `meetings` meetings of a project, a team and a decision thread each, tied to each other and, from the second
    /// meeting on, to one earlier project of the library.
    private static func library(meetings: Int, seed: UInt64) -> Library {
        var rng = Generator(state: seed)
        var library = Library()
        var projects: [UUID] = []
        for index in 0..<meetings {
            let meeting = id(&rng)
            let project = KnowledgeWikiSnapshot.Entity(id: id(&rng), kind: .project, name: "Project \(index)")
            let team = KnowledgeWikiSnapshot.Entity(id: id(&rng), kind: .team, name: "Team \(index)")
            let decision = KnowledgeWikiSnapshot.Entity(id: id(&rng), kind: .decisionThread, name: "Decision \(index)")
            library.entities += [project, team, decision]
            library.facts += [
                fact(team.id, .owns, project.id, meeting: meeting, day: index, using: &rng),
                fact(decision.id, .partOf, project.id, meeting: meeting, day: index, using: &rng),
            ]
            if let earlier = projects.randomElement(using: &rng) {
                library.facts.append(fact(project.id, .relatesTo, earlier, meeting: meeting, day: index, using: &rng))
            }
            projects.append(project.id)
            library.meetings += 1
        }
        return library
    }

    private func milliseconds(_ body: () throws -> Void) rethrows -> Double {
        let clock = ContinuousClock()
        let elapsed = try clock.measure(body)
        return Double(elapsed.components.seconds) * 1_000 + Double(elapsed.components.attoseconds) / 1e15
    }

    private func report(_ name: String, meetings: Int, _ ms: Double) {
        print("[knowledge-scale] stage=\(name) meetings=\(meetings) ms=\(String(format: "%.1f", ms))")
    }

    @Test(arguments: [100, 600])
    func theReadLayersRunOverALibraryOfThisSize(meetings: Int) throws {
        let library = Self.library(meetings: meetings, seed: 42)
        var pages: [KnowledgeWikiPage] = []
        report("project", meetings: meetings, try milliseconds {
            pages = try KnowledgeWikiProjector.project(.init(revision: 1, entities: library.entities, facts: library.facts))
        })
        #expect(pages.count == library.entities.count)

        var index: KnowledgeGraphIndex?
        report("graph_index", meetings: meetings, milliseconds { index = KnowledgeGraphIndex(pages: pages) })
        let root = try #require(library.entities.first?.id)
        var answer: KnowledgeGraph?
        report("graph_query_depth2", meetings: meetings, milliseconds {
            answer = index?.query(.init(rootID: root, depth: 2))
        })
        #expect(answer != nil)

        var partition: KnowledgeCommunities.Partition?
        report("communities", meetings: meetings, try milliseconds { partition = try KnowledgeCommunities.detect(pages: pages) })
        #expect(partition?.communities.isEmpty == false)

        var timeline: KnowledgeTimeline?
        report("timeline", meetings: meetings, milliseconds { timeline = KnowledgeTimeline.build(pages: pages) })
        #expect(timeline != nil)
        report("events", meetings: meetings, milliseconds { _ = KnowledgeEventDerivation.events(from: pages) })
        report("brief", meetings: meetings, milliseconds { _ = KnowledgeBrief.build(pages: pages) })
        let entityList = pages.map(\.entity).sorted { $0.id.uuidString < $1.id.uuidString }
        report("same_as", meetings: meetings, try milliseconds {
            _ = try KnowledgeInference.deriveSameAsCandidates(from: entityList, profile: .experimental)
        })
        report("current_commitments", meetings: meetings, milliseconds {
            _ = KnowledgeInference.deriveCurrentCommitments(from: library.facts)
        })
        report("suggestions", meetings: meetings, try milliseconds {
            _ = try KnowledgeInference.suggestions(from: pages, touching: [root])
        })
    }

    @Test func aLibraryPastTheProjectorsBoundsIsRefusedNotTruncated() throws {
        // 1,000 meetings of three identities each is 3,000 identities, past the 2,048 the projector accepts.
        let library = Self.library(meetings: 1_000, seed: 7)
        #expect(library.entities.count > KnowledgeWikiProjector.entityLimit)
        var refused = false
        report("project_refusal", meetings: 1_000, milliseconds {
            do {
                _ = try KnowledgeWikiProjector.project(.init(revision: 1, entities: library.entities, facts: library.facts))
            } catch KnowledgeWikiProjectionError.projectionLimit { refused = true } catch { refused = false }
        })
        #expect(refused)
    }
}
