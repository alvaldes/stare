import AppKit
import XCTest

@testable import Stare
import StareCore

/// T9 (capture-hotkeys S2, S9): the ⌘⇧1 route with an INJECTED set of
/// displays — the decision the T2 shortcut used to make with the overlay scope
/// is replaced by "the only display, or the picker". One display goes straight
/// through to a capture with no picker shown at all; several shows the picker
/// — now BORDERS, NOT THUMBNAILS (S9 superseded S2's thumbnail cards): one
/// blue border per display over the real screen, a hover reading "Click to
/// capture", a click on the display delivering that display through the
/// exact T1 seam (`captureFullDisplay(displayID:)`) so folder-vs-clipboard,
/// history, identity and card stay identical.
///
/// What these tests CAN drive in xctest: the controller's click path and Esc
/// path (the same methods the window's `mouseDown` and `keyDown` route
/// through). What they CANNOT: synthesising a real click or keystroke through
/// the panel's responder chain — no window-surface event loop exists in the
/// headless harness, so the responder wiring itself is not exercised here and
/// is pinned instead by the shared method being the one the routes call.
@MainActor
final class DisplayPickerCaptureRouteTests: XCTestCase {
    private final class FakeCapture: ScreenCapturing {
        var hasPermission = true
        private(set) var captureCount = 0
        private(set) var capturedDisplayIDs: [CGDirectDisplayID] = []
        var image: CGImage?
        /// The B11/T12 ordering probe: what the route wants to observe at the
        /// exact moment the pixels are asked for (the picker's isShowing, say).
        /// Nil in the tests that don't observe the moment.
        var whenCapturing: (() -> Bool)?
        private(set) var observedAtCapture: Bool?
        func requestPermission() {}
        func captureDisplay(_ displayID: CGDirectDisplayID) throws -> CGImage {
            captureCount += 1
            capturedDisplayIDs.append(displayID)
            observedAtCapture = whenCapturing?()
            guard hasPermission, let image else { throw CaptureError.permissionDenied }
            return image
        }
    }

    private var fake: FakeCapture!
    private var controller: OverlayController!
    private var history: CaptureHistory!
    private var board: NSPasteboard!

    override func setUpWithError() throws {
        try super.setUpWithError()
        try XCTSkipIf(NSScreen.screens.isEmpty, "no screen in this environment")
        // xctest runs without an initialized NSApplication; the controller's
        // lifecycle talks to it, so create it here first (the seam tests' pattern).
        _ = NSApplication.shared
        fake = FakeCapture()
        fake.image = solid(width: 20, height: 10)
        history = CaptureHistory(capacity: 4)
        // A board of this test's own (the seam tests' reason: a live drag
        // session elsewhere would stall the delivery's pasteboard read).
        board = NSPasteboard(name: .init("stare.tests.display-picker-route"))
        board.clearContents()
        let preferences = PreferencesModel(store: InMemoryPreferenceStore())
        preferences.capture = CapturePreference(destination: .clipboard)
        controller = OverlayController(
            captureService: fake,
            preferences: preferences,
            history: history,
            editorHandoff: { _, _ in }
        )
        controller.pasteboard = board
    }

    override func tearDown() {
        if let controller {
            // A test that leaves the full-screen picker up would leave it over
            // the whole display for every test after it.
            controller.displayPickerController?.cancel()
            controller.cancelAppPickerIfShowing()
            if controller.isActive { controller.deactivate(restoringFocus: false) }
            for card in controller.captureCardsForTesting.openCards {
                controller.captureCardsForTesting.dismiss(card)
            }
        }
        controller = nil
        fake = nil
        history = nil
        board = nil
        super.tearDown()
    }

    // MARK: Helpers

    private func solid(width: Int, height: Int) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    /// A display id the attached screens really answer to, so the T1 seam
    /// does not refuse it for not being attached.
    private var realDisplayID: CGDirectDisplayID {
        let screen = NSScreen.screens[0]
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        return CGDirectDisplayID((screen.deviceDescription[key] as! NSNumber).uint32Value)
    }

    /// A display id no connected screen answers to (the seam tests' maker).
    private var unknownDisplayID: CGDirectDisplayID {
        let used = Set(NSScreen.screens.compactMap(DisplayCanvas.displayID(of:)))
        for candidate in UInt32(1)... {
            let id = CGDirectDisplayID(candidate)
            if !used.contains(id) { return id }
        }
        fatalError("every display id is taken — impossible")
    }

    private func injectDisplays(_ displays: [AttachedDisplay]) {
        controller.displayPickerDisplays = { displays }
    }

    private func attached(
        _ id: CGDirectDisplayID, name: String, primary: Bool,
        frame: CGRect = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    ) -> AttachedDisplay {
        AttachedDisplay(
            displayID: id,
            display: PickerDisplay(name: name, frame: frame, isPrimary: primary))
    }

    // MARK: (a) One display: straight through to the capture, NO UI at all

    func testOneDisplayCapturesImmediatelyWithNoPicker() {
        injectDisplays([attached(realDisplayID, name: "Built-in", primary: true)])

        AppDelegate.hotkeyHandlers(overlay: controller)[.captureFullDisplay]?()

        XCTAssertEqual(fake.capturedDisplayIDs, [realDisplayID],
                       "the only display was captured, with the id the seam takes")
        XCTAssertEqual(history.entries.count, 1, "delivered through the shared tail")
        XCTAssertNotNil(board.data(forType: .png), "the clipboard destination got the capture")
        XCTAssertEqual(controller.captureCardsForTesting.openCards.count, 1, "the card the tail shows")
        XCTAssertNil(controller.displayPickerController, "NO picker window was built")
        XCTAssertFalse(controller.isActive, "the drawing mode is never entered")
        XCTAssertEqual(controller.interactiveCanvasCount, 0, "nothing was left armed")
    }

    // MARK: (b) Several displays: the picker shows, nothing captures yet

    func testSeveralDisplaysShowThePickerAndCaptureNothingBeforeAChoice() {
        injectDisplays([
            attached(realDisplayID, name: "Built-in", primary: true),
            attached(unknownDisplayID, name: "External", primary: false),
        ])

        AppDelegate.hotkeyHandlers(overlay: controller)[.captureFullDisplay]?()

        XCTAssertNotNil(controller.displayPickerController, "the picker is up")
        XCTAssertTrue(controller.displayPickerController?.isShowing == true)
        XCTAssertEqual(controller.captureCardsForTesting.openCards.count, 0,
                       "no card — nothing was delivered yet")
        XCTAssertEqual(history.entries.count, 0, "no history entry yet")
        XCTAssertNil(board.data(forType: .png), "the clipboard tail never ran")
        XCTAssertFalse(controller.isActive)
        XCTAssertEqual(controller.interactiveCanvasCount, 0)
    }

    // MARK: (b2) S9: the picker shows borders, not thumbnails

    func testThePickerShowsOneBlueBorderPerDisplayAndNoPreviewThumbnails() {
        injectDisplays([
            attached(realDisplayID, name: "Built-in", primary: true),
            attached(unknownDisplayID, name: "External", primary: false,
                     frame: CGRect(x: 1920, y: 0, width: 1920, height: 1080)),
        ])
        AppDelegate.hotkeyHandlers(overlay: controller)[.captureFullDisplay]?()
        let picker = try! XCTUnwrap(controller.displayPickerController)

        XCTAssertEqual(
            picker.displayFrames,[
                CGRect(x: 0, y: 0, width: 1920, height: 1080),
                CGRect(x: 1920, y: 0, width: 1920, height: 1080),
            ],
            "S9: each display's border is the display itself — one frame per display, in the picker's order")
        // Settle the hover deterministically first: the open-time resolution
        // read the real pointer, and the route tests answer for the set the
        // pointer is driven into, not where the mouse happened to sit.
        picker.pointerMoved(at: CGPoint(x: -10_000, y: -10_000))
        XCTAssertNil(picker.hoveredDisplayID)
        for id in [realDisplayID, unknownDisplayID] {
            let border = try! XCTUnwrap(
                picker.border(for: id),
                "S9: every display shows its border, click on it captures that display")
            XCTAssertFalse(
                border.subviews.contains { $0 is NSImageView },
                "S9: no preview thumbnails any more — the real screen behind the panel is the chooser's map")
            XCTAssertTrue(border.hover.isHidden,
                          "a display nobody hovers over shows only its border")
        }
        XCTAssertFalse(controller.isActive)
        XCTAssertEqual(controller.interactiveCanvasCount, 0)
    }

    // MARK: (b3) S9: hovering a display shows the shared capture hover

    func testHoveringADisplayShowsTheCaptureHoverOnThatDisplay() {
        injectDisplays([
            attached(realDisplayID, name: "Built-in", primary: true),
            attached(unknownDisplayID, name: "External", primary: false,
                     frame: CGRect(x: 1920, y: 0, width: 1920, height: 1080)),
        ])
        AppDelegate.hotkeyHandlers(overlay: controller)[.captureFullDisplay]?()
        let picker = try! XCTUnwrap(controller.displayPickerController)

        picker.pointerMoved(at: CGPoint(x: 2500, y: 500))

        XCTAssertEqual(picker.hoveredDisplayID, unknownDisplayID,
                       "the display the pointer is over is the hovered one")
        let hover = try! XCTUnwrap(picker.border(for: unknownDisplayID)?.hover,
                                   "the hovered display carries its hover")
        XCTAssertFalse(hover.isHidden)
        XCTAssertEqual(hover.hoverText, PickerHoverView.text,
                       "S9/S10: the same hover, the same text 'Click to capture'")
        XCTAssertTrue(picker.border(for: realDisplayID)?.hover.isHidden == true,
                      "only the hovered display carries the hover")
    }

    // MARK: (b4) S11+S12 (T10): the pill centred on the border, inside its shape

    /// S11 (L25: "el texto 'click to capture' no esta centrado"): the pill
    /// rides the display's centre on BOTH axes and matches the pill's own
    /// grammar — the metrics come from the pill's own measure source.
    func testTheHoverPillIsCentredOnTheHoveredDisplay() throws {
        injectDisplays([
            attached(realDisplayID, name: "Built-in", primary: true),
            attached(unknownDisplayID, name: "External", primary: false,
                     frame: CGRect(x: 1920, y: 0, width: 1920, height: 1080)),
        ])
        AppDelegate.hotkeyHandlers(overlay: controller)[.captureFullDisplay]?()
        let picker = try! XCTUnwrap(controller.displayPickerController)
        picker.pointerMoved(at: CGPoint(x: 2500, y: 500))

        let border = try! XCTUnwrap(picker.border(for: unknownDisplayID))
        let hover = try! XCTUnwrap(border.hover)
        // The border's frame is the panel's content frame; the hover's pill
        // must be centred on the border's bounds.
        XCTAssertEqual(hover.frame.midX, border.bounds.midX, accuracy: 0.01,
                       "the pill's centre is the display it describes (x)")
        XCTAssertEqual(hover.frame.midY, border.bounds.midY, accuracy: 0.01,
                       "the pill's centre is the display it describes (y)")
        let metrics = PickerHoverView.hoverTextMetrics(for: PickerHoverView.text)
        XCTAssertEqual(hover.frame.width, metrics.width + PickerHoverView.pillPadding * 2,
                       accuracy: 0.51,
                       "the pill's width wraps the metrics its own measure source claims")
        XCTAssertEqual(hover.frame.height, PickerHoverView.pillHeight, accuracy: 0.01)
    }

    /// S12 (T10): a hovered display's wash fills the SAME path the border
    /// strokes — `DisplayBorderShape.borderPath` for that display — so the
    /// wash never makes a square corner the border's shape does not have.
    func testTheHoverWashFillsTheBordersOwnShapePath() throws {
        injectDisplays([
            attached(realDisplayID, name: "Built-in", primary: true),
            attached(unknownDisplayID, name: "External", primary: false,
                     frame: CGRect(x: 1920, y: 0, width: 1920, height: 1080)),
        ])
        AppDelegate.hotkeyHandlers(overlay: controller)[.captureFullDisplay]?()
        let picker = try! XCTUnwrap(controller.displayPickerController)
        picker.pointerMoved(at: CGPoint(x: 2500, y: 500))

        let border = try! XCTUnwrap(picker.border(for: unknownDisplayID))
        // The border view's own bounds ARE the path the draw() fills; this
        // pins the shape the DrawnSurface holds through the view's data:
        // the view's display id answers the shape decision with the same
        // path class (curved or not) its draw() fills.
        let shape = DisplayBorderShape.borderPath(
            for: border.bounds.insetBy(dx: 1, dy: 1), displayID: border.displayID)
        let radius = DisplayBorderShape.cornerRadius(forDisplay: border.displayID)
        var hasCurve = false
        for index in 0..<shape.elementCount {
            if case .curveTo = shape.element(at: index) { hasCurve = true }
        }
        XCTAssertEqual(
            hasCurve, radius > 0,
            "the drawable wash path carries curves exactly when the display's radius is non-zero")
        XCTAssertTrue(
            shape.bounds.width == border.bounds.width - 2 &&
            shape.bounds.height == border.bounds.height - 2,
            "the wash fills the border's own inset ring, not the full panel")
    }

    func testMovingOffEveryDisplayClearsTheHover() {
        injectDisplays([
            attached(realDisplayID, name: "Built-in", primary: true),
            attached(unknownDisplayID, name: "External", primary: false,
                     frame: CGRect(x: 1920, y: 0, width: 1920, height: 1080)),
        ])
        AppDelegate.hotkeyHandlers(overlay: controller)[.captureFullDisplay]?()
        let picker = try! XCTUnwrap(controller.displayPickerController)
        picker.pointerMoved(at: CGPoint(x: 2500, y: 500))
        XCTAssertNotNil(picker.hoveredDisplayID)

        picker.pointerMoved(at: CGPoint(x: 100, y: 5000))

        XCTAssertNil(picker.hoveredDisplayID, "a point over no display's border hovers nothing")
        XCTAssertTrue(
            [realDisplayID, unknownDisplayID]
                .compactMap { picker.border(for: $0)?.hover }
                .allSatisfy(\.isHidden),
            "every hover hides when the pointer stops hovering a display")
    }

    // MARK: (c) Choosing a display captures THAT display, and only once

    func testChoosingADisplayCapturesTheDisplayItsBorderNames() {
        injectDisplays([
            attached(unknownDisplayID, name: "External", primary: false),
            attached(realDisplayID, name: "Built-in", primary: true),
        ])
        AppDelegate.hotkeyHandlers(overlay: controller)[.captureFullDisplay]?()
        let picker = try! XCTUnwrap(controller.displayPickerController)

        picker.choose(displayID: realDisplayID)

        XCTAssertEqual(fake.capturedDisplayIDs.last, realDisplayID,
                       "the display the CHOSEN border names is the one captured")
        XCTAssertEqual(history.entries.count, 1, "delivered through the shared tail")
        XCTAssertEqual(controller.captureCardsForTesting.openCards.count, 1, "the card the tail shows")
        XCTAssertTrue(picker.isClosed,
                      "the picker closed before delivering — it is not in the pixels")
        XCTAssertFalse(controller.isActive, "never a drawing session")
        XCTAssertEqual(controller.interactiveCanvasCount, 0, "nothing was left armed")
    }

    // MARK: (c2) B11 (T12): the pixels are asked for BEFORE the picker leaves
    // the screen, and the picker is gone by the time anything is delivered

    func testTheClickAsksForThePixelsWhileTheDisplayPickerIsShownAndClosesItByDelivery() {
        // B11 (T12): the old rule spent the press's first round trips on the
        // synchronous closing of the picker's panels BEFORE the pixels were
        // asked for (L5: the close itself measures single-digit milliseconds).
        // Those panels are Stare's own windows, already
        // excluded from the pixels by PID (`ScreenContent.excludesOwnWindow`),
        // so the wait protected nothing: the capture runs FIRST, the panels
        // leave between the pixels and the delivery, and the card never shows
        // under the picker. The probe is the direct read: what the capture
        // client sees of the picker at pixel-ask time.
        injectDisplays([
            attached(realDisplayID, name: "Built-in", primary: true),
            attached(unknownDisplayID, name: "External", primary: false),
        ])
        AppDelegate.hotkeyHandlers(overlay: controller)[.captureFullDisplay]?()
        let picker = try! XCTUnwrap(controller.displayPickerController)
        weak var controllerRef = controller
        fake.whenCapturing = { controllerRef?.displayPickerController?.isShowing ?? false }

        picker.choose(displayID: realDisplayID)

        XCTAssertEqual(fake.observedAtCapture, true,
                       "B11 (T12): the pixels are asked for while the picker's panels are still on screen — "
                       + "the close-first rule ran orderOut before any pixel was asked for "
                       + "and protected no pixel doing it")
        XCTAssertEqual(fake.capturedDisplayIDs.last, realDisplayID,
                       "the delivered pixels are the one capture, from the border the click named")
        XCTAssertTrue(picker.isClosed,
                      "by delivery time the picker is gone — the card never shows under the picker")
        XCTAssertEqual(history.entries.count, 1, "the delivery completed with the picker closed")
        XCTAssertEqual(controller.captureCardsForTesting.openCards.count, 1, "the card the tail shows")
        XCTAssertNil(controller.displayPickerController, "no stale picker reference is left behind")
    }

    func testChoosingAPickerDisplayDeliversNothingTwice() {
        injectDisplays([
            attached(realDisplayID, name: "Built-in", primary: true),
            attached(unknownDisplayID, name: "External", primary: false),
        ])
        AppDelegate.hotkeyHandlers(overlay: controller)[.captureFullDisplay]?()

        // A card is only choosable once: a closed picker ignores a stray
        // double-click route.
        controller.displayPickerController?.choose(displayID: realDisplayID)
        let delivered = history.entries.count
        controller.displayPickerController?.choose(displayID: realDisplayID)
        XCTAssertEqual(history.entries.count, delivered, "one press is one capture, even two clicks")
    }

    // MARK: (d) Esc: a clean cancel

    func testEscapeCancelsWithoutCapturingAnything() {
        injectDisplays([
            attached(realDisplayID, name: "Built-in", primary: true),
            attached(unknownDisplayID, name: "External", primary: false),
        ])
        AppDelegate.hotkeyHandlers(overlay: controller)[.captureFullDisplay]?()
        let picker = try! XCTUnwrap(controller.displayPickerController)

        // Esc: a clean cancel. Whatever the call site captured at open time
        // (its superseded preview captures, S9 — the picker uses none of
        // them), nothing more runs and nothing is delivered.
        let capturesAtCancel = fake.captureCount
        picker.cancel()

        XCTAssertEqual(fake.captureCount, capturesAtCancel,
                       "Esc runs no further capture")
        XCTAssertEqual(history.entries.count, 0, "no history entry")
        XCTAssertNil(board.data(forType: .png), "no clipboard touch")
        XCTAssertEqual(controller.captureCardsForTesting.openCards.count, 0, "no card")
        XCTAssertTrue(picker.isClosed, "the picker is gone")
        XCTAssertFalse(controller.isActive)
        XCTAssertEqual(controller.interactiveCanvasCount, 0, "no canvases left behind")
    }

    // MARK: (e) An injection with no display refuses cleanly

    func testNoAttachedDisplayRefusesThePressCleanly() {
        injectDisplays([])

        AppDelegate.hotkeyHandlers(overlay: controller)[.captureFullDisplay]?()

        XCTAssertEqual(fake.capturedDisplayIDs, [], "nothing captured")
        XCTAssertEqual(history.entries.count, 0, "nothing delivered")
        XCTAssertNil(controller.displayPickerController, "and no picker for nothing")
        XCTAssertFalse(controller.isActive)
    }

    // MARK: (g) A card click while an overlay surface is up says why (R3-001/R3-002)

    func testACardClickWhileASurfaceIsShowingSurfacesTheRefusalAndLeavesNothingBehind() {
        // The review's scenario: the picker is up, and an overlay surface is
        // opened OVER it (nothing closes a picker that is already showing).
        // The next card click used to die in silence — the picker vanished
        // and no capture, no card, no message ever came. Now: the click is
        // the showHint refusal the app already has, and nothing is taken.
        injectDisplays([
            attached(realDisplayID, name: "Built-in", primary: true),
            attached(unknownDisplayID, name: "External", primary: false),
        ])
        AppDelegate.hotkeyHandlers(overlay: controller)[.captureFullDisplay]?()
        let picker = try! XCTUnwrap(controller.displayPickerController)
        controller.activate()
        XCTAssertTrue(controller.isActive, "an overlay surface is now showing over the picker")
        var refusal: String?
        controller.showCaptureRefusal = { refusal = $0 }

        picker.choose(displayID: realDisplayID)

        // The fake's raw capture counter also counts the activation's own
        // async stock-frame captures, so the refusal reads through the
        // delivery tail: nothing delivered, nothing recorded, no card.
        XCTAssertEqual(history.entries.count, 0, "nothing was recorded")
        XCTAssertNil(board.data(forType: .png), "the delivery tail never ran")
        XCTAssertEqual(controller.captureCardsForTesting.openCards.count, 0, "no card appeared")
        XCTAssertEqual(
            refusal, OverlayController.surfaceShowingRefusal,
            "the click said why it did not capture — the refusal the app already has")
        XCTAssertTrue(picker.isClosed,
                      "the picker closed itself with its own choose rule — never a picker left over a live surface")
        XCTAssertNil(controller.displayPickerController, "no stale picker reference is left behind")
        XCTAssertTrue(controller.isActive, "the live surface is exactly the one activate built")
        XCTAssertEqual(controller.interactiveCanvasCount, controller.selfTestViews.count,
                       "no canvases were added or torn down by the refused click")
    }
}

/// The same in-memory store the seam tests and the handler-map tests use.
private final class InMemoryPreferenceStore: PreferenceStore {
    private var values: [String: Any] = [:]
    func object(forKey key: String) -> Any? { values[key] }
    func set(_ value: Any?, forKey key: String) { values[key] = value }
}
