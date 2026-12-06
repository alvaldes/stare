import AppKit
import CoreGraphics
import XCTest

@testable import Stare
import StareCore

/// The owner on build 37: the editor shows what the PNG leaves transparent
/// as the usual checkerboard instead of white, so a shadow cast into a None
/// background's transparent padding is visible while it is edited.
@MainActor
final class EditorTransparencyCheckerboardTests: XCTestCase {

    func testATransparentPictureShowsTheCheckerboard() throws {
        let clear = try XCTUnwrap(Self.clearImage(width: 240, height: 160))
        let canvas = CaptureEditorCanvas(image: clear)
        canvas.state = EditorState()
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 300, height: 200),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.confineToPrimaryScreen()
        window.contentView = canvas
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }

        let rep = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 300, pixelsHigh: 200,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        canvas.cacheDisplay(in: canvas.bounds, to: rep)
        func grey(_ x: Int, _ y: Int) throws -> CGFloat {
            try XCTUnwrap(rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB)).redComponent
        }
        let size = Int(CaptureEditorCanvas.checkerboardSquare)
        let a = try grey(150, 100)
        let b = try grey(150 + size, 100)
        XCTAssertNotEqual(a, b, accuracy: 0.03, "neighbouring squares alternate")
        XCTAssertGreaterThan(min(a, b), 0.7, "both squares are light")
        XCTAssertEqual(try grey(150 + 2 * size, 100), a, accuracy: 0.01, "and the pattern repeats")
    }

    static func clearImage(width: Int, height: Int) -> CGImage? {
        CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage()
    }
}
