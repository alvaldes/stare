import CoreGraphics
import XCTest

@testable import StareCore

/// The rich gradients (background-tool S5, the owner's choice L9: "van al
/// lado"): fifteen multi-colour gradients after the twenty two-stop ones, so
/// every stored `gradient:N` keeps the gradient it named.
final class CaptureBackdropMeshGradientTests: XCTestCase {
    func testTheFifteenGoAfterTheTwentyAndTheTwentyStayPut() {
        XCTAssertEqual(CaptureBackdropLibrary.classicGradients.count, 20)
        XCTAssertEqual(CaptureBackdropLibrary.meshGradients.count, 15)
        XCTAssertEqual(
            CaptureBackdropLibrary.gradients,
            CaptureBackdropLibrary.classicGradients + CaptureBackdropLibrary.meshGradients)
        for fill in CaptureBackdropLibrary.classicGradients {
            guard case .gradient = fill.kind else { return XCTFail("the first twenty stay two-stop gradients") }
        }
    }

    func testEveryNewGradientIsADiagonalBaseWithTwoOrThreeBlobs() {
        for fill in CaptureBackdropLibrary.meshGradients {
            guard case .mesh(_, _, let blobs) = fill.kind else { return XCTFail("\(fill) is not a mesh") }
            XCTAssertTrue((2...3).contains(blobs.count))
            for blob in blobs {
                XCTAssertTrue((0...1).contains(blob.x) && (0...1).contains(blob.y), "a blob sits inside the frame")
                XCTAssertGreaterThan(blob.radius, 0)
            }
        }
    }

    func testAStoredNewGradientRoundTripsByIndex() {
        let sunset = CaptureBackdropBackground(kind: .gradient, index: 20)
        XCTAssertEqual(sunset.token, "gradient:20")
        XCTAssertEqual(CaptureBackdropBackground(token: "gradient:20"), sunset)
        XCTAssertEqual(sunset.sample, CaptureBackdropLibrary.meshGradients.first)
    }

    /// Sunset: a yellow blob near the visual top-right and a magenta one near
    /// the visual bottom-left over a coral-to-peach diagonal.
    func testANewGradientPaintsItsBlobsWhereTheySit() throws {
        let image = try XCTUnwrap(Self.solid(width: 40, height: 40))
        let style = CaptureBackdropStyle(
            background: CaptureBackdropBackground(kind: .gradient, index: 20), padding: 60)
        let composed = try XCTUnwrap(CaptureBackdrop.composed(image, style: style))
        let topRight = CaptureBackdropBlurTests.pixel(composed, x: composed.width - 18, y: 18)
        let bottomLeft = CaptureBackdropBlurTests.pixel(composed, x: 18, y: composed.height - 18)
        XCTAssertEqual(topRight.a, 255)
        XCTAssertGreaterThan(Int(topRight.g), Int(bottomLeft.g) + 60, "the yellow blob lifts the top right")
        XCTAssertGreaterThan(Int(bottomLeft.r), Int(bottomLeft.g) + 100, "the magenta blob keeps the bottom left a deep red")
    }

    private static func solid(width: Int, height: Int) -> CGImage? {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        context?.setFillColor(CGColor(gray: 0.5, alpha: 1))
        context?.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context?.makeImage()
    }
}
