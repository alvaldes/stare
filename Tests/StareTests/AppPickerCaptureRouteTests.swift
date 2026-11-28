import AppKit
import XCTest

@testable import Stare
import StareCore

/// T4 (capture-hotkeys S3): the ⌃⇧2 app-picker route with an INJECTED set of
/// on-screen window candidates. The press shows the picker the drawing
/// overlay never enters; a click over a window delivers THAT window's rect —
/// the delivered image is the window border crop, not the display — through
/// the exact shared tail, so folder-vs-clipboard, history, identity and card
/// are identical to every other capture. Nothing eligible captures nothing,
/// the picker stays up, and Esc cancels cleanly (no capture, no history
/// entry, no card).
///
/// What these tests CAN drive in xctest: the controller's pointer, click and
/// Esc paths — the SAME methods the panel's mouse handlers and `keyDown`
/// route through. What they CANNOT: a real pointer move or a real click
/// through the responder chain — the headless harness has no window-surface
/// event loop, so the pointer's position is driven by injected CG-space
/// points and the window wiring itself is pinned by those shared methods
/// being the ones the routes call (the display-picker tests' note too).
@MainActor
final class AppPickerCaptureRouteTests: XCTestCase {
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
    private var preferences: PreferencesModel!

    override func setUpWithError() throws {
        try super.setUpWithError()
        try XCTSkipIf(NSScreen.screens.isEmpty, "no screen in this environment")
        // xctest runs without an initialized NSApplication; the controller's
        // lifecycle talks to it, so create it here first (the seam tests' pattern).
        _ = NSApplication.shared
        fake = FakeCapture()
        // A full-display-resolution image: `deliver` checks the crop by the
        // image's pixels against the panel's points, so matching sizes give a
        // scale of exactly 1 and the crop reads back in window-list points.
        let frame = NSScreen.screens[0].frame
        fake.image = solid(width: Int(frame.width), height: Int(frame.height))
        history = CaptureHistory(capacity: 4)
        // A board of this test's own (the seam tests' reason: a live drag
        // session elsewhere would stall the delivery's pasteboard read).
        board = NSPasteboard(name: .init("stare.tests.app-picker-route"))
        board.clearContents()
        preferences = PreferencesModel(store: InMemoryPreferenceStore())
        preferences.capture.destination = CaptureDestination.clipboard
        controller = OverlayController(
            captureService: fake,
            preferences: preferences,
            history: history,
            editorHandoff: { _, _ in }
        )
        controller.pasteboard = board
    }

    override func tearDown() {
        controller?.appPickerController?.close()
        controller?.appPickerWindows = { [] }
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
        preferences = nil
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

    private func realDisplayID() -> CGDirectDisplayID {
        let screen = NSScreen.screens[0]
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        return CGDirectDisplayID((screen.deviceDescription[key] as! NSNumber).uint32Value)
    }

    private func injectWindows(_ windows: [WindowCandidate]) {
        controller.appPickerWindows = { windows }
    }

    private func otherWindow(
        _ id: CGWindowID,
        bounds: CGRect,
        ownerPID: Int32 = 500
    ) -> WindowCandidate {
        WindowCandidate(
            windowID: id, ownerPID: ownerPID, layer: 0, alpha: 1,
            bounds: bounds, isOnScreen: true)
    }

    /// A route press's one injected window on the host screen, in the CG
    /// window-list space the enumeration reports.
    private func pressOneWindow(bounds: CGRect) {
        injectWindows([otherWindow(77, bounds: bounds)])
        AppDelegate.hotkeyHandlers(overlay: controller)[.captureApp]?()
    }

    // MARK: (a) The press shows the picker and captures nothing yet

    func testThePressShowsThePickerAndCapturesNothing() {
        pressOneWindow(bounds: CGRect(x: 20, y: 30, width: 300, height: 200))

        let picker = try! XCTUnwrap(controller.appPickerController)
        XCTAssertTrue(picker.isShowing, "the picker is up")
        XCTAssertEqual(fake.capturedDisplayIDs, [], "nothing is captured before a click")
        XCTAssertEqual(history.entries.count, 0, "no history entry yet")
        XCTAssertNil(board.data(forType: .png), "the clipboard tail never ran")
        XCTAssertEqual(controller.captureCardsForTesting.openCards.count, 0, "no card")
        XCTAssertFalse(controller.isActive, "the drawing mode is never entered")
        XCTAssertEqual(controller.interactiveCanvasCount, 0, "nothing was left armed")
        XCTAssertFalse(controller.isAnyOverlaySurfaceActive,
                       "the picker is not an overlay surface, as the display picker")
    }

    // MARK: (b) Hover: the pointer highlights the window under it

    func testMovingThePointerOverAWindowHighlightsItAndTheTopmost() {
        pressOneWindow(bounds: CGRect(x: 20, y: 30, width: 300, height: 200))
        let picker = try! XCTUnwrap(controller.appPickerController)

        picker.pointerMoved(at: CGPoint(x: 150, y: 100))

        XCTAssertEqual(picker.highlighted?.windowID, 77,
                       "the window the pointer is over is highlighted, topmost rules apply")
    }

    func testHoverScoresTopmostNotLargest() {
        injectWindows([
            otherWindow(70, bounds: CGRect(x: 200, y: 200, width: 200, height: 200)),
            otherWindow(71, bounds: CGRect(x: 0, y: 0, width: 1600, height: 1000)),
        ])
        AppDelegate.hotkeyHandlers(overlay: controller)[.captureApp]?()
        let picker = try! XCTUnwrap(controller.appPickerController)

        picker.pointerMoved(at: CGPoint(x: 300, y: 300))

        XCTAssertEqual(picker.highlighted?.windowID, 70,
                       "the front window at the point wins, never the biggest")
    }

    func testHoverOverNothingEligibleClearsTheHighlight() {
        pressOneWindow(bounds: CGRect(x: 20, y: 30, width: 300, height: 200))
        let picker = try! XCTUnwrap(controller.appPickerController)
        picker.pointerMoved(at: CGPoint(x: 150, y: 100))
        XCTAssertNotNil(picker.highlighted)

        picker.pointerMoved(at: CGPoint(x: 700, y: 700))

        XCTAssertNil(picker.highlighted, "a point over no eligible window resolves to nothing")
    }

    func testStaresOwnWindowsAreNeverHighlightedEvenUnderThePointer() {
        // Stare's own panel sits on top at the point; the window BENEATH it
        // is what resolves (S6), and a point over ONLY Stare's windows
        // resolves to nothing.
        injectWindows([
            otherWindow(80, bounds: CGRect(x: 0, y: 0, width: 500, height: 500),
                        ownerPID: ProcessInfo.processInfo.processIdentifier),
            otherWindow(81, bounds: CGRect(x: 0, y: 0, width: 500, height: 500)),
        ])
        AppDelegate.hotkeyHandlers(overlay: controller)[.captureApp]?()
        let picker = try! XCTUnwrap(controller.appPickerController)

        picker.pointerMoved(at: CGPoint(x: 100, y: 100))
        XCTAssertEqual(picker.highlighted?.windowID, 81, "Stare itself is never offered")
        injectWindows([otherWindow(80, bounds: CGRect(x: 0, y: 0, width: 500, height: 500),
                                   ownerPID: ProcessInfo.processInfo.processIdentifier)])
        picker.pointerMoved(at: CGPoint(x: 100, y: 100))
        XCTAssertNil(picker.highlighted, "only Stare's own window at the point: the highlight clears")
    }

    // MARK: (c) A click over a window captures THAT window

    func testClickingTheHighlightedWindowCapturesItsRectNotTheDisplay() throws {
        // The window rect is in CG window-list points on the host display;
        // at scale 1 (fake image sized to the screen) the delivered crop is
        // exactly this rect — never the whole display.
        let windowBounds = CGRect(x: 40, y: 60, width: 300, height: 200)
        pressOneWindow(bounds: windowBounds)
        let picker = try! XCTUnwrap(controller.appPickerController)

        picker.click(at: CGPoint(x: 150, y: 150))

        XCTAssertEqual(fake.capturedDisplayIDs, [realDisplayID()],
                       "the window's own display is what was captured")
        XCTAssertEqual(fake.captureCount, 1, "one click is one capture")
        let delivered = try XCTUnwrap(history.entries.first?.image)
        XCTAssertEqual(CGSize(width: delivered.width, height: delivered.height),
                       CGSize(width: windowBounds.width, height: windowBounds.height),
                       "the delivered image is the WINDOW's rect, not the display")
        XCTAssertNotNil(board.data(forType: .png), "delivered through the shared tail")
        XCTAssertEqual(history.entries.count, 1, "one click is one history entry")
        XCTAssertEqual(controller.captureCardsForTesting.openCards.count, 1, "the card the tail shows")
        XCTAssertTrue(picker.isClosed,
                      "the picker closed before delivering — it is never in the pixels")
        XCTAssertFalse(controller.isActive, "never a drawing session")
        XCTAssertEqual(controller.interactiveCanvasCount, 0, "nothing was left armed")
    }

    func testClickingWhereASmallerFrontWindowSitsCapturesTheFrontOne() throws {
        injectWindows([
            otherWindow(70, bounds: CGRect(x: 200, y: 200, width: 200, height: 200)),
            otherWindow(71, bounds: CGRect(x: 0, y: 0, width: 1600, height: 1000)),
        ])
        AppDelegate.hotkeyHandlers(overlay: controller)[.captureApp]?()

        controller.appPickerController?.click(at: CGPoint(x: 300, y: 300))

        let delivered = try XCTUnwrap(history.entries.first?.image)
        XCTAssertEqual(CGSize(width: delivered.width, height: delivered.height),
                       CGSize(width: 200, height: 200),
                       "the front window at the point is what was captured")
    }

    // MARK: (d) A click over nothing eligible does nothing

    func testClickingWhereNothingIsEligibleCapturesNothingAndNeverCancels() {
        pressOneWindow(bounds: CGRect(x: 20, y: 30, width: 300, height: 200))
        let picker = try! XCTUnwrap(controller.appPickerController)

        picker.click(at: CGPoint(x: 700, y: 700))

        XCTAssertEqual(fake.capturedDisplayIDs, [], "nothing was captured")
        XCTAssertEqual(history.entries.count, 0, "no history entry")
        XCTAssertNil(board.data(forType: .png), "no clipboard touch")
        XCTAssertEqual(controller.captureCardsForTesting.openCards.count, 0, "no card")
        XCTAssertTrue(picker.isShowing, "the click neither captured NOR cancelled: the picker stays up")
        XCTAssertFalse(picker.isClosed)
    }

    // MARK: (e) Esc: a clean cancel

    func testEscapeCancelsWithoutCapturingAnything() {
        pressOneWindow(bounds: CGRect(x: 20, y: 30, width: 300, height: 200))
        let picker = try! XCTUnwrap(controller.appPickerController)
        picker.pointerMoved(at: CGPoint(x: 150, y: 100))

        picker.cancel()

        XCTAssertEqual(fake.captureCount, 0, "Esc runs no capture")
        XCTAssertEqual(history.entries.count, 0, "no history entry")
        XCTAssertNil(board.data(forType: .png), "no clipboard touch")
        XCTAssertEqual(controller.captureCardsForTesting.openCards.count, 0, "no card")
        XCTAssertTrue(picker.isClosed, "the picker is gone")
        XCTAssertFalse(controller.isActive)
        XCTAssertEqual(controller.interactiveCanvasCount, 0, "no canvases left behind")
        XCTAssertFalse(controller.isAnyOverlaySurfaceActive)
    }

    // MARK: (f) A press with nothing eligible refuses without a picker

    func testAPressWithNoEligibleWindowShowsNoPickerAndCapturesNothing() {
        injectWindows([])
        AppDelegate.hotkeyHandlers(overlay: controller)[.captureApp]?()

        XCTAssertNil(controller.appPickerController, "no window to offer — no UI at all")
        XCTAssertEqual(fake.capturedDisplayIDs, [])
        XCTAssertEqual(history.entries.count, 0)
        XCTAssertFalse(controller.isActive)
    }

    func testAPressWhereOnlyStaresOwnWindowsAreOnScreenRefuses() {
        injectWindows([
            otherWindow(80, bounds: CGRect(x: 0, y: 0, width: 500, height: 500),
                        ownerPID: ProcessInfo.processInfo.processIdentifier),
        ])
        AppDelegate.hotkeyHandlers(overlay: controller)[.captureApp]?()

        XCTAssertNil(controller.appPickerController, "Stare is never offered to itself (S6)")
        XCTAssertEqual(fake.captureCount, 0)
    }
}

/// The same in-memory store the display-picker route tests use, so the model
/// never touches the user's real preferences.
private final class InMemoryPreferenceStore: PreferenceStore {
    private var values: [String: Any] = [:]
    func object(forKey key: String) -> Any? { values[key] }
    func set(_ value: Any?, forKey key: String) { values[key] = value }
}
