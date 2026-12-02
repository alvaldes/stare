import AppKit
import XCTest

@testable import Stare
import StareCore

/// E11/S5: the editor window has a real minimum size, read from the bar's
/// own fitting size: the bar's width, and the bar's height plus 200 pt of
/// canvas. The window can never get narrower than the bar it draws, nor
/// hold a canvas shorter than the 200 pt S5 names.
@MainActor
final class EditorWindowFloorTests: XCTestCase {

    private static func solidImage(width: Int, height: Int) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    /// A real editor window on screen, the route the app takes — the same
    /// fixture shape the Reduce Motion tests present a real popover from.
    private func liveEditor() throws -> (CaptureEditorWindow, CaptureEditorContent) {
        let window = CaptureEditorWindow(
            image: Self.solidImage(width: 200, height: 140)!,
            capture: .standard,
            redactionStyle: .blur,
            onDeliver: nil) { _ in }
        window.confineToPrimaryScreen()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        let content = try XCTUnwrap(
            window.contentView as? CaptureEditorContent,
            "the editor window hosts the content")
        return (window, content)
    }

    /// S5: the ONE floor the window carries is the bar's own fitting size —
    /// width the bar's width, height the bar's height plus 200 pt of canvas.
    func testTheWindowFloorIsTheBarsWidthAndTheBarsHeightPlus200OfCanvas() throws {
        let (window, content) = try liveEditor()
        defer { window.orderOut(nil) }
        let bar = content.chrome.fittingSize
        XCTAssertGreaterThan(bar.width, 0, "the bar measures a real width")
        XCTAssertGreaterThan(bar.height, 0, "the bar measures a real height")
        XCTAssertEqual(
            window.contentMinSize,
            CGSize(width: bar.width, height: bar.height + 200),
            "the floor is the bar's width x (the bar's height + 200 pt of canvas)")
        // The window reads the ONE answer the content derives from the bar,
        // so a second floor can never drift from the first.
        XCTAssertEqual(window.contentMinSize, content.minimumContentSize)
    }
}
