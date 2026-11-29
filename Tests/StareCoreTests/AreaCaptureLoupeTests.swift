import CoreGraphics
import XCTest
@testable import StareCore

/// The area drag's magnifier (S11, T2b slice B): where the loupe sits around
/// the pointer — never covering the pixel being chosen, flipping to the other
/// side near a display edge, clamped inside the display — and which pixels of
/// the frozen frame it magnifies. Pure decisions; the view only paints them.
final class AreaCaptureLoupeTests: XCTestCase {
    /// A display in view space (top-left origin), big enough that the shipped
    /// loupe fits comfortably.
    private let display = CGRect(x: 0, y: 0, width: 1000, height: 700)
    /// The frozen frame is a native capture: two pixels per view point.
    private let framePixels = CGSize(width: 2000, height: 1400)
    private let pixelsPerPoint: CGFloat = 2

    // MARK: Placement

    func testTheLoupeHangsBelowRightOfThePointerWithoutCoveringIt() {
        let frame = AreaCaptureLoupe.frame(
            around: CGPoint(x: 500, y: 350), bounds: display)
        XCTAssertEqual(frame, CGRect(x: 524, y: 374, width: 120, height: 120))
        XCTAssertFalse(
            frame.contains(CGPoint(x: 500, y: 350)),
            "the loupe must never cover the pixel being chosen")
    }

    func testNearTheRightEdgeItFlipsToTheLeft() {
        let frame = AreaCaptureLoupe.frame(
            around: CGPoint(x: 990, y: 350), bounds: display)
        XCTAssertEqual(frame, CGRect(x: 846, y: 374, width: 120, height: 120))
        XCTAssertLessThanOrEqual(frame.maxX, display.maxX, "still inside the display")
    }

    func testNearTheBottomEdgeItFlipsAbove() {
        let frame = AreaCaptureLoupe.frame(
            around: CGPoint(x: 500, y: 690), bounds: display)
        XCTAssertEqual(frame, CGRect(x: 524, y: 546, width: 120, height: 120))
        XCTAssertLessThanOrEqual(frame.maxY, display.maxY, "still inside the display")
    }

    func testNearTheBottomRightCornerItFlipsBothAxes() {
        let frame = AreaCaptureLoupe.frame(
            around: CGPoint(x: 990, y: 690), bounds: display)
        XCTAssertEqual(frame, CGRect(x: 846, y: 546, width: 120, height: 120))
    }

    func testWhenNeitherSideFitsTheLoupeIsClampedInsideTheDisplay() {
        let narrow = CGRect(x: 0, y: 0, width: 130, height: 700)
        let frame = AreaCaptureLoupe.frame(
            around: CGPoint(x: 65, y: 350), bounds: narrow)
        XCTAssertEqual(frame, CGRect(x: 0, y: 374, width: 120, height: 120))
        XCTAssertTrue(narrow.contains(frame), "clamped, never outside")
    }

    func testALoupeSideLargerThanTheDisplayShrinksToFit() {
        let tiny = CGRect(x: 0, y: 0, width: 80, height: 80)
        let frame = AreaCaptureLoupe.frame(
            around: CGPoint(x: 40, y: 40), bounds: tiny)
        XCTAssertEqual(frame, CGRect(x: 0, y: 0, width: 80, height: 80))
    }

    // MARK: Source and projection

    func testAPointerInTheOpenMagnifiesTheSquareAroundItCentredInTheLoupe() {
        let plan = AreaCaptureLoupe.plan(
            at: CGPoint(x: 500, y: 350),
            bounds: display,
            framePixelSize: framePixels,
            pixelsPerPoint: pixelsPerPoint
        )
        let planValue = try! XCTUnwrap(plan)
        // The loupe sits below-right with the shipped gap.
        XCTAssertEqual(planValue.frame, CGRect(x: 524, y: 374, width: 120, height: 120))
        // Source: `side / magnification` points centred on the pointer, in
        // frame pixel coordinates (top-left origin, as `CGImage.cropping(to:)`
        // crops): 30 pt around (500, 350) → pixels (970, 670, 60, 60).
        XCTAssertEqual(planValue.source, CGRect(x: 970, y: 670, width: 60, height: 60))
        // Unclamped, the source lands exactly on the loupe.
        XCTAssertEqual(planValue.destination, planValue.frame)
        // The pointer's pixel sits at the loupe's centre, where the crosshair
        // marks the exact edge being chosen.
        XCTAssertEqual(planValue.crosshair, CGPoint(x: 584, y: 434))
    }

    func testNearTheRightEdgeTheSourceClampsToTheFrameAndTheLoupeStaysUnstretched() {
        let plan = try! XCTUnwrap(AreaCaptureLoupe.plan(
            at: CGPoint(x: 995, y: 350),
            bounds: display,
            framePixelSize: framePixels,
            pixelsPerPoint: pixelsPerPoint
        ))
        // The loupe flips left of the pointer.
        XCTAssertEqual(plan.frame, CGRect(x: 851, y: 374, width: 120, height: 120))
        // The source reaches the frame's right edge and no further.
        XCTAssertEqual(plan.source, CGRect(x: 1960, y: 670, width: 40, height: 60))
        // Only the pixels that exist are magnified (80 pt wide, never
        // stretched over the full loupe); the pointer stays centred.
        XCTAssertEqual(plan.destination, CGRect(x: 851, y: 374, width: 80, height: 120))
        XCTAssertEqual(plan.crosshair, CGPoint(x: 911, y: 434))
    }

    func testNearTheLeftEdgeTheEmptySideIsOnTheLeft() {
        let plan = try! XCTUnwrap(AreaCaptureLoupe.plan(
            at: CGPoint(x: 8, y: 350),
            bounds: display,
            framePixelSize: framePixels,
            pixelsPerPoint: pixelsPerPoint
        ))
        XCTAssertEqual(plan.frame, CGRect(x: 32, y: 374, width: 120, height: 120))
        XCTAssertEqual(plan.source, CGRect(x: 0, y: 670, width: 46, height: 60))
        XCTAssertEqual(plan.destination, CGRect(x: 60, y: 374, width: 92, height: 120))
        XCTAssertEqual(plan.crosshair, CGPoint(x: 92, y: 434))
    }

    func testAPointerTooFarOutsideTheDisplayHasNoPlan() {
        XCTAssertNil(AreaCaptureLoupe.plan(
            at: CGPoint(x: 1200, y: 350),
            bounds: display,
            framePixelSize: framePixels,
            pixelsPerPoint: pixelsPerPoint
        ))
        XCTAssertNil(AreaCaptureLoupe.plan(
            at: CGPoint(x: 500, y: -50),
            bounds: display,
            framePixelSize: framePixels,
            pixelsPerPoint: pixelsPerPoint
        ))
    }

    func testAZeroPixelScaleHasNoPlan() {
        XCTAssertNil(AreaCaptureLoupe.plan(
            at: CGPoint(x: 500, y: 350),
            bounds: display,
            framePixelSize: framePixels,
            pixelsPerPoint: 0
        ))
    }

    // MARK: Orientation

    // `CGImage.cropping(to:)` crops in the frame's own pixel space, which is
    // top-left origin (CaptureEditor's `EditorCropSpace` states the same
    // convention for the editor's crops). These tests read actual cropped
    // pixels, not coordinate arithmetic: the frame carries distinct
    // horizontal bands and the pointer sits well off the display's vertical
    // centre — a mirrored, bottom-left source rect lands a different band, so
    // it fails under the very pixels it chose.

    /// The frozen frame split into two horizontal bands in top-left pixel
    /// space: `topHalf` covers rows 0..<700, `bottomHalf` rows 700..<1400.
    /// CGContext fills bottom-up, so the bottom band is painted at its own
    /// context y first and the top band above it.
    private func bandedFrame(
        topHalf: (r: CGFloat, g: CGFloat, b: CGFloat),
        bottomHalf: (r: CGFloat, g: CGFloat, b: CGFloat)
    ) -> CGImage {
        let context = CGContext(
            data: nil, width: 2000, height: 1400, bitsPerComponent: 8,
            bytesPerRow: 2000 * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(red: bottomHalf.r, green: bottomHalf.g, blue: bottomHalf.b, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 2000, height: 700))
        context.setFillColor(red: topHalf.r, green: topHalf.g, blue: topHalf.b, alpha: 1)
        context.fill(CGRect(x: 0, y: 700, width: 2000, height: 700))
        return context.makeImage()!
    }

    /// The single pixel of `image` whose top-left corner index is `point`:
    /// cropped 1×1 in the frame's own top-left space, decoded to RGBA8.
    private func pixel(
        of image: CGImage, at point: CGPoint
    ) throws -> (r: UInt8, g: UInt8, b: UInt8) {
        let one = try XCTUnwrap(image.cropping(
            to: CGRect(origin: point, size: CGSize(width: 1, height: 1))))
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(one, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let bytes = try XCTUnwrap(context.data).bindMemory(to: UInt8.self, capacity: 4)
        return (bytes[0], bytes[1], bytes[2])
    }

    func testAnOffCentrePointerMagnifiesThePixelUnderItInTopLeftPixelSpace() throws {
        // The pointer (500, 300) sits on pixel row 600 under the top-left
        // convention `CGImage.cropping(to:)` crops by, but on row 800 under a
        // bottom-left one — different halves, so a mirrored source fails on
        // the pixels themselves.
        let frame = bandedFrame(topHalf: (0, 1, 0), bottomHalf: (0, 0, 1))
        let plan = try XCTUnwrap(AreaCaptureLoupe.plan(
            at: CGPoint(x: 500, y: 300),
            bounds: display,
            framePixelSize: framePixels,
            pixelsPerPoint: pixelsPerPoint
        ))
        let crop = try XCTUnwrap(frame.cropping(to: plan.source))
        let centre = try pixel(
            of: crop, at: CGPoint(x: crop.width / 2, y: crop.height / 2))
        XCTAssertEqual(centre.g, 255, "the crop's centre pixel is the pixel under the pointer")
        XCTAssertEqual(centre.b, 0)
        XCTAssertEqual(centre.r, 0)
    }

    func testADisplayWhoseOriginIsNotZeroStillMagnifiesTopLeft() throws {
        // A display canvas does not sit at (0,0): a display above or left of
        // the primary has a negative origin, and the conversion must be
        // bounds-relative. Here (1700, 300) is 300 points below the display's
        // own top edge, which is pixel row 1200 — the bottom band.
        let offOriginDisplay = CGRect(x: 1200, y: -300, width: 1000, height: 700)
        let frame = bandedFrame(topHalf: (1, 0, 0), bottomHalf: (0, 0, 1))
        let plan = try XCTUnwrap(AreaCaptureLoupe.plan(
            at: CGPoint(x: 1700, y: 300),
            bounds: offOriginDisplay,
            framePixelSize: framePixels,
            pixelsPerPoint: pixelsPerPoint
        ))
        let crop = try XCTUnwrap(frame.cropping(to: plan.source))
        let centre = try pixel(
            of: crop, at: CGPoint(x: crop.width / 2, y: crop.height / 2))
        XCTAssertEqual(centre.b, 255, "the crop's centre pixel is the pixel under the pointer")
        XCTAssertEqual(centre.g, 0)
        XCTAssertEqual(centre.r, 0)
    }

    // MARK: The paint pass the views trade their contexts to

    /// Renders `paint` into its own bitmap. The context is first put into
    /// the TOP-LEFT space the plan speaks — the same composition the views
    /// hand the painter (an unflipped surface flips; the flipped overlay
    /// already speaks it) — so the bitmap's memory row 0 corresponds to the
    /// display's top edge.
    private struct Painted {
        let context: CGContext
        let bytes: UnsafeMutablePointer<UInt8>
    }

    /// Renders `paint` into its own bitmap. The context is first put into
    /// the TOP-LEFT space the plan speaks — the same composition the views
    /// hand the painter (an unflipped surface flips; the flipped overlay
    /// already speaks it) — so the bitmap's memory row 0 corresponds to the
    /// display's top edge. The context owns the buffer, so it is returned
    /// alongside the bytes.
    private func paintedPlan(
        plan: AreaCaptureLoupe.Plan,
        frameImage: CGImage,
        width: Int,
        height: Int
    ) throws -> Painted {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        AreaCaptureLoupe.paint(plan: plan, frameImage: frameImage, in: context)
        return Painted(
            context: context,
            bytes: try XCTUnwrap(context.data).bindMemory(
                to: UInt8.self, capacity: width * height * 4))
    }

    /// Byte colour at the bitmap's own (x, y) — row 0 at the top.
    private func paintColour(
        _ bytes: UnsafeMutablePointer<UInt8>, width: Int, x: Int, y: Int
    ) -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8) {
        let index = 4 * (y * width + x)
        return (bytes[index], bytes[index + 1], bytes[index + 2], bytes[index + 3])
    }

    /// The painted loupe is the overlay's loupe, pixel for pixel: the
    /// magnified crop fills the frame UPRIGHT (the source's top band at the
    /// loupe's top — read off the banded frame's own pixels, so a mirrored
    /// draw fails under the very bands it chose), the grey (S5) top stroke
    /// of the ring rides over it (not the near-white chrome L5 pinned),
    /// and near an edge the empty rest of the loupe stays empty instead of
    /// stretching the pixels.
    func testThePaintPassMagnifiesTheCropUprightAndStrokesTheSharedChrome() throws {
        // The pointer in the open, over the green-top/blue-bottom frame:
        // the source square (60×60 px around pixel row 670) is entirely in
        // the GREEN band, so the loupe fills green throughout.
        let frame = bandedFrame(topHalf: (0, 1, 0), bottomHalf: (0, 0, 1))
        let plan = try XCTUnwrap(AreaCaptureLoupe.plan(
            at: CGPoint(x: 500, y: 350),
            bounds: display,
            framePixelSize: framePixels,
            pixelsPerPoint: pixelsPerPoint
        ))
        let painted = try paintedPlan(
            plan: plan, frameImage: frame, width: 1000, height: 700)
        let bytes = painted.bytes

        // The loupe's interior is the magnified green: the middle rows
        // between the crosshair's row read green everywhere.
        for probe in [CGPoint(x: 545, y: 390), CGPoint(x: 600, y: 410), CGPoint(x: 620, y: 380)] {
            let c = paintColour(bytes, width: 1000, x: Int(probe.x), y: Int(probe.y))
            XCTAssertEqual(c.g, 255, "the crop fills the loupe's interior at \(probe)")
            XCTAssertEqual(c.r, 0, "the crop fills the loupe's interior at \(probe)")
        }
        // The crosshair rides over the crop at the plan's own crosshair row
        // (434): grey, not the near-white chrome L5 pinned (S5). The bytes
        // read PREMULTIPLIED and the hairline lies between pixel rows, so
        // the sampled row reads fractionally covered — the floors sit
        // under that read (full coverage would read ≈ 0.7).
        var crosshairPeak: UInt8 = 0
        for x in 552...568 {
            for y in 432...436 {
                crosshairPeak = max(crosshairPeak, paintColour(bytes, width: 1000, x: x, y: y).r)
            }
        }
        XCTAssertGreaterThan(crosshairPeak, 70, "the crosshair strokes over the crop at its own row")
        XCTAssertLessThanOrEqual(crosshairPeak, 235, "S5 grey: subdued crosshair, not near-white (255 = L5)")

        // The ring's top edge (frame minY 374) strokes above the crop, over
        // the bare bitmap: grey, not near-white. Midway across the top edge
        // (clear of the rounded corners) — likewise fractionally covered.
        var ringPeak: UInt8 = 0
        for x in 540...608 {
            for y in 374...378 {
                ringPeak = max(ringPeak, paintColour(bytes, width: 1000, x: x, y: y).r)
            }
        }
        XCTAssertGreaterThan(ringPeak, 70, "the ring strokes at the loupe's top edge")
        XCTAssertLessThanOrEqual(ringPeak, 235, "S5 grey: subdued ring, not near-white (255 = L5)")

        // And the bare bitmap outside the loupe's frame stays untouched.
        let outside = paintColour(bytes, width: 1000, x: 700, y: 200)
        XCTAssertEqual(outside.a, 0, "nothing paints outside the loupe's frame")
    }

    /// Near an edge the source clamps to the frame, so only the pixels that
    /// exist are magnified: the rest of the loupe's interior stays EMPTY
    /// (transparent), never stretched pixels.
    func testThePaintPassLeavesTheEmptyRestOfAnEdgeLoupeEmpty() throws {
        let frame = bandedFrame(topHalf: (0, 1, 0), bottomHalf: (0, 0, 1))
        let plan = try XCTUnwrap(AreaCaptureLoupe.plan(
            at: CGPoint(x: 995, y: 350),
            bounds: display,
            framePixelSize: framePixels,
            pixelsPerPoint: pixelsPerPoint
        ))
        XCTAssertEqual(plan.destination.width, 80, "the pre-pinned clamped destination")
        let painted = try paintedPlan(
            plan: plan, frameImage: frame, width: 1000, height: 700)
        let bytes = painted.bytes

        // Beyond the destination's right edge (x = 931), inside the frame
        // (which runs to x = 971) and between the ring's own stroke
        // (≈ x 966…971), the loupe stays empty instead of stretching.
        let empty = paintColour(bytes, width: 1000, x: 945, y: 420)
        XCTAssertEqual(empty.a, 0, "the empty rest of the loupe stays empty, never stretched")
    }
}
