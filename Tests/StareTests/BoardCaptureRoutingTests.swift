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
            view.board.currentPage.image?.id,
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
            view.board.currentPage.image?.id, pastedID,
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

    /// THE DEFECT this unit exists for. With the board up and the drawing mode
    /// active, the board's own panel must not hold the key: its Escape handler
    /// is `closeBoard`, so a key the user presses to CANCEL a capture would
    /// take the board down instead. What the person expects — and what S1 asks
    /// for — is that Escape cancels the capture and the board stays exactly
    /// where it was.
    func testEscapeWhileCapturingCancelsTheCaptureAndLeavesTheBoardOpen() throws {
        let (controller, boardView) = try openBoard()
        controller.activate()
        XCTAssertTrue(controller.isBoardActive, "the board is up while the capture runs")

        let key = NSApp.keyWindow
        XCTAssertFalse(
            key === boardView.window,
            "the board's panel took the key: Escape would close the board instead of cancelling the capture"
        )

        // Send it where a keystroke would go, and the board must survive. A
        // headless window may not dispatch the key at all, which is why the
        // assertion is about the board, not about the capture: the failure this
        // names is the board disappearing.
        if let key, let event = escapeEvent(window: key) {
            key.sendEvent(event)
        }
        XCTAssertTrue(
            controller.isBoardActive,
            "Escape cancels the capture; the board it found open is still open"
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

    /// The regression the flag could cause in the other direction: skipping the
    /// BOARD branch must not skip the drawing clear that lives below it. With no
    /// board up, the flag changes nothing, and the drawing canvases are cleared
    /// as every deactivation has always cleared them.
    func testTheFlagOnlyGatesTheBoardBranchSoTheDrawingClearStillRuns() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "no screens: the drawing canvases need one")
        _ = NSApplication.shared
        let controller = OverlayController(captureService: CaptureService())
        addTeardownBlock {
            if controller.isActive { controller.deactivate(restoringFocus: false) }
            if controller.isBoardActive { controller.toggleBoard() }
        }
        controller.activate()
        let drawingView = try XCTUnwrap(
            controller.selfTestViews.first,
            "the drawing mode built its canvases"
        )
        drawingView.state.tool = .pen
        drawMark(in: drawingView, window: try XCTUnwrap(drawingView.window))
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        guard drawingView.session.strokes.count > 0 else {
            throw XCTSkip("the synthetic pen drag did not register a mark on this host")
        }

        controller.clearAll(keepingBoard: true)

        XCTAssertEqual(
            drawingView.session.strokes.count, 0,
            "the flag skips the board's branch, never the drawing mode's own clear"
        )
    }

    // MARK: - Nothing changes without a board (S2, S3)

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
}
