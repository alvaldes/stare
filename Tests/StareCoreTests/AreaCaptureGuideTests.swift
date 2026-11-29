import CoreGraphics
import XCTest

@testable import StareCore

/// The area drag's dotted guides (S4): the POINTER carries the crosshair —
/// one vertical and one horizontal rule through the pointer, out to THIS
/// display's edges — present from the moment area mode arms and throughout
/// the drag. Exactly one rule per axis, always the pointer's: the selection's
/// edges are never ruled, so during a drag the origin's rules cannot exist.
/// Pure geometry, decided once — the view only paints it, exactly like
/// `AreaCaptureLoupe`'s plan/paint split.
final class AreaCaptureGuideTests: XCTestCase {
    /// A display in view space (top-left origin).
    private let display = CGRect(x: 0, y: 0, width: 1000, height: 700)

    // MARK: The pointer's crosshair

    /// A pointer in the open: exactly two rules, the vertical and the
    /// horizontal through the pointer, each spanning the whole display out
    /// to its edges.
    func testThePointerCrosshairIsExactlyTwoRulesThroughThePoint() {
        let guides = AreaCaptureGuides.guides(at: CGPoint(x: 400, y: 300), bounds: display)
        XCTAssertEqual(guides.count, 2)
        // The vertical rule through the pointer runs the display's full
        // height; the horizontal its full width.
        XCTAssertTrue(guides.contains(AreaCaptureGuides.Guide(
            line: CGRect(x: 400, y: 0, width: 0, height: 700))))
        XCTAssertTrue(guides.contains(AreaCaptureGuides.Guide(
            line: CGRect(x: 0, y: 300, width: 1000, height: 0))))
        for guide in guides {
            XCTAssertTrue(display.insetBy(dx: -0.5, dy: -0.5).contains(guide.line), "every rule lives inside the display")
        }
    }

    /// The type answers the painter's shape questions directly: a rule is
    /// vertical or horizontal, never both, never neither.
    func testARuleKnowsItsOrientation() {
        let vertical = AreaCaptureGuides.Guide(line: CGRect(x: 7, y: 0, width: 0, height: 50))
        let horizontal = AreaCaptureGuides.Guide(line: CGRect(x: 0, y: 7, width: 50, height: 0))
        XCTAssertTrue(vertical.isVertical)
        XCTAssertFalse(vertical.isHorizontal)
        XCTAssertTrue(horizontal.isHorizontal)
        XCTAssertFalse(horizontal.isVertical)
    }

    // MARK: No pointer, no room

    /// No pointer (armed before the first move lands a point), or an empty
    /// display: nothing to rule.
    func testNoPointerOrEmptyDisplayMeansNoGuides() {
        XCTAssertTrue(AreaCaptureGuides.guides(at: nil, bounds: display).isEmpty)
        XCTAssertTrue(AreaCaptureGuides.guides(
            at: CGPoint(x: 400, y: 300), bounds: CGRect.zero).isEmpty)
    }

    // MARK: The clipping (never an edge outside the display)

    /// A pointer outside the display draws nothing: both rules would sit
    /// away from the display, so neither exists.
    func testAPointerOutsideTheDisplayDrawsNothing() {
        XCTAssertTrue(AreaCaptureGuides.guides(
            at: CGPoint(x: 1500, y: 1600), bounds: display).isEmpty)
        XCTAssertTrue(AreaCaptureGuides.guides(
            at: CGPoint(x: -150, y: -160), bounds: display).isEmpty)
    }

    /// A pointer sitting exactly on a display edge drops ONLY the rule that
    /// would run along that edge: the display's own edge already says where
    /// the screen ends, and a rule there could only imply a farther edge
    /// that does not exist. The perpendicular rule keeps its place.
    func testAPointerOnADisplayEdgeDropsOnlyThatAxisRule() {
        // On the display's left edge: the vertical rule would sit exactly on
        // the boundary, so only the horizontal rule through the pointer is
        // drawn.
        let onLeft = AreaCaptureGuides.guides(at: CGPoint(x: 0, y: 300), bounds: display)
        XCTAssertEqual(onLeft.count, 1)
        XCTAssertTrue(onLeft.contains(AreaCaptureGuides.Guide(
            line: CGRect(x: 0, y: 300, width: 1000, height: 0))))
        XCTAssertFalse(onLeft.contains { $0.isVertical },
            "no vertical rule may run along the display's left edge")
        // On the display's top edge: symmetric.
        let onTop = AreaCaptureGuides.guides(at: CGPoint(x: 500, y: 0), bounds: display)
        XCTAssertEqual(onTop.count, 1)
        XCTAssertTrue(onTop.contains(AreaCaptureGuides.Guide(
            line: CGRect(x: 500, y: 0, width: 0, height: 700))))
        XCTAssertFalse(onTop.contains { $0.isHorizontal },
            "no horizontal rule may run along the display's top edge")
    }

    /// A display whose origin is not zero (a display above or left of the
    /// primary): the rules extend to THAT display's edges, never past — on a
    /// multi-display Mac there is no cross-canvas geometry.
    func testRulesRunToTheDisplay_sOwnEdgesOnAnOffOriginDisplay() {
        let offOrigin = CGRect(x: 1200, y: -300, width: 1000, height: 700)
        let guides = AreaCaptureGuides.guides(at: CGPoint(x: 1300, y: -200), bounds: offOrigin)
        XCTAssertEqual(guides.count, 2)
        // The vertical rule reaches exactly the display's top and bottom
        // edges; the horizontal its left and right.
        XCTAssertTrue(guides.contains(AreaCaptureGuides.Guide(
            line: CGRect(x: 1300, y: -300, width: 0, height: 700))))
        XCTAssertTrue(guides.contains(AreaCaptureGuides.Guide(
            line: CGRect(x: 1200, y: -200, width: 1000, height: 0))))
        // And no rule ever leaves the display.
        for guide in guides {
            XCTAssertTrue(offOrigin.insetBy(dx: -0.5, dy: -0.5).contains(guide.line))
        }
    }

    // MARK: The paint constants the view strokes with

    /// CANARY S5 — re-derivation of L5's constants pin after the owner used
    /// the build: "agrega mas espacio entre los puntos y bajale un poco el
    /// tamanno a estos". The gap grows 3 → 6 (so the dot pitch, dot + gap,
    /// grows 4 → 6.75) and the dot shrinks: the dash drops 1 → 0.75 and the
    /// line width 1 → 0.75 — with the round cap, that cap's width IS a dot's
    /// rendered diameter, so L5's 1.6-pt dot drops to 1.35. The pixel proof
    /// of the rendered run pattern lives in AreaCaptureGuidesViewTests.
    func testThePaintConstantsStaySubdued() {
        XCTAssertEqual(AreaCaptureGuides.lineWidth, 0.75, "S5 keeps the rule hairline-thin")
        XCTAssertEqual(AreaCaptureGuides.dotLength, 0.75, "S5: smaller dots (was 1)")
        XCTAssertEqual(AreaCaptureGuides.gapLength, 6, "S5: more air between dots (was 3)")
    }

    // MARK: The paint pass the views trade their contexts to

    /// Renders `paint` over the pure geometry into its own bitmap. The
    /// context is first put into the TOP-LEFT space the rules speak — the
    /// same composition the views hand the painter (an unflipped surface
    /// flips; the flipped overlay already speaks it) — so the bitmap's
    /// memory row 0 corresponds to the display's top edge.
    private struct Painted {
        let context: CGContext
        let bytes: UnsafeMutablePointer<UInt8>
    }

    /// Renders `paint` over the pure geometry into its own bitmap. The
    /// context is first put into the TOP-LEFT space the rules speak — the
    /// same composition the views hand the painter (an unflipped surface
    /// flips; the flipped overlay already speaks it) — so the bitmap's
    /// memory row 0 corresponds to the display's top edge. The context it
    /// self owns the buffer, so it is returned alongside the bytes.
    private func painted(
        _ guides: [AreaCaptureGuides.Guide],
        width: Int,
        height: Int
    ) throws -> Painted {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        AreaCaptureGuides.paint(guides, in: context)
        return Painted(
            context: context,
            bytes: try XCTUnwrap(context.data).bindMemory(
                to: UInt8.self, capacity: width * height * 4))
    }

    /// Byte colour at the bitmap's own (x, y) — row 0 at the top.
    private func colour(
        _ bytes: UnsafeMutablePointer<UInt8>, width: Int, x: Int, y: Int
    ) -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8) {
        let index = 4 * (y * width + x)
        return (bytes[index], bytes[index + 1], bytes[index + 2], bytes[index + 3])
    }

    /// The painted rules carry the shipped chrome where the geometry says a
    /// rule runs — a grey dot on the pointer's vertical rule (the grey 0.75
    /// top stroke, the dark under-stroke under it) — and paint NOTHING
    /// anywhere else.
    func testThePaintPassStrokesTheShippedChromeWhereARuleRuns() throws {
        let display = CGRect(x: 0, y: 0, width: 1000, height: 700)
        let painted = try painted(
            AreaCaptureGuides.guides(at: CGPoint(x: 400, y: 350), bounds: display),
            width: 1000, height: 700)
        let bytes = painted.bytes

        // A dot sits on the vertical rule (x = 400), sampled over a span
        // large enough to catch one of the 6.75-pitch dots. The bytes read
        // PREMULTIPLIED, and the round-capped dot's coverage at the column
        // is fractional, so the floor sits under the full-stroke read
        // (grey 0.75 would read ≈ 0.67 at full coverage): the dot must read
        // — and stay grey, never the near-white chrome L5 pinned (S5).
        var peak: CGFloat = 0
        for y in 250..<450 {
            let c = colour(bytes, width: 1000, x: 400, y: y)
            peak = max(peak, CGFloat(min(c.r, c.g, c.b)) / 255)
        }
        XCTAssertGreaterThan(peak, 0.3, "the grey dot reads on the rule's own line")
        XCTAssertLessThanOrEqual(peak, 0.7, "S5 grey: subdued, not L5's near-white chrome")

        // And nothing paints off the rules: far from both axis positions
        // the bitmap stays empty.
        let far = colour(bytes, width: 1000, x: 750, y: 150)
        XCTAssertEqual(far.a, 0, "nothing paints where no rule runs")
    }

    /// An empty answer paints NOTHING at all: the painter is chrome, not
    /// background.
    func testThePaintPassPaintsNothingForAnEmptyAnswer() throws {
        let painted = try painted([], width: 1000, height: 700)
        let bytes = painted.bytes
        for probe in [CGPoint(x: 400, y: 300), CGPoint(x: 900, y: 90), CGPoint(x: 10, y: 690)] {
            let c = colour(bytes, width: 1000, x: Int(probe.x), y: Int(probe.y))
            XCTAssertEqual(c.a, 0, "no rule, no paint at \(probe)")
        }
    }
}
