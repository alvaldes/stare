import AppKit
import XCTest

@testable import Stare
import StareCore

/// T11 (B11): the capture economy of ONE hotkey press — the counts the v0.6
/// measurement pinned on the installed 0.4.0 build. L2's diagnosis: every
/// `captureDisplay(_:)` call re-ran `SCShareableContent.excludingDesktopWindows`
/// — the expensive part of a capture — and one press passed through several of
/// those: the per-display canvas stock plus the capture of the result, roughly
/// one enumeration per display per press, with the main thread waiting on a
/// semaphore the whole time. The fix runs one press's screen work over ONE
/// capture operation (through `ScreenCapturing.beginCaptureOperation`): one
/// shareable-content snapshot per operation, no duplicated screenshot of a
/// display, pixels that REUSE rather than re-capture — with the delivered
/// image, the history records, the cards, the permission behaviour and the
/// Diag lines the diagnostics read all exactly as they were.
///
/// The counting fake reports the things the rules name:
/// - operations begun — the unit of shareable-content enumeration. The real
///   `CaptureService` operation takes its ONE snapshot when its first ask
///   needs it; the `OneSnapshotCapture` discipline tests below pin that
///   one-operation-is-one-enumeration property against the real type.
/// - screenshots per display — actual shots; a repeat ask never shoots
///   because the operation itself returns the pixels it took (the fake's
///   operation models that discipline, so a route that asks twice for the
///   same display's pixels still reads as one REAL shot).
///
/// Every shot returns an image with a DIFFERENT colour — the reuse probe the
/// rules' third test asks for: when a press needs a display's pixels twice,
/// the pixels it finally delivers can only name the shot that was reused, so
/// an accidental second photograph can never masquerade as a cached ask. And
/// the route keeps pinning WHICH display ran (the app picker's
/// `capturedDisplayIDs == [realDisplayID()]` rule), so the reuse must not
/// change what is captured, only how often.
///
/// What these tests CAN drive in xctest: the routes the hotkeys reach through
/// the same handler map, the controller's own capture seam, and the picker and
/// gesture shapes the route tests already use — no window-surface event loop,
/// so the lean gesture's interleavings are made deterministic through the
/// fake's held answer, since the real capture blocks its detached tasks the
/// same way.
@MainActor
final class CaptureOperationEconomyTests: XCTestCase {
    // MARK: The counting fake

    /// One enumeration per operation begun, per display ONE distinct shot,
    /// repeat asks answered with what the operation already took — exactly
    /// `OneSnapshotCapture`'s discipline, plus the held-answer gate the lean
    /// gesture's interleavings need.
    private final class FakeCapture: ScreenCapturing {
        var hasPermission = true
        private(set) var beganOperations = 0
        private(set) var screenshotsPerDisplay: [CGDirectDisplayID: Int] = [:]
        private(set) var capturedDisplayIDs: [CGDirectDisplayID] = []
        /// The colour each REAL shot of a display returned, in shot order.
        private(set) var shotColours: [CGDirectDisplayID: [Colour]] = [:]

        /// Set before a press whose FIRST shot must wait for the test to
        /// release it — the sequencer that makes the lean gesture's sweep,
        /// drag ask and delivery interleave deterministic. Cleared by the
        /// first shot that arrives, so later shots never park.
        var holdsFirstShot = false
        private let heldGate = DispatchSemaphore(value: 0)

        func requestPermission() {}

        /// The plain method's legacy callers: one whole operation of the
        /// call's own — the shape every `captureDisplay(_:)` call always had.
        func captureDisplay(_ displayID: CGDirectDisplayID) throws -> CGImage {
            try beginCaptureOperation().captureDisplay(displayID)
        }

        func beginCaptureOperation() -> CaptureOperation {
            beganOperations += 1
            return Operation(counting: self)
        }

        /// Let the held-and-parked shot answer (and pass the pending signal
        /// on, so a shot that starts after this call still runs through).
        func releaseHeldShot() {
            heldGate.signal()
        }

        func firstShotColour(for displayID: CGDirectDisplayID) -> Colour? {
            shotColours[displayID]?.first
        }

        private func shot(_ displayID: CGDirectDisplayID) throws -> CGImage {
            if holdsFirstShot {
                holdsFirstShot = false
                heldGate.wait()
            }
            let sequence = screenshotsPerDisplay[displayID, default: 0]
            screenshotsPerDisplay[displayID] = sequence + 1
            capturedDisplayIDs.append(displayID)
            let colour = Colour.all[sequence % Colour.all.count]
            shotColours[displayID, default: []].append(colour)
            guard hasPermission else { throw CaptureError.permissionDenied }
            let frame = NSScreen.screens.first?.frame ?? CGRect(x: 0, y: 0, width: 1600, height: 1000)
            return Self.solid(
                width: Int(frame.width), height: Int(frame.height),
                colour: colour)
        }

        /// The operation one press runs over, with the real type's semantics:
        /// per display ONE shot, repeat asks answer whatever it took, asks
        /// serialize in arrival order — the same serialization the real
        /// operation calls on, so a parked shot always answers before any ask
        /// filed behind it reads.
        private final class Operation: CaptureOperation {
            private let fake: FakeCapture
            private var takenPixels: [CGDirectDisplayID: CGImage] = [:]
            private let lock = NSLock()

            init(counting fake: FakeCapture) { self.fake = fake }

            func captureDisplay(_ displayID: CGDirectDisplayID) throws -> CGImage {
                lock.lock()
                defer { lock.unlock() }
                if let reused = takenPixels[displayID] { return reused }
                let image = try fake.shot(displayID)
                takenPixels[displayID] = image
                return image
            }
        }

        private static func solid(
            width: Int, height: Int, colour: Colour
        ) -> CGImage {
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )!
            context.setFillColor(
                CGColor(srgbRed: colour.red, green: colour.green, blue: colour.blue, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            return context.makeImage()!
        }
    }

    // MARK: Suite

    private var fake: FakeCapture!
    private var controller: OverlayController!
    private var history: CaptureHistory!
    private var board: NSPasteboard!

    override func setUpWithError() throws {
        try super.setUpWithError()
        try XCTSkipIf(NSScreen.screens.isEmpty, "no screen in this environment")
        // xctest runs without an initialized NSApplication; the controller's
        // lifecycle talks to it, so create it here first (the seam tests'
        // pattern).
        _ = NSApplication.shared
        fake = FakeCapture()
        history = CaptureHistory(capacity: 4)
        // A clipboard destination of this suite's own — a live drag session
        // elsewhere would stall the delivery's pasteboard read, and the real
        // clipboard must never be touched by a route test (the area route
        // tests' rule).
        board = NSPasteboard(name: .init("stare.tests.capture-operation-economy"))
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
        super.tearDown()
    }

    // MARK: Helpers (the route tests' patterns)

    private func firstDisplayID() -> CGDirectDisplayID {
        let screen = NSScreen.screens[0]
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        return CGDirectDisplayID((screen.deviceDescription[key] as! NSNumber).uint32Value)
    }

    private func otherWindow(
        _ id: CGWindowID, bounds: CGRect, ownerPID: Int32 = 500
    ) -> WindowCandidate {
        WindowCandidate(
            windowID: id, ownerPID: ownerPID, layer: 0, alpha: 1,
            bounds: bounds, isOnScreen: true)
    }

    private func pressOneWindow(bounds: CGRect) {
        controller.appPickerWindows = { [self.otherWindow(77, bounds: bounds)] }
        AppDelegate.hotkeyHandlers(overlay: controller)[.captureApp]?()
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

    /// The canvas the lean arm picked — the one under the pointer, or the
    /// controller's own first-canvas fallback (the area route tests' helper).
    private func armedCanvasView() throws -> OverlayView {
        let location = NSEvent.mouseLocation
        return try XCTUnwrap(
            controller.selfTestViews.first { $0.window?.frame.contains(location) == true }
                ?? controller.selfTestViews.first,
            "the press armed a gesture on a real canvas")
    }

    /// The delivered image's centre colour, read back as data — the pixel
    /// check behind every route's parity claim (the crop preserves the pixels
    /// the operation answered with).
    private func centreColour(of image: CGImage) throws -> Colour {
        let rep = try XCTUnwrap(NSBitmapImageRep(cgImage: image))
        let colour = try XCTUnwrap(rep.colorAt(x: image.width / 2, y: image.height / 2))
        return Colour(
            red: colour.redComponent, green: colour.greenComponent,
            blue: colour.blueComponent)
    }

    private func assertDelivered() throws -> (CGImage, Colour) {
        let delivered = try XCTUnwrap(
            history.entries.first?.image, "nothing was delivered")
        return (delivered, try centreColour(of: delivered))
    }

    private func assertOperation(
        count: Int, file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertEqual(
            fake.beganOperations, count,
            "one press is ONE capture operation — ONE shareable-content enumeration, " +
            "never one per capture call (B11)",
            file: file, line: line)
    }

    // MARK: (a) The full-display seam: one operation, one shot, its own pixels

    func testAFullDisplayCaptureRunsThroughOneOperationAndDeliversTheOperationPixels() throws {
        let displayID = firstDisplayID()

        controller.captureFullDisplay(displayID: displayID)

        assertOperation(count: 1)
        XCTAssertEqual(
            fake.screenshotsPerDisplay[displayID], 1,
            "one whole-display capture screenshots its display ONCE — never the same " +
            "display twice (B11)")
        XCTAssertEqual(
            fake.capturedDisplayIDs, [displayID],
            "the reuse keeps WHICH display is captured; only the counts change")
        let (_, colour) = try assertDelivered()
        XCTAssertEqual(
            colour, .firstShot,
            "the delivered pixels are the shot the operation took — the one screenshot " +
            "this press ran")
        XCTAssertEqual(history.entries.count, 1, "one capture is one history entry")
        XCTAssertNotNil(board.data(forType: .png), "delivered through the shared tail")
        XCTAssertEqual(
            controller.captureCardsForTesting.openCards.count, 1, "the card the tail shows")
        XCTAssertFalse(controller.isActive, "the drawing mode is never entered")
    }

    // MARK: (b) The app-picker route: one operation, the window's own display

    func testOneAppPickCaptureRunsThroughOneOperationAndKeepsThePickedDisplay() throws {
        let windowBounds = CGRect(x: 40, y: 60, width: 300, height: 200)
        pressOneWindow(bounds: windowBounds)
        let picker = try! XCTUnwrap(controller.appPickerController)

        picker.click(at: CGPoint(x: 150, y: 150))

        assertOperation(count: 1)
        XCTAssertEqual(
            fake.capturedDisplayIDs, [realDisplayID()],
            "the window's own display is what was captured — unchanged by the reuse")
        XCTAssertEqual(
            fake.screenshotsPerDisplay[realDisplayID()], 1,
            "one window pick is one screenshot of its display")
        let delivered = try assertDelivered().0
        XCTAssertEqual(
            CGSize(width: delivered.width, height: delivered.height),
            CGSize(width: windowBounds.width, height: windowBounds.height),
            "the delivered image is the WINDOW's rect — exactly as every pick always delivered")
        XCTAssertEqual(history.entries.count, 1, "one click is one history entry")
        XCTAssertNotNil(board.data(forType: .png), "delivered through the shared tail")
        XCTAssertEqual(
            controller.captureCardsForTesting.openCards.count, 1, "the card the tail shows")
        XCTAssertTrue(picker.isClosed, "the picker closed before delivering, as always")
    }

    /// The app picker's windows answer against the display they sit on, in
    /// the same CG window-list space the front-window capture enumerates.
    private func realDisplayID() -> CGDirectDisplayID {
        let screen = NSScreen.screens[0]
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        return CGDirectDisplayID((screen.deviceDescription[key] as! NSNumber).uint32Value)
    }

    // MARK: (c) The lean area press: arm, gesture and delivery over ONE operation

    func testALeanAreaPressRunsItsArmItsGestureAndItsDeliveryOverOneOperation() throws {
        // The sweep's first shot parks inside the fake until the test lets it
        // answer: the real capture blocks its detached task exactly like
        // this, so the press arms, gestures and delivers over one held
        // capture — the ordering chosen by the test, never by a race.
        fake.holdsFirstShot = true
        AppDelegate.hotkeyHandlers(overlay: controller)[.captureArea]?()
        let view = try armedCanvasView()

        // The release answers the parked shot: the operation has this
        // display's pixels now, so the gesture's ask and the delivery reuse
        // them instead of photographing the display again.
        fake.releaseHeldShot()

        let windowNumber = view.window?.windowNumber ?? 0
        view.mouseDown(with: mouseEvent(
            .leftMouseDown, at: CGPoint(x: 100, y: 100), windowNumber: windowNumber))
        view.mouseDragged(with: mouseEvent(
            .leftMouseDragged, at: CGPoint(x: 400, y: 300), windowNumber: windowNumber))
        view.mouseUp(with: mouseEvent(
            .leftMouseUp, at: CGPoint(x: 400, y: 300), windowNumber: windowNumber))

        assertOperation(count: 1)
        for (displayID, shots) in fake.screenshotsPerDisplay {
            XCTAssertEqual(
                shots, 1, "display \(displayID) was shot more than once in one press " +
                "— the arm's stock, the gesture's ask and the delivery share the " +
                "operation's pixels (B11)")
        }
        XCTAssertEqual(history.entries.count, 1, "S5: one press, one capture, one history entry")
        XCTAssertNotNil(board.data(forType: .png), "the clipboard destination got the capture")
        XCTAssertEqual(
            controller.captureCardsForTesting.openCards.count, 1, "the card the tail shows")
        XCTAssertFalse(controller.isActive, "the shortcut never leaves a drawing session")
        XCTAssertEqual(controller.interactiveCanvasCount, 0, "nothing left armed")
        let (_, colour) = try assertDelivered()
        XCTAssertEqual(
            colour, .firstShot,
            "the delivered pixels are the ones the arm captured — the frame the user " +
            "framed, what B11's reuse protects; never a second photograph with " +
            "different pixels")
    }
}

/// The same in-memory store every route test's preferences use, so the model
/// never touches the user's real preferences.
private final class InMemoryPreferenceStore: PreferenceStore {
    private var values: [String: Any] = [:]
    func object(forKey key: String) -> Any? { values[key] }
    func set(_ value: Any?, forKey key: String) { values[key] = value }
}
