import AppKit
import XCTest

@testable import Stare
import StareCore

/// T1 (capture-hotkeys S5): the full-display capture seam outside the drawing
/// mode. A fake `ScreenCapturing` drives `captureFullDisplay(displayID:)` and
/// the tests pin what the hotkeys' caller may count on: one press is one
/// capture and one history entry, an unknown display leaves nothing running,
/// and a showing overlay is never torn down by a refused capture.
@MainActor
final class FullDisplayCaptureSeamTests: XCTestCase {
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
        // xctest runs without an initialized NSApplication and the controller's
        // lifecycle talks to it, so create it here first.
        _ = NSApplication.shared
        fake = FakeCapture()
        fake.image = solid(width: 20, height: 10)
        history = CaptureHistory(capacity: 4)
        // A board of this test's own: a live drag session elsewhere keeps the
        // general pasteboard claimed by a file promise nobody will request,
        // and a read of it then waits for it (the stall the card tests measured).
        board = NSPasteboard(name: .init("stare.tests.full-display-seam"))
        board.clearContents()
        // The clipboard destination explicitly: `.standard` is the fresh
        // install's Downloads folder, and a delivery there would write files
        // instead of touching the board these assertions read.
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

    private func firstDisplayID() -> CGDirectDisplayID {
        let screen = NSScreen.screens[0]
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        return CGDirectDisplayID((screen.deviceDescription[key] as! NSNumber).uint32Value)
    }

    /// A display id no connected screen answers to.
    private func unknownDisplayID() -> CGDirectDisplayID {
        let used = Set(NSScreen.screens.compactMap(DisplayCanvas.displayID(of:)))
        for candidate in UInt32(1)... {
            let id = CGDirectDisplayID(candidate)
            if !used.contains(id) { return id }
        }
        fatalError("every display id is taken — impossible")
    }

    // MARK: (a) One call: one capture, one delivery

    func testAKnownDisplayCapturesOnceAndDeliversOnce() {
        controller.captureFullDisplay(displayID: firstDisplayID())

        XCTAssertEqual(fake.captureCount, 1, "one press is one capture — never two")
        XCTAssertEqual(history.entries.count, 1, "and one session-history entry")
        XCTAssertNotNil(board.data(forType: .png), "the delivery reached the clipboard tail")
        XCTAssertNotNil(board.data(forType: .tiff), "with the delivery's both-format rule")
        XCTAssertEqual(
            controller.captureCardsForTesting.openCards.count, 1,
            "the card the tail shows")
        XCTAssertFalse(controller.isActive, "the drawing mode is never entered")
        XCTAssertEqual(
            controller.interactiveCanvasCount, 0,
            "the canvases the capture armed are torn down — none leaked")
    }

    // MARK: (b) An unknown display leaves nothing running

    func testAnUnknownDisplayLeavesNothingRunning() {
        controller.captureFullDisplay(displayID: unknownDisplayID())

        XCTAssertEqual(fake.captureCount, 0, "nothing was captured")
        XCTAssertEqual(history.entries.count, 0, "nothing was delivered")
        XCTAssertNil(board.data(forType: .png), "the clipboard tail never ran")
        XCTAssertEqual(controller.captureCardsForTesting.openCards.count, 0, "no card")
        XCTAssertFalse(controller.isActive)
        XCTAssertEqual(controller.interactiveCanvasCount, 0, "no canvases were left armed")
    }

    // MARK: (c) A second call delivers once again — never twice per press

    func testASecondCallDeliversExactlyOncePerCall() {
        controller.captureFullDisplay(displayID: firstDisplayID())
        controller.captureFullDisplay(displayID: firstDisplayID())

        XCTAssertEqual(fake.captureCount, 2, "exactly one capture per call")
        XCTAssertEqual(history.entries.count, 2, "exactly one history entry per call")
        XCTAssertEqual(controller.interactiveCanvasCount, 0, "and no canvases leak across calls")
    }

    // MARK: (d) A showing overlay is never torn down by a refused call

    func testCallingWhileTheOverlayIsShowingLeavesThatOverlayAlone() {
        controller.activate()
        XCTAssertTrue(controller.isActive, "the drawing mode has to be up for this test")
        let canvasesBefore = controller.interactiveCanvasCount
        XCTAssertGreaterThan(canvasesBefore, 0, "activate built the drawing canvases")

        controller.captureFullDisplay(displayID: firstDisplayID())

        XCTAssertTrue(controller.isActive, "the refusal must not tear the overlay down")
        XCTAssertEqual(
            controller.interactiveCanvasCount, canvasesBefore,
            "the live canvases are exactly the ones activate built — untouched")
        XCTAssertEqual(history.entries.count, 0, "the refused call delivered nothing")
        XCTAssertNil(board.data(forType: .png), "and never reached the delivery tail")
    }

    // MARK: The shared permission gate still runs before any capture

    func testWithoutScreenRecordingPermissionNothingIsCapturedOrDelivered() {
        fake.hasPermission = false

        controller.captureFullDisplay(displayID: firstDisplayID())

        XCTAssertEqual(
            fake.captureCount, 0,
            "the gate in composedOverlayMarks runs before the service is asked")
        XCTAssertEqual(history.entries.count, 0, "no capture, no delivery")
        XCTAssertNil(board.data(forType: .png), "nothing reached the clipboard")
        XCTAssertFalse(controller.isActive)
        XCTAssertEqual(controller.interactiveCanvasCount, 0, "and nothing leaked")
    }
}

/// The same in-memory store the settings render tests use, so the model never
/// touches the user's real preferences.
private final class InMemoryPreferenceStore: PreferenceStore {
    private var values: [String: Any] = [:]
    func object(forKey key: String) -> Any? { values[key] }
    func set(_ value: Any?, forKey key: String) { values[key] = value }
}
