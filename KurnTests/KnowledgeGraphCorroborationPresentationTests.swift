import Foundation
import KurnCore
import KurnKnowledge
import Testing
@testable import Kurn

/// G5: a statement said in several meetings is one edge in the Graph Explorer, each meeting's passage still reachable.
@MainActor
struct KnowledgeGraphCorroborationPresentationTests {
    private static let team = UUID(), portal = UUID()
    private static let early = UUID(), late = UUID()

    /// The team blocks the portal, said in the late meeting, then the early one, then again in the late one when `twice`.
    private static func read(twice: Bool = false) throws -> KnowledgeBrowserRead {
        func fact(_ meeting: UUID, day: Double) -> KnowledgeWikiSnapshot.Fact {
            let date = Date(timeIntervalSince1970: 1_800_000_000 + day * 86_400)
            return KnowledgeWikiSnapshot.Fact(
                id: UUID(), subjectID: team, predicate: .blocks, objectID: portal,
                qualifiers: .init(modality: .reported, polarity: .positive, claimKind: .internalStatusReport, authority: .attributed,
                                  confidence: .medium, review: .machineExtracted),
                source: .init(meetingID: meeting, recordedAt: date, observedAt: date, evidence: [
                    .init(id: UUID(), recordingID: UUID(), segmentIDs: ["s1"], quote: "quoted", startMs: 0, endMs: 500,
                          attributedSpeaker: "Speaker 1"),
                ]))
        }
        let facts = [fact(late, day: 7), fact(early, day: 0)] + (twice ? [fact(late, day: 7)] : [])
        let entities: [KnowledgeWikiSnapshot.Entity] = [.init(id: team, kind: .team, name: "Platform"),
                                                        .init(id: portal, kind: .project, name: "Portal")]
        return try KnowledgeBrowserRead(meetingIDs: [early, late], wiki: .init(revision: 1, entities: entities, facts: facts),
                                        meetingTitles: [early: "Kickoff", late: "Weekly"], policyRevisionKey: "p1")
    }

    private static func scene(_ read: KnowledgeBrowserRead, folding: Bool,
                              states: [UUID: KnowledgeGraphPresentation.EdgeState]? = nil) throws -> KnowledgeGraphPresentation.Scene {
        let laidOut = try #require(KnowledgeGraphQueryService().laidOut(KnowledgeGraph.Query(rootID: portal), in: read))
        return KnowledgeGraphPresentation.scene(laidOut.graph, layout: laidOut.layout, pages: read.pages, states: states,
                                                folding: folding, meetingTitles: read.meetingTitles)
    }

    @Test func theSameStatementFromTwoMeetingsIsOneEdgeListingBoth() throws {
        let read = try Self.read()
        let scene = try Self.scene(read, folding: true)
        let edge = try #require(scene.edges.first)
        #expect(scene.edges.count == 1 && edge.factIDs.count == 2 && edge.meetingCount == 2)
        #expect(edge.factIDs.first == edge.factID)
        #expect(edge.corroboration.map(\.meeting) == ["Kickoff", "Weekly"])
        #expect(edge.corroboration.allSatisfy { $0.evidence != nil })
        #expect(Set(edge.corroboration.map(\.factID)) == Set(edge.factIDs))
        #expect(KnowledgeGraphPresentation.notes(edge).contains(String(format: KnowledgeGraphPresentation.copy("corroborated"), 2)))
        #expect(KnowledgeGraphPresentation.scope(scene, pages: read.pages, meetingTitles: read.meetingTitles).meetings
            == ["Kickoff", "Weekly"])
        // Unfolded, or in a dated mode, every claim is its own edge again.
        let unfolded = try Self.scene(read, folding: false)
        #expect(unfolded.edges.count == 2 && unfolded.edges.allSatisfy { $0.corroboration.isEmpty && $0.factIDs.count == 1 })
        let states = Dictionary(uniqueKeysWithValues: unfolded.edges.map { ($0.factID, KnowledgeGraphPresentation.EdgeState.holds(.definite)) })
        #expect(try Self.scene(read, folding: true, states: states).edges.count == 2)
    }

    @Test func aStatementRepeatedInOneMeetingSaysHowManyTimes() throws {
        let edge = try #require(try Self.scene(try Self.read(twice: true), folding: true).edges.first)
        #expect(edge.factIDs.count == 3 && edge.meetingCount == 2 && edge.corroboration.count == 3)
        #expect(edge.corroboration.map(\.meeting) == ["Kickoff", "Weekly", "Weekly"])
        var single = edge
        single.meetingCount = 1
        #expect(KnowledgeGraphPresentation.corroborationNotes(single) == [String(format: KnowledgeGraphPresentation.copy("restated"), 3)])
        single.factIDs = [edge.factID]
        #expect(KnowledgeGraphPresentation.corroborationNotes(single).isEmpty)
    }

    @Test func aFoldedSearchResultSaysHowOftenItsStatementWasMade() throws {
        let read = try Self.read(twice: true)
        let index = try KnowledgeSearchIndex(pages: read.pages, meetingIDs: read.meetingIDs)
        let hits = KnowledgeSearchIndex.folding(try index.search(query: "Portal", limit: 100))
        let assertion = try #require(hits.first { $0.document.kind == .assertion })
        #expect(assertion.assertionIDs.count == 3)
        #expect(KnowledgeGraphPresentation.corroborationNote(assertion) == String(format: KnowledgeGraphPresentation.copy("corroborated"), 2))
        #expect(KnowledgeGraphPresentation.corroborationNote(claims: 2, meetings: 1)
            == String(format: KnowledgeGraphPresentation.copy("restated"), 2))
        #expect(KnowledgeGraphPresentation.corroborationNote(claims: 1, meetings: 1) == nil)
        #expect(hits.filter { $0.document.kind != .assertion }.allSatisfy { KnowledgeGraphPresentation.corroborationNote($0) == nil })
    }
}
