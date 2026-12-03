import AppKit
import XCTest

@testable import Stare
import StareCore

/// T7 (capture-hotkeys S4, S5, S7): the ⌘⇧4 area shortcut. The gesture is
/// the one drawing mode already has on ⇧S — a drag on a frozen frame with
/// the magnifier — but press shows ONLY that: no tool bar, no drawing hint,
/// no armed-tool chrome, no restored drawing session behind the clears.
/// `Esc` cancels with nothing captured and closes the lean session (the
/// screen goes back to the app that had focus), a completed drag delivers
/// exactly one capture through the shared tail (one history entry, the card
/// as every capture shows it) and leaves nothing armed, and a ⇧S press
/// inside a live drawing session keeps behaving exactly as it always did —
/// a regression check, not a feature.
///
/// What these tests CAN drive in xctest: the controller's route press, the
/// canvas view's own mouse and key paths — the SAME entry points the real
/// press, drag and Esc reach through. What they CANNOT: synthesising a real
/// global hotkey or a window-surface drag (the headless harness has no event
/// loop), so the wiring itself is pinned by these being the routes' real
/// methods.
@MainActor
final class AreaShortcutRouteTests: XCTestCase {
    private final class FakeCapture: ScreenCapturing {
        var hasPermission = true
        private(set) var captureCount = 0
        private(set) var capturedDisplayIDs: [CGDirectDisplayID] = []
        var image: CGImage?
        func requestPermission() {}
        func captureDisplay(_ displayID: CGDirectDisplayID) throws -> CGImage {
            captureCount += 1
            capturedDisplayIDs.append(displayID)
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
        // lifecycle talks to it, so create it here first (the route tests'
        // pattern).
        _ = NSApplication.shared
        fake = FakeCapture()
        fake.image = solid(width: 20, height: 10)
        history = CaptureHistory(capacity: 4)
        // A clipboard destination of this test's own — a live drag session
        // elsewhere would stall the delivery's pasteboard read, and the real
        // clipboard must never be touched by a route test (the seam tests'
        // rule).
        board = NSPasteboard(name: .init("stare.tests.area-shortcut-route"))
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
        // The drawing chrome under test is preference-driven: force every
        // piece on, so the press is measured against the most chrome'd
        // drawing mode the user could have.
        controller.state.showArmedFrame = true
    }

    override func tearDown() {
        if let controller {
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
        context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    /// The route press: the same handler map the global hotkey registers.
    private func press() {
        AppDelegate.hotkeyHandlers(overlay: controller)[.captureArea]?()
    }

    private func mouseEvent(
        _ type: NSEvent.EventType, at point: CGPoint, windowNumber: Int
    ) -> NSEvent {
        NSEvent.mouseEvent(
            with: type, location: point,
            modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: windowNumber, context: nil, eventNumber: 1,
            clickCount: 1, pressure: 1)!
    }

    private func escapeEvent() -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "",
            isARepeat: false, keyCode: 53)!
    }

    /// The canvas the arm picked — the one under the pointer (the ⇧S rule),
    /// or the controller's own first-canvas fallback, the same helper the
    /// handler-map tests arm through.
    private func armedCanvasView() throws -> OverlayView {
        let location = NSEvent.mouseLocation
        return try XCTUnwrap(
            controller.selfTestViews.first { $0.window?.frame.contains(location) == true }
                ?? controller.selfTestViews.first,
            "the press armed a gesture on a real canvas")
    }

    // MARK: (a) The press arms ONLY the gesture — S7

    func testThePressArmsOnlyTheGestureAndNoneOfDrawingModesChrome() throws {
        press()

        // The gesture's own surfaces are up: the lean session holds the
        // screen on the one display that serves it.
        XCTAssertTrue(controller.isAnyOverlaySurfaceActive, "the lean session holds the screen")
        XCTAssertEqual(controller.interactiveCanvasCount, 1,
                       "only the display the gesture is armed on takes clicks")

        // And none of drawing mode's chrome came with it (S7).
        XCTAssertFalse(controller.isToolbarShowing, "no tool bar — nothing to arm a tool with")
        for view in controller.selfTestViews {
            XCTAssertFalse(view.isHintShowing, "no drawing-mode hint pill")
            XCTAssertFalse(view.showsEdgeFrame,
                           "no armed edge frame — a drawing-session meaning the gesture never carries")
        }

        // Nothing was delivered by the press itself (S5).
        XCTAssertEqual(history.entries.count, 0, "no history entry from the press")
        XCTAssertNil(board.data(forType: .png), "the delivery tail never ran")
        XCTAssertEqual(controller.captureCardsForTesting.openCards.count, 0, "no card")
    }

    // MARK: (b) A completed drag delivers exactly one capture — S5

    func testACompletedDragCapturesOnceAndLeavesNothingOfTheGestureBehind() throws {
        press()
        let view = try armedCanvasView()
        let windowNumber = view.window?.windowNumber ?? 0

        view.mouseDown(with: mouseEvent(.leftMouseDown, at: CGPoint(x: 100, y: 100), windowNumber: windowNumber))
        view.mouseDragged(with: mouseEvent(.leftMouseDragged, at: CGPoint(x: 400, y: 300), windowNumber: windowNumber))
        view.mouseUp(with: mouseEvent(.leftMouseUp, at: CGPoint(x: 400, y: 300), windowNumber: windowNumber))

        XCTAssertEqual(history.entries.count, 1, "S5: one press, one capture, one history entry")
        XCTAssertNotNil(board.data(forType: .png), "the clipboard destination got the capture")
        XCTAssertEqual(controller.captureCardsForTesting.openCards.count, 1,
                       "the card shows as every capture's does")
        XCTAssertFalse(controller.isActive, "the shortcut never leaves a drawing session")
        XCTAssertEqual(controller.interactiveCanvasCount, 0, "nothing left armed")
        XCTAssertFalse(controller.isToolbarShowing, "the bar came down with the gesture")
    }

    // MARK: (c) Esc: nothing captured, the lean session closes — S7

    func testEscapeCancelsWithNothingCapturedAndClosesTheLeanSession() throws {
        press()
        let view = try armedCanvasView()

        view.keyDown(with: escapeEvent())

        XCTAssertEqual(history.entries.count, 0, "nothing was captured")
        XCTAssertNil(board.data(forType: .png), "the clipboard tail never ran")
        XCTAssertEqual(controller.captureCardsForTesting.openCards.count, 0, "no card")
        XCTAssertFalse(controller.isActive,
                       "the lean session closed — the screen belongs to the app that had focus")
        XCTAssertEqual(controller.interactiveCanvasCount, 0, "nothing left armed")
    }

    // MARK: (d) A release that captures nothing closes the lean session too — S5/S7

    func testAStrayClicksReleaseClosesTheLeanSessionWithoutCapturing() throws {
        press()
        let view = try armedCanvasView()
        let windowNumber = view.window?.windowNumber ?? 0

        view.mouseDown(with: mouseEvent(.leftMouseDown, at: CGPoint(x: 100, y: 100), windowNumber: windowNumber))
        view.mouseDragged(with: mouseEvent(.leftMouseDragged, at: CGPoint(x: 102, y: 102), windowNumber: windowNumber))
        view.mouseUp(with: mouseEvent(.leftMouseUp, at: CGPoint(x: 102, y: 102), windowNumber: windowNumber))

        XCTAssertEqual(history.entries.count, 0, "a drag below the minimum is a stray click")
        XCTAssertEqual(controller.captureCardsForTesting.openCards.count, 0, "no card")
        XCTAssertFalse(controller.isActive, "the gesture left nothing behind")
        XCTAssertEqual(controller.interactiveCanvasCount, 0)
    }

    // MARK: (e) Regression: ⇧S inside drawing mode is exactly as it always was

    func testDrawingModeShiftSKeepsItsSessionAndItsChromeOnEsc() throws {
        controller.activate()
        XCTAssertTrue(controller.isActive, "drawing mode is showing")
        XCTAssertTrue(controller.isToolbarShowing, "drawing mode shows its own bar — unchanged")
        let view = try armedCanvasView()

        // ⇧S inside drawing mode arms the SAME gesture, from the view's
        // own ⇧S entry point.
        view.beginAreaSelection()
        view.keyDown(with: escapeEvent())

        // Esc during a ⇧S drag cancels ONLY the gesture — the drawing session
        // and its chrome stay up, exactly as they always have.
        XCTAssertTrue(controller.isActive, "the drawing session survives the gesture's Esc")
        XCTAssertTrue(controller.isToolbarShowing, "the bar stays, as drawing mode always kept it")
        XCTAssertEqual(history.entries.count, 0, "nothing was captured by the gesture's Esc")
    }
}

/// The same in-memory store the route tests use, so nothing touches the
/// user's real preferences.
private final class InMemoryPreferenceStore: PreferenceStore {
    private var values: [String: Any] = [:]
    func object(forKey key: String) -> Any? { values[key] }
    func set(_ value: Any?, forKey key: String) { values[key] = value }
}
