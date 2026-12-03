import AppKit
import CoreGraphics
import XCTest

@testable import Stare
import StareCore

/// T7 (S2, S4): the board's selection is ONE kind of thing at a time. The
/// three defects the owner saw on the built app — a press claiming the image
/// over a mark selection kept both, a selected mark's frame lost its presses
/// to the image it draws over, and those presses are the Chrome's, resolved
/// by the overlay's own geometry, never a second one.
@MainActor
final class BoardZOrderSelectionTests: XCTestCase {
    private let size = CGSize(width: 900, height: 600)

    // MARK: Helpers (the same fixture shape BoardZOrderPaintTests uses)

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
        _ type: NSEvent.EventType, at point: CGPoint, window: NSWindow
    ) -> NSEvent? {
        NSEvent.mouseEvent(
            with: type,
            location: CGPoint(x: point.x, y: size.height - point.y),
            modifierFlags: [],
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

    /// A pen stroke drawn through the view, returned by id. The tool is
    /// switched only for the drag, so the caller's tool survives.
    private func strokeReal(
        _ view: WhiteboardView, window: NSWindow, from: CGPoint, to: CGPoint
    ) -> UUID {
        let previousTool = view.state.tool
        view.state.tool = .pen
        drag(view, window: window, from: from, to: to)
        view.state.tool = previousTool
        return view.session.strokes.last!.id
    }

    private func makeBoardView(tool: Tool = .select) throws
        -> (view: WhiteboardView, board: WhiteboardPages, window: NSWindow) {
        try XCTSkipIf(NSScreen.main == nil, "no display: the window-backed gesture paths cannot run")
        let state = EditorState()
        state.tool = tool
        let board = WhiteboardPages()
        let view = WhiteboardView(
            frame: CGRect(origin: .zero, size: size), state: state, board: board, onEscape: {}
        )
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: size),
            styleMask: [.borderless], backing: .buffered, defer: false
        )
        window.contentView = view
        window.showForTest()
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        return (view, board, window)
    }

    // MARK: One kind of selection at a time (T7 defect 1)

    /// A press that claims the image drops the mark selection with it: the
    /// image is the selection alone, the mark is deselected — the owner's
    /// report ("selecciono una marca y despues hago click en una imagen y se
    /// quedan marcados los 2") is gone.
    func testAPressOnAnImageDropsTheMarkSelection() throws {
        let (view, board, window) = try makeBoardView(tool: .select)
        defer { window.orderOut(nil) }

        view.pasteImage(solid(100, 80, 1, 0, 0))
        let layerBefore = board.currentPage.images[0].rect
        let mark = strokeReal(
            view, window: window, from: CGPoint(x: 150, y: 150), to: CGPoint(x: 180, y: 180)
        )
        XCTAssertEqual(board.zOrder.last, .mark(mark), "the mark was drawn after the paste")
        XCTAssertFalse(view.isBoardImageSelected, "the mark's draw consumed the image selection")

        click(view, window: window, at: CGPoint(x: 165, y: 165))
        XCTAssertEqual(view.selectedMarkIDs, [mark], "the mark is selected first")
        XCTAssertFalse(view.isBoardImageSelected)

        // The press lands on the image body, 200+ points from the mark's ink.
        click(view, window: window, at: CGPoint(x: 480, y: 320))

        XCTAssertTrue(view.isBoardImageSelected, "the press takes the image")
        XCTAssertEqual(view.selectedImageIndex, 0)
        XCTAssertTrue(view.selectedMarkIDs.isEmpty, "the mark selection is gone: one kind at a time")
        XCTAssertEqual(
            board.currentPage.images[0].rect, layerBefore,
            "a plain click selects the layer, it never moves it"
        )
        XCTAssertEqual(board.zOrder.count, 2, "and nothing left the page behind the press")
    }

    /// The other direction holds as always: a press that selects a mark
    /// drops the image selection with it.
    func testAPressOnAMarkAfterAnImageSelectionTakesTheMarkAlone() throws {
        let (view, board, window) = try makeBoardView(tool: .select)
        defer { window.orderOut(nil) }

        view.pasteImage(solid(100, 80, 1, 0, 0))
        XCTAssertTrue(view.isBoardImageSelected, "the paste took the selection")
        let layerBefore = board.currentPage.images[0].rect
        _ = strokeReal(
            view, window: window, from: CGPoint(x: 150, y: 150), to: CGPoint(x: 180, y: 180)
        )

        click(view, window: window, at: CGPoint(x: 165, y: 165))

        XCTAssertEqual(view.selectedMarkIDs.count, 1, "the press takes the mark")
        XCTAssertFalse(view.isBoardImageSelected, "the image selection is gone: one kind at a time")
        XCTAssertNil(view.selectedImageIndex)
        XCTAssertEqual(board.currentPage.images[0].rect, layerBefore)
    }

    // MARK: The selected mark's chrome wins over an image beneath (T7 defect 2)

    /// A mark above the image, selected: its rotation knob — part of the
    /// chrome that draws OVER the image, 20 points above the frame and far
    /// outside the ink's cursor reach — is a press on the MARK, never on the
    /// image beneath. The drag the press starts rotates the mark; the image
    /// stays exactly where it was.
    func testTheSelectedMarksRotationKnobAboveAnImageGrabsTheMarkNotTheImage() throws {
        let (view, board, window) = try makeBoardView(tool: .pen)
        defer { window.orderOut(nil) }

        view.pasteImage(solid(100, 80, 1, 0, 0))
        let layerBefore = board.currentPage.images[0].rect
        let mark = strokeReal(
            view, window: window, from: CGPoint(x: 450, y: 300), to: CGPoint(x: 480, y: 330)
        )
        XCTAssertEqual(board.zOrder.suffix(2), [.image(board.currentPage.images[0].id), .mark(mark)])

        view.state.tool = .select
        click(view, window: window, at: CGPoint(x: 462, y: 312))
        XCTAssertEqual(view.selectedMarkIDs, [mark], "the mark is selected")
        XCTAssertFalse(view.isBoardImageSelected)

        // The knob sits 20 view points above the top frame edge — outside the
        // ink's cursor reach, so only the chrome owns that press.
        view.mouseDown(with: buttonEvent(.leftMouseDown, at: CGPoint(x: 465, y: 277), window: window)!)
        view.mouseDragged(with: buttonEvent(.leftMouseDragged, at: CGPoint(x: 485, y: 240), window: window)!)
        view.mouseUp(with: buttonEvent(.leftMouseUp, at: CGPoint(x: 485, y: 240), window: window)!)

        XCTAssertEqual(view.selectedMarkIDs, [mark], "the drag edited the selected mark")
        XCTAssertFalse(view.isBoardImageSelected, "the image beneath never takes the press")
        XCTAssertEqual(
            board.currentPage.images[0].rect, layerBefore,
            "the image did not move: the frame grabbed the mark"
        )
        let edited = try XCTUnwrap(view.session.strokes.first(where: { $0.id == mark }))
        XCTAssertGreaterThan(abs(edited.rotation), 0.05, "the knob drag rotated the mark")
    }
}
