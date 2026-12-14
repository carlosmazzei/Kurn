import CoreGraphics
import Foundation
import KurnCore
import KurnKnowledge
import Testing
@testable import Kurn

/// K4.3 navigation: zoom and pan (`KnowledgeGraphViewport`), the header saying which selected meetings the graph
/// covers, and showing a frontier node's own relationships in place.
@MainActor
struct KnowledgeGraphExplorerNavigationTests {
    private typealias Viewport = KnowledgeGraphViewport
    private typealias Point = KnowledgeGraphLayout.Point
    private static let size = CGSize(width: 200, height: 200)

    private static func close(_ lhs: CGPoint, _ rhs: CGPoint) -> Bool {
        abs(lhs.x - rhs.x) < 1e-9 && abs(lhs.y - rhs.y) < 1e-9
    }

    // MARK: - Viewport

    @Test func theFittedDrawingFillsTheCanvasAndZoomKeepsItsAnchorStill() {
        #expect(Self.close(Viewport.fit.place(Point(x: 0.5, y: 0.25), in: Self.size), CGPoint(x: 100, y: 50)))
        #expect(!Viewport.fit.isZoomed && Viewport.fit.canZoomIn)
        let zoomed = Viewport.fit.zoomed(to: 2, anchor: CGPoint(x: 100, y: 100), in: Self.size)
        #expect(zoomed.scale == 2 && zoomed.isZoomed)
        #expect(Self.close(zoomed.place(Point(x: 0.5, y: 0.5), in: Self.size), CGPoint(x: 100, y: 100)))
        // Points spread apart around the anchor.
        #expect(Self.close(zoomed.place(Point(x: 0.75, y: 0.5), in: Self.size), CGPoint(x: 200, y: 100)))
        let corner = Viewport.fit.zoomed(to: 2, anchor: .zero, in: Self.size)
        #expect(Self.close(corner.place(Point(x: 0.1, y: 0.1), in: Self.size), CGPoint(x: 40, y: 40)))
    }

    @Test func zoomIsBoundedAndAnEmptyCanvasChangesNothing() {
        let most = Viewport.fit.zoomed(to: 10, anchor: CGPoint(x: 50, y: 50), in: Self.size)
        #expect(most.scale == Viewport.maximumScale && !most.canZoomIn)
        #expect(most.zoomed(to: 0.2, anchor: CGPoint(x: 50, y: 50), in: Self.size) == .fit)
        #expect(Viewport.fit.zoomed(to: 3, anchor: .zero, in: .zero) == .fit)
        #expect(Viewport.fit.panned(by: CGSize(width: 40, height: 40), in: .zero) == .fit)
        let stepped = Viewport.fit.zoomed(by: Viewport.step, in: Self.size)
        #expect(stepped.scale == Viewport.step)
        #expect(Self.close(stepped.place(Point(x: 0.5, y: 0.5), in: Self.size), CGPoint(x: 100, y: 100)))
    }

    @Test func panningNeverMovesTheDrawingOutOfSight() {
        #expect(Viewport.fit.panned(by: CGSize(width: 60, height: -60), in: Self.size) == .fit)
        let zoomed = Viewport.fit.zoomed(to: 2, anchor: CGPoint(x: 100, y: 100), in: Self.size)
        let right = zoomed.panned(by: CGSize(width: 50, height: 0), in: Self.size)
        #expect(Self.close(right.place(Point(x: 0.5, y: 0.5), in: Self.size), CGPoint(x: 150, y: 100)))
        let far = zoomed.panned(by: CGSize(width: 5_000, height: -5_000), in: Self.size)
        #expect(Self.close(far.place(Point(x: 0, y: 1), in: Self.size), CGPoint(x: 0, y: 200)))
    }

    @Test func focusingCentresAPointAsFarAsTheEdgesAllowAndADoubleTapToggles() {
        let zoomed = Viewport.fit.zoomed(to: 2, anchor: .zero, in: Self.size)
        let centred = zoomed.focusing(on: Point(x: 0.4, y: 0.6))
        #expect(Self.close(centred.place(Point(x: 0.4, y: 0.6), in: Self.size), CGPoint(x: 100, y: 100)))
        let edge = zoomed.focusing(on: Point(x: 0.95, y: 0.95))
        #expect(Self.close(edge.place(Point(x: 1, y: 1), in: Self.size), CGPoint(x: 200, y: 200)))
        #expect(Viewport.fit.focusing(on: Point(x: 0.9, y: 0.1)) == .fit)
        let tapped = Viewport.fit.toggled(at: CGPoint(x: 20, y: 180), in: Self.size)
        #expect(tapped.scale == Viewport.doubleTapScale)
        #expect(Self.close(tapped.place(Point(x: 0.1, y: 0.9), in: Self.size), CGPoint(x: 20, y: 180)))
        #expect(tapped.toggled(at: .zero, in: Self.size) == .fit)
    }

    // MARK: - Scope

    private static let hub = UUID()

    /// The hub with one relationship per meeting; `extra` meetings are selected but contribute nothing shown.
    private static func read(titles: [String], extra: [String] = []) throws -> (KnowledgeBrowserRead, [UUID: String]) {
        var entities: [KnowledgeWikiSnapshot.Entity] = [.init(id: hub, kind: .project, name: "Portal")]
        var facts: [KnowledgeWikiSnapshot.Fact] = []
        var meetingTitles: [UUID: String] = [:]
        for title in titles {
            let meeting = UUID(), other = UUID()
            meetingTitles[meeting] = title
            entities.append(.init(id: other, kind: .team, name: "Team " + title))
            facts.append(.init(
                id: UUID(), subjectID: other, predicate: .blocks, objectID: hub,
                qualifiers: .init(modality: .reported, polarity: .positive, claimKind: .internalStatusReport, authority: .attributed,
                                  confidence: .medium, review: .machineExtracted),
                source: .init(meetingID: meeting, recordedAt: Date(timeIntervalSince1970: 1_800_000_000), evidence: [
                    .init(id: UUID(), recordingID: UUID(), segmentIDs: ["s1"], quote: "quoted", startMs: 0, endMs: 500,
                          attributedSpeaker: "Speaker 1"),
                ])))
        }
        for title in extra { meetingTitles[UUID()] = title }
        let read = try KnowledgeBrowserRead(meetingIDs: Set(meetingTitles.keys), wiki: .init(revision: 1, entities: entities, facts: facts),
                                            meetingTitles: meetingTitles, policyRevisionKey: "p1")
        return (read, meetingTitles)
    }

    private static func scene(_ read: KnowledgeBrowserRead) throws -> KnowledgeGraphPresentation.Scene {
        let laidOut = try #require(KnowledgeGraphQueryService().laidOut(KnowledgeGraph.Query(rootID: hub), in: read))
        return KnowledgeGraphPresentation.scene(laidOut.graph, layout: laidOut.layout, pages: read.pages)
    }

    @Test func theHeaderNamesTheCentreAndTheSelectedMeetingsItsRelationshipsComeFrom() throws {
        let (read, titles) = try Self.read(titles: ["Weekly", "Kickoff"], extra: ["Retro"])
        let header = KnowledgeGraphPresentation.scope(try Self.scene(read), pages: read.pages, meetingTitles: titles)
        #expect(header.title.contains("Portal"))
        #expect(header.meetings == ["Kickoff", "Weekly"])
        #expect(header.detail.contains("Kickoff, Weekly") && header.detail.contains("2") && header.detail.contains("3"))
        #expect(!header.detail.contains("Retro"))
    }

    @Test func manyMeetingsAreNamedUpToALimitAndNoneIsSaidInWords() throws {
        let names = ["A one", "B two", "C three", "D four", "E five"]
        let (read, titles) = try Self.read(titles: names)
        let header = KnowledgeGraphPresentation.scope(try Self.scene(read), pages: read.pages, meetingTitles: titles)
        #expect(header.meetings == names)
        #expect(header.detail.contains("A one, B two, C three") && !header.detail.contains("D four"))
        #expect(header.detail.contains(String(format: KnowledgeGraphPresentation.copy("scope.more"), 2)))
        let empty = KnowledgeGraphPresentation.Scene(rootID: Self.hub, nodes: [], edges: [], isTruncated: false, cycles: [])
        let none = KnowledgeGraphPresentation.scope(empty, pages: read.pages, meetingTitles: titles)
        #expect(none.meetings.isEmpty && none.detail.contains("5"))
        #expect(none.title.contains(KnowledgeGraphPresentation.copy("unnamed")))
    }

    // MARK: - Expansion

    private static func node(_ id: UUID, root: Bool = false, more: Bool = true) -> KnowledgeGraphPresentation.Node {
        KnowledgeGraphPresentation.Node(id: id, name: "Node", depth: root ? 0 : 1, isRoot: root, hasMore: more,
                                        point: Point(x: 0.5, y: 0.5))
    }

    @Test func aFrontierNodeExpandsAndCollapsesAndRecentringStartsOver() {
        let root = UUID(), other = UUID()
        var exploration = KnowledgeGraphPresentation.Exploration(root: root)
        #expect(exploration.canExpand(Self.node(other)))
        #expect(!exploration.canExpand(Self.node(other, more: false)) && !exploration.canExpand(Self.node(root, root: true)))
        exploration.expand(other)
        #expect(exploration.expanded == [other] && exploration.selected == other && !exploration.canExpand(Self.node(other)))
        exploration.expand(root)
        #expect(exploration.expanded == [other])
        exploration.collapse(other)
        #expect(exploration.expanded.isEmpty)
        for _ in 0..<(KnowledgeGraph.Query.maximumExpansions + 2) { exploration.expand(UUID()) }
        #expect(exploration.expanded.count == KnowledgeGraph.Query.maximumExpansions)
        #expect(!exploration.canExpand(Self.node(UUID())))
        exploration.recentre(on: other)
        #expect(exploration.expanded.isEmpty && exploration.root == other)
        let scene = KnowledgeGraphPresentation.Scene(rootID: root, nodes: [Self.node(other)], edges: [], isTruncated: false, cycles: [])
        let label = KnowledgeGraphPresentation.label(Self.node(other), scene: scene, expanded: true)
        #expect(label.contains(KnowledgeGraphPresentation.copy("expanded")))
        #expect(!KnowledgeGraphPresentation.label(Self.node(other), scene: scene).contains(KnowledgeGraphPresentation.copy("expanded")))
    }

    @Test func expandingInPlaceAddsTheNeighboursAndKeepsShownNodesWhereTheyWere() throws {
        let meeting = UUID(), first = UUID(), middle = UUID(), last = UUID()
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
        let read = try KnowledgeBrowserRead(meetingIDs: [meeting],
                                            wiki: .init(revision: 1, entities: entities, facts: [fact(first, middle), fact(middle, last)]),
                                            meetingTitles: [meeting: "Weekly"], policyRevisionKey: "p1")
        let service = KnowledgeGraphQueryService()
        var exploration = service.exploration(from: first)
        let before = try #require(service.laidOut(exploration, from: first, in: read))
        #expect(Set(before.graph.nodes.map(\.id)) == [first, middle] && before.graph.frontier == [middle])
        exploration.expand(middle)
        let after = try #require(service.laidOut(exploration, from: first, in: read))
        #expect(Set(after.graph.nodes.map(\.id)) == [first, middle, last] && after.graph.frontier.isEmpty)
        #expect(after.layout.positions[first] == before.layout.positions[first])
        #expect(after.layout.positions[middle] == before.layout.positions[middle])
    }
}
