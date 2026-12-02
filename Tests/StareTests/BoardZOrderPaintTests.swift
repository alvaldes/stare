import AppKit
import CoreGraphics
import XCTest

@testable import Stare
import StareCore

/// T2/S2–S3–S6: the BOARD VIEW paints and hit-tests in `board.zOrder` — the
/// one shared order of marks and image layers — instead of "images beneath
/// every mark". The overlay itself (`OverlayView.draw`) keeps its own
/// behaviour: its default `drawLayers` body is exactly today's mark paint,
/// so the transparent overlay, the pinned window and the capture card are
/// untouched. S6 untouched: ⌥-drag move, corner ⌥-drag resize, ⌫ delete,
/// Escape's clear, page changes, the capture path.
@MainActor
final class BoardZOrderPaintTests: XCTestCase {
    private let size = CGSize(width: 900, height: 600)

    // MARK: Helpers (the same fixture shape BoardImageLayerTests uses)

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

    private func buttonEvent(
        _ type: NSEvent.EventType, at point: CGPoint, window: NSWindow, option: Bool = false
    ) -> NSEvent? {
        NSEvent.mouseEvent(
            with: type,
            location: CGPoint(x: point.x, y: size.height - point.y),
            modifierFlags: option ? [.option] : [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 1,
            clickCount: 1, pressure: 1
        )
    }

    private func click(_ view: WhiteboardView, window: NSWindow, at point: CGPoint) {
        view.mouseDown(with: buttonEvent(.leftMouseDown, at: point, window: window)!)
        view.mouseUp(with: buttonEvent(.leftMouseUp, at: point, window: window)!)
    }

    private func drag(
        _ view: WhiteboardView, window: NSWindow, from start: CGPoint, to end: CGPoint
    ) {
        view.mouseDown(with: buttonEvent(.leftMouseDown, at: start, window: window)!)
        view.mouseDragged(with: buttonEvent(.leftMouseDragged, at: end, window: window)!)
        view.mouseUp(with: buttonEvent(.leftMouseUp, at: end, window: window)!)
    }

    /// A colour in VIEW space (top-left origin, the flipped view's own) read
    /// off a cached display, the way BoardImageLayerTests measures its paints.
    private func viewColour(
        _ rep: NSBitmapImageRep, view: NSView, at point: CGPoint
    ) -> (red: CGFloat, green: CGFloat, blue: CGFloat) {
        let scale = CGFloat(rep.pixelsWide) / view.bounds.width
        let x = min(max(Int(point.x * scale), 0), rep.pixelsWide - 1)
        let y = min(max(Int(point.y * scale), 0), rep.pixelsHigh - 1)
        let colour = rep.colorAt(x: x, y: y)!.usingColorSpace(.deviceRGB)!
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        colour.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return (red, green, blue)
    }

    private func cachedDisplay(_ view: WhiteboardView) -> NSBitmapImageRep {
        view.displayIfNeeded()
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 900, pixelsHigh: 600, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0)!
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep
    }

    /// The real view in a real window, so the gesture path runs whole. Window
    /// order is never asserted — only the model through the view.
    private func makeBoardView(tool: Tool) throws -> (view: WhiteboardView, board: WhiteboardPages, window: NSWindow) {
        try XCTSkipIf(NSScreen.main == nil, "no display: the window-backed gesture paths cannot run")
        let state = EditorState()
        state.tool = tool
        let board = WhiteboardPages()
        let view = WhiteboardView(
            frame: CGRect(origin: .zero, size: size), state: state, board: board, onEscape: {}
        )
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: size),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = view
        window.showForTest()
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        return (view, board, window)
    }

    /// A committed mark drawn straight over the pasted layer's middle.
    private func markOverTheLayer(_ view: WhiteboardView, board: WhiteboardPages, window: NSWindow) -> UUID {
        // The paste centres at (400, 260, 100, 80): the drag from its middle
        // is ink on the layer by construction.
        drag(view, window: window, from: CGPoint(x: 450, y: 300), to: CGPoint(x: 480, y: 330))
        return board.currentPage.session.strokes.first!.id
    }

    // MARK: Rule 1 — a mark above the layer wins the press (S2)

    /// A select press on a point where a MARK sits above the IMAGE takes the
    /// mark, not the image beneath it: grabBoardImage walks `zOrder`, so the
    /// topmost layer at the point decides, and a mark never grants the image.
    func testAPressWhereAMarkSitsAboveAnImageSelectsTheMarkNotTheImage() throws {
        let (view, board, window) = try makeBoardView(tool: .pen)
        defer { window.orderOut(nil) }

        view.pasteImage(solid(100, 80, 1, 0, 0))
        _ = try XCTUnwrap(board.currentPage.images.last)
        let mark = markOverTheLayer(view, board: board, window: window)
        XCTAssertEqual(board.currentPage.session.strokes.count, 1)
        // Paint order: the mark was drawn after the paste, so it is on top.
        XCTAssertEqual(board.zOrder.suffix(2), [.image(board.currentPage.images[0].id), .mark(mark)])

        view.state.tool = .select
        click(view, window: window, at: CGPoint(x: 450, y: 300))

        XCTAssertEqual(view.selectedMarkIDs, [mark], "the press selects the mark above the layer")
        XCTAssertFalse(view.isBoardImageSelected, "the layer beneath the mark never takes the press")
        XCTAssertNil(view.selectedImageIndex)
    }

    // MARK: Rule 2 — Bring to Front makes the raised layer the press (S2)

    /// With two overlapping layers, a press takes what the ORDER says is on
    /// top, not what the paste order says: `reorder(.image(x), .bringToFront)`
    /// then a press grabs `x` even though the other one was pasted later.
    func testBringToFrontMakesThePressGrabTheRaisedImage() throws {
        let (view, board, window) = try makeBoardView(tool: .select)
        defer { window.orderOut(nil) }

        view.pasteImage(solid(100, 80, 1, 0, 0))
        let raised = board.currentPage.images[0].id
        view.pasteImage(solid(60, 40, 0, 0, 1))
        let pastedLast = board.currentPage.images[1].id
        XCTAssertNotEqual(raised, pastedLast)

        XCTAssertTrue(board.reorder(.image(raised), .bringToFront))
        // Bottom first: raising the bottom layer puts it LAST, on top.
        XCTAssertEqual(board.zOrder, [.image(pastedLast), .image(raised)])

        // Both pastes centre: (450, 300) is covered by both, so the ORDER
        // decides which one the press takes.
        click(view, window: window, at: CGPoint(x: 450, y: 300))

        XCTAssertEqual(view.selectedImageIndex, 0, "the raised layer is the one the press grabs")
        XCTAssertTrue(view.isBoardImageSelected)

        // Selecting never reorders (S3): the order is exactly the user's.
        XCTAssertEqual(board.zOrder, [.image(pastedLast), .image(raised)])
    }

    // MARK: The paint follows the order (S2)

    /// The view paints image layers in `zOrder`: the paint at the overlapping
    /// middle is the later paste's colour until the earlier one is brought to
    /// front, then it is the raised one's colour — before anything presses.
    func testThePaintFollowsTheOrderWhenAnImageIsBroughtToFront() throws {
        let (view, board, window) = try makeBoardView(tool: .pen)
        defer { window.orderOut(nil) }

        view.pasteImage(solid(100, 80, 1, 0, 0))
        let raised = board.currentPage.images[0].id
        view.pasteImage(solid(60, 40, 0, 0, 1))
        let pastedLast = board.currentPage.images[1].id

        var rep = cachedDisplay(view)
        var middle = viewColour(rep, view: view, at: CGPoint(x: 450, y: 300))
        XCTAssertLessThan(middle.red, 0.2, "the later paste paints over the earlier one: \(middle)")
        XCTAssertEqual(middle.blue, 1, accuracy: 0.05, "the later paste's colour: \(middle)")

        XCTAssertTrue(board.reorder(.image(raised), .bringToFront))
        rep = cachedDisplay(view)
        middle = viewColour(rep, view: view, at: CGPoint(x: 450, y: 300))
        XCTAssertLessThan(middle.blue, 0.2, "after Bring to Front the raised layer paints on top: \(middle)")
        XCTAssertEqual(middle.red, 1, accuracy: 0.05, "the raised layer's colour: \(middle)")
        XCTAssertEqual(board.zOrder, [.image(pastedLast), .image(raised)])
    }

    // MARK: Rule 3 — what the press never takes (S6, preserved)

    /// A point outside every layer is refused: the selection (image chrome and
    /// marks) is given up and the tool's own behaviour runs on.
    func testAPressOutsideEveryLayerStillClearsTheSelection() throws {
        let (view, board, window) = try makeBoardView(tool: .pen)
        defer { window.orderOut(nil) }

        view.pasteImage(solid(100, 80, 1, 0, 0))
        let mark = markOverTheLayer(view, board: board, window: window)
        view.restoreSelection([mark])
        view.state.tool = .select

        click(view, window: window, at: CGPoint(x: 100, y: 100))

        XCTAssertFalse(view.isBoardImageSelected)
        XCTAssertNil(view.selectedImageIndex)
        XCTAssertTrue(view.selectedMarkIDs.isEmpty, "the empty-canvas press gives the selection up")
        XCTAssertEqual(board.currentPage.images.count, 1, "and nothing leaves the page behind it")
        XCTAssertEqual(board.zOrder, [.image(board.currentPage.images[0].id), .mark(mark)])
    }
}
