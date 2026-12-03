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

    // MARK: Dragging a selection of captures

    /// A drag on ONE of several selected captures moves every one of them, and
    /// the selection survives the drag: the gesture is on the selection, the
    /// way a drag on a selected mark already moves the whole group.
    func testDraggingOneOfSeveralSelectedCapturesMovesThemAll() throws {
        let (view, board, window) = try makeBoardView()
        defer { window.orderOut(nil) }
        twoLayers(view, board)
        sweep(view, window: window, from: CGPoint(x: 30, y: 30), to: CGPoint(x: 620, y: 520))
        XCTAssertEqual(view.selectedImageIndices.count, 2, "both captures are selected")

        let primary = try XCTUnwrap(view.selectedImageIndex)
        let before = board.currentPage.images.map(\.rect)
        let grab = CGPoint(x: before[primary].midX, y: before[primary].midY)
        let other = before.indices.first { $0 != primary }!

        // The drag runs on the primary's interior, 40 pt right and 25 pt down.
        sweep(view, window: window, from: grab, to: CGPoint(x: grab.x + 40, y: grab.y + 25))

        let after = board.currentPage.images.map(\.rect)
        XCTAssertEqual(after[primary].minX, before[primary].minX + 40, accuracy: 0.01, "the grabbed capture moved")
        XCTAssertEqual(after[primary].minY, before[primary].minY + 25, accuracy: 0.01)
        XCTAssertEqual(after[other].minX, before[other].minX + 40, accuracy: 0.01, "the other selected capture moved too")
        XCTAssertEqual(after[other].minY, before[other].minY + 25, accuracy: 0.01)
        XCTAssertEqual(view.selectedImageIndices.count, 2, "the selection survives the drag")
        XCTAssertTrue(view.isBoardImageSelected)
    }

    /// Mixed selection (S3): a sweep that takes a pen mark AND two captures,
    /// then a drag on one capture's interior moves the mark too and every
    /// capture, in one gesture, with the whole selection intact. Travel is
    /// reported once through `onBoardMixedMove` (never the image-only lane).
    func testDraggingACaptureInAMixedSelectionMovesTheMarkAndAllCapturesTogether() throws {
        let (view, board, window) = try makeBoardView()
        defer { window.orderOut(nil) }

        // A pen mark whose position is known: drawn through the real path.
        view.state.tool = .pen
        sweep(view, window: window, from: CGPoint(x: 200, y: 480), to: CGPoint(x: 260, y: 500))
        view.state.tool = .select
        let markBefore = try XCTUnwrap(view.session.strokes.first)

        // Two captures at known places.
        view.pasteImage(solid(100, 80, 1, 0, 0))
        view.pasteImage(solid(100, 80, 0, 0, 1))
        _ = board.placePageImage(
            onLayer: 0, at: CGRect(x: 60, y: 60, width: 100, height: 80),
            clampedTo: CGRect(origin: .zero, size: size)
        )
        let imagesBefore = board.currentPage.images.map(\.rect)

        // The sweep takes the mark and both captures at once: a mixed selection.
        sweep(view, window: window, from: CGPoint(x: 30, y: 30), to: CGPoint(x: 620, y: 520))
        XCTAssertEqual(view.selectedMarkIDs, [markBefore.id], "the sweep took the mark")
        XCTAssertEqual(view.selectedImageIndices.count, 2, "and both captures")

        var mixedMoves: [(before: [BoardImage], after: [BoardImage], page: Int)] = []
        view.onBoardMixedMove = { before, after, page in mixedMoves.append((before, after, page)) }

        // One gesture on one capture's interior travels the whole selection.
        let primary = try XCTUnwrap(view.selectedImageIndex)
        let grab = CGPoint(x: imagesBefore[primary].midX, y: imagesBefore[primary].midY)
        sweep(view, window: window, from: grab, to: CGPoint(x: grab.x + 40, y: grab.y + 25))

        let imagesAfter = board.currentPage.images.map(\.rect)
        for index in imagesBefore.indices {
            XCTAssertEqual(
                imagesAfter[index].minX, imagesBefore[index].minX + 40, accuracy: 0.01,
                "capture \(index) moved with the drag")
            XCTAssertEqual(imagesAfter[index].minY, imagesBefore[index].minY + 25, accuracy: 0.01)
        }
        let markAfter = try XCTUnwrap(view.session.strokes.first { $0.id == markBefore.id })
        let beforePoint = try XCTUnwrap(markBefore.points.first)
        let afterPoint = try XCTUnwrap(markAfter.points.first)
        XCTAssertEqual(
            afterPoint.x, beforePoint.x + 40, accuracy: 0.01,
            "the pen line moved together with the captures")
        XCTAssertEqual(afterPoint.y, beforePoint.y + 25, accuracy: 0.01)

        // The whole selection survived the drag untouched (S3).
        XCTAssertEqual(view.selectedMarkIDs, [markBefore.id])
        XCTAssertEqual(view.selectedImageIndices.count, 2)
        XCTAssertTrue(view.isBoardImageSelected)

        // ONE report for the whole gesture, through the mixed lane only.
        XCTAssertEqual(mixedMoves.count, 1, "one travel report for the gesture")
        XCTAssertEqual(mixedMoves.first?.page, board.currentIndex)
        XCTAssertNotEqual(mixedMoves.first?.after, mixedMoves.first?.before)
    }

    /// A drag on a capture OUTSIDE the selection collapses the selection to it
    /// and moves it alone — the group rule never swallows a press meant for
    /// another layer.
    func testDraggingAnUnselectedCaptureCollapsesTheSelectionToIt() throws {
        let (view, board, window) = try makeBoardView()
        defer { window.orderOut(nil) }
        twoLayers(view, board)
        // A third capture parked outside the sweep's rectangle.
        view.pasteImage(solid(100, 80, 0, 1, 0))
        _ = board.placePageImage(
            onLayer: 2, at: CGRect(x: 700, y: 20, width: 100, height: 80),
            clampedTo: CGRect(origin: .zero, size: size)
        )
        sweep(view, window: window, from: CGPoint(x: 30, y: 30), to: CGPoint(x: 620, y: 520))
        XCTAssertEqual(view.selectedImageIndices, [0, 1], "the parked capture stayed out of the sweep")

        let before = board.currentPage.images.map(\.rect)
        let grab = CGPoint(x: before[2].midX, y: before[2].midY)
        sweep(view, window: window, from: grab, to: CGPoint(x: grab.x + 40, y: grab.y + 25))

        let after = board.currentPage.images.map(\.rect)
        XCTAssertEqual(view.selectedImageIndices, [2], "the press collapsed the selection to the layer it grabbed")
        XCTAssertEqual(after[2].minX, before[2].minX + 40, accuracy: 0.01)
        XCTAssertEqual(after[0], before[0], "a capture that was no longer selected did not move")
        XCTAssertEqual(after[1], before[1])
    }
}
