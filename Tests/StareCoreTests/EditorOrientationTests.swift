import CoreGraphics
import XCTest

@testable import StareCore

/// crop-redesign S4, A2: the picture's orientation — quarter turns to the left
/// and a horizontal mirror — as a pure value with its pixel geometry. The
/// editor reads everything it remaps (the crop region, layer placements, the
/// marks' recorded spaces) through these maps, so they are pinned here.
final class EditorOrientationTests: XCTestCase {
    private let size = CGSize(width: 40, height: 10)

    // MARK: - The value

    func testRotatingLeftFourTimesAndFlippingTwiceAreTheIdentity() {
        var turned = EditorOrientation.identity
        for _ in 0..<4 { turned = turned.rotatedLeft() }
        XCTAssertEqual(turned, .identity)
        XCTAssertEqual(EditorOrientation.identity.flippedHorizontally().flippedHorizontally(), .identity)
        XCTAssertTrue(EditorOrientation.identity.isIdentity)
        XCTAssertFalse(EditorOrientation.identity.rotatedLeft().isIdentity)
    }

    func testTheOrientedSizeSwapsOnAnOddTurnOnly() {
        XCTAssertEqual(EditorOrientation.identity.orientedSize(size), size)
        XCTAssertEqual(EditorOrientation.identity.rotatedLeft().orientedSize(size), CGSize(width: 10, height: 40))
        XCTAssertEqual(EditorOrientation.identity.rotatedLeft().rotatedLeft().orientedSize(size), size)
        XCTAssertEqual(EditorOrientation.identity.flippedHorizontally().orientedSize(size), size)
    }

    // MARK: - Point and rect geometry (top-left origin, pixel edges)

    func testARotationLeftTakesTheTopRightCornerToTheTopLeft() {
        let left = EditorOrientation.identity.rotatedLeft()
        XCTAssertEqual(left.map(CGPoint(x: 40, y: 0), in: size), CGPoint(x: 0, y: 0))
        XCTAssertEqual(left.map(CGPoint(x: 0, y: 0), in: size), CGPoint(x: 0, y: 40))
        XCTAssertEqual(left.map(CGPoint(x: 0, y: 10), in: size), CGPoint(x: 10, y: 40))
        XCTAssertEqual(left.map(CGRect(x: 30, y: 0, width: 10, height: 5), in: size),
                       CGRect(x: 0, y: 0, width: 5, height: 10))
    }

    func testAFlipMirrorsAcrossTheVerticalAxis() {
        let flip = EditorOrientation.identity.flippedHorizontally()
        XCTAssertEqual(flip.map(CGPoint(x: 0, y: 3), in: size), CGPoint(x: 40, y: 3))
        XCTAssertEqual(flip.map(CGRect(x: 0, y: 0, width: 10, height: 5), in: size),
                       CGRect(x: 30, y: 0, width: 10, height: 5))
    }

    func testAFlipAfterATurnMirrorsTheTurnedPicture() {
        // Turned left the picture is 10×40; the flip then mirrors THAT across
        // its own vertical axis: the original top-right corner, now at the
        // top-left, lands at the top-right of the turned picture.
        let turnedThenFlipped = EditorOrientation.identity.rotatedLeft().flippedHorizontally()
        XCTAssertEqual(turnedThenFlipped.map(CGPoint(x: 40, y: 0), in: size), CGPoint(x: 10, y: 0))
        XCTAssertEqual(turnedThenFlipped.orientedSize(size), CGSize(width: 10, height: 40))
    }

    func testCompositionIsTheMapOfOneAfterTheOther() {
        let all: [EditorOrientation] = (0..<4).flatMap { turns in
            [false, true].map { EditorOrientation(quarterTurns: turns, isMirrored: $0) }
        }
        let point = CGPoint(x: 7, y: 3)
        for first in all {
            for second in all {
                let composed = first.then(second)
                let stepwise = second.map(first.map(point, in: size), in: first.orientedSize(size))
                XCTAssertEqual(composed.map(point, in: size), stepwise, "\(first) then \(second)")
            }
            XCTAssertEqual(first.then(first.inverse), .identity)
            XCTAssertEqual(first.inverse.then(first), .identity)
            let back = first.inverse.map(first.map(point, in: size), in: first.orientedSize(size))
            XCTAssertEqual(back, point)
        }
    }

    // MARK: - Pixels

    /// A 4×2 picture whose top-left pixel is red and the rest blue.
    private static func marked() -> CGImage {
        let context = CGContext(
            data: nil, width: 4, height: 2, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 4, height: 2))
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        // Bottom-left origin: the top row is y 1.
        context.fill(CGRect(x: 0, y: 1, width: 1, height: 1))
        return context.makeImage()!
    }

    /// The RGBA bytes of an image, top row first.
    private static func pixels(_ image: CGImage) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = CGContext(
            data: &bytes, width: image.width, height: image.height, bitsPerComponent: 8,
            bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return bytes
    }

    private static func isRed(_ image: CGImage, x: Int, y: Int) -> Bool {
        let bytes = pixels(image)
        let index = (y * image.width + x) * 4
        return bytes[index] == 255 && bytes[index + 2] == 0
    }

    func testTheIdentityHandsTheSameImageBack() {
        let image = Self.marked()
        XCTAssertTrue(EditorOrientation.identity.applied(to: image) === image, "no redraw, no resample")
    }

    func testTheImageTurnsAndMirrorsLikeThePointMap() throws {
        let image = Self.marked()
        let left = try XCTUnwrap(EditorOrientation.identity.rotatedLeft().applied(to: image))
        XCTAssertEqual(left.width, 2)
        XCTAssertEqual(left.height, 4)
        // The top-left pixel (0,0)-(1,1) maps to (0,3)-(1,4): the bottom-left.
        XCTAssertTrue(Self.isRed(left, x: 0, y: 3))
        XCTAssertFalse(Self.isRed(left, x: 0, y: 0))

        let flipped = try XCTUnwrap(EditorOrientation.identity.flippedHorizontally().applied(to: image))
        XCTAssertEqual(flipped.width, 4)
        XCTAssertTrue(Self.isRed(flipped, x: 3, y: 0))
        XCTAssertFalse(Self.isRed(flipped, x: 0, y: 0))
    }

    func testTurningIsLossless() throws {
        let image = Self.marked()
        var turned = image
        for _ in 0..<4 {
            turned = try XCTUnwrap(EditorOrientation.identity.rotatedLeft().applied(to: turned))
        }
        XCTAssertEqual(Self.pixels(turned), Self.pixels(image))
    }
    // MARK: - Canvas layers follow the picture

    func testALayerTurnsWithThePictureAndComesBackItself() throws {
        let picture = CGSize(width: 40, height: 10)
        let image = Self.marked()
        let layer = CanvasLayer(image: image, placement: CGRect(x: 30, y: 0, width: 4, height: 2))

        let left = EditorOrientation.identity.rotatedLeft()
        let turned = layer.reoriented(by: left, inCanvasOf: picture)
        XCTAssertEqual(turned.id, layer.id, "the same layer")
        XCTAssertEqual(turned.placement, CGRect(x: 0, y: 6, width: 2, height: 4))
        XCTAssertEqual(turned.orientation, left)
        XCTAssertEqual(turned.image.width, 2)
        XCTAssertEqual(turned.image.height, 4)
        XCTAssertTrue(Self.isRed(turned.image, x: 0, y: 3))

        let back = turned.reoriented(by: left.inverse, inCanvasOf: left.orientedSize(picture))
        XCTAssertTrue(back.image === image, "the identity hands the layer's own image back")
        XCTAssertEqual(back.placement, layer.placement)
    }

    func testTheCompositionReorientsItsLayersOntoTheNewBase() throws {
        let base = Self.marked()
        var composition = CanvasComposition(base: base)
        let layer = composition.append(Self.marked(), at: CGRect(x: 0, y: 0, width: 2, height: 1))
        let left = EditorOrientation.identity.rotatedLeft()
        let turnedBase = try XCTUnwrap(left.applied(to: base))

        composition.reorient(by: left, base: turnedBase)

        XCTAssertTrue(composition.base === turnedBase)
        XCTAssertEqual(composition.canvas.size, CGSize(width: 2, height: 4))
        XCTAssertEqual(composition.layers.map(\.id), [layer.id])
        XCTAssertEqual(composition.layers.first?.placement,
                       left.map(layer.placement, in: CGSize(width: 4, height: 2)))
        XCTAssertNotEqual(composition.layers.first?.placement, layer.placement)

        composition.restore([layer], base: base)
        XCTAssertTrue(composition.base === base)
        XCTAssertEqual(composition.layers, [layer])
    }
}
