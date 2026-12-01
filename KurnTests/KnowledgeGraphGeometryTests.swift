import CoreGraphics
import Foundation
import Testing
@testable import Kurn

/// The Graph Explorer's line geometry: a bowed line's control point and where its arrowhead lands.
struct KnowledgeGraphGeometryTests {
    private let from = CGPoint(x: 0, y: 0), to = CGPoint(x: 100, y: 0)

    private func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }

    @Test func aBowedControlSitsAFifthOfTheLengthBesideTheMidpoint() {
        let control = KnowledgeGraphGeometry.bowedControl(from: from, to: to)
        #expect(control == CGPoint(x: 50, y: 20))
        // The same pair the other way bows to the opposite side, so two lines between them stay two lines.
        #expect(KnowledgeGraphGeometry.bowedControl(from: to, to: from) == CGPoint(x: 50, y: -20))
    }

    @Test func aStraightHeadStopsOnTheRimAlongTheLine() {
        let placed = KnowledgeGraphGeometry.arrowPlacement(from: from, to: to, radius: 9)
        #expect(placed.tip == CGPoint(x: 89, y: 0))
        #expect(placed.direction == CGVector(dx: 1, dy: 0))
    }

    @Test func aHeadClearsTheCentreRectangleInsteadOfItsCircle() {
        let frame = CGRect(x: 60, y: -10, width: 80, height: 20)
        let placed = KnowledgeGraphGeometry.arrowPlacement(from: from, to: to, radius: 9, clearing: frame)
        #expect(placed.tip == CGPoint(x: 58, y: 0))
    }

    @Test func aBowedHeadLiesOnTheCurveAtTheInsetFromTheNode() {
        let control = KnowledgeGraphGeometry.bowedControl(from: from, to: to)
        let placed = KnowledgeGraphGeometry.arrowPlacement(from: from, to: to, control: control, radius: 9)
        #expect(abs(distance(placed.tip, to) - 11) < 0.01)
        // On the curve itself: some parameter reproduces the tip.
        let onCurve = stride(from: 0.0, through: 1.0, by: 0.0002).contains {
            distance(KnowledgeGraphGeometry.point(on: from, to: to, control: control, at: CGFloat($0)), placed.tip) < 0.1
        }
        #expect(onCurve)
        // It is not the point of the straight tangent line from the control, which would lie off the curve.
        let end = KnowledgeGraphGeometry.direction(on: from, to: to, control: control, at: 1)
        let tangentTip = CGPoint(x: to.x - end.dx * 11, y: to.y - end.dy * 11)
        #expect(distance(placed.tip, tangentTip) > 0.1)
        #expect(abs(hypot(placed.direction.dx, placed.direction.dy) - 1) < 0.0001)
    }

    @Test func aBowedHeadFollowsTheCurveWhereTheEndTangentWouldNot() {
        let control = KnowledgeGraphGeometry.bowedControl(from: from, to: to)
        let placed = KnowledgeGraphGeometry.arrowPlacement(from: from, to: to, control: control, radius: 9)
        let end = KnowledgeGraphGeometry.direction(on: from, to: to, control: control, at: 1)
        // The curve is still turning there, so the head's direction differs from the direction at the very end.
        #expect(placed.direction != end)
        #expect(placed.direction.dy > end.dy)
    }

    @Test func aDegenerateLineStillGivesAUnitDirection() {
        let placed = KnowledgeGraphGeometry.arrowPlacement(from: to, to: to, radius: 9)
        #expect(abs(hypot(placed.direction.dx, placed.direction.dy) - 1) < 0.0001)
        let curved = KnowledgeGraphGeometry.arrowPlacement(from: to, to: to, control: to, radius: 9)
        #expect(abs(hypot(curved.direction.dx, curved.direction.dy) - 1) < 0.0001)
    }
}
