import AppKit
import CoreGraphics
import XCTest

@testable import Stare
import StareCore

/// T1/S2+S3+S6: `BoardImage` carries a rotation (radians, zero by default)
/// and derives the geometry a rotated layer needs — its centre, its corners
/// under rotation, the transform that draws it, and the map that carries a
/// page point into the layer's own unrotated space and back — so a hit-test
/// asks "is this point inside the shape" without re-deriving the maths
/// anywhere else. The rotation reuses `Stroke.rotationTransform`, the same
/// map the marks render, hit-test and handle with, so a capture wears the
/// same convention a mark does. At rotation zero every derived answer is
/// exactly the unrotated one, and a capture pasted and placed as it is today
/// comes out unchanged; images are session-only, so nothing persists.
final class BoardImageRotationTests: XCTestCase {
    private func solid(_ width: Int, _ height: Int, _ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> CGImage {
        let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(srgbRed: red, green: green, blue: blue, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    // MARK: Rule 1 — the corners land where the maths says, the centre stays

    /// A 90° turn: the rect corners reorder under the rotation and the centre
    /// does not move — the pivot is `rect`'s own centre, exactly like a
    /// mark's anchor is the centre of its unrotated geometry.
    func testAQuarterTurnPutsTheCornersWhereTheMathsSaysAndKeepsTheCentre() {
        let image = solid(4, 4, 1, 0, 0)
        var layer = BoardImage(image: image, rect: CGRect(x: 100, y: 50, width: 100, height: 60))
        layer.rotation = .pi / 2

        // Drawing the four unrotated corners through the mark's own shared
        // map, the one the model reuses, is what the corners must equal.
        let anchor = CGPoint(x: 150, y: 80)
        let map = Stroke.rotationTransform(around: anchor, by: .pi / 2)
        let expected = [
            CGPoint(x: 100, y: 50).applying(map),
            CGPoint(x: 200, y: 50).applying(map),
            CGPoint(x: 100, y: 110).applying(map),
            CGPoint(x: 200, y: 110).applying(map),
        ]

        XCTAssertEqual(layer.centre, anchor, "the centre is the pivot and a rotation never moves it")
        XCTAssertEqual(layer.corners, expected,
            "the corners land exactly where Stroke.rotationTransform puts them")
        func near(_ a: CGPoint, _ x: CGFloat, _ y: CGFloat) {
            XCTAssertEqual(a.x, x, accuracy: 1e-9, "corner x lands where the maths says")
            XCTAssertEqual(a.y, y, accuracy: 1e-9, "corner y lands where the maths says")
        }
        near(layer.corners[0], 180, 30)
        near(layer.corners[1], 180, 130)
        near(layer.corners[2], 120, 30)
        near(layer.corners[3], 120, 130)
    }

    /// A 45° turn spills outside the stored rect: the derived axis-aligned
    /// box must be the display bounds a rotated mark answers with, larger
    /// than the rect whenever the corners spill over.
    func testAFortyFiveDegreeTurnSpillsIntoABoxLargerThanTheRect() {
        let image = solid(4, 4, 1, 0, 0)
        var layer = BoardImage(image: image, rect: CGRect(x: 100, y: 100, width: 100, height: 60))
        layer.rotation = .pi / 4
        let anchor = CGPoint(x: 150, y: 130)
        let map = Stroke.rotationTransform(around: anchor, by: .pi / 4)
        var expected = CGRect.null
        for corner in [CGPoint(x: 100, y: 100), CGPoint(x: 200, y: 100),
            CGPoint(x: 200, y: 160), CGPoint(x: 100, y: 160)] {
            expected = expected.union(CGRect(origin: corner.applying(map), size: .zero))
        }
        XCTAssertGreaterThan(layer.displayBounds.width, layer.rect.width,
            "a 45° spill cannot fit the unrotated rect")
        XCTAssertEqual(layer.displayBounds, expected)
        XCTAssertEqual(layer.displayBounds.midX, anchor.x, accuracy: 1e-9,
            "the spilled box keeps the centre on both axes")
        XCTAssertEqual(layer.displayBounds.midY, anchor.y, accuracy: 1e-9)    }

    // MARK: Rule 2 — page space maps into the layer's own space and back

    func testAPagePointMapsIntoAndBackOutOfTheLayersOwnSpace() {
        let image = solid(4, 4, 1, 0, 0)
        var layer = BoardImage(image: image, rect: CGRect(x: 100, y: 50, width: 100, height: 60))
        layer.rotation = .pi / 4

        // Own space shares the rect's coordinates: its centre, in page space
        // or in the layer's own, is the same pivot point. A float rotation
        // turns a zero vector back to itself to within its own epsilon.
        XCTAssertEqual(layer.point(fromPage: layer.centre).x, layer.centre.x, accuracy: 1e-9)
        XCTAssertEqual(layer.point(fromPage: layer.centre).y, layer.centre.y, accuracy: 1e-9)

        // The drawn top-left corner, mapped back, is the stored rect's origin:
        // the layer's own space is the unrotated placement it was placed with.
        func near(_ mapped: CGPoint, _ x: CGFloat, _ y: CGFloat) {
            XCTAssertEqual(mapped.x, x, accuracy: 1e-9, "mapped back into the layer's own space")
            XCTAssertEqual(mapped.y, y, accuracy: 1e-9, "mapped back into the layer's own space")
        }
        near(layer.point(fromPage: layer.corners[0]), 100, 50)
        near(layer.point(fromPage: layer.corners[1]), 200, 50)
        near(layer.point(fromPage: layer.corners[2]), 100, 110)
        near(layer.point(fromPage: layer.corners[3]), 200, 110)

        // And back out again: the map undoes itself for an arbitrary point.
        let page = CGPoint(x: 163, y: 71)
        let back = layer.point(toPage: layer.point(fromPage: page))
        XCTAssertEqual(back.x, page.x, accuracy: 1e-9)
        XCTAssertEqual(back.y, page.y, accuracy: 1e-9)
    }

    /// S3's hit-test question, on a case the unrotated rect would answer the
    /// opposite way, so the test cannot pass by accident: a wide short bar
    /// turned a quarter turn becomes tall and narrow, and the same page point
    /// flips from inside the rect to outside it.
    func testAQuarterTurnedBarAnswersInsideAndOutsideWhereTheRectWouldNot() {
        let image = solid(4, 4, 1, 0, 0)
        var layer = BoardImage(image: image, rect: CGRect(x: 100, y: 100, width: 100, height: 20))
        layer.rotation = .pi / 2

        // Unrotated, this point lies above the 20-point-high bar: outside.
        // Rotated to stand up, it is in the middle of the bar: inside.
        XCTAssertFalse(layer.rect.contains(CGPoint(x: 145, y: 95)),
            "the guard: the unrotated rect answers the opposite")
        XCTAssertTrue(layer.contains(CGPoint(x: 145, y: 95)), "the turned shape answers where it looks")

        // And the mirror case: a press inside the unrotated rect is outside
        // the turned bar (the turned bar spans x ∈ [130, 160]).
        XCTAssertTrue(layer.rect.contains(CGPoint(x: 180, y: 110)))
        XCTAssertFalse(layer.contains(CGPoint(x: 180, y: 110)))
    }

    // MARK: Rule 3 — rotation zero is exactly today's answers

    func testWithRotationZeroEveryDerivedAnswerIsTheUnrotatedOneExactly() {
        let image = solid(4, 4, 1, 0, 0)
        let layer = BoardImage(image: image, rect: CGRect(x: 100, y: 50, width: 100, height: 60))
        XCTAssertTrue(layer.rotation == 0)

        XCTAssertEqual(layer.centre, CGPoint(x: 150, y: 80))
        XCTAssertEqual(layer.corners, [
            CGPoint(x: 100, y: 50),
            CGPoint(x: 200, y: 50),
            CGPoint(x: 100, y: 110),
            CGPoint(x: 200, y: 110),
        ])
        XCTAssertEqual(layer.drawTransform, CGAffineTransform.identity,
            "no rotation draws with the identity transform")
        XCTAssertEqual(CGRect(x: 100, y: 50, width: 100, height: 60).applying(layer.drawTransform), layer.rect)
        XCTAssertEqual(layer.displayBounds, layer.rect)
        XCTAssertEqual(layer.point(fromPage: CGPoint(x: 163, y: 71)), CGPoint(x: 163, y: 71))
        XCTAssertEqual(layer.point(toPage: CGPoint(x: 163, y: 71)), CGPoint(x: 163, y: 71))
        XCTAssertTrue(layer.contains(CGPoint(x: 150, y: 80)))
        XCTAssertFalse(layer.contains(CGPoint(x: 900, y: 900)))
        XCTAssertEqual(layer.rect.contains(CGPoint(x: 150, y: 80)), layer.contains(CGPoint(x: 150, y: 80)))
    }

    // MARK: Rule 4 — BoardImage's existing behaviour is untouched

    func testTheDefaultRotationIsZeroAndAPastePlacesTheSameRectAsBefore() {
        let image = solid(100, 80, 1, 0, 0)
        let placed = BoardImage(image: image, rect: CGRect(x: 400, y: 260, width: 100, height: 80))
        XCTAssertEqual(placed.rotation, 0, "a placement that never rotated carries no rotation")

        // The same paste-and-place flow the layer tests pin: own size below
        // the inserted fraction's cap, centred in the 900×600 view.
        let pasted = BoardImage.pasted(
            image, inView: CGRect(x: 0, y: 0, width: 900, height: 600), transform: .identity)
        XCTAssertEqual(pasted.rect, CGRect(x: 400, y: 260, width: 100, height: 80),
            "the placement is exactly what today's paste produces")
        XCTAssertEqual(pasted.rotation, 0, "a fresh paste has nothing to rotate")
        XCTAssertEqual(pasted.viewRect(for: .identity), CGRect(x: 400, y: 260, width: 100, height: 80))
    }
}
