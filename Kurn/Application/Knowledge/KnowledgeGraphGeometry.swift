import CoreGraphics
import Foundation

/// The drawing geometry of the Graph Explorer's lines, kept apart from the `Canvas` so it can be tested: where a bowed
/// line's control point sits and where its arrowhead lands. Pure functions over points; nothing here reads a model.
enum KnowledgeGraphGeometry {
    /// Where an arrowhead sits and which way it points.
    struct Placement: Equatable {
        /// The head's tip, on the line (not on the tangent line beside it) and clear of the node it points at.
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

    /// How far from the node's centre an arrowhead's tip stops: `radius + 2` for a circle, or the rectangle's edge
    /// along `direction` when the node is the centre of the graph.
    static func inset(radius: CGFloat, direction: CGVector, clearing frame: CGRect?) -> CGFloat {
        guard let frame else { return radius + 2 }
        let toSide = abs(direction.dx) > 0.001 ? (frame.width / 2 + 2) / abs(direction.dx) : CGFloat.infinity
        let toEnd = abs(direction.dy) > 0.001 ? (frame.height / 2 + 2) / abs(direction.dy) : CGFloat.infinity
        let nearest = min(toSide, toEnd)
        return nearest.isFinite ? nearest : radius + 2
    }

    /// The arrowhead of a line ending at `to`: straight when `control` is nil, otherwise on the curve the control point
    /// bends. The tip is the point of the line `inset` away from `to`, with the line's own direction there, so a bowed
    /// head follows the curve instead of a tangent drawn from its far end.
    static func arrowPlacement(from: CGPoint, to: CGPoint, control: CGPoint? = nil, radius: CGFloat,
                               clearing frame: CGRect? = nil) -> Placement {
        guard let control else {
            let direction = unit(to.x - from.x, to.y - from.y, fallback: CGVector(dx: 1, dy: 0))
            let distance = inset(radius: radius, direction: direction, clearing: frame)
            return Placement(tip: CGPoint(x: to.x - direction.dx * distance, y: to.y - direction.dy * distance),
                             direction: direction)
        }
        let ending = direction(on: from, to: to, control: control, at: 1)
        let distance = inset(radius: radius, direction: ending, clearing: frame)
        // The distance to `to` falls as t grows, so the curve's point `distance` away is found by bisection.
        var low: CGFloat = 0, high: CGFloat = 1
        for _ in 0..<32 {
            let middle = (low + high) / 2
            let here = point(on: from, to: to, control: control, at: middle)
            if hypot(here.x - to.x, here.y - to.y) > distance { low = middle } else { high = middle }
        }
        let t = (low + high) / 2
        return Placement(tip: point(on: from, to: to, control: control, at: t), direction: direction(on: from, to: to, control: control, at: t))
    }

    private static func unit(_ dx: CGFloat, _ dy: CGFloat, fallback: CGVector) -> CGVector {
        let length = hypot(dx, dy)
        if length > 0.001 { return CGVector(dx: dx / length, dy: dy / length) }
        let backup = hypot(fallback.dx, fallback.dy)
        return backup > 0.001 ? CGVector(dx: fallback.dx / backup, dy: fallback.dy / backup) : CGVector(dx: 1, dy: 0)
    }
}
