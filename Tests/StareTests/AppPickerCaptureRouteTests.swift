import AppKit
import XCTest

@testable import Stare
import StareCore

/// T4 (capture-hotkeys S3): the ⌘⇧2 app-picker route with an INJECTED set of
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
        picker.pollTickClock = { 0 }

        picker.pointerMoved(at: CGPoint(x: 100, y: 100))
        XCTAssertEqual(picker.highlighted?.windowID, 81, "Stare itself is never offered")
        injectWindows([otherWindow(80, bounds: CGRect(x: 0, y: 0, width: 500, height: 500),
                                   ownerPID: ProcessInfo.processInfo.processIdentifier)])
        // The pointer has not moved, so the throttled poll (R3-005) skips the
        // 60 Hz ticks — but the idle staleness tick bounds how long the ring
        // can stay stale: the next read drops the vanished window.
        picker.pollTickClock = { AppPickerPointerPoll.idleReenumerationInterval }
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

    // MARK: (c2) B11 (T12): the pixels are asked for BEFORE the picker leaves
    // the screen, and the picker is gone by the time anything is delivered

    func testTheClickAsksForThePixelsWhileTheAppPickerIsShownAndClosesItByDelivery() throws {
        // On the installed build a picker click ran both panels' synchronous
        // orderOut BEFORE the capture even started (L5 fixed the attribution:
        // the close itself is cheap, but it stood between the click and the
        // pixels). The panels are Stare's own windows and the capture already
        // excludes them by PID (`ScreenContent.excludesOwnWindow`), so that
        // wait protected no pixel — T12 moves the close to the capture seam:
        // pixels → picker gone → delivery. The probe is the direct read:
        // what the capture client sees of the picker at pixel-ask time.
        let windowBounds = CGRect(x: 40, y: 60, width: 300, height: 200)
        pressOneWindow(bounds: windowBounds)
        let picker = try XCTUnwrap(controller.appPickerController)
        weak var controllerRef = controller
        fake.whenCapturing = { controllerRef?.appPickerController?.isShowing ?? false }

        picker.click(at: CGPoint(x: 150, y: 150))

        XCTAssertEqual(fake.observedAtCapture, true,
                       "B11 (T12): the pixels are asked for while the app picker's panels are still on screen — "
                       + "the close-first rule ran orderOut before any pixel was asked for, "
                       + "and excluded own windows protect nothing in that wait")
        XCTAssertEqual(fake.capturedDisplayIDs, [realDisplayID()],
                       "the delivered pixels are the one capture, unchanged by the new order")
        let delivered = try XCTUnwrap(history.entries.first?.image)
        XCTAssertEqual(CGSize(width: delivered.width, height: delivered.height),
                       CGSize(width: windowBounds.width, height: windowBounds.height),
                       "the delivered image is unchanged: the WINDOW's rect, exactly the old tail produced")
        XCTAssertTrue(picker.isClosed,
                      "by delivery time the picker is gone — the card never shows under the picker")
        XCTAssertEqual(history.entries.count, 1, "one click is one history entry, as before")
        XCTAssertNotNil(board.data(forType: .png), "the clipboard tail still ran")
        XCTAssertEqual(controller.captureCardsForTesting.openCards.count, 1, "the card the tail shows")
        XCTAssertNil(controller.appPickerController, "no stale picker reference is left behind")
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

    // MARK: (g) A click while an overlay surface is up says why (R3-001/R3-002)

    func testAClickWhileASurfaceIsShowingSurfacesTheRefusalAndLeavesNothingBehind() throws {
        // The review's scenario: the picker is up, and an overlay surface is
        // opened OVER it. The next ring click used to die in silence — the
        // picker vanished and no capture, no card, no message ever came.
        pressOneWindow(bounds: CGRect(x: 20, y: 30, width: 300, height: 200))
        let picker = try XCTUnwrap(controller.appPickerController)
        controller.activate()
        XCTAssertTrue(controller.isActive, "an overlay surface is now showing over the picker")
        var refusal: String?
        controller.showCaptureRefusal = { refusal = $0 }

        picker.click(at: CGPoint(x: 150, y: 150))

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
                      "the picker closed itself with its own click rule — never a picker left over a live surface")
        XCTAssertNil(controller.appPickerController, "no stale picker reference is left behind")
        XCTAssertTrue(controller.isActive, "the live surface is exactly the one activate built")
        XCTAssertEqual(controller.interactiveCanvasCount, controller.selfTestViews.count,
                       "no canvases were added or torn down by the refused click")
    }

    // MARK: (h) A ring whose target cannot be built says why (R3-004)

    func testAClickOnARingWhoseTargetCannotBeBuiltSaysWhyInsteadOfDyingSilently() throws {
        // A visible highlight ring was a promise the click could not keep:
        // the target build fails (no display holds the window's bounds),
        // and the click used to return with nothing said. Now: the ring the
        // click could not keep is dropped, the picker says why with the
        // same refusal vocabulary the delivery tail uses, and the picker
        // stays up exactly as a click over nothing eligible does.
        pressOneWindow(bounds: CGRect(x: 20, y: 30, width: 300, height: 200))
        let picker = try XCTUnwrap(controller.appPickerController)
        picker.pointerMoved(at: CGPoint(x: 150, y: 150))
        XCTAssertNotNil(picker.highlighted, "the ring is showing — the promise the click would break")
        controller.appPickerTargetBuilder = { _ in nil }

        picker.click(at: CGPoint(x: 150, y: 150))

        XCTAssertEqual(fake.capturedDisplayIDs, [], "nothing was captured")
        XCTAssertEqual(history.entries.count, 0, "nothing was recorded")
        XCTAssertNil(board.data(forType: .png), "the delivery tail never ran")
        XCTAssertEqual(controller.captureCardsForTesting.openCards.count, 0, "no card appeared")
        XCTAssertNil(picker.highlighted, "the ring the click could not keep is down")
        XCTAssertEqual(
            picker.refusalMessage, OverlayController.unbuildableTargetRefusal,
            "the picker said why — no more silence")
        XCTAssertTrue(picker.isShowing, "nothing was captured or cancelled: the picker stays up, as a click over nothing eligible does")
        XCTAssertFalse(picker.isClosed)
        XCTAssertFalse(controller.isActive, "no drawing session was ever entered")
    }

    // MARK: (i) The pointer poll does not re-enumerate uselessly (R3-005)

    func testThePointerPollSkipsEnumerationWhileNothingThePointerCanChangeHappened() throws {
        var enumerations = 0
        let candidates = [otherWindow(77, bounds: CGRect(x: 20, y: 30, width: 300, height: 200))]
        controller.appPickerWindows = { enumerations += 1; return candidates }
        AppDelegate.hotkeyHandlers(overlay: controller)[.captureApp]?()
        let picker = try XCTUnwrap(controller.appPickerController)
        let atPress = enumerations
        XCTAssertGreaterThanOrEqual(
            atPress, 1, "the press's own eligibility probe read the list once")
        // A frozen clock, so the runs between steps cannot depend on real
        // time. The pointer stands inside the highlighted window.
        picker.pollTickClock = { 10 }
        let point = CGPoint(x: 150, y: 150)

        picker.pointerMoved(at: point)
        let afterFirstMove = enumerations
        XCTAssertEqual(afterFirstMove, atPress + 1, "the first tick enumerates: the answer does not exist yet")

        for _ in 0..<120 { picker.pointerMoved(at: point) }  // two seconds of 60 Hz ticks
        XCTAssertEqual(
            enumerations, afterFirstMove,
            "a pointer settled inside its highlight re-enumerates none of the 60 Hz ticks")
        XCTAssertNotNil(picker.highlighted, "the highlight survives the skipped ticks")

        picker.pollTickClock = { 100 }
        picker.pointerMoved(at: point)
        XCTAssertEqual(
            enumerations, afterFirstMove + 1,
            "the idle staleness tick re-enumerates a settled pointer")

        picker.pointerMoved(at: CGPoint(x: 700, y: 700))
        XCTAssertEqual(
            enumerations, afterFirstMove + 2,
            "real movement re-enumerates at once")
        XCTAssertNil(picker.highlighted, "and the highlight stays honest after it")
    }
    // MARK: (i) S8: the highlight ring follows the window's own rounded corners

    func testTheHighlightBorderFollowsTheWindowsOwnRoundedCorners() {
        // S8/L20: the blue border reads as the window's own outline — the
        // same rounded corners a standard AppKit window carries — and never
        // a square rectangle drawn around it.
        let windowRect = CGRect(x: 20, y: 30, width: 300, height: 200)

        let path = AppPickerWindowShape.borderPath(for: windowRect)

        var hasCurve = false
        for index in 0..<path.elementCount {
            if case .curveTo = path.element(at: index) { hasCurve = true }
        }
        XCTAssertTrue(
            hasCurve,
            "the border path carries the window's rounded corners — it is not a square")
        XCTAssertEqual(
            path.lineWidth, AppPickerWindowShape.borderWidth,
            "the border keeps the ring's own width")
        for (value, edge) in [
            (path.bounds.minX, windowRect.minX), (path.bounds.maxX, windowRect.maxX),
            (path.bounds.minY, windowRect.minY), (path.bounds.maxY, windowRect.maxY),
        ] {
            XCTAssertEqual(
                value, edge, accuracy: 1.5,
                "the ring sits just inside the window's own rect (arc control points included)")
        }
    }

    func testTheRoundedBorderClampsToATinyWindowInsteadOfBreaking() {
        let path = AppPickerWindowShape.borderPath(for: CGRect(x: 0, y: 0, width: 6, height: 4))

        XCTAssertNotNil(path, "a window narrower than the corner radius still gets its ring")
    }

    func testTheDocumentedStandardWindowCornerRadiusIsPinneInOnePlace() {
        // macOS publishes no API for a window's own corner radius; the one
        // documented constant claims the standard windows' 10 pt (macOS 11+).
        // Correct it here AND in its test when a measurement improves it.
        XCTAssertEqual(AppPickerWindowShape.standardWindowCornerRadius, 10)
    }

    // MARK: (i2) S14: the wash is clipped to the rounded border path

    /// S14 (T11, L25): the dimmed wash is painted through the SAME rounded
    /// path the border traces — one path, one shape decision — so no square
    /// corner of wash shows outside the ring («el backdrop se pasa de los
    /// bordes y parece un mal recorte»).
    func testTheHighlightWashPathIsTheBorderPathExactly() {
        let windowRect = CGRect(x: 20, y: 30, width: 300, height: 200)

        let wash = AppPickerWindowShape.washPath(for: windowRect)
        let border = AppPickerWindowShape.borderPath(for: windowRect)

        XCTAssertEqual(
            wash.bounds.minX, border.bounds.minX, accuracy: 0.01,
            "the wash's outline IS the border's outline — one path, one shape")
        XCTAssertEqual(
            wash.bounds.minY, border.bounds.minY, accuracy: 0.01)
        XCTAssertEqual(
            wash.bounds.width, border.bounds.width, accuracy: 0.01)
        XCTAssertEqual(
            wash.bounds.height, border.bounds.height, accuracy: 0.01)
        var hasCurve = false
        for index in 0..<wash.elementCount {
            if case .curveTo = wash.element(at: index) { hasCurve = true }
        }
        XCTAssertTrue(
            hasCurve,
            "the wash path carries the window's rounded corners, not a square rect")
    }

    /// The wash can never escape a window's rect's rounded corners: the
    /// path's corner behaviour equals the border's, so a pixel outside the
    /// ring is also outside the clip (verified structurally — the two paths
    /// are the same construction for the same rect).
    func testTheHighlightWashPathNeverExceedsTheBorderPath() {
        for rect in [
            CGRect(x: 0, y: 0, width: 300, height: 200),
            CGRect(x: 10, y: 10, width: 40, height: 20),
            CGRect(x: 100, y: 100, width: 1600, height: 900),
        ] {
            let wash = AppPickerWindowShape.washPath(for: rect).bounds
            let border = AppPickerWindowShape.borderPath(for: rect).bounds
            XCTAssertEqual(wash.minX, border.minX, accuracy: 0.01)
            XCTAssertEqual(wash.minY, border.minY, accuracy: 0.01,
                           "the wash is clipped to the ring's own path for every rect")
            XCTAssertEqual(wash.width, border.width, accuracy: 0.01)
            XCTAssertEqual(wash.height, border.height, accuracy: 0.01)
        }
    }

    /// The clip's reach: a view-level render asserts the WASH paints inside
    /// the rounded ring's bounds — the wash's painted extent never exceeds
    /// the highlight's own rect (the pixels are the clip's own proof, not
    /// an eyeball check: the painted bitmap is read as data).
    func testTheHighlightWashPaintedExtentStaysInsideTheHighlightRect() throws {
        pressOneWindow(bounds: CGRect(x: 60, y: 60, width: 280, height: 180))
        let picker = try! XCTUnwrap(controller.appPickerController)
        picker.pointerMoved(at: CGPoint(x: 200, y: 150))
        let view = try! XCTUnwrap(picker.contentViewsForTesting().first)

        let rep = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 400, pixelsHigh: 300,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        view.cacheDisplay(in: NSRect(x: 0, y: 0, width: 400, height: 300), to: rep)

        // The highlighted window occupies AppKit-local y (300 - 60-180)..(300-60)
        // = 60..240 in the render's top-left pixels; the wash's dark pixels
        // must sit inside the ring's rounded corners: no dark pixel above
        // the highlight rect's TOP minus the radius, outside the corner arc.
        let radius = AppPickerWindowShape.standardWindowCornerRadius
        let topPx = 300 - 240   // render y of the window's AppKit top edge
        // The probe reads the corner box around the ring's top-left arc: a
        // square wash paints the box's outer corner dark; a clipped one
        // leaves the arc's outside untouched (white, 1.0). The probe counts
        // pixels in the WASH's own density band (0.75..0.95 — dimmer than
        // the untouched surface, lighter than the ring's stroke) that sit
        // outside the arc: those pixels can only be wash remnants.
        let radiusInt = Int(radius)
        let scan = radiusInt + 2
        // The path is inset by 1 (the ring's seat, `borderPath`), so the
        // arc's centre sits at (left+1+r, top+1+r) in TOP-LEFT pixels.
        let centre = (x: 60 + 1 + radiusInt, y: topPx + 1 + radiusInt)
        var outsideCorner = 0
        for py in topPx..<(topPx + scan) {
            for px in 60..<(60 + scan) {
                let ddx = Double(centre.x - px), ddy = Double(centre.y - py)
                let insideArc = ddx * ddx + ddy * ddy <= Double(radiusInt * radiusInt)
                if !insideArc {
                    let c = rep.colorAt(x: px, y: py)!
                    let lum = c.brightnessComponent
                    if lum < 0.95 && lum > 0.75 { outsideCorner += 1 }
                }
            }
        }
        XCTAssertEqual(
            outsideCorner, 0,
            "no wash pixels outside the ring's arc — the wash is clipped to the border's path")
    }

    // MARK: (j) S10: the app highlight carries the shared hover

    func testTheAppHighlightCarriesTheCaptureHoverOnTheWindowUnderThePointer() {
        pressOneWindow(bounds: CGRect(x: 20, y: 30, width: 300, height: 200))
        let picker = try! XCTUnwrap(controller.appPickerController)
        picker.pointerMoved(at: CGPoint(x: 150, y: 100))
        XCTAssertNotNil(picker.highlighted, "the window under the pointer is highlighted")

        let carrying = picker.contentViewsForTesting().first { !$0.hoverView.isHidden }
        let hover = try! XCTUnwrap(carrying?.hoverView,
                                   "the highlight carries its hover (S10)")

        XCTAssertEqual(hover.hoverText, PickerHoverView.text,
                       "S10: the app picker's hover is the same hover, the same text")
        XCTAssertTrue(carrying!.bounds.contains(hover.frame),
                      "the pill sits on the window it describes, never outside it")
    }

    func testTheAppHoverLeavesWhenTheHighlightDoes() {
        pressOneWindow(bounds: CGRect(x: 20, y: 30, width: 300, height: 200))
        let picker = try! XCTUnwrap(controller.appPickerController)
        picker.pointerMoved(at: CGPoint(x: 150, y: 100))
        XCTAssertNotNil(picker.highlighted)

        picker.pointerMoved(at: CGPoint(x: 700, y: 700))

        XCTAssertNil(picker.highlighted, "a point over no eligible window clears the highlight")
        XCTAssertTrue(
            picker.contentViewsForTesting().allSatisfy { $0.hoverView.isHidden },
            "and the hover leaves with it")
    }
}

/// The same in-memory store the display-picker route tests use, so the model
/// never touches the user's real preferences.
private final class InMemoryPreferenceStore: PreferenceStore {
    private var values: [String: Any] = [:]
    func object(forKey key: String) -> Any? { values[key] }
    func set(_ value: Any?, forKey key: String) { values[key] = value }
}
