import CoreGraphics
import Foundation

/// The drawing geometry of the Graph Explorer's lines, kept apart from the `Canvas` so it can be tested: where a bowed
/// line's control point sits and where its arrowhead lands. Pure functions over points; nothing here reads a model.
enum KnowledgeGraphGeometry {
    /// Where an arrowhead sits and which way it points.
    struct Placement: Equatable {
        /// The head's tip, on the line (not on the tangent line beside it) and outside the node it points at.
        let tip: CGPoint
        /// A unit vector along the line at the tip.
        let direction: CGVector
    }

    /// The control point of a bowed line: the midpoint pushed to one side of the line by a fifth of its length. The side
    /// follows the direction (a line one way bows opposite to the same pair the other way), so it is stable.
    static func bowedControl(from: CGPoint, to: CGPoint) -> CGPoint {
        let dx = to.x - from.x, dy = to.y - from.y
        return CGPoint(x: (from.x + to.x) / 2 - dy * 0.2, y: (from.y + to.y) / 2 + dx * 0.2)
    }

    /// The point of the quadratic curve `from` → `to` bent by `control`, at parameter `t` (0...1).
    static func point(on from: CGPoint, to: CGPoint, control: CGPoint, at t: CGFloat) -> CGPoint {
        let a = (1 - t) * (1 - t), b = 2 * (1 - t) * t, c = t * t
        return CGPoint(x: a * from.x + b * control.x + c * to.x, y: a * from.y + b * control.y + c * to.y)
    }

    /// The unit direction of that curve at `t`; the line's own direction when the curve is degenerate there.
    static func direction(on from: CGPoint, to: CGPoint, control: CGPoint, at t: CGFloat) -> CGVector {
        let dx = 2 * (1 - t) * (control.x - from.x) + 2 * t * (to.x - control.x)
        let dy = 2 * (1 - t) * (control.y - from.y) + 2 * t * (to.y - control.y)
        return unit(dx, dy, fallback: CGVector(dx: to.x - from.x, dy: to.y - from.y))
    }

    /// The arrowhead of a line ending at `to`: straight when `control` is nil, otherwise on the curve the control point
    /// bends. The tip is the last point of the line outside the node it points at, so a bowed head follows the curve and
    /// never lands under the node: the node is the circle of `radius + 2` around `to`, or `frame` (the centre's
    /// rectangle) grown by two points. Nil when the line has no part outside it (both ends on one point, or a line
    /// that lies inside the node), where no head should be drawn.
    static func arrowPlacement(from: CGPoint, to: CGPoint, control: CGPoint? = nil, radius: CGFloat,
                               clearing frame: CGRect? = nil) -> Placement? {
        guard from != to else { return nil }
        // A straight line is the curve whose control point is its midpoint.
        let bend = control ?? CGPoint(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2)
        let expanded = frame.map { $0.insetBy(dx: -2, dy: -2) }
        func isInside(_ point: CGPoint) -> Bool {
            if let expanded { return expanded.contains(point) }
            return hypot(point.x - to.x, point.y - to.y) <= radius + 2
        }
        // Walk back from the end to the first sample outside the node, then bisect the crossing.
        let steps = 512
        var outside: CGFloat?
        for index in stride(from: steps - 1, through: 0, by: -1) {
            let t = CGFloat(index) / CGFloat(steps)
            if !isInside(point(on: from, to: to, control: bend, at: t)) { outside = t; break }
        }
        guard var low = outside else { return nil }
        var high = min(1, low + 1 / CGFloat(steps))
        for _ in 0..<32 {
            let middle = (low + high) / 2
            if isInside(point(on: from, to: to, control: bend, at: middle)) { high = middle } else { low = middle }
        }
        return Placement(tip: point(on: from, to: to, control: bend, at: low), direction: direction(on: from, to: to, control: bend, at: low))
    }

    private static func unit(_ dx: CGFloat, _ dy: CGFloat, fallback: CGVector) -> CGVector {
        let length = hypot(dx, dy)
        if length > 0.001 { return CGVector(dx: dx / length, dy: dy / length) }
        let backup = hypot(fallback.dx, fallback.dy)
        return backup > 0.001 ? CGVector(dx: fallback.dx / backup, dy: fallback.dy / backup) : CGVector(dx: 1, dy: 0)
    }
}

extension KnowledgeGraphPresentation.Scene {
    /// Whether a derived relation is drawn bowed: when a stated claim already joins the same pair, in either direction, so
    /// the two stay two lines instead of one drawn over the other.
    func bows(_ relation: KnowledgeGraphPresentation.Derived) -> Bool {
        edges.contains {
            ($0.sourceID == relation.sourceID && $0.targetID == relation.targetID)
                || ($0.sourceID == relation.targetID && $0.targetID == relation.sourceID)
        }
    }
}
