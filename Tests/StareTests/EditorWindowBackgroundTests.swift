import AppKit
import XCTest
@testable import Stare
import StareCore

/// R5: the editor has ONE background. The owner photographed a white strip under
/// the chrome against the grey around the image; the canvas paints
/// `underPageBackgroundColor` and the strip had nothing under it at all.
///
/// Measured, not deduced — the first attempt at this defect painted the wrong
/// surface white and the panel's own colours were never the subject.
@MainActor
final class EditorWindowBackgroundTests: XCTestCase {
    func testTheStripUnderTheChromePaintsTheSameGreyTheCanvasDoes() throws {
        var closed = false
        let window = CaptureEditorWindow(
            image: Self.solid(), capture: CapturePreference(destination: .clipboard),
            onClose: { _ in closed = true })
        window.orderFrontRegardless()
        defer {
            window.orderOut(nil)
            XCTAssertFalse(closed, "opening and closing for a colour adds no close")
        }
        let content = try XCTUnwrap(window.contentView)
        content.layoutSubtreeIfNeeded()
        let rep = try XCTUnwrap(content.bitmapImageRepForCachingDisplay(in: content.bounds))
        content.cacheDisplay(in: content.bounds, to: rep)

        func tone(_ x: Int, _ y: Int) throws -> NSColor {
            try XCTUnwrap(rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), "no pixel at \(x),\(y)")
        }
        // The strip the chrome sits on, and the canvas beside the image — both
        // are "background", so both must be the same colour.
        let strip = try tone(4, 20)
        let side = try tone(4, rep.pixelsHigh - 40)
        let otherSide = try tone(rep.pixelsWide - 4, rep.pixelsHigh - 40)
        for (name, sample) in [("side", side), ("other side", otherSide)] {
            XCTAssertEqual(
                strip.redComponent, sample.redComponent, accuracy: 0.002,
                "R5: the strip under the chrome must be the canvas's own grey, not a second tone "
                    + "(strip \(strip.redComponent) against \(name) \(sample.redComponent))")
            XCTAssertEqual(strip.greenComponent, sample.greenComponent, accuracy: 0.002)
            XCTAssertEqual(strip.blueComponent, sample.blueComponent, accuracy: 0.002)
        }
    }

    private static func solid() -> CGImage {
        let context = CGContext(
            data: nil, width: 200, height: 120, bitsPerComponent: 8, bytesPerRow: 800,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(gray: 0.2, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 200, height: 120))
        return context.makeImage()!
    }
}
