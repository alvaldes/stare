import AppKit
import XCTest

@testable import Stare
import StareCore

/// T3 (capture-hotkeys S2): the ⌘⇧1 route with an INJECTED set of displays —
/// the decision the T2 shortcut used to make with the overlay scope is
/// replaced by "the only display, or the picker". One display goes straight
/// through to a capture with no picker shown at all; several shows the picker
/// and captures nothing until a card is chosen, delivering through the exact
/// T1 seam (`captureFullDisplay(displayID:)`) so folder-vs-clipboard, history,
/// identity and card stay identical.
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

    private func attached(_ id: CGDirectDisplayID, name: String, primary: Bool) -> AttachedDisplay {
        AttachedDisplay(
            displayID: id,
            display: PickerDisplay(
                name: name,
                frame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
                isPrimary: primary))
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

    // MARK: (c) Choosing a card captures THAT display, and only once

    func testChoosingACardCapturesTheDisplayTheCardNames() {
        injectDisplays([
            attached(unknownDisplayID, name: "External", primary: false),
            attached(realDisplayID, name: "Built-in", primary: true),
        ])
        AppDelegate.hotkeyHandlers(overlay: controller)[.captureFullDisplay]?()
        let picker = try! XCTUnwrap(controller.displayPickerController)

        picker.choose(displayID: realDisplayID)

        XCTAssertEqual(fake.capturedDisplayIDs.last, realDisplayID,
                       "the display the CHOSEN card names is the one captured")
        XCTAssertEqual(history.entries.count, 1, "delivered through the shared tail")
        XCTAssertEqual(controller.captureCardsForTesting.openCards.count, 1, "the card the tail shows")
        XCTAssertTrue(picker.isClosed,
                      "the picker closed before delivering — it is not in the pixels")
        XCTAssertFalse(controller.isActive, "never a drawing session")
        XCTAssertEqual(controller.interactiveCanvasCount, 0, "nothing was left armed")
    }

    func testChoosingAPickerCardDeliversNothingTwice() {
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

        // Esc: a clean cancel. Whatever the picker's thumbnails captured at
        // open time, nothing more runs and nothing is delivered.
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
