import Foundation
import KurnCore
import KurnKnowledge
import Testing
@testable import Kurn

/// K7.4: derived relations are drawn dotted between shown nodes, only when asked for, and computed on read.
@MainActor
struct KnowledgeGraphDerivedDrawingTests {
    private static let meeting = UUID(), first = UUID(), middle = UUID(), last = UUID()

    private static func read(chain: Bool = true) throws -> KnowledgeBrowserRead {
        func fact(_ subject: UUID, _ object: UUID) -> KnowledgeWikiSnapshot.Fact {
            KnowledgeWikiSnapshot.Fact(
                id: UUID(), subjectID: subject, predicate: .blocks, objectID: object,
                qualifiers: .init(modality: .reported, polarity: .positive, claimKind: .internalStatusReport, authority: .attributed,
                                  confidence: .medium, review: .machineExtracted),
                source: .init(meetingID: meeting, recordedAt: Date(timeIntervalSince1970: 1_800_000_000), evidence: [
                    .init(id: UUID(), recordingID: UUID(), segmentIDs: ["s1"], quote: "quoted", startMs: 0, endMs: 500,
                          attributedSpeaker: "Speaker 1"),
                ]))
        }
        let entities: [KnowledgeWikiSnapshot.Entity] = [
            .init(id: first, kind: .team, name: "Platform"), .init(id: middle, kind: .project, name: "Portal"),
            .init(id: last, kind: .project, name: "Launch"),
        ]
        let facts = chain ? [fact(first, middle), fact(middle, last)] : [fact(first, middle)]
        return try KnowledgeBrowserRead(meetingIDs: [meeting], wiki: .init(revision: 1, entities: entities, facts: facts),
                                        meetingTitles: [meeting: "Weekly"], policyRevisionKey: "p1")
    }

    private static func drawn(inferred: Bool, mode: KnowledgeGraphPresentation.GraphMode = .relationships,
                              chain: Bool = true) throws -> KnowledgeGraphPresentation.Scene {
        let read = try read(chain: chain)
        var exploration = KnowledgeGraphPresentation.Exploration(root: middle)
        exploration.options.includesInferred = inferred
        exploration.mode = mode
        let laidOut = try #require(KnowledgeGraphQueryService().laidOut(exploration.options.query(root: middle), in: read))
        let scene = KnowledgeGraphPresentation.scene(laidOut.graph, layout: laidOut.layout, pages: read.pages)
        return KnowledgeGraphPresentation.drawingDerived(scene, exploration: exploration, pages: read.pages,
                                                         now: Date(timeIntervalSince1970: 1_800_000_000))
    }

    @Test func aChainOfBlocksIsDrawnAsOneDerivedRelationBetweenShownNodes() throws {
        let scene = try Self.drawn(inferred: true)
        #expect(Set(scene.nodes.map(\.id)) == [Self.first, Self.middle, Self.last])
        let relation = try #require(scene.derived.first)
        #expect(scene.derived.count == 1 && relation.sourceID == Self.first && relation.targetID == Self.last)
        #expect(relation.premiseCount == 2 && relation.evidence != nil)
        #expect(relation.text.contains("Platform") && relation.text.contains("Launch"))
        // It touches both ends and not the middle, and the stated edges are unchanged.
        #expect(scene.derived(touching: Self.first).count == 1 && scene.derived(touching: Self.middle).isEmpty)
        #expect(scene.edges.count == 2 && scene.edges.allSatisfy { !$0.isInferred })
        #expect(scene.summary.contains("1"))
    }

    @Test func nothingIsDerivedUnlessAskedForOrInAHistoricalMode() throws {
        #expect(try Self.drawn(inferred: false).derived.isEmpty)
        #expect(try Self.drawn(inferred: true, mode: .evolution).derived.isEmpty)
        #expect(try Self.drawn(inferred: true, chain: false).derived.isEmpty)
    }

    @Test func aDerivedRelationNeedsBothEndsShown() throws {
        let read = try Self.read()
        var exploration = KnowledgeGraphPresentation.Exploration(root: Self.first)
        exploration.options.includesInferred = true
        exploration.options.depth = 1
        let laidOut = try #require(KnowledgeGraphQueryService().laidOut(exploration.options.query(root: Self.first), in: read))
        let scene = KnowledgeGraphPresentation.scene(laidOut.graph, layout: laidOut.layout, pages: read.pages)
        #expect(!scene.nodes.contains { $0.id == Self.last })
        #expect(KnowledgeGraphPresentation.drawingDerived(scene, exploration: exploration, pages: read.pages, now: Date()).derived.isEmpty)
    }

    @Test func theNoteSaysInferredAndHowManyClaimsItFollowsFrom() throws {
        let relation = try #require(try Self.drawn(inferred: true).derived.first)
        let note = KnowledgeGraphPresentation.derivedNote(relation)
        #expect(note.contains(KnowledgeGraphPresentation.copy("inferred")) && note.contains("2"))
    }

    @Test func theCardAndTheDrawingShareOneDerivation() throws {
        let read = try Self.read()
        var exploration = KnowledgeGraphPresentation.Exploration(root: Self.middle)
        exploration.options.includesInferred = true
        let laidOut = try #require(KnowledgeGraphQueryService().laidOut(exploration.options.query(root: Self.middle), in: read))
        let scene = KnowledgeGraphPresentation.scene(laidOut.graph, layout: laidOut.layout, pages: read.pages)
        let suggestions = KnowledgeGraphPresentation.suggestions(pages: read.pages, touching: Set(scene.nodes.map(\.id)), now: Date())
        // The derived edge is both a card row and a drawn relation, with the same identity and text.
        let relation = try #require(suggestions.derived.first)
        let row = try #require(suggestions.items.first { $0.kind == .derivedEdge })
        #expect(row.id == relation.id && row.text == relation.text && row.evidence == relation.evidence)
        #expect(KnowledgeGraphPresentation.drawing(scene, using: suggestions).derived == suggestions.derived)
        #expect(KnowledgeGraphPresentation.drawing(scene, using: .none).derived.isEmpty)
    }

    @Test func aDerivedRelationBesideAStatedClaimOnTheSamePairKeepsBoth() throws {
        // A refers to C by a stated claim, and A blocks C by derivation: both are in the scene for one pair.
        func fact(_ subject: UUID, _ predicate: KnowledgePredicate, _ object: UUID) -> KnowledgeWikiSnapshot.Fact {
            KnowledgeWikiSnapshot.Fact(
                id: UUID(), subjectID: subject, predicate: predicate, objectID: object,
                qualifiers: .init(modality: .reported, polarity: .positive, claimKind: .internalStatusReport, authority: .attributed,
                                  confidence: .medium, review: .machineExtracted),
                source: .init(meetingID: Self.meeting, recordedAt: Date(timeIntervalSince1970: 1_800_000_000), evidence: [
                    .init(id: UUID(), recordingID: UUID(), segmentIDs: ["s1"], quote: "quoted", startMs: 0, endMs: 500,
                          attributedSpeaker: "Speaker 1"),
                ]))
        }
        let entities: [KnowledgeWikiSnapshot.Entity] = [
            .init(id: Self.first, kind: .team, name: "Platform"), .init(id: Self.middle, kind: .project, name: "Portal"),
            .init(id: Self.last, kind: .project, name: "Launch"),
        ]
        let facts = [fact(Self.first, .blocks, Self.middle), fact(Self.middle, .blocks, Self.last), fact(Self.first, .relatesTo, Self.last)]
        let read = try KnowledgeBrowserRead(meetingIDs: [Self.meeting], wiki: .init(revision: 1, entities: entities, facts: facts),
                                            meetingTitles: [Self.meeting: "Weekly"], policyRevisionKey: "p1")
        var exploration = KnowledgeGraphPresentation.Exploration(root: Self.middle)
        exploration.options.includesInferred = true
        let laidOut = try #require(KnowledgeGraphQueryService().laidOut(exploration.options.query(root: Self.middle), in: read))
        let scene = KnowledgeGraphPresentation.drawingDerived(
            KnowledgeGraphPresentation.scene(laidOut.graph, layout: laidOut.layout, pages: read.pages),
            exploration: exploration, pages: read.pages, now: Date(timeIntervalSince1970: 1_800_000_000))
        // The pair has a stated claim of another predicate, and the chain still derives its own relation for it: two
        // things share the pair, one stated and one derived, and the drawing keeps both.
        let stated = scene.edges.filter { $0.sourceID == Self.first && $0.targetID == Self.last }
        #expect(stated.count == 1 && stated.allSatisfy { !$0.isInferred })
        let relation = try #require(scene.derived.first)
        #expect(scene.derived.count == 1 && relation.sourceID == Self.first && relation.targetID == Self.last)
        // The drawing bows that relation so the two lines stay two, whichever way the stated claim runs.
        #expect(scene.bows(relation))
        let reversed = KnowledgeGraphPresentation.Derived(id: relation.id, sourceID: relation.targetID, targetID: relation.sourceID,
                                                          text: relation.text, premiseCount: relation.premiseCount, evidence: relation.evidence)
        #expect(scene.bows(reversed))
        let unrelated = KnowledgeGraphPresentation.Derived(id: "unrelated", sourceID: Self.first, targetID: UUID(),
                                                           text: "", premiseCount: 2, evidence: nil)
        #expect(!scene.bows(unrelated))
    }
}
