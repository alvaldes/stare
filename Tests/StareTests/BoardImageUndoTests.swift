import AppKit
import XCTest

@testable import Stare
import StareCore

/// L8: the board's image stack is on the SAME undo stream as the marks. Each
/// edit reports itself once with the page's whole stack before and after, and
/// the model restores either side, which is what makes undo and redo work.
@MainActor
final class BoardImageUndoTests: XCTestCase {
    private let size = CGSize(width: 900, height: 600)

    private func solid(_ width: Int, _ height: Int) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    private func buttonEvent(
        _ type: NSEvent.EventType, at point: CGPoint, window: NSWindow
    ) -> NSEvent? {
        NSEvent.mouseEvent(
            with: type,
            location: CGPoint(x: point.x, y: size.height - point.y),
            modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 1,
            clickCount: 1, pressure: 1
        )
    }

    private func drag(_ view: WhiteboardView, window: NSWindow, from start: CGPoint, to end: CGPoint) {
        view.mouseDown(with: buttonEvent(.leftMouseDown, at: start, window: window)!)
        view.mouseDragged(with: buttonEvent(.leftMouseDragged, at: end, window: window)!)
        view.mouseUp(with: buttonEvent(.leftMouseUp, at: end, window: window)!)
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
        // The one entry point (test hygiene, S1): parks the window on the
        // primary screen — a global-origin frame lands on whichever display
        // owns the origin — and registers it in the after-test sweep.
        window.showForTest()
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        return (view, board, window)
    }

    func testAPasteReportsTheEmptyPageItReplaced() throws {
        let (view, _, window) = try makeBoardView()
        defer { window.orderOut(nil) }
        var edits: [([BoardImage], [BoardImage])] = []
        view.onBoardImageEdited = { before, after, _ in edits.append((before, after)) }

        view.pasteImage(solid(100, 80))

        XCTAssertEqual(edits.count, 1, "one paste, one step")
        XCTAssertNil(edits.first?.0.last, "the page carried nothing before it")
        XCTAssertNotNil(edits.first?.1.last)
    }

    func testADragReportsOneEditFromWhereTheLayerStarted() throws {
        let (view, board, window) = try makeBoardView()
        defer { window.orderOut(nil) }
        view.pasteImage(solid(100, 80))
        let pasted = try XCTUnwrap(board.currentPage.images.last)
        var edits: [([BoardImage], [BoardImage])] = []
        view.onBoardImageEdited = { before, after, _ in edits.append((before, after)) }

        // Several dragged events, one gesture: the stream gets one step.
        view.mouseDown(with: buttonEvent(.leftMouseDown, at: CGPoint(x: 450, y: 300), window: window)!)
        for dx in [10.0, 20.0, 30.0] {
            view.mouseDragged(with: buttonEvent(.leftMouseDragged, at: CGPoint(x: 450 + dx, y: 300), window: window)!)
        }
        view.mouseUp(with: buttonEvent(.leftMouseUp, at: CGPoint(x: 480, y: 300), window: window)!)

        XCTAssertEqual(edits.count, 1, "a drag is one step, not one per event")
        XCTAssertEqual(edits.first?.0.last?.rect, pasted.rect, "it starts from where the layer was")
        let moved = try XCTUnwrap(edits.first?.1.last?.rect.origin.x)
        XCTAssertEqual(moved, pasted.rect.origin.x + 30, accuracy: 0.5)
    }

    func testDeletingTheLayerReportsItAndTheModelPutsItBack() throws {
        let (view, board, window) = try makeBoardView()
        defer { window.orderOut(nil) }
        view.pasteImage(solid(100, 80))
        let pasted = try XCTUnwrap(board.currentPage.images.last)
        var edits: [([BoardImage], [BoardImage])] = []
        view.onBoardImageEdited = { before, after, page in edits.append((before, after)) }

        let escape = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0,
            context: nil, characters: "\u{1B}", charactersIgnoringModifiers: "\u{1B}",
            isARepeat: false, keyCode: 53
        )!
        view.keyDown(with: escape)

        XCTAssertTrue(board.currentPage.images.isEmpty, "esc removed the layer")
        XCTAssertEqual(edits.count, 1, "and reported the removal")
        XCTAssertEqual(edits.first?.0.last?.id, pasted.id, "with the exact stack it took away")

        // Undo: the model puts that exact stack back, and the board can show it.
        XCTAssertTrue(view.restorePageImages(edits[0].0, onPage: 0))
        XCTAssertEqual(board.currentPage.images, [pasted])
    }

    /// The whole path: the controller's own undo and redo, which is what ⌘Z and
    /// ⇧⌘Z reach, on a real board.
    func testUndoAndRedoOnTheControllerTakeTheLayerOffAndPutItBack() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "no screens: the board canvases need one")
        _ = NSApplication.shared
        let controller = OverlayController(captureService: CaptureService())
        controller.toggleBoard()
        guard controller.isBoardActive,
            let view = controller.selfTestViews.compactMap({ $0 as? WhiteboardView }).first
        else {
            controller.toggleBoard()
            throw XCTSkip("board canvas could not be created")
        }
        defer { controller.toggleBoard() }

        view.pasteImage(solid(40, 20))
        let pasted = try XCTUnwrap(view.board.currentPage.images.last)
        XCTAssertEqual(controller.historyEntryCount, 1, "the paste is one step on the stream")

        controller.undo()
        XCTAssertTrue(view.board.currentPage.images.isEmpty, "⌘Z takes the paste back off the page")

        controller.redo()
        XCTAssertEqual(view.board.currentPage.images.last?.id, pasted.id, "⇧⌘Z puts that same layer back")
        XCTAssertEqual(view.board.currentPage.images.last?.rect, pasted.rect)
    }

    /// The owner's report: after closing and reopening the board, ⌘Z and ⇧⌘Z
    /// stop working — in board mode and in drawing mode alike. Two things have to
    /// hold, and both were missing: the history has to SURVIVE the cycle (the
    /// pages and marks do, with their ids, so their steps still apply — the log
    /// showed `entries=0` right after returning), and a canvas built by the
    /// second `openBoard` has to report its image edits too.
    func testUndoStillWorksAfterTheBoardIsClosedAndReopened() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "no screens: the board canvases need one")
        _ = NSApplication.shared
        let controller = OverlayController(captureService: CaptureService())
        controller.toggleBoard()
        guard let firstView = controller.selfTestViews.compactMap({ $0 as? WhiteboardView }).first else {
            controller.toggleBoard()
            throw XCTSkip("board canvas could not be created")
        }
        firstView.pasteImage(solid(40, 20))
        XCTAssertEqual(controller.historyEntryCount, 1)

        // Close and reopen — the owner's sequence.
        controller.toggleBoard()
        controller.toggleBoard()
        defer { controller.toggleBoard() }
        guard let secondView = controller.selfTestViews.compactMap({ $0 as? WhiteboardView }).first else {
            throw XCTSkip("board canvas could not be created after reopening")
        }
        secondView.pasteImage(solid(40, 20))
        XCTAssertEqual(
            controller.historyEntryCount, 2,
            "the first paste's step survived the cycle, and the second paste is a step of its own"
        )

        // The entry routes to the display the paste happened on, and a machine
        // with more than one screen has a canvas per display — and the board
        // KEEPS its pages across a close, so the first paste is still there.
        // The question is only about the layer this paste created.
        let pastedID = try XCTUnwrap(secondView.board.currentPage.images.last?.id)
        func carries(_ id: UUID) -> Bool {
            controller.selfTestViews
                .compactMap { $0 as? WhiteboardView }
                .contains { $0.board.currentPage.images.contains { $0.id == id } }
        }
        XCTAssertTrue(carries(pastedID))
        controller.undo()
        XCTAssertFalse(carries(pastedID), "⌘Z still takes it off after the reopen")
        controller.redo()
        XCTAssertTrue(carries(pastedID), "and ⇧⌘Z still puts it back")
    }

    /// The key path itself: ⌘Z delivered to the board's view, after a
    /// close/reopen cycle. This separates "the handler is wrong" from "the event
    /// never arrives", which headless cannot decide the other way round.
    func testCommandZReachesTheBoardAfterAReopen() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "no screens: the board canvases need one")
        _ = NSApplication.shared
        let controller = OverlayController(captureService: CaptureService())
        controller.toggleBoard()
        guard let view = controller.selfTestViews.compactMap({ $0 as? WhiteboardView }).first else {
            controller.toggleBoard()
            throw XCTSkip("board canvas could not be created")
        }
        controller.toggleBoard()
        controller.toggleBoard()
        defer { controller.toggleBoard() }
        guard let reopened = controller.selfTestViews.compactMap({ $0 as? WhiteboardView }).first else {
            throw XCTSkip("board canvas could not be created after reopening")
        }
        _ = view

        reopened.pasteImage(solid(40, 20))
        XCTAssertFalse(reopened.board.currentPage.images.isEmpty)

        func commandZ(shift: Bool) -> NSEvent {
            NSEvent.keyEvent(
                with: .keyDown, location: .zero,
                modifierFlags: shift ? [.command, .shift] : [.command],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0,
                context: nil, characters: "z", charactersIgnoringModifiers: "z",
                isARepeat: false, keyCode: 6
            )!
        }
        reopened.keyDown(with: commandZ(shift: false))
        XCTAssertTrue(reopened.board.currentPage.images.isEmpty, "⌘Z on the view takes the paste off")
        reopened.keyDown(with: commandZ(shift: true))
        XCTAssertFalse(reopened.board.currentPage.images.isEmpty, "⇧⌘Z puts it back")
    }

    func testRestoringAPageThatNoLongerExistsReportsNothing() throws {
        let (view, _, window) = try makeBoardView()
        defer { window.orderOut(nil) }
        XCTAssertFalse(view.restorePageImages([], onPage: 7), "no such page, nothing to restore")
    }
}
