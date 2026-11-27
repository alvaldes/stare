import CoreGraphics
import Foundation

/// The edit-cursor transformations of an existing mark, resolved as pure
/// geometry in StareCore. Every function applies to an untouched snapshot of
/// the stroke and returns a new stroke, so a drag stays idempotent from its
/// start: the overlay transforms the drag-start snapshot each frame, never the
/// result of the previous frame.
///
/// Translation bakes into the points, a corner drag deforms the mark (each axis
/// on its own) unless the ⇧ gesture asks for the shape it had, and rotation is
/// metadata on the stroke, never baked into the points.
public enum MarkTransform {
    /// Bakes the drag delta into the points. The text origin is the first
    /// point, so it moves with the mark.
    public static func translated(_ stroke: Stroke, by delta: CGPoint) -> Stroke {
        var result = stroke
        result.points = stroke.points.map {
            CGPoint(x: $0.x + delta.x, y: $0.y + delta.y)
        }
        return result
    }

    /// Uniform scale by `factor` about `anchor` — the view-space corner
    /// opposite the dragged handle. Every point moves along its ray from the
    /// anchor, so the mark keeps its original shape.
    public static func scaled(_ stroke: Stroke, from anchor: CGPoint, by factor: CGFloat) -> Stroke {
        scaled(stroke, from: anchor, byX: factor, y: factor)
    }

    /// Free deformation about `anchor`: `x` scales along the mark's own x axis,
    /// `y` along its y axis, so a mark can be squashed and stretched on one
    /// axis alone. Geometry, the text box and a numbered badge all follow.
    ///
    /// A mark with only one dimension to scale — a text box whose font follows
    /// its width, a numbered badge that has to stay round — follows the width
    /// on both axes, so the box, the glyphs and the badge can never disagree
    /// about the size they are drawn at.
    public static func scaled(
        _ stroke: Stroke,
        from anchor: CGPoint,
        byX x: CGFloat,
        y: CGFloat
    ) -> Stroke {
        let factors = clampedFactors(stroke, x: x, y: y)
        var result = stroke
        result.points = stroke.points.map {
            CGPoint(x: anchor.x + ($0.x - anchor.x) * factors.x,
                    y: anchor.y + ($0.y - anchor.y) * factors.y)
        }
        if let size = result.textSize {
            // A text mark's font follows the box width, so its height follows
            // the width too: scaling the height on its own would leave the box
            // and the glyphs disagreeing about how tall the text is.
            result.textSize = CGSize(width: size.width * factors.x, height: size.height * factors.x)
        }
        // A numbered badge is drawn at its own stored size, so it scales with
        // the mark instead of sliding (advisory A). It is round, so it takes the
        // one factor it is scaled by and never turns into an ellipse.
        if let badge = result.badgeSize {
            result.badgeSize = badge * factors.y
        }
        return result
    }

    /// The factors a deform actually applies: each axis never reaches zero, so a
    /// drag past the anchor collapses instead of mirroring the mark, and a mark
    /// with a single dimension takes the width on both axes.
    private static func clampedFactors(
        _ stroke: Stroke,
        x: CGFloat,
        y: CGFloat
    ) -> (x: CGFloat, y: CGFloat) {
        let cx = max(x, 0.01)
        if stroke.tool == .text || stroke.tool == .number {
            return (cx, cx)
        }
        return (cx, max(y, 0.01))
    }

    /// The uniform factor of a corner drag: the ratio of the distances from the
    /// anchor to the drag point and to the dragged corner. This is the ⇧
    /// gesture's factor, the one that keeps the mark's shape.
    public static func scaleFactor(
        from anchor: CGPoint,
        draggedCorner: CGPoint,
        to point: CGPoint
    ) -> CGFloat {
        let base = distance(draggedCorner, anchor)
        guard base > 0.001 else { return 1 }
        return distance(point, anchor) / base
    }

    /// The factor of each axis of a corner drag: how many times further from the
    /// anchor the pointer is than the dragged corner was, along x and along y.
    /// The two are independent, which is what lets a mark be stretched on one
    /// axis alone. An axis the mark has no extent on stays as it was.
    public static func axisFactors(
        from anchor: CGPoint,
        draggedCorner: CGPoint,
        to point: CGPoint
    ) -> (x: CGFloat, y: CGFloat) {
        func ratio(_ base: CGFloat, _ target: CGFloat) -> CGFloat {
            abs(base) > 0.001 ? target / base : 1
        }
        return (
            x: ratio(draggedCorner.x - anchor.x, point.x - anchor.x),
            y: ratio(draggedCorner.y - anchor.y, point.y - anchor.y)
        )
    }

    /// Resolves a corner-handle drag. By default the drag deforms the mark:
    /// each axis follows the pointer on its own, so a sideways drag stretches
    /// the width and leaves the height alone. `keepingShape` is the ⇧ gesture —
    /// the single uniform factor of the distance ratio, the shape the mark had.
    ///
    /// In both modes the scale is anchored on the opposite corner of the mark's
    /// own geometry (the handle point without the constant bounds padding,
    /// rotated with the mark), which is what keeps the opposite selection
    /// handle exactly where it was through the whole drag. Handles that are not
    /// corners leave the mark untouched.
    public static func scaled(
        _ stroke: Stroke,
        dragging handle: MarkHandle,
        to point: CGPoint,
        keepingShape: Bool = false
    ) -> Stroke {
        let selection = MarkSelection(stroke: stroke)
        let handles = selection.handlePoints(rotationHandleOffset: MarkSelection.defaultRotationHandleOffset)
        guard let draggedHandle = handles[handle],
              oppositeCorner(of: handle) != handle,
              let anchorHandle = handles[oppositeCorner(of: handle)],
              let anchor = viewGeometryCorner(of: oppositeCorner(of: handle), for: stroke)
        else { return stroke }
        if keepingShape {
            let factor = scaleFactor(from: anchorHandle, draggedCorner: draggedHandle, to: point)
            return scaled(stroke, from: anchor, by: factor)
        }
        // A free drag works along the mark's own axes: the pointer and the two
        // handle points lose the rotation first, so a sideways drag stretches
        // the mark's own width, whatever way it happens to be turned. The scale
        // lands on the geometry corner in the mark's own space, and one
        // translation more holds that corner where it is on screen.
        let unrotate = Stroke.rotationTransform(around: stroke.anchor, by: -stroke.rotation)
        let factors = axisFactors(
            from: anchorHandle.applying(unrotate),
            draggedCorner: draggedHandle.applying(unrotate),
            to: point.applying(unrotate)
        )
        guard let localAnchor = geometryCorner(of: oppositeCorner(of: handle), for: stroke) else {
            return stroke
        }
        let deformed = scaled(stroke, from: localAnchor, byX: factors.x, y: factors.y)
        let pin = pinningTranslation(
            stroke,
            anchor: localAnchor,
            x: factors.x,
            y: factors.y
        )
        return pin == .zero ? deformed : translated(deformed, by: pin)
    }

    /// Adds `angle` radians to the rotation about the anchor. The points are
    /// left untouched, so the mark keeps its shape.
    public static func rotated(_ stroke: Stroke, by angle: CGFloat) -> Stroke {
        var result = stroke
        result.rotation += angle
        return result
    }

    // MARK: - Corner geometry

    /// The translation that keeps the anchor corner of a rotated mark where it
    /// is on screen. A deform rewrites the unrotated points, but the mark is
    /// drawn turned about its own centre, and a deform moves that centre: the
    /// drawn corner would slide away from the pointer's grab point unless the
    /// deform carries this one correction. It is zero on an unturned mark and
    /// it reproduces the shape-preserving drag exactly when both factors agree.
    private static func pinningTranslation(
        _ stroke: Stroke,
        anchor: CGPoint,
        x: CGFloat,
        y: CGFloat
    ) -> CGPoint {
        guard stroke.rotation != 0 else { return .zero }
        let factors = clampedFactors(stroke, x: x, y: y)
        // (I − D)·(anchor − centre), then turned: (M − I) of it.
        let local = CGPoint(
            x: (1 - factors.x) * (anchor.x - stroke.anchor.x),
            y: (1 - factors.y) * (anchor.y - stroke.anchor.y)
        )
        let turned = local.applying(CGAffineTransform(rotationAngle: stroke.rotation))
        return CGPoint(x: turned.x - local.x, y: turned.y - local.y)
    }

    private static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = a.x - b.x
        let dy = a.y - b.y
        return (dx * dx + dy * dy).squareRoot()
    }

    private static func oppositeCorner(of handle: MarkHandle) -> MarkHandle {
        switch handle {
        case .topLeft: .bottomRight
        case .topRight: .bottomLeft
        case .bottomLeft: .topRight
        case .bottomRight: .topLeft
        case .rotation, .body: handle
        }
    }

    /// View-space position of a corner handle on the mark as it now looks.
    private static func viewCorner(of handle: MarkHandle, for stroke: Stroke) -> CGPoint? {
        let bounds = stroke.bounds
        let unrotated: CGPoint
        switch handle {
        case .topLeft: unrotated = CGPoint(x: bounds.minX, y: bounds.minY)
        case .topRight: unrotated = CGPoint(x: bounds.maxX, y: bounds.minY)
        case .bottomLeft: unrotated = CGPoint(x: bounds.minX, y: bounds.maxY)
        case .bottomRight: unrotated = CGPoint(x: bounds.maxX, y: bounds.maxY)
        case .rotation, .body: return nil
        }
        guard stroke.rotation != 0 else { return unrotated }
        return unrotated.applying(
            Stroke.rotationTransform(around: stroke.anchor, by: stroke.rotation)
        )
    }

    /// The mark's own geometry box for a handle — the bounds box without the
    /// constant bounds padding: the text's own box for a text mark, the path's
    /// bounding box for everything else. Unrotated, the way the points are.
    private static func geometryBox(for stroke: Stroke) -> CGRect? {
        if stroke.tool == .text, let origin = stroke.points.first {
            return CGRect(origin: origin, size: stroke.textSize ?? .zero)
        }
        let box = PathBuilder.path(for: stroke).boundingBoxOfPath
        return box.isNull ? nil : box
    }

    /// Unrotated geometry corner of a handle, in the space the points live in.
    private static func geometryCorner(of handle: MarkHandle, for stroke: Stroke) -> CGPoint? {
        guard let box = geometryBox(for: stroke) else { return nil }
        switch handle {
        case .topLeft: return CGPoint(x: box.minX, y: box.minY)
        case .topRight: return CGPoint(x: box.maxX, y: box.minY)
        case .bottomLeft: return CGPoint(x: box.minX, y: box.maxY)
        case .bottomRight: return CGPoint(x: box.maxX, y: box.maxY)
        case .rotation, .body: return nil
        }
    }

    /// The mark's own geometry corner for a handle, rotated with the mark.
    /// Scaling about this point keeps the opposite selection handle fixed: the
    /// geometry corner never moves, and the padding is added back unchanged.
    private static func viewGeometryCorner(of handle: MarkHandle, for stroke: Stroke) -> CGPoint? {
        guard let corner = geometryCorner(of: handle, for: stroke) else { return nil }
        guard stroke.rotation != 0 else { return corner }
        return corner.applying(
            Stroke.rotationTransform(around: stroke.anchor, by: stroke.rotation)
        )
    }
}
