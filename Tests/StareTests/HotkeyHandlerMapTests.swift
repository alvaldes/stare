import AppKit
import XCTest

@testable import Stare
import StareCore

/// T2 (capture-hotkeys S1, S4) + T4 (S3, S6): the hotkey handler map's
/// routes. The map is the AppDelegate's own factory; these tests build it
/// against a real `OverlayController` driven by a fake capture service and
/// pin what each of the three new actions leads to: ⌘⇧1 the full-display
/// capture seam (T1), ⌘⇧2 the app picker (the window under the pointer
/// highlights, a click delivers THAT window through the shared tail, Esc
/// cancels — and Stare is never offered), ⌘⇧4 the ⇧S area gesture armed
/// from OUTSIDE the drawing mode — and every capture ends through the
/// shared delivery tail, never leaving the user inside a drawing session
/// (S5). It also pins that the five original handlers are unchanged.
@MainActor
final class HotkeyHandlerMapTests: XCTestCase {
    private final class FakeCapture: ScreenCapturing {
        var hasPermission = true
        private(set) var captureCount = 0
        var image: CGImage?
        func requestPermission() {}
        func captureDisplay(_ displayID: CGDirectDisplayID) throws -> CGImage {
            captureCount += 1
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
        // A board of this test's own, so no other test's drag session can stall
        // a delivery read (same reason the seam tests name their own board).
        board = NSPasteboard(name: .init("stare.tests.hotkey-handler-map"))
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
            if controller.isActive { controller.deactivate(restoringFocus: false) }
            if controller.isBoardActive { controller.toggleBoard() }
            for card in controller.captureCardsForTesting.openCards {
                controller.captureCardsForTesting.dismiss(card)
            }
        }
        fake = nil
        controller = nil
        history = nil
        board = nil
        super.tearDown()
    }

    // MARK: Helpers

    private var recognitionWitness = 0

    private func handlers() -> [HotkeyAction: () -> Void] {
        AppDelegate.hotkeyHandlers(overlay: controller) { [weak self] in
            self?.recognitionWitness += 1
        }
    }

    private func firstDisplayID() -> CGDirectDisplayID {
        let screen = NSScreen.screens[0]
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        return CGDirectDisplayID((screen.deviceDescription[key] as! NSNumber).uint32Value)
    }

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

    private func mouseEvent(
        _ type: NSEvent.EventType, at point: CGPoint,
        windowNumber: Int
    ) -> NSEvent {
        NSEvent.mouseEvent(
            with: type, location: point,
            modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: windowNumber, context: nil, eventNumber: 1,
            clickCount: 1, pressure: 1)!
    }

    // MARK: (a) ⌘⇧1 — the full-display seam

    func testFullDisplayActionCapturesOnceDeliversOnceAndNeverEntersDrawingMode() {
        // T3 replaced the T2 display decision with "the only display, or the
        // picker"; this host has several screens, so the S2 one-press pin is
        // taken on an injected SINGLE display — the press goes straight
        // through the seam, no picker, one capture, one delivery.
        let displayID = firstDisplayID()
        controller.displayPickerDisplays = {
            [AttachedDisplay(
                displayID: displayID,
                display: PickerDisplay(
                    name: NSScreen.screens[0].localizedName,
                    frame: NSScreen.screens[0].frame,
                    isPrimary: true))]
        }

        handlers()[.captureFullDisplay]?()

        XCTAssertEqual(fake.captureCount, 1, "one press is one capture")
        XCTAssertEqual(history.entries.count, 1, "delivered through the shared tail")
        XCTAssertNotNil(board.data(forType: .png), "the clipboard destination got the capture")
        XCTAssertEqual(controller.captureCardsForTesting.openCards.count, 1, "the card the tail shows")
        XCTAssertFalse(controller.isActive, "the drawing mode is never entered")
        XCTAssertEqual(controller.interactiveCanvasCount, 0, "nothing was left armed")
    }

    // MARK: (b) ⌘⇧2 — the app picker (T4/S3)

    private func appWindow(
        _ id: CGWindowID,
        bounds: CGRect,
        ownerPID: Int32 = 500
    ) -> WindowCandidate {
        WindowCandidate(
            windowID: id, ownerPID: ownerPID, layer: 0, alpha: 1,
            bounds: bounds, isOnScreen: true)
    }

    func testCaptureAppActionShowsThePickerAndItsClickDeliversThatWindow() throws {
        // The headless harness has no real other-app window under a real
        // pointer, so the route's candidate list (injectable exactly for
        // this) names one window on the first display: the press must open
        // the picker — no capture, no canvases — and the click's delivery is
        // the window's own rect through the shared tail (the full route
        // behavior drives in AppPickerCaptureRouteTests; here the map's
        // landing).
        let screen = NSScreen.screens[0]
        let bounds = screen.visibleFrame.insetBy(dx: 60, dy: 60)
        controller.appPickerWindows = { [self.appWindow(99, bounds: bounds)] }

        handlers()[.captureApp]?()

        let picker = try XCTUnwrap(controller.appPickerController,
                                   "⌘⇧2 opens the picker, not a front-window capture path")
        XCTAssertTrue(picker.isShowing)
        XCTAssertEqual(fake.captureCount, 0, "the press itself runs no capture")
        XCTAssertEqual(controller.interactiveCanvasCount, 0, "no canvases were armed")

        let windowPoint = CGPoint(
            x: bounds.midX,
            y: (NSScreen.screens.first?.frame.maxY ?? 0) - bounds.midY)
        picker.click(at: windowPoint)

        XCTAssertEqual(fake.captureCount, 1, "the click is the capture")
        XCTAssertEqual(history.entries.count, 1, "the chosen-window path delivers, not a parallel tail")
        XCTAssertEqual(controller.captureCardsForTesting.openCards.count, 1, "the card the tail shows")
        XCTAssertFalse(controller.isActive, "the drawing mode is never entered")
        XCTAssertEqual(controller.interactiveCanvasCount, 0, "nothing was left armed")
    }

    func testCaptureAppActionWithoutAnEligibleWindowOpensNothingAndChangesNothing() {
        // T4's refusal rule (the T2 semantics it replaced): no eligible
        // window, no picker at all, no capture, nothing delivered.
        controller.appPickerWindows = { [] }

        handlers()[.captureApp]?()

        XCTAssertNil(controller.appPickerController, "no window to offer: no UI")
        XCTAssertEqual(fake.captureCount, 0, "no capture ran")
        XCTAssertEqual(history.entries.count, 0, "nothing was delivered")
        XCTAssertEqual(controller.captureCardsForTesting.openCards.count, 0, "no card")
        XCTAssertEqual(controller.interactiveCanvasCount, 0, "nothing was left armed")
    }

    // MARK: (c) ⌘⇧4 — the ⇧S area gesture, armed from outside the overlay

    func testCaptureAreaActionArmsTheAreaGestureAndTheDragDeliversThenLeavesTheMode() throws {
        // The capture happens on the drag's end, exactly as ⇧S does today: the
        // gesture itself is not duplicated, it is driven through the real
        // canvas view's mouse path.
        handlers()[.captureArea]?()

        XCTAssertTrue(controller.isActive, "arming activates the overlay")
        let view = try XCTUnwrap(armedCanvasView(), "the gesture armed on a real canvas")
        guard let window = view.window else {
            XCTFail("the armed canvas has no window to receive the drag")
            return
        }

        view.mouseDown(with: mouseEvent(.leftMouseDown, at: CGPoint(x: 100, y: 100), windowNumber: window.windowNumber))
        view.mouseDragged(with: mouseEvent(.leftMouseDragged, at: CGPoint(x: 400, y: 300), windowNumber: window.windowNumber))
        view.mouseUp(with: mouseEvent(.leftMouseUp, at: CGPoint(x: 400, y: 300), windowNumber: window.windowNumber))

        XCTAssertEqual(history.entries.count, 1, "the drag's end delivered the area")
        XCTAssertEqual(controller.captureCardsForTesting.openCards.count, 1, "the card the tail shows")
        XCTAssertNotNil(board.data(forType: .png))
        XCTAssertFalse(
            controller.isActive,
            "S5: the shortcut never leaves the user inside a drawing session")
        XCTAssertEqual(controller.interactiveCanvasCount, 0, "the armed canvases came back down")
    }

    /// The canvas the arming picked: the controller arms the one under the
    /// pointer (the ⇧S rule), whose panel the pointer's location lies on —
    /// or the controller's own first-canvas fallback when the location matches
    /// none.
    private func armedCanvasView() -> OverlayView? {
        let location = NSEvent.mouseLocation
        return controller.selfTestViews.first { $0.window?.frame.contains(location) == true }
            ?? controller.selfTestViews.first
    }

    // MARK: (c2) ⌘⇧4 while a surface is showing refuses (R3-003)

    func testCaptureAreaActionWhileASurfaceIsShowingRefusesAndLeavesTheLiveSessionUntouched() throws {
        // The review's R3-003: pressed inside a live drawing session, the
        // area route used to run `activate`'s wiring over the live canvases —
        // every canvas's onCaptureRequest was overwritten with the
        // deliver-then-deactivate tail, putting the user's own session away
        // when the repurposed delivery ended. Now: the route refuses exactly
        // like the display and app routes, and the session keeps everything
        // it had — its marks, its canvases, and its own capture wiring.
        controller.activate()
        XCTAssertTrue(controller.isActive, "a live session is showing")
        let canvasesBefore = controller.interactiveCanvasCount
        let view = try XCTUnwrap(controller.selfTestViews.first)
        var witnessCalls = 0
        view.onCaptureRequest = { _ in witnessCalls += 1 }
        var refusal: String?
        controller.showCaptureRefusal = { refusal = $0 }

        handlers()[.captureArea]?()

        XCTAssertEqual(
            refusal, OverlayController.surfaceShowingRefusal,
            "the refusal speaks: it is the same message the display and window routes say, not a silent no-op")
        XCTAssertEqual(
            history.entries.count, 0,
            "nothing was captured or delivered (the fake's raw counter also counts the activation's own async stock-frame captures, so the refusal reads through the delivery tail)")
        XCTAssertNil(board.data(forType: .png), "the delivery tail never ran")
        XCTAssertTrue(controller.isActive, "the live session is exactly the one the user had")
        XCTAssertEqual(
            controller.interactiveCanvasCount, canvasesBefore,
            "the live canvases are untouched")
        view.onCaptureRequest?(nil)
        XCTAssertEqual(
            witnessCalls, 1,
            "the session's own capture wiring survived the refused press — the route did not repurpose it")
        XCTAssertTrue(controller.isActive, "and running the session's own wiring did not end the session")
    }

    // MARK: (d) Recognise Text routes through its own closure (S7)

    /// ⌘⇧0 moved into the map (S7): the handler is the AppDelegate's one
    /// recognition route, injected as a closure because the recognition flow
    /// is the delegate's own, not the overlay controller's.
    func testRecogniseTextActionRunsTheRecognitionRoute() {
        handlers()[.recognizeText]?()

        XCTAssertEqual(recognitionWitness, 1, "one press, one recognition round")
        XCTAssertEqual(fake.captureCount, 0, "the gesture runs no capture on its own")
        XCTAssertFalse(controller.isActive, "no drawing mode is armed")
    }

    // MARK: (e) The original handlers are unchanged

    /// Every action that is not one of the three capture hotkeys keeps its
    /// handler — and since S7 that set includes Recognise Text.
    func testTheOriginalHandlersStillRouteTheirActions() {
        let map = handlers()
        for action in HotkeyAction.allCases.filter({
            $0 != .captureFullDisplay && $0 != .captureApp && $0 != .captureArea
        }) {
            XCTAssertNotNil(map[action], "\(action.title) keeps its handler")
        }
    }
}

/// The same in-memory store the settings render tests and the seam tests use,
/// so the model never touches the user's real preferences.
private final class InMemoryPreferenceStore: PreferenceStore {
    private var values: [String: Any] = [:]
    func object(forKey key: String) -> Any? { values[key] }
    func set(_ value: Any?, forKey key: String) { values[key] = value }
}
