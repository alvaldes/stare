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

    // MARK: A mixed selection moves as ONE drag, ONE undo step (T5)

    /// A mouse event at a CONTENT point (top-left origin) inside `view`'s
    /// window; content point semantics are the same helpers the view-level
    /// tests use, sized to the view's real bounds.
    private func mouseEvent(
        _ type: NSEvent.EventType, at point: CGPoint, in view: NSView
    ) -> NSEvent? {
        guard let window = view.window else { return nil }
        return NSEvent.mouseEvent(
            with: type,
            location: CGPoint(x: point.x, y: view.bounds.height - point.y),
            modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 1,
            clickCount: 1, pressure: 1
        )
    }

    private func gesture(
        _ view: WhiteboardView, from start: CGPoint, to end: CGPoint
    ) {
        view.mouseDown(with: mouseEvent(.leftMouseDown, at: start, in: view)!)
        view.mouseDragged(with: mouseEvent(.leftMouseDragged, at: end, in: view)!)
        view.mouseUp(with: mouseEvent(.leftMouseUp, at: end, in: view)!)
    }

    /// The controller-path setup for a mixed drag: a real board canvas with a
    /// committed pen mark and `captures` pasted captures set beside one
    /// another, all taken by one sweep, all positions frozen BEFORE the drag.
    private func mixedSelection(
        _ controller: OverlayController, captures: Int = 2, sweep: Bool = true
    ) throws -> (view: WhiteboardView, markBefore: Stroke, imagesBefore: [CGRect]) {
        try XCTSkipIf(NSScreen.screens.isEmpty, "no screens: the board canvases need one")
        _ = NSApplication.shared
        controller.toggleBoard()
        guard controller.isBoardActive,
            let view = controller.selfTestViews.compactMap({ $0 as? WhiteboardView }).first
        else {
            controller.toggleBoard()
            throw XCTSkip("board canvas could not be created")
        }
        let bounds = view.bounds
        // A pen mark inside the sweep's rectangle, away from the captures.
        view.state.tool = .pen
        gesture(
            view,
            from: CGPoint(x: bounds.minX + 20, y: bounds.maxY - 20),
            to: CGPoint(x: bounds.minX + 80, y: bounds.maxY - 40)
        )
        view.state.tool = .select
        XCTAssertEqual(view.session.strokes.count, 1, "the mark committed")
        // Captures: pasted, then parked at separate known places.
        for _ in 0..<captures where !view.pasteImage(solid(60, 40)) { }
        XCTAssertEqual(view.board.currentPage.images.count, captures)
        let visible = CGRect(origin: .zero, size: bounds.size)
        XCTAssertTrue(view.board.placePageImage(
            onLayer: 0, at: CGRect(x: 10, y: 40, width: 60, height: 40), clampedTo: visible)
        )
        if captures > 1 {
            XCTAssertTrue(view.board.placePageImage(
                onLayer: 1, at: CGRect(x: bounds.maxX - 80, y: view.board.currentPage.images[0].rect.maxY + 20, width: 60, height: 40), clampedTo: visible)
            )
        }
        // One sweep over the display takes the mark and both captures.
        if sweep {
            gesture(
                view,
                from: CGPoint(x: bounds.minX + 2, y: bounds.minY + 2),
                to: CGPoint(x: bounds.maxX - 2, y: bounds.maxY - 2)
            )
            XCTAssertEqual(view.selectedMarkIDs.count, 1, "the sweep took the mark")
            XCTAssertEqual(view.selectedImageIndices.count, captures, "and the captures")
        }
        let markBefore = try XCTUnwrap(view.session.strokes.first)
        return (view, markBefore, view.board.currentPage.images.map(\.rect))
    }

    /// S3 + S4: one mixed drag is ONE step on the global history — one ⌘Z
    /// restores the marks' positions AND the captures' placements, and one
    /// ⇧⌘Z moves both again.
    func testOneMixedDragIsOneUndoStepRestoringBothKinds() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "no screens: the board canvases need one")
        _ = NSApplication.shared
        let controller = OverlayController(captureService: CaptureService())
        defer { if controller.isBoardActive { controller.toggleBoard() } }
        let (view, markBefore, imagesBefore) = try mixedSelection(controller)
        let entriesBeforeDrag = controller.historyEntryCount

        // The drag: one capture's interior, 40 pt right and 25 pt down.
        let primary = try XCTUnwrap(view.selectedImageIndex)
        let grab = CGPoint(x: imagesBefore[primary].midX, y: imagesBefore[primary].midY)
        gesture(view, from: grab, to: CGPoint(x: grab.x + 40, y: grab.y + 25))

        let markAfter = try XCTUnwrap(view.session.strokes.first { $0.id == markBefore.id })
        XCTAssertNotEqual(markAfter.points, markBefore.points, "the drag moved the marks' half too")
        XCTAssertEqual(controller.historyEntryCount, entriesBeforeDrag + 1, "ONE entry for the whole drag")
        XCTAssertEqual(controller.historyNamedPages.last, view.board.currentIndex)

        // One ⌘Z restores both halves.
        controller.undo()
        let markUndone = try XCTUnwrap(view.session.strokes.first { $0.id == markBefore.id })
        XCTAssertEqual(markUndone.points, markBefore.points, "the marks went back to where they started")
        XCTAssertEqual(
            view.board.currentPage.images.map(\.rect), imagesBefore,
            "and the captures' placements went back with them")

        // One ⇧⌘Z moves both again.
        controller.redo()
        let markRedone = try XCTUnwrap(view.session.strokes.first { $0.id == markBefore.id })
        XCTAssertEqual(markRedone.points, markAfter.points, "the marks moved again")
        XCTAssertEqual(
            view.board.currentPage.images[primary].rect.minX, imagesBefore[primary].minX + 40, accuracy: 0.01,
            "the dragged capture landed at the drag's travel")
    }

    /// S7: a drag on an UNSELECTED capture still collapses the mixed selection
    /// to it — the mark selection drops — and it moves alone, ONE board-image
    /// entry of its own kind, no mixed entry.
    func testDragOnUnselectedCaptureCollapsesAndStaysOneBoardImageEntry() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "no screens: the board canvases need one")
        _ = NSApplication.shared
        let controller = OverlayController(captureService: CaptureService())
        defer { if controller.isBoardActive { controller.toggleBoard() } }
        let (view, markBefore, imagesBefore) = try mixedSelection(controller, captures: 2, sweep: false)
        _ = imagesBefore
        // The sweep below covers the mark and both captures, so the second
        // capture moves into its reach; the drag's target is parked RIGHT of
        // the sweep afterwards, so the press is the only thing that names it.
        XCTAssertTrue(view.board.placePageImage(
            onLayer: 1,
            at: CGRect(x: view.bounds.midX, y: 180, width: 60, height: 40),
            clampedTo: CGRect(origin: .zero, size: view.bounds.size)
        ))
        XCTAssertTrue(view.pasteImage(solid(60, 40)))
        XCTAssertTrue(view.board.placePageImage(
            onLayer: 2,
            at: CGRect(x: view.bounds.maxX - 80, y: 260, width: 60, height: 40),
            clampedTo: CGRect(origin: .zero, size: view.bounds.size)
        ))
        let sweepEndX = view.bounds.midX + 70
        XCTAssertLessThan(sweepEndX, view.bounds.maxX - 90, "the parked capture is outside the sweep")
        gesture(
            view,
            from: CGPoint(x: view.bounds.minX + 2, y: view.bounds.minY + 2),
            to: CGPoint(x: sweepEndX, y: view.bounds.maxY - 2)
        )
        XCTAssertTrue(view.selectedImageIndices == Set([0, 1]), "the parked capture stayed out")
        XCTAssertTrue(view.selectedMarkIDs.count == 1, "and the mark")
        let markSnapshot = try XCTUnwrap(view.session.strokes.first)
        let firstTwoBefore = Array(view.board.currentPage.images.map(\.rect).prefix(2))
        let parkedBefore = view.board.currentPage.images[2].rect
        let entriesBeforeDrag = controller.historyEntryCount

        let grab = CGPoint(x: parkedBefore.midX, y: parkedBefore.midY)
        gesture(view, from: grab, to: CGPoint(x: grab.x - 40, y: grab.y + 25))

        XCTAssertEqual(view.selectedImageIndices, Set([2]), "the press collapsed the selection to the layer it grabbed")
        XCTAssertEqual(
            view.board.currentPage.images[2].rect.minX, parkedBefore.minX - 40, accuracy: 0.01,
            "it moved alone")
        XCTAssertEqual(
            Array(view.board.currentPage.images.map(\.rect).prefix(2)), firstTwoBefore,
            "the others stayed put")
        XCTAssertEqual(
            try XCTUnwrap(view.session.strokes.first { $0.id == markSnapshot.id }).points,
            markSnapshot.points, "the mark never moved with a collapse press")
        XCTAssertEqual(controller.historyEntryCount, entriesBeforeDrag + 1, "one entry of its own kind")
    }

    /// S7: a single-kind drag still emits exactly one entry of its own kind —
    /// a drag on a selected mark with no captures on the page is ONE batch
    /// entry that adjusts the marks alone, never an image or mixed entry.
    func testSingleKindMarkDragStaysOneBatchEntry() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "no screens: the board canvases need one")
        _ = NSApplication.shared
        let controller = OverlayController(captureService: CaptureService())
        defer { if controller.isBoardActive { controller.toggleBoard() } }
        controller.toggleBoard()
        guard let view = controller.selfTestViews.compactMap({ $0 as? WhiteboardView }).first else {
            controller.toggleBoard()
            throw XCTSkip("board canvas could not be created")
        }
        view.state.tool = .pen
        gesture(view, from: CGPoint(x: 30, y: 30), to: CGPoint(x: 90, y: 50))
        view.state.tool = .select
        XCTAssertEqual(view.session.strokes.count, 1)
        XCTAssertTrue(view.board.currentPage.images.isEmpty, "a marks-only page")
        let entriesAfterDraw = controller.historyEntryCount
        // A marks-only sweep makes a marks-only selection.
        gesture(view, from: CGPoint(x: 20, y: 20), to: CGPoint(x: 110, y: 70))
        XCTAssertEqual(view.selectedMarkIDs.count, 1)
        XCTAssertFalse(view.isBoardImageSelected)
        let markBefore = try XCTUnwrap(view.session.strokes.first)

        // The mark's MIDDLE is its body: its corners are its own grips (S5).
        let markPointsBefore = markBefore.points
        let first = try XCTUnwrap(markPointsBefore.first), last = try XCTUnwrap(markPointsBefore.last)
        let grab = CGPoint(x: (first.x + last.x) / 2, y: (first.y + last.y) / 2)
        gesture(view, from: grab, to: CGPoint(x: grab.x + 40, y: grab.y + 25))

        XCTAssertEqual(controller.historyEntryCount, entriesAfterDraw + 1, "one entry for the drag")
        let markAfter = try XCTUnwrap(view.session.strokes.first { $0.id == markBefore.id })
        XCTAssertEqual(markAfter.points.count, markPointsBefore.count)
        for (before, after) in zip(markPointsBefore, markAfter.points) {
            XCTAssertEqual(after.x, before.x + 40, accuracy: 0.01)
            XCTAssertEqual(after.y, before.y + 25, accuracy: 0.01)
        }
        XCTAssertTrue(view.board.currentPage.images.isEmpty)

        // One ⌘Z restores the mark — the batch side alone; the page's
        // (empty) image stack is untouched.
        controller.undo()
        XCTAssertEqual(
            try XCTUnwrap(view.session.strokes.first { $0.id == markBefore.id }).points,
            markBefore.points)
        XCTAssertTrue(view.board.currentPage.images.isEmpty)
        controller.redo()
        XCTAssertEqual(
            try XCTUnwrap(view.session.strokes.first { $0.id == markBefore.id })
                .points.first?.x, markAfter.points.first?.x)
    }

    /// S5: a press on a SELECTED capture's corner grip edits that capture
    /// only — never the group travel (the mixed movement does not swallow
    /// grips), and the marks never move with a grip.
    func testGripPressOnSelectedCaptureEditsThatCaptureOnly() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "no screens: the board canvases need one")
        _ = NSApplication.shared
        let controller = OverlayController(captureService: CaptureService())
        defer { if controller.isBoardActive { controller.toggleBoard() } }
        let (view, markBefore, imagesBefore) = try mixedSelection(controller, captures: 1)
        XCTAssertTrue(view.isBoardImageSelected, "the capture stays selected")
        let entriesBeforeDrag = controller.historyEntryCount

        // The top-left corner IS the grip: a corner press resizes that
        // capture instead of travelling the group.
        let rect = imagesBefore[0]
        let corner = CGPoint(x: rect.minX, y: rect.minY)
        gesture(view, from: corner, to: CGPoint(x: corner.x + 30, y: corner.y + 20))

        XCTAssertEqual(
            view.board.currentPage.images[0].rect.minX, rect.minX + 30,
            accuracy: 0.01, "the grip resized the capture alone")
        XCTAssertEqual(
            view.board.currentPage.images[0].rect.minY, rect.minY + 20,
            accuracy: 0.01)
        XCTAssertEqual(
            view.board.currentPage.images[0].rect.width, rect.width - 30, accuracy: 0.01)
        // The mark stayed exactly where it was (grips are not group travel).
        XCTAssertEqual(
            try XCTUnwrap(view.session.strokes.first).points, markBefore.points,
            "the mark never moved with the grip")
        XCTAssertEqual(controller.historyEntryCount, entriesBeforeDrag + 1, "the single-capture edit is its own step")
    }
}
