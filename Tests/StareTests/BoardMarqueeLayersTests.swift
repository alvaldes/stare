import AppKit
import CoreGraphics
import XCTest

@testable import Stare
import StareCore

/// The owner's close-out report: "el selector que al seleccionar un area se
/// seleccionan todas las marcas que toca no selecciona las imagenes". A marquee
/// sweeps the board and takes the captures it covers, exactly as it already took
/// the marks — and ⌫ then removes every layer it took, as one step.
@MainActor
final class BoardMarqueeLayersTests: XCTestCase {
    private let size = CGSize(width: 900, height: 600)

    private func solid(_ width: Int, _ height: Int, _ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(srgbRed: red, green: green, blue: blue, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    private func event(_ type: NSEvent.EventType, at point: CGPoint, window: NSWindow) -> NSEvent {
        NSEvent.mouseEvent(
            with: type,
            location: CGPoint(x: point.x, y: size.height - point.y),
            modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 1,
            clickCount: 1, pressure: 1
        )!
    }

    private func makeBoardView() throws -> (view: WhiteboardView, board: WhiteboardPages, window: NSWindow) {
        try XCTSkipIf(NSScreen.main == nil, "no display: the window-backed gesture paths cannot run")
        let state = EditorState()
        state.tool = .select
        let board = WhiteboardPages()
        let view = WhiteboardView(
            frame: CGRect(origin: .zero, size: size), state: state, board: board, onEscape: {}
        )
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: size),
            styleMask: [.borderless], backing: .buffered, defer: false
        )
        window.contentView = view
        window.makeKeyAndOrderFront(nil)
        NSScreen.main?.backingScaleFactor
        return (view, board, window)
    }

    private func sweep(_ view: WhiteboardView, window: NSWindow, from start: CGPoint, to end: CGPoint) {
        view.mouseDown(with: event(.leftMouseDown, at: start, window: window))
        view.mouseDragged(with: event(.leftMouseDragged, at: end, window: window))
        view.mouseUp(with: event(.leftMouseUp, at: end, window: window))
    }

    /// Two captures at known places: the first pasted at the centre, the second
    /// moved well away from it.
    private func twoLayers(_ view: WhiteboardView, _ board: WhiteboardPages) {
        view.pasteImage(solid(100, 80, 1, 0, 0))
        view.pasteImage(solid(100, 80, 0, 0, 1))
        _ = board.placePageImage(
            onLayer: 0, at: CGRect(x: 60, y: 60, width: 100, height: 80),
            clampedTo: CGRect(x: 0, y: 0, width: size.width, height: size.height)
        )
    }

    /// A sweep over both captures takes both, with the topmost as the primary.
    func testTheMarqueeSelectsEveryCaptureItTouches() throws {
        let (view, board, window) = try makeBoardView()
        defer { window.orderOut(nil) }
        twoLayers(view, board)
        XCTAssertEqual(board.currentPage.images.count, 2)

        sweep(view, window: window, from: CGPoint(x: 30, y: 30), to: CGPoint(x: 620, y: 520))

        XCTAssertTrue(view.isBoardImageSelected, "the sweep selected the captures")
        XCTAssertEqual(view.selectedImageIndices.count, 2, "both were inside the sweep")
        XCTAssertNotNil(view.selectedImageIndex, "one of them is the primary")
        XCTAssertEqual(
            view.selectedImageIndex, view.selectedImageIndices.max(),
            "the primary is the topmost of what the sweep took"
        )
    }

    /// A sweep over nothing clears the layer selection, the way it already
    /// cleared the marks.
    func testTheMarqueeOverNothingClearsTheLayerSelection() throws {
        let (view, board, window) = try makeBoardView()
        defer { window.orderOut(nil) }
        twoLayers(view, board)
        sweep(view, window: window, from: CGPoint(x: 30, y: 30), to: CGPoint(x: 620, y: 520))
        XCTAssertEqual(view.selectedImageIndices.count, 2)

        sweep(view, window: window, from: CGPoint(x: 700, y: 30), to: CGPoint(x: 880, y: 90))

        XCTAssertFalse(view.isBoardImageSelected, "nothing under the sweep: no layer selection")
        XCTAssertTrue(view.selectedImageIndices.isEmpty)
    }

    /// ⌫ removes every layer the sweep took, in one go.
    func testBackspaceDeletesEverySelectedLayer() throws {
        let (view, board, window) = try makeBoardView()
        defer { window.orderOut(nil) }
        twoLayers(view, board)
        sweep(view, window: window, from: CGPoint(x: 30, y: 30), to: CGPoint(x: 620, y: 520))
        XCTAssertEqual(view.selectedImageIndices.count, 2)

        view.keyDown(with: NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, characters: "\u{7f}", charactersIgnoringModifiers: "\u{7f}",
            isARepeat: false, keyCode: 51
        )!)

        XCTAssertTrue(board.currentPage.images.isEmpty, "both selected layers left together")
        XCTAssertFalse(view.isBoardImageSelected)
    }
}
