import CoreGraphics
import KurnCore
import KurnKnowledge

/// How far the Graph Explorer is zoomed and where it is panned (CLAUDE.md "Knowledge graph explorer (K4.3)").
/// Positions stay in the layout's unit square: zooming spreads them apart while node marks and names keep their
/// size, so a dense neighbourhood becomes readable instead of only bigger. The offset is in fractions of the canvas,
/// so it survives a change of canvas size, and it is clamped so the drawing always covers the canvas: it can never
/// be panned out of sight.
struct KnowledgeGraphViewport: Equatable {
    static let minimumScale: CGFloat = 1
    static let maximumScale: CGFloat = 4
    /// How much one zoom-in or zoom-out button press changes the scale.
    static let step: CGFloat = 1.5
    /// What a double tap zooms to from the fitted drawing.
    static let doubleTapScale: CGFloat = 2.5
    /// The whole neighbourhood, as laid out.
    static let fit = KnowledgeGraphViewport()

    private(set) var scale: CGFloat = 1
    /// Where the drawing's top-left corner sits, in fractions of the canvas: zero at scale 1, never positive.
    private(set) var offset = CGVector.zero

    var isZoomed: Bool { scale > Self.minimumScale + 0.001 }
    var canZoomIn: Bool { scale < Self.maximumScale - 0.001 }

    /// Where a unit-square point is drawn in a canvas of `size`.
    func place(_ point: KnowledgeGraphLayout.Point, in size: CGSize) -> CGPoint {
        CGPoint(x: (CGFloat(point.x) * scale + offset.dx) * size.width, y: (CGFloat(point.y) * scale + offset.dy) * size.height)
    }

    /// Zoomed to `newScale` (clamped to 1…4) about `anchor`, a canvas point that stays where it is.
    func zoomed(to newScale: CGFloat, anchor: CGPoint, in size: CGSize) -> Self {
        guard size.width > 0, size.height > 0 else { return self }
        let target = min(max(newScale, Self.minimumScale), Self.maximumScale)
        let unitX = anchor.x / size.width, unitY = anchor.y / size.height
        let ratio = target / scale
        var next = self
        next.scale = target
        next.offset = CGVector(dx: unitX - (unitX - offset.dx) * ratio, dy: unitY - (unitY - offset.dy) * ratio)
        return next.clamped()
    }

    /// Zoomed by `factor` about the canvas centre, as the zoom buttons do.
    func zoomed(by factor: CGFloat, in size: CGSize) -> Self {
        zoomed(to: scale * factor, anchor: CGPoint(x: size.width / 2, y: size.height / 2), in: size)
    }

    /// Moved by a drag of `translation` points.
    func panned(by translation: CGSize, in size: CGSize) -> Self {
        guard size.width > 0, size.height > 0 else { return self }
        var next = self
        next.offset = CGVector(dx: offset.dx + translation.width / size.width, dy: offset.dy + translation.height / size.height)
        return next.clamped()
    }

    /// Panned so `point` sits at the canvas centre at the current scale, as near as the drawing's edges allow.
    func focusing(on point: KnowledgeGraphLayout.Point) -> Self {
        var next = self
        next.offset = CGVector(dx: 0.5 - CGFloat(point.x) * scale, dy: 0.5 - CGFloat(point.y) * scale)
        return next.clamped()
    }

    /// A double tap: back to the whole drawing when zoomed, else zoomed in on the tapped place.
    func toggled(at location: CGPoint, in size: CGSize) -> Self {
        isZoomed ? .fit : zoomed(to: Self.doubleTapScale, anchor: location, in: size)
    }

    private func clamped() -> Self {
        var next = self
        let lowest = 1 - scale
        next.offset = CGVector(dx: min(max(offset.dx, lowest), 0), dy: min(max(offset.dy, lowest), 0))
        return next
    }
}
