import AppKit
import XCTest

@testable import Stare
import StareCore

/// B3/T3: with a board open on one display, capturing something from another
/// window lands in the board — the board is not closed, not replaced, and its
/// page keeps what it had. Without a board open, nothing about a capture
/// changes.
///
/// The two halves are pinned separately: `activate()` must stop taking the
/// board down (the first test), and the delivery must put the capture on the
/// page the user is looking at (the second). The pure routing rule that decides
/// the second half lives in StareCore and is pinned there too.
@MainActor
final class BoardCaptureRoutingTests: XCTestCase {
    private func solid(_ width: Int, _ height: Int) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(srgbRed: 0.2, green: 0.4, blue: 0.8, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    /// A controller with a board genuinely open, or a skip on a machine with no
    /// display to open one on. The teardown takes both modes down whatever the
    /// test did, so a failing assertion cannot leave the process holding a
    /// screen.
    private func openBoard() throws -> (controller: OverlayController, view: WhiteboardView) {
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
        addTeardownBlock {
            if controller.isActive { controller.deactivate(restoringFocus: false) }
            if controller.isBoardActive { controller.toggleBoard() }
            // A capture leaves its corner card up for seconds; dismiss it so
            // it does not ride over the tests that follow.
            for card in controller.captureCardsForTesting.openCards {
                controller.captureCardsForTesting.dismiss(card)
            }
        }
        return (controller, view)
    }

    // MARK: - The board survives the capture (S1, S2)

    /// Entering the drawing mode to pick what to capture must not take the
    /// board down: the whole point of B3 is that the board is still there when
    /// the capture arrives.
    func testActivatingTheOverlayKeepsAnOpenBoardUp() throws {
        let (controller, view) = try openBoard()
        view.pasteImage(solid(40, 20))
        let pastedID = try XCTUnwrap(
            view.board.currentPage.images.last?.id,
            "the page starts with the content the user put there"
        )
        let pageIndex = view.board.currentIndex

        controller.activate()

        XCTAssertTrue(
            controller.isBoardActive,
            "a capture keeps the board it found open (S1/S2), on any display"
        )
        XCTAssertEqual(view.board.currentIndex, pageIndex, "still on the page the user was looking at")
        XCTAssertEqual(
            view.board.currentPage.images.last?.id, pastedID,
            "and that page still carries what it had"
        )
    }

    // MARK: - Why the end-to-end paste has no test of its own

    // A test that drove `capture(displayID:)` through the board's own
    // composition and asserted the page gained a layer was written and then
    // REMOVED: it flaked one run in five, and the flake was never in this
    // change — the board's composition (`captureBoardMarks`) sometimes returns
    // early on a host with no real display mode, long before `deliver` runs.
    // The two halves it tried to join are each pinned where they belong: the
    // routing rule below, and `pasteImage` through the board path in
    // `CaptureHistoryPanelTests.testAPickWhileTheBoardIsOpenPastesOntoThePage`.
    // The line that joins them is the one insertion in `deliver`, and it calls
    // that same method on that same view.

    // MARK: - Esc cancels the capture, it does not close the board (S1)

    /// THE DEFECT this unit exists for, measured where it can be measured.
    ///
    /// The first version of this test compared `NSApp.keyWindow` against the
    /// board's window and passed because BOTH were nil — a green that verified
    /// nothing. The key window is not observable in this harness (the test app
    /// never becomes the active app), so what is pinned here is the value the
    /// routing is built on — the capture owns the overlay while it runs — and
    /// the outcome the user sees: cancelling the capture, which is what Escape
    /// does once it reaches the capture, leaves the board exactly as it was.
    func testEscapeCancelsTheCaptureAndLeavesTheBoardOpen() throws {
        let (controller, view) = try openBoard()
        let pageIndex = view.board.currentIndex
        let strokesBefore = try drawOneMark(in: view)

        controller.activate()
        XCTAssertTrue(controller.isBoardActive, "the board is up while the capture runs")
        XCTAssertEqual(
            OverlayOwner.owner(isActive: controller.isActive, isBoardActive: controller.isBoardActive),
            .drawing,
            "Escape belongs to the capture while it runs, not to the board's own escape handler"
        )

        // Escape on the drawing canvas cancels the capture: the drawing mode
        // goes away and the board it found stays exactly where it was.
        controller.deactivate(restoringFocus: false)

        XCTAssertFalse(controller.isActive, "the capture is the mode that ended")
        XCTAssertTrue(controller.isBoardActive, "the board it found open is still open")
        XCTAssertEqual(view.board.currentIndex, pageIndex, "on the same page")
        XCTAssertEqual(
            view.session.strokes.count, strokesBefore,
            "with its marks: cancelling a capture is not clearing a board"
        )
    }

    // MARK: - The board keeps what it had (S2)

    /// A capture is an event in someone's work, not a reset of it: the marks
    /// already on the board's page are still there afterwards. The deactivation
    /// that ends every capture runs `clearAll`, and its board branch clears the
    /// page's own session — so this is the assertion that keeps the board's
    /// content out of that clear.
    func testACaptureLeavesTheBoardsMarksInPlace() throws {
        let (controller, view) = try openBoard()
        let pageIndex = view.board.currentIndex
        let strokesBefore = try drawOneMark(in: view)

        controller.activate()
        controller.capture(displayID: try XCTUnwrap(controller.firstCanvasDisplayID), area: nil)

        XCTAssertTrue(controller.isBoardActive, "the board is still the mode")
        XCTAssertEqual(
            view.session.strokes.count, strokesBefore,
            "the capture did not take the board's marks with it"
        )
        XCTAssertEqual(view.board.currentIndex, pageIndex, "and it is still the page the user was on")
    }

    // MARK: - The clear the flag skips is only the board's (S2, S3)

    /// The other direction of the same guard, and the reason it is a parameter:
    /// a hard clear the USER asked for — the toolbar's Clear, the menu item —
    /// still wipes the page it was pressed on.
    func testAHardClearTheUserAskedForStillWipesTheBoardPage() throws {
        let (controller, view) = try openBoard()
        _ = try drawOneMark(in: view)
        XCTAssertGreaterThan(view.session.strokes.count, 0)

        controller.clearAll()

        XCTAssertEqual(
            view.session.strokes.count, 0,
            "the board's own Clear still clears the board"
        )
    }

    /// F2: the previous version asked for `keepingBoard: true` with NO board
    /// open, where the condition is false either way — so it could not tell a
    /// working gate from a missing one. With a board open the gate is the only
    /// thing standing between the user's marks and the clear.
    func testKeepingBoardIsWhatKeepsTheBoardsMarksThroughAClear() throws {
        let (controller, view) = try openBoard()
        let strokesBefore = try drawOneMark(in: view)

        controller.clearAll(keepingBoard: true)

        XCTAssertEqual(
            view.session.strokes.count, strokesBefore,
            "the gate is what keeps them: with it the board branch never runs"
        )
        XCTAssertTrue(controller.isBoardActive, "and the board is still up")
    }

    /// The other side of the same gate, so the flag cannot be a no-op: the
    /// plain clear — the one the user asks for — still empties the page.
    func testAPlainClearStillEmptiesThePagesMarks() throws {
        let (controller, view) = try openBoard()
        _ = try drawOneMark(in: view)

        controller.clearAll()

        XCTAssertEqual(view.session.strokes.count, 0, "the board's own Clear still clears it")
    }

    // MARK: - F1: the palette belongs to the capture, not to the board (S1)

    /// The blocking defect: while the overlay captures with a board open, the
    /// palette on screen was the BOARD's, so its bin deleted the board's page
    /// (no undo) and its Done closed the board. The rule: the owner of the
    /// overlay is the capture while it runs.
    func testTheCaptureOwnsTheOverlayWhileABoardStandsOpen() {
        XCTAssertEqual(
            OverlayOwner.owner(isActive: true, isBoardActive: true), .drawing,
            "a running capture owns the overlay, whatever is open behind it"
        )
        XCTAssertEqual(
            OverlayOwner.owner(isActive: false, isBoardActive: true), .board,
            "with no capture running the board owns it"
        )
        XCTAssertEqual(OverlayOwner.owner(isActive: true, isBoardActive: false), .drawing)
        XCTAssertEqual(OverlayOwner.owner(isActive: false, isBoardActive: false), .none)

        // The two questions this value answers are asked by different methods —
        // the palette by `showToolbar`, the keyboard by `assertActivation` — so
        // each one is pinned from the value, not by re-deriving the condition at
        // the call site. A capture running over a board owns BOTH.
        for (isActive, isBoardActive) in [(true, true), (false, true), (true, false), (false, false)] {
            let owner = OverlayOwner.owner(isActive: isActive, isBoardActive: isBoardActive)
            XCTAssertEqual(
                owner.showsBoardPalette, owner == .board,
                "the board's palette is the board's: \(owner)"
            )
            XCTAssertEqual(
                owner.keyGoesToBoard, owner == .board,
                "and the board's keyboard is the board's: \(owner)"
            )
        }
    }

    /// And the palette the controller builds really follows that rule: with a
    /// board open and the capture running, the toolbar is the drawing bar — the
    /// one whose Clear clears the capture, whose Done ends the capture, and
    /// which has no bin to delete a page with.
    func testThePaletteIsTheDrawingBarWhileACaptureRunsOverABoard() throws {
        let (controller, _) = try openBoard()
        XCTAssertEqual(controller.toolbarMode, "board", "the board's palette while the board is the mode")

        controller.activate()

        XCTAssertEqual(
            controller.toolbarMode, "draw",
            "the capture's palette: the board's bin and its Done never reach the user mid-capture"
        )

        // And when the capture ends, the board that survived gets its own
        // palette back — it is still the mode, and its controls are its own.
        controller.deactivate(restoringFocus: false)
        XCTAssertTrue(controller.isBoardActive, "the board survived the capture")
        XCTAssertEqual(
            controller.toolbarMode, "board",
            "and it has its palette again, instead of standing there with no controls"
        )
    }

    // MARK: - Nothing changes without a board (S2, S3)    // MARK: - Nothing changes without a board (S2, S3)

    /// The routing rule the delivery consults: with no board open the capture
    /// takes exactly the path it always took, and the board only takes it when
    /// it is open AND has a view to paste into — the same guard the history
    /// pick has kept since T2b.
    func testTheBoardTakesACaptureOnlyWhileItIsOpenWithAView() {
        XCTAssertEqual(
            CaptureBoardRoute.route(isBoardActive: false, hasBoardView: true), .preferenceOnly,
            "scenario one — no board open: today's delivery, untouched"
        )
        XCTAssertEqual(
            CaptureBoardRoute.route(isBoardActive: true, hasBoardView: false), .preferenceOnly,
            "a board still being rebuilt has nothing to paste into"
        )
        XCTAssertEqual(
            CaptureBoardRoute.route(isBoardActive: true, hasBoardView: true), .boardPage,
            "scenario two — one open board takes the capture, alongside today's delivery"
        )
        // Scenario three, several boards: the capture goes to the canvas the
        // pointer is on. That choice is `boardCanvasUnderPointer`'s, not this
        // rule's — this rule only answers whether a board takes the picture at
        // all, and it answers the same for one board or five. A history pick is
        // the fourth route and keeps its own rule, which must agree with this
        // one state by state.
        for isBoardActive in [true, false] {
            for hasBoardView in [true, false] {
                let capture = CaptureBoardRoute.route(
                    isBoardActive: isBoardActive, hasBoardView: hasBoardView
                )
                let pick = HistoryPickDestination.destination(
                    isBoardActive: isBoardActive, hasBoardView: hasBoardView
                )
                XCTAssertEqual(
                    capture == .boardPage, pick == .whiteboardPage,
                    "a capture and a history pick must agree about when a board takes the picture"
                )
            }
        }
    }

    // MARK: - Event plumbing for the mark the board has to keep

    private func escapeEvent(window: NSWindow) -> NSEvent? {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil,
            characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
            isARepeat: false, keyCode: 53
        )
    }

    private func buttonEvent(
        _ type: NSEvent.EventType, at point: CGPoint, window: NSWindow
    ) -> NSEvent? {
        NSEvent.mouseEvent(
            with: type,
            location: CGPoint(x: point.x, y: window.frame.height - point.y),
            modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 1,
            clickCount: 1, pressure: 1
        )
    }

    /// One short pen drag, so the page really holds a mark instead of a fake
    /// one — the same events a person's hand makes — and the stroke count it
    /// left. A synthetic drag on a host that will not register it is a skip,
    /// not a failure: what the test is about is the capture, not the pointer.
    @discardableResult
    private func drawOneMark(in view: WhiteboardView) throws -> Int {
        view.state.tool = .pen
        drawMark(in: view, window: try XCTUnwrap(view.window))
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        let count = view.session.strokes.count
        guard count > 0 else {
            throw XCTSkip("the synthetic pen drag did not register a mark on this host")
        }
        return count
    }

    /// One short pen drag, so the page really holds a mark instead of a fake
    /// one: the same events a person's hand makes.
    private func drawMark(in view: OverlayView, window: NSWindow) {
        let start = CGPoint(x: 120, y: 120)
        let end = CGPoint(x: 220, y: 180)
        guard let down = buttonEvent(.leftMouseDown, at: start, window: window),
            let dragged = buttonEvent(.leftMouseDragged, at: end, window: window),
            let up = buttonEvent(.leftMouseUp, at: end, window: window)
        else { return }
        view.mouseDown(with: down)
        view.mouseDragged(with: dragged)
        view.mouseUp(with: up)
    }

    // S1/S2: the owner's request, end to end, from the display that does NOT hold the board.
    func testP1ACaptureFromAnotherDisplayLandsOnTheOpenBoardPage() throws {
        try XCTSkipIf(NSScreen.screens.count < 2, "one display: the cross-display route cannot be exercised")
        _ = NSApplication.shared
        let controller = OverlayController(captureService: CaptureService())
        controller.state.boardScope = "active"   // one board canvas: the other display is board-free
        controller.toggleBoard()
        let view = try XCTUnwrap(controller.selfTestViews.compactMap { $0 as? WhiteboardView }.first)
        addTeardownBlock {
            if controller.isActive { controller.deactivate(restoringFocus: false) }
            if controller.isBoardActive { controller.toggleBoard() }
            for card in controller.captureCardsForTesting.openCards {
                controller.captureCardsForTesting.dismiss(card)
            }
        }
        let boardID = try XCTUnwrap(DisplayCanvas.displayID(of: try XCTUnwrap(view.window?.screen)))
        let otherID = try XCTUnwrap(NSScreen.screens.compactMap { screen in
            DisplayCanvas.displayID(of: screen).flatMap { $0 == boardID ? nil : $0 }
        }.first)
        let page = view.board.currentIndex, pages = view.board.count
        XCTAssertTrue(view.board.currentPage.images.isEmpty)
        controller.activate()
        XCTAssertTrue(controller.isBoardActive, "S1: entering the capture must not close the board")
        controller.capture(displayID: otherID, area: nil)
        let deadline = Date().addingTimeInterval(10)
        while Date() < deadline, view.board.currentPage.images.isEmpty {
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        XCTAssertFalse(view.board.currentPage.images.isEmpty, "S1: the capture is on the page, as insertable content")
        XCTAssertEqual(view.board.currentIndex, page, "S2: still the page the user was looking at")
        XCTAssertEqual(view.board.count, pages, "S2: the board was not replaced")
        XCTAssertTrue(controller.isBoardActive, "S1: the board is still open after the capture")
    }

    // S1: the palette the capture mode shows while a board is open must be the DRAWING palette.
    func testP2ThePaletteShownWhileCapturingWithABoardOpenIsTheDrawings() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "no screens")
        _ = NSApplication.shared
        let controller = OverlayController(captureService: CaptureService())
        controller.toggleBoard()
        _ = try XCTUnwrap(controller.selfTestViews.compactMap { $0 as? WhiteboardView }.first)
        addTeardownBlock {
            if controller.isActive { controller.deactivate(restoringFocus: false) }
            if controller.isBoardActive { controller.toggleBoard() }
        }
        controller.activate()
        XCTAssertTrue(controller.isToolbarShowing, "the capture palette is on screen")
        XCTAssertNil(controller.state.whiteboardPage, "the capture palette must not be the board's")
    }
}
