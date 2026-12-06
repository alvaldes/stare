import CoreGraphics
import XCTest

@testable import StareCore

/// The backdrop's ratio and alignment (backdrop-ratio S1-S4): the composed
/// canvas keeps the style's ratio whatever the padding, inset or shadow, the
/// capture keeps its pixels 1:1, and the alignment decides where the slack
/// goes while the uniform margin stays on every side.
final class CaptureBackdropRatioTests: XCTestCase {
    private let wide = CGSize(width: 480, height: 320)
    private let tall = CGSize(width: 320, height: 480)

    private func style(
        padding: Int = 0,
        ratio: CaptureBackdropRatio = .auto,
        alignment: CaptureBackdropAlignment = .center
    ) -> CaptureBackdropStyle {
        CaptureBackdropStyle(
            background: CaptureBackdropBackground(kind: .plainColour, index: 1),
            padding: padding,
            ratio: ratio,
            alignment: alignment
        )
    }

    // MARK: Auto

    func testAutoWithNoMarginIsTheCaptureItself() {
        let layout = CaptureBackdrop.layout(for: wide, style: style())
        XCTAssertEqual(layout.canvas, wide, "nothing composes around it, so the canvas is the capture")
        XCTAssertEqual(layout.imageRect, CGRect(origin: .zero, size: wide))
    }

    func testAutoKeepsTheCapturesShapeAndTheShortAxisMarginIsThePadding() {
        let layout = CaptureBackdrop.layout(for: wide, style: style(padding: 64))
        XCTAssertEqual(layout.canvas.width / layout.canvas.height, 1.5, accuracy: 1 / layout.canvas.height)
        XCTAssertEqual(layout.topMargin, 64, "the short axis carries exactly the padding")
        XCTAssertEqual(layout.bottomMargin, 64)
        XCTAssertGreaterThanOrEqual(layout.leftMargin, 64, "every side keeps the uniform margin (S3)")
        XCTAssertGreaterThanOrEqual(layout.rightMargin, 64)
        XCTAssertLessThanOrEqual(abs(layout.leftMargin - layout.rightMargin), 1, "centre splits the slack evenly")
    }

    func testRaisingThePaddingUnderAutoNeverChangesTheCanvasShape() {
        let small = CaptureBackdrop.layout(for: wide, style: style(padding: 16)).canvas
        let large = CaptureBackdrop.layout(for: wide, style: style(padding: 64)).canvas
        XCTAssertEqual(small.width / small.height, large.width / large.height, accuracy: 0.005,
            "S1: the padding grows the frame, never its shape")
    }

    /// The owner's limit (L6): Auto follows the capture's shape only between
    /// 1:3 and 3:1, so a thin strip never asks for a canvas tens of thousands
    /// of pixels long. A 4000×20 strip with 128 px of padding stays at 3:1.
    func testAutoHoldsAThinStripAtThreeToOne() {
        let strip = CGSize(width: 4000, height: 20)
        let layout = CaptureBackdrop.layout(for: strip, style: style(padding: 128))
        XCTAssertEqual(layout.canvas.width, 4256, "the long axis keeps exactly the padding")
        XCTAssertEqual(layout.canvas.width / layout.canvas.height, 3, accuracy: 3 / layout.canvas.height, "one pixel of rounding on the short side")
        XCTAssertEqual(layout.leftMargin, 128)
    }

    func testAutoHoldsATallStripAtOneToThree() {
        let strip = CGSize(width: 20, height: 4000)
        let layout = CaptureBackdrop.layout(for: strip, style: style(padding: 128))
        XCTAssertEqual(layout.canvas.height, 4256)
        XCTAssertEqual(layout.canvas.height / layout.canvas.width, 3, accuracy: 3 / layout.canvas.width, "one pixel of rounding on the short side")
    }

    func testAutoLeavesAShapeInsideTheLimitAsItIs() {
        XCTAssertEqual(CaptureBackdropRatio.auto.aspect(for: CGSize(width: 300, height: 100)), 3)
        XCTAssertEqual(CaptureBackdropRatio.auto.aspect(for: CGSize(width: 1920, height: 1080)), 1920.0 / 1080.0)
        XCTAssertEqual(CaptureBackdropRatio.auto.aspect(for: CGSize(width: 100, height: 300)), 1.0 / 3.0)
    }

    func testAThinStripWithNoMarginIsStillTheCaptureItself() {
        let strip = CGSize(width: 4000, height: 20)
        XCTAssertEqual(CaptureBackdrop.layout(for: strip, style: style()).canvas, strip,
            "the limit only shapes a frame that composes; nothing composes at zero margin")
    }

    // MARK: Fixed ratios and alignment

    func testSquareOnAWideCaptureCentresTheSlack() {
        let layout = CaptureBackdrop.layout(for: wide, style: style(ratio: .square))
        XCTAssertEqual(layout.canvas, CGSize(width: 480, height: 480))
        XCTAssertEqual(layout.topMargin, 80)
        XCTAssertEqual(layout.bottomMargin, 80)
    }

    func testTopAlignmentPutsTheCaptureAtTheVisualTop() {
        let layout = CaptureBackdrop.layout(for: wide, style: style(ratio: .square, alignment: .top))
        XCTAssertEqual(layout.topMargin, 0, "the visual top carries no slack")
        XCTAssertEqual(layout.imageRect.minY, 160, "CoreGraphics counts from the bottom")
    }

    func testBottomAlignmentPutsTheCaptureAtTheVisualBottom() {
        let layout = CaptureBackdrop.layout(for: wide, style: style(ratio: .square, alignment: .bottom))
        XCTAssertEqual(layout.imageRect.minY, 0)
        XCTAssertEqual(layout.bottomMargin, 0)
    }

    func testSixteenNineOnATallCaptureGrowsTheWidthAndLeadingKeepsThePadding() {
        let layout = CaptureBackdrop.layout(
            for: tall, style: style(padding: 20, ratio: .sixteenNine, alignment: .leading))
        XCTAssertEqual(layout.canvas.height, 520)
        XCTAssertEqual(layout.canvas.width, (520.0 * 16 / 9).rounded(.up))
        XCTAssertEqual(layout.leftMargin, 20, "leading keeps only the uniform margin on the left")
        XCTAssertEqual(layout.topMargin, 20)
    }

    func testTheCaptureKeepsItsPixelSizeUnderEveryRatio() {
        for ratio in CaptureBackdropRatio.allCases {
            for size in [wide, tall] {
                let layout = CaptureBackdrop.layout(for: size, style: style(padding: 12, ratio: ratio))
                XCTAssertEqual(layout.imageRect.size, size, "\(ratio): the capture is never resampled")
                XCTAssertEqual(
                    CGFloat(layout.leftMargin + layout.rightMargin) + size.width, layout.canvas.width,
                    "\(ratio): the horizontal margins and the capture fill the canvas")
                XCTAssertEqual(
                    CGFloat(layout.topMargin + layout.bottomMargin) + size.height, layout.canvas.height,
                    "\(ratio): the vertical margins and the capture fill the canvas")
            }
        }
    }

    // MARK: Composition

    func testANoneStyleStillComposesNothingWhateverTheRatio() throws {
        let image = try XCTUnwrap(Self.solid(width: 48, height: 32))
        let none = CaptureBackdropStyle(ratio: .sixteenNine, alignment: .topLeading)
        XCTAssertNil(CaptureBackdrop.composed(image, style: none), "a ratio alone is not a backdrop (S4)")
    }

    func testComposedOutputIsTheLayoutCanvasForAFixedRatio() throws {
        let image = try XCTUnwrap(Self.solid(width: 48, height: 32))
        let fixed = style(padding: 4, ratio: .nineSixteen, alignment: .bottomTrailing)
        let composed = try XCTUnwrap(CaptureBackdrop.composed(image, style: fixed))
        let layout = CaptureBackdrop.layout(for: CGSize(width: 48, height: 32), style: fixed)
        XCTAssertEqual(CGFloat(composed.width), layout.canvas.width)
        XCTAssertEqual(CGFloat(composed.height), layout.canvas.height)
    }

    // MARK: Codable

    func testAStyleBlobWithoutRatioOrAlignmentDecodesAutoAndCentre() throws {
        let data = try JSONEncoder().encode(style(padding: 8, ratio: .fourThree, alignment: .top))
        var object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        object.removeValue(forKey: "ratio")
        object.removeValue(forKey: "alignment")
        let decoded = try JSONDecoder().decode(
            CaptureBackdropStyle.self, from: try JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(decoded.ratio, .auto)
        XCTAssertEqual(decoded.alignment, .center)
        XCTAssertEqual(decoded.padding, 8, "the rest of the style survives")
    }

    func testAStyleRoundTripKeepsItsRatioAndAlignment() throws {
        let original = style(padding: 8, ratio: .threeTwo, alignment: .bottomLeading)
        let decoded = try JSONDecoder().decode(
            CaptureBackdropStyle.self, from: try JSONEncoder().encode(original))
        XCTAssertEqual(decoded, original)
    }

    func testAPreferenceBlobWithoutRatioOrAlignmentDecodesAutoAndCentre() throws {
        var preference = CapturePreference()
        preference.backdropRatio = .sixteenTen
        preference.backdropAlignment = .trailing
        var object = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: try JSONEncoder().encode(preference)) as? [String: Any])
        object.removeValue(forKey: "backdropRatio")
        object.removeValue(forKey: "backdropAlignment")
        let decoded = try JSONDecoder().decode(
            CapturePreference.self, from: try JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(decoded.backdropRatio, .auto)
        XCTAssertEqual(decoded.backdropAlignment, .center)
    }

    func testAPreferenceRoundTripKeepsItsRatioAndAlignmentInTheStyle() throws {
        var preference = CapturePreference()
        preference.backdropRatio = .threeFour
        preference.backdropAlignment = .topTrailing
        let decoded = try JSONDecoder().decode(
            CapturePreference.self, from: try JSONEncoder().encode(preference))
        XCTAssertEqual(decoded.backdropRatio, .threeFour)
        XCTAssertEqual(decoded.backdropAlignment, .topTrailing)
        XCTAssertEqual(decoded.backdropStyle.ratio, .threeFour, "the computed style carries the ratio")
        XCTAssertEqual(decoded.backdropStyle.alignment, .topTrailing)
    }

    private static func solid(width: Int, height: Int) -> CGImage? {
        let context = CGContext(
            data: nil, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
        context?.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.6, alpha: 1))
        context?.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context?.makeImage()
    }
}
