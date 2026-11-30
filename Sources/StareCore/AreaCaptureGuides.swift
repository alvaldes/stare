import CoreGraphics

/// Pure geometry of the area drag's dotted guides (S4): while area mode is
/// armed — before and during the drag alike — the POINTER carries the
/// crosshair, one vertical and one horizontal rule through the pointer, out
/// to this display's edges. Exactly one rule per axis, always the pointer's:
/// the selection's edges are never ruled, so the origin's rules the first
/// version drew cannot exist. This chrome is the eye's aid only; what the
/// capture takes is still the selection rectangle alone, which the guides
/// never read.
///
/// Everything computes from the pointer's point and the display's bounds
/// alone (kept pure, like `AreaCaptureLoupe`'s plan). The clipping is the
/// same one the first version lived by, applied per axis: a point outside
/// the display's span on an axis draws no rule on that axis (so a pointer on
/// another display draws nothing here), and no rule is drawn exactly on a
/// display edge — a rule there could only imply a farther edge that does not
/// exist.
///
/// The view paints all of this; nothing here touches AppKit. The paint pass
/// below is CoreGraphics only — a view trades it its own context, already in
/// the top-left space the rules speak (`OverlayView` is flipped;
/// `TextSelectionSurfaceView` flips its context once before painting).
public enum AreaCaptureGuides {
    /// The rule's stroke width, in view points (the paint pass uses it)
    /// and, with the round cap, a dot's rendered diameter. S5 asked the
    /// dots smaller ("bajale un poco el tamanno a estos"): 1 → 0.75, so
    /// the dot drops from 1.6 to 1.35.
    public static let lineWidth: CGFloat = 0.75
    /// The dotted pattern's dot, in points: a short dash with a round cap,
    /// so the rule reads as a line of dots, never a solid stroke. S5:
    /// a bit smaller — 1 → 0.75.
    public static let dotLength: CGFloat = 0.75
    /// The dotted pattern's gap, in points. S5 asked more air between
    /// the dots ("agrega mas espacio"): 3 → 6, so the pitch (dot + gap)
    /// grows 4 → 6.75.
    public static let gapLength: CGFloat = 6

    /// One dotted rule: a zero-width (vertical) or zero-height (horizontal)
    /// segment — `line` is the span the painter strokes from `min` to `max`.
    public struct Guide: Equatable, Sendable {
        public let line: CGRect

        public init(line: CGRect) { self.line = line }

        public var isVertical: Bool { line.width == 0 }
        public var isHorizontal: Bool { line.height == 0 }
    }

    /// The pointer's crosshair rules inside `bounds` (the display, top-left
    /// origin view space), or none when there is nothing to rule: no pointer,
    /// no room on an axis (outside the display, or a point sitting on the
    /// display's edge — a rule there would sit exactly on the boundary).
    ///
    /// The pointer must be INSIDE the display for any rule to exist. The
    /// per-axis guard below is what keeps a rule off an edge, but on its own
    /// it let a pointer on ANOTHER display rule this one on the axis that
    /// happened to line up — a full-width rule painted at the height where the
    /// cursor was when the shortcut was pressed, which is the owner's
    /// duplicated guide (R14). One containment test, then the axes.
    public static func guides(at point: CGPoint?, bounds: CGRect) -> [Guide] {
        guard let point, bounds.width > 0, bounds.height > 0 else { return [] }
        guard bounds.contains(point) else { return [] }

        var guides: [Guide] = []
        func rule(vertical: Bool) {
            let position = vertical ? point.x : point.y
            let start = vertical ? bounds.minX : bounds.minY
            let end = vertical ? bounds.maxX : bounds.maxY
            guard position > start, position < end else { return }
            let line = vertical
                ? CGRect(x: position, y: bounds.minY, width: 0, height: bounds.height)
                : CGRect(x: bounds.minX, y: position, width: bounds.width, height: 0)
            guides.append(Guide(line: line))
        }
        rule(vertical: true)
        rule(vertical: false)
        return guides
    }

    /// Paints the rules with the shipped chrome — a dim dark rule under the
    /// grey (S5) dotted top stroke, the dark-under/bright-on-top trick that
    /// reads on light and dark content — with the dots of the shipped
    /// pitch, using only CoreGraphics. The `context` is already in the
    /// top-left space the rules speak; the same strokes the ⇧S drag paints
    /// (`OverlayView.drawAreaGuides`), so every consumer of the guides
    /// looks alike.
    public static func paint(_ guides: [Guide], in context: CGContext) {
        guard !guides.isEmpty else { return }
        context.saveGState()
        context.setLineDash(phase: 0, lengths: [dotLength, gapLength])
        for guide in guides {
            for (colour, width) in [
                (CGColor(gray: 0, alpha: 0.35), lineWidth + 1),
                // S5: "un color mas gris no tan blanco" — the top stroke is
                // a mid grey, with the alpha compensating so the smaller
                // stroke still reads at 1×, and the dark under-stroke keeps
                // it legible on light and dark content.
                (CGColor(gray: 0.75, alpha: 0.9), lineWidth + 0.6),
            ] {
                context.setStrokeColor(colour)
                context.setLineWidth(width)
                context.move(to: CGPoint(x: guide.line.minX, y: guide.line.minY))
                context.addLine(to: CGPoint(x: guide.line.maxX, y: guide.line.maxY))
                context.strokePath()
            }
        }
        context.setLineDash(phase: 0, lengths: [])
        context.restoreGState()
    }
}
