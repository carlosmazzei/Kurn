import KurnCore
import KurnKnowledge
import SwiftUI

/// The Graph Explorer's drawing and its hit-testing overlay (K4.3). The canvas is decorative for assistive
/// technologies; each node's button carries its name and state, and its actions. Pinch or the buttons zoom
/// (`KnowledgeGraphViewport`): positions spread apart while marks and names keep their size. Once zoomed, a drag
/// pans; at the fitted size it is left to the page's scroll. A double tap zooms in on a place or back out.
struct KnowledgeGraphCanvas: View {
    let scene: KnowledgeGraphPresentation.Scene
    let selected: UUID
    /// Nodes whose own relationships can be added in place, and those already added.
    let expandable: Set<UUID>
    let expanded: Set<UUID>
    let onSelect: (UUID) -> Void
    let onExpand: (UUID) -> Void
    @State private var viewport = KnowledgeGraphViewport.fit
    @State private var pinchStart: KnowledgeGraphViewport?
    @State private var panStart: KnowledgeGraphViewport?
    private let radius: CGFloat = 9

    /// One arrowhead to draw once the nodes are down: the line's end, its control point when it bows, the node it
    /// points at and its colour.
    private struct ArrowHead {
        let from: CGPoint
        let to: CGPoint
        var control: CGPoint?
        let target: UUID
        let shading: GraphicsContext.Shading
    }

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            ZStack(alignment: .topLeading) {
                Canvas { context, size in draw(in: &context, size: size) }
                    .accessibilityHidden(true)
                ForEach(scene.nodes) { node in
                    let point = viewport.place(node.point, in: size)
                    // A node panned out of the canvas has no target: it cannot be seen, so it must not be tapped.
                    if CGRect(origin: .zero, size: size).insetBy(dx: -4, dy: -4).contains(point) {
                        nodeButton(node, at: point)
                    }
                }
            }
            .contentShape(Rectangle())
            .clipped()
            .gesture(pinch(in: size))
            .highPriorityGesture(pan(in: size), including: viewport.isZoomed ? .all : .subviews)
            .onTapGesture(count: 2, coordinateSpace: .local) { location in
                viewport = viewport.toggled(at: location, in: size)
            }
            .overlay(alignment: .bottomTrailing) { controls(in: size) }
        }
        .onChange(of: scene.rootID) { _, _ in viewport = .fit }
    }

    private func nodeButton(_ node: KnowledgeGraphPresentation.Node, at point: CGPoint) -> some View {
        Button { onSelect(node.id) } label: {
            Color.clear.frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .position(point)
        .accessibilityLabel(KnowledgeGraphPresentation.label(node, scene: scene, expanded: expanded.contains(node.id)))
        .accessibilityAddTraits(node.id == selected ? .isSelected : [])
        .accessibilityActions {
            if expandable.contains(node.id) {
                Button(KnowledgeGraphPresentation.copy("expand")) { onExpand(node.id) }
            }
        }
        .accessibilityIdentifier("knowledge.graph.node")
    }

    private func pinch(in size: CGSize) -> some Gesture {
        MagnifyGesture()
            .onChanged { value in
                let start = pinchStart ?? viewport
                pinchStart = start
                viewport = start.zoomed(to: start.scale * value.magnification, anchor: value.startLocation, in: size)
            }
            .onEnded { _ in pinchStart = nil }
    }

    private func pan(in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                let start = panStart ?? viewport
                panStart = start
                viewport = start.panned(by: value.translation, in: size)
            }
            .onEnded { _ in panStart = nil }
    }

    /// Zoom out, zoom in and, once zoomed, centre on the selected node and show the whole graph: pinching has
    /// no equivalent for a switch or VoiceOver user, these buttons are it.
    private func controls(in size: CGSize) -> some View {
        HStack(spacing: 6) {
            if viewport.isZoomed {
                control("fit", systemImage: "arrow.down.right.and.arrow.up.left", identifier: "knowledge.graph.fit") {
                    viewport = .fit
                }
                if let point = scene.node(selected)?.point {
                    control("focus", systemImage: "scope", identifier: "knowledge.graph.focus") {
                        viewport = viewport.focusing(on: point)
                    }
                }
                control("zoom_out", systemImage: "minus.magnifyingglass", identifier: "knowledge.graph.zoomOut") {
                    viewport = viewport.zoomed(by: 1 / KnowledgeGraphViewport.step, in: size)
                }
            }
            if viewport.canZoomIn {
                control("zoom_in", systemImage: "plus.magnifyingglass", identifier: "knowledge.graph.zoomIn") {
                    // Zooming in from the buttons keeps the selected node in view.
                    viewport = viewport.zoomed(by: KnowledgeGraphViewport.step, in: size)
                    if let point = scene.node(selected)?.point { viewport = viewport.focusing(on: point) }
                }
            }
        }
        .padding(8)
    }

    private func control(_ key: String, systemImage: String, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(KnowledgeGraphPresentation.copy(key), systemImage: systemImage)
                .labelStyle(.iconOnly)
                .font(Theme.subheadlineEmphasized)
                .foregroundStyle(Theme.ink)
                .frame(width: 44, height: 44)
                .background(Theme.fill, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(KnowledgeGraphPresentation.copy(key))
        .accessibilityIdentifier(identifier)
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        drawLanes(in: &context, size: size)
        let touching = Set(scene.edges(touching: selected).map(\.factID))
        // The centre's label is measured first: its rectangle is what an arrowhead must clear.
        var rootLabels: [UUID: GraphicsContext.ResolvedText] = [:]
        var rootFrames: [UUID: CGRect] = [:]
        for node in scene.nodes where node.isRoot {
            let centre = viewport.place(node.point, in: size)
            let resolved = context.resolve(Text(verbatim: node.name).font(Theme.captionEmphasized).foregroundStyle(Theme.onInk))
            let width = max(resolved.measure(in: size).width + 18, radius * 2 + 10)
            rootLabels[node.id] = resolved
            rootFrames[node.id] = CGRect(x: centre.x - width / 2, y: centre.y - radius - 4, width: width, height: (radius + 4) * 2)
        }
        // Arrowheads are drawn after the nodes, so a node never covers one.
        var heads: [ArrowHead] = []
        for edge in scene.edges {
            guard let source = scene.node(edge.sourceID), let target = scene.node(edge.targetID) else { continue }
            let from = viewport.place(source.point, in: size)
            let to = viewport.place(target.point, in: size)
            var line = Path()
            line.move(to: from)
            line.addLine(to: to)
            // Tentative claims are dashed, inferred ones dotted and negated ones crossed out: a
            // shape, not only a colour, carries each state.
            let style = StrokeStyle(lineWidth: touching.contains(edge.factID) ? 2.5 : 1.2, dash: edge.isTentative ? [6, 4] : edge.isInferred ? [1, 4] : [])
            let shading: GraphicsContext.Shading = .color(touching.contains(edge.factID) ? Theme.ink : Theme.decorationTertiary)
            context.stroke(line, with: shading, style: style)
            heads.append(ArrowHead(from: from, to: to, target: target.id, shading: shading))
            if edge.isNegated { context.stroke(cross(at: midpoint(from, to)), with: shading, lineWidth: 2) }
            if let mark = stateMark(edge.state, at: along(from, to, 0.35)) { context.stroke(mark, with: shading, lineWidth: 2) }
        }
        // Derived relations are dotted and thin, drawn under the nodes: a shape, never only a colour. One that runs
        // between a pair a stated claim already joins bows to a side, so the two stay two lines.
        for relation in scene.derived {
            guard let source = scene.node(relation.sourceID), let target = scene.node(relation.targetID) else { continue }
            let from = viewport.place(source.point, in: size)
            let to = viewport.place(target.point, in: size)
            let control = scene.bows(relation) ? KnowledgeGraphGeometry.bowedControl(from: from, to: to) : nil
            var line = Path()
            line.move(to: from)
            if let control { line.addQuadCurve(to: to, control: control) } else { line.addLine(to: to) }
            let shading: GraphicsContext.Shading = .color(Theme.textSecondary)
            context.stroke(line, with: shading, style: StrokeStyle(lineWidth: 1.2, lineCap: .round, dash: [0.5, 5]))
            // The head sits on the path and follows it, curved or not.
            heads.append(ArrowHead(from: from, to: to, control: control, target: target.id, shading: shading))
        }
        for node in scene.nodes {
            let centre = viewport.place(node.point, in: size)
            // The centre is an ink-filled rounded rect carrying its name; every
            // other node is a paper circle with an ink stroke and the name below.
            if node.isRoot, let resolved = rootLabels[node.id], let frame = rootFrames[node.id] {
                context.fill(Path(roundedRect: frame, cornerRadius: 8), with: .color(Theme.ink))
                context.draw(resolved, at: centre, anchor: .center)
            } else {
                let frame = CGRect(x: centre.x - radius, y: centre.y - radius, width: radius * 2, height: radius * 2)
                let circle = Path(ellipseIn: frame)
                context.fill(circle, with: .color(Theme.surface))
                context.stroke(circle, with: .color(Theme.ink), lineWidth: 1.5)
            }
            if node.hasMore {
                let outer = Path(ellipseIn: CGRect(x: centre.x - radius - 5, y: centre.y - radius - 5,
                                                   width: (radius + 5) * 2, height: (radius + 5) * 2))
                context.stroke(outer, with: .color(Theme.decorationTertiary), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
            }
            if node.id == selected {
                let ring = Path(ellipseIn: CGRect(x: centre.x - radius - 9, y: centre.y - radius - 9,
                                                  width: (radius + 9) * 2, height: (radius + 9) * 2))
                context.stroke(ring, with: .color(Theme.textPrimary), lineWidth: 2.5)
            }
            if !node.isRoot {
                context.draw(Text(verbatim: node.name).font(Theme.captionEmphasized).foregroundStyle(Theme.textPrimary),
                             at: CGPoint(x: centre.x, y: centre.y + radius + 14), anchor: .center)
            }
        }
        for head in heads {
            context.fill(arrowhead(head, clearing: rootFrames[head.target]), with: head.shading)
        }
    }

    /// Lines between the context lanes, and each lane's name at its top left.
    private func drawLanes(in context: inout GraphicsContext, size: CGSize) {
        let count = CGFloat(scene.lanes.count)
        for (index, lane) in scene.lanes.enumerated() {
            // Lanes are bands of the unit square, so they zoom and pan with the nodes.
            let top = viewport.place(KnowledgeGraphLayout.Point(x: 0, y: Double(CGFloat(index) / count)), in: size).y
            if index > 0 {
                var line = Path()
                line.move(to: CGPoint(x: 0, y: top))
                line.addLine(to: CGPoint(x: size.width, y: top))
                context.stroke(line, with: .color(Theme.separator), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
            context.draw(Text(verbatim: lane.title.uppercased()).font(Theme.caption2Emphasized).foregroundStyle(Theme.textTertiary),
                         at: CGPoint(x: 6, y: top + 6), anchor: .topLeading)
        }
    }

    private func midpoint(_ from: CGPoint, _ to: CGPoint) -> CGPoint { along(from, to, 0.5) }

    private func along(_ from: CGPoint, _ to: CGPoint, _ fraction: CGFloat) -> CGPoint {
        CGPoint(x: from.x + (to.x - from.x) * fraction, y: from.y + (to.y - from.y) * fraction)
    }

    /// The shape that marks an edge's state in the evolution and compare modes:
    /// a plus for a relationship that started, a square for one that ended,
    /// and a ring around either, or alone, for one that may not have held on a
    /// day it is shown for (the footer and the rows say so in words).
    private func stateMark(_ state: KnowledgeGraphPresentation.EdgeState?, at point: CGPoint) -> Path? {
        guard let state else { return nil }
        var path = Path()
        switch state {
        case .started:
            path.move(to: CGPoint(x: point.x - 5, y: point.y))
            path.addLine(to: CGPoint(x: point.x + 5, y: point.y))
            path.move(to: CGPoint(x: point.x, y: point.y - 5))
            path.addLine(to: CGPoint(x: point.x, y: point.y + 5))
        case .ended:
            path.addRect(CGRect(x: point.x - 4, y: point.y - 4, width: 8, height: 8))
        case .holds, .kept:
            break
        }
        if state.isUncertain { path.addEllipse(in: CGRect(x: point.x - 8, y: point.y - 8, width: 16, height: 16)) }
        return path.isEmpty ? nil : path
    }

    private func cross(at point: CGPoint) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: point.x - 5, y: point.y - 5))
        path.addLine(to: CGPoint(x: point.x + 5, y: point.y + 5))
        path.move(to: CGPoint(x: point.x + 5, y: point.y - 5))
        path.addLine(to: CGPoint(x: point.x - 5, y: point.y + 5))
        return path
    }

    /// A small arrowhead on the target's rim, pointing in the claim's direction. When the target is the centre,
    /// `frame` is its rectangle and the head stops at its edge instead of under it.
    private func arrowhead(_ head: ArrowHead, clearing frame: CGRect? = nil) -> Path {
        // No head where the line has no part outside the node (a relation that starts and ends on one point).
        guard let placed = KnowledgeGraphGeometry.arrowPlacement(from: head.from, to: head.to, control: head.control,
                                                                 radius: radius, clearing: frame) else { return Path() }
        let tip = placed.tip, ux = placed.direction.dx, uy = placed.direction.dy
        let base = CGPoint(x: tip.x - ux * 8, y: tip.y - uy * 8)
        var path = Path()
        path.move(to: tip)
        path.addLine(to: CGPoint(x: base.x - uy * 4, y: base.y + ux * 4))
        path.addLine(to: CGPoint(x: base.x + uy * 4, y: base.y - ux * 4))
        path.closeSubpath()
        return path
    }
}
