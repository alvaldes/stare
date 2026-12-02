import AppKit
import CoreGraphics
import XCTest

@testable import Stare
import StareCore

/// T2b/S2: the capture composites the page in the SAME order the view paints,
/// so what gets copied and saved is what the board shows — and a blur mark
/// diffuses only what sits beneath it in that order, never a capture the user
/// put on top.
final class BoardZOrderCaptureTests: XCTestCase {
    private let visible = CGRect(x: 0, y: 0, width: 200, height: 200)

    // MARK: Helpers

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

    /// A black half and a white half: a blur over it has something to diffuse,
    /// and a capture above it keeps the hard edge.
    private func halfAndHalf(_ width: Int, _ height: Int) -> CGImage {
        let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: width / 2, y: 0, width: width / 2, height: height))
        return context.makeImage()!
    }

    private func pixel(_ image: CGImage, x: Int, y: Int) -> (red: CGFloat, green: CGFloat, blue: CGFloat) {
        let representation = NSBitmapImageRep(cgImage: image)
        let colour = representation.colorAt(x: x, y: image.height - 1 - y)!.usingColorSpace(.deviceRGB)!
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        colour.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return (red, green, blue)
    }

    /// A filled mark covering the middle of the page.
    private func addFilledRectangle(_ board: WhiteboardPages, ink: Ink) {
        var session = board.currentPage.session
        session.begin(at: CGPoint(x: 20, y: 20), tool: .rectangle, ink: ink, fill: true)
        session.extend(to: CGPoint(x: 180, y: 180))
        session.commit()
        board.adopt(session)
    }

    private func base(_ board: WhiteboardPages) -> CGImage {
        board.currentPage.background.captureBase(width: 200, height: 200, isDark: false)!
    }

    // MARK: S2 — the capture follows the page's order

    /// A capture the user brought above a mark is above it in the composed
    /// pixels too, and sending it back puts the mark on top again.
    func testACaptureBroughtToFrontComposesAboveTheMark() {
        let board = WhiteboardPages()
        let image = board.paste(solid(200, 200, 0.9, 0.1, 0.1), inView: visible)!.id
        addFilledRectangle(board, ink: .blue)

        let beneath = board.currentPage.composed(over: base(board), scale: 1)!
        let underMark = pixel(beneath, x: 100, y: 100)
        // The mark covers the image: the pixel is the mark's, not the capture's.
        XCTAssertGreaterThan(
            abs(underMark.red - 0.9) + abs(underMark.green - 0.1) + abs(underMark.blue - 0.1),
            0.2,
            "the mark was on top of the capture"
        )

        XCTAssertTrue(board.reorder(.image(image), .bringToFront))
        let above = board.currentPage.composed(over: base(board), scale: 1)!
        let overMark = pixel(above, x: 100, y: 100)
        // The raised capture dominates the pixel now, and it clearly wins over
        // the mark: the red of the capture, not the flat colour of the ink.
        XCTAssertGreaterThan(overMark.red, 0.8, "the raised capture is the pixel now")
        XCTAssertLessThan(overMark.green, 0.35, "the raised capture is above the mark")
        XCTAssertGreaterThan(overMark.red - underMark.red, 0.2, "the raise changed the pixel")
    }

    /// A page nobody reordered composes exactly what the old two-step path
    /// composed: images under every mark, marks in draw order.
    func testAPageNobodyReorderedComposesAsItAlwaysDid() {
        let board = WhiteboardPages()
        _ = board.paste(solid(120, 120, 0.2, 0.7, 0.3), inView: visible)
        addFilledRectangle(board, ink: .red)
        let page = board.currentPage
        let base = base(board)

        let throughTheOrder = page.composed(over: base, scale: 1)!
        let theOldWay = MarkCompositor.composite(
            marks: page.session.strokes,
            over: BoardImage.composited(
                page.images,
                over: base,
                transform: page.transform,
                scale: 1
            )!,
            scale: 1
        )!

        for point in [(10, 10), (100, 100), (190, 40), (40, 190)] {
            let a = pixel(throughTheOrder, x: point.0, y: point.1)
            let b = pixel(theOldWay, x: point.0, y: point.1)
            XCTAssertEqual(a.red, b.red, accuracy: 0.002, "red at \(point)")
            XCTAssertEqual(a.green, b.green, accuracy: 0.002, "green at \(point)")
            XCTAssertEqual(a.blue, b.blue, accuracy: 0.002, "blue at \(point)")
        }
    }

    /// A blur only ever diffuses what is beneath it: with the capture under the
    /// blur the hard edge is diffused, with the capture brought above it the
    /// edge stays hard.
    func testABlurDiffusesTheCaptureBeneathItAndNotTheOneAboveIt() {
        let board = WhiteboardPages()
        let image = board.paste(halfAndHalf(200, 200), inView: visible)!.id
        var session = board.currentPage.session
        session.begin(at: CGPoint(x: 20, y: 20), tool: .blur, ink: .black, redactionStyle: .blur)
        session.extend(to: CGPoint(x: 180, y: 180))
        session.commit()
        board.adopt(session)

        let diffused = board.currentPage.composed(over: base(board), scale: 1, diffusesContent: true)!
        let insideTheBlur = pixel(diffused, x: 100, y: 100)
        XCTAssertGreaterThan(insideTheBlur.red, 0.02, "the blur diffused the capture under it")
        XCTAssertLessThan(insideTheBlur.red, 0.98, "the blur diffused the capture under it")

        XCTAssertTrue(board.reorder(.image(image), .bringToFront))
        let crisp = board.currentPage.composed(over: base(board), scale: 1, diffusesContent: true)!
        let aboveTheBlur = pixel(crisp, x: 100, y: 100)
        XCTAssertGreaterThan(aboveTheBlur.blue, 0.5, "the raised capture is not diffused by the blur under it")
    }

    // MARK: S2 — what counts as "beneath"

    /// `layersBeneath` names exactly the layers under a layer, in order.
    func testLayersBeneathNamesOnlyWhatIsUnderTheLayer() {
        let board = WhiteboardPages()
        let image = board.paste(solid(40, 40, 0.1, 0.1, 0.9), inView: visible)!.id
        addFilledRectangle(board, ink: .red)
        let mark = board.currentPage.session.strokes.last!.id

        XCTAssertEqual(board.currentPage.layersBeneath(.mark(mark)), [.image(image)])
        XCTAssertEqual(board.currentPage.layersBeneath(.image(image)), [])

        XCTAssertTrue(board.reorder(.image(image), .bringToFront))
        XCTAssertEqual(board.currentPage.layersBeneath(.image(image)), [.mark(mark)])
        XCTAssertEqual(board.currentPage.layersBeneath(.mark(mark)), [])
    }
}
