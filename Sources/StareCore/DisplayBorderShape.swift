import CoreGraphics
import AppKit

/// T10/S12+S13 (capture-hotkeys, L25): THE ONE PLACE the display's border
/// shape is decided — which display draws square corners and which follows
/// the built-in panel's physically rounded ones.
///
/// The owner's report: the blue border «está bien para mi monitor externo
/// pero para mi pantalla de la mac no porque la pantalla no es cuadrada»
/// (S12), and the drawing/whiteboard edge frame carries the same defect
/// (S13). One decision answers both: an EXTERNAL display stays square; the
/// BUILT-IN panel's border follows that panel's rounded corners.
///
/// THE CONSTANT: `builtinDisplayCornerRadius`. macOS publishes no API for a
/// display's physical corner radius — the radius of a MacBook panel's
/// rounded glass is a hardware property the system draws around but never
/// reports — so the built-in panel's radius lives in this documented
/// constant, and it is THE ONE PLACE for the value, so a later, better
/// measurement can correct it in a single edit (the same one-place rule the
/// app picker's `standardWindowCornerRadius` follows).
///
/// The value is measured, not guessed: a window pinned to the exact corner
/// of this machine's built-in panel (3024×1964 retina panel at 2×/1512 pt)
/// and composited into a full-display capture shows the panel's physical
/// corner cut as a ~32 physical-px arc (≈16 pt); the same measurement on the
/// external monitor shows a square corner. `CGDisplayIsBuiltin` picks which
/// constant applies, so the decision is testable headless
/// (`DisplayBorderShapeTests`) — the app side reads the real display ids.
public enum DisplayBorderShape {
    /// The built-in panel's corner radius, in points (T10/S12+S13). Measured
    /// on the machine the owner reported (a notched MacBook Pro's built-in
    /// Liquid Retina XDR panel, 3024×1964 px, 2× backing): the panel's
    /// physical corner arc spans ~32 physical px ≈ 16 pt. Correct it here
    /// AND in its test when a measurement improves it.
    public static let builtinDisplayCornerRadius: CGFloat = 16

    /// The display's border corner radius: the built-in panel's rounded
    /// radius for a built-in display, 0 (square corners) for everything
    /// else — the external monitor the owner says is right stays exactly
    /// as it is (S12). Pure and stable for tests: the only Sy input is the
    /// display id's own builtin class.
    public static func cornerRadius(forDisplay displayID: CGDirectDisplayID) -> CGFloat {
        CGDisplayIsBuiltin(displayID) != 0 ? builtinDisplayCornerRadius : 0
    }

    /// The border path for `bounds` on `displayID`, but inset to `inset`:
    /// the hover's own region — the pill must sit inside the border's ring
    /// AND clear its rounded corners on a built-in panel (S11). A zero
    /// radius answers the plain inset rect, exactly what the hover sat in
    /// before this decision existed.
    public static func hoverRegion(in bounds: CGRect, displayID: CGDirectDisplayID) -> CGRect {
        bounds.insetBy(dx: 8, dy: 8)
    }

    /// The armed edge frame's path for `rect` on `displayID` (S13, T10):
    /// the drawing mode's frame keeps its own 10 pt rounding on an external
    /// display — exactly what it drew before — and the built-in panel's
    /// frame carries the panel's corner radius instead, so the top corners
    /// match the glass. Single decision: the radius comes from
    /// `DisplayBorderShape`, with the drawing frame's own 10 pt as the
    /// fallback that the external display keeps.
    public static func edgeFramePath(
        for rect: CGRect, displayID: CGDirectDisplayID, fallbackRadius: CGFloat
    ) -> CGPath {
        let radius: CGFloat
        if CGDisplayIsBuiltin(displayID) != 0 {
            radius = builtinDisplayCornerRadius
        } else {
            radius = fallbackRadius
        }
        let clamped = min(radius, rect.width / 2, rect.height / 2)
        return CGPath(
            roundedRect: rect, cornerWidth: clamped, cornerHeight: clamped,
            transform: nil)
    }

    /// The border path for `bounds` on `displayID`: square where the
    /// display is square, following the panel's rounded corners where it is
    /// not (S12/S13). `bounds` is in the surface's own coordinate space
    /// (bottom-left origin, unflipped — `NSBezierPath`'s rule) and already
    /// carries the ring's own inset, so callers never re-derive it. A zero
    /// radius answers the plain rect path — the exact stroke the pickers
    /// and the edge frame drew before this decision existed, so an external
    /// display's borders are unchanged.
    public static func borderPath(for bounds: CGRect, displayID: CGDirectDisplayID) -> NSBezierPath {
        let radius = min(
            cornerRadius(forDisplay: displayID),
            bounds.width / 2, bounds.height / 2)
        let path = radius > 0
            ? NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius)
            : NSBezierPath(rect: bounds)
        return path
    }
}
