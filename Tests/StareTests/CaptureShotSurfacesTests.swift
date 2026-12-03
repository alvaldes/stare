import AppKit
import XCTest

@testable import Stare
import StareCore

/// R6b (the owner's L7, after build 10): "no quiero que se muestre en la
/// captura ni la card ni el historial. para el historial solo cerrarlo cuando
/// se presione para crear una captura. y para la card ocultarla mientras se
/// hace la captura y volver a mostrarla cuando se tome la captura" — the
/// capture card and the capture-history panel leave the shot. Everything else
/// of Stare keeps riding into the pixels exactly as B6 landed that rule
/// (715f690): the editor, the board, the pinned images, the toolbar.
@MainActor
final class CaptureShotSurfacesTests: XCTestCase {
    private final class FakeCapture: ScreenCapturing {
        var hasPermission = true
        private(set) var captureCount = 0
        var image: CGImage?
        /// What the route wants to observe at the exact moment the pixels are
        /// asked for (the picker tests' probe): the shot-surface state R6b
        /// governs — the cards visible and the history showing, or not.
        var whenCapturing: (() -> Void)?
        func requestPermission() {}
        func captureDisplay(_ displayID: CGDirectDisplayID) throws -> CGImage {
            captureCount += 1
            whenCapturing?()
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
        // lifecycle talks to it, so create it here first (the seam tests' pattern).
        _ = NSApplication.shared
        fake = FakeCapture()
        fake.image = solid(width: 20, height: 10)
        history = CaptureHistory(capacity: 4)
        // A board of this test's own (the seam tests' reason: a live drag
        // session elsewhere would stall the delivery's pasteboard read).
        board = NSPasteboard(name: .init("stare.tests.shot-surfaces"))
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
            for card in controller.captureCardsForTesting.openCards {
                controller.captureCardsForTesting.dismiss(card)
            }
            controller.captureHistoryPanel.hide()
        }
        controller = nil
        fake = nil
        history = nil
        board = nil
        // The controller's pins float through the one shared coordinator; the
        // close bypasses the fade, so teardown is the same synchronous step it
        // is in the pinned-window tests.
        PinnedImageCoordinator.shared.closeAll()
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

    private var realDisplayID: CGDirectDisplayID {
        let screen = NSScreen.screens[0]
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        return CGDirectDisplayID((screen.deviceDescription[key] as! NSNumber).uint32Value)
    }

    /// A capture-sized fixture for the cards.
    private func image() -> CGImage { solid(width: 1512, height: 982) }

    /// A card on the main screen, through the controller's own stack.
    @discardableResult
    private func openCard() -> CaptureCard {
        controller.captureCardsForTesting.show(image(), on: NSScreen.main)
        return controller.captureCardsForTesting.openCards.last!
    }

    private func openHistory() {
        controller.captureHistoryPanel.showPanel()
        XCTAssertTrue(controller.isCaptureHistoryVisible, "the strip the test stands on: the history is up")
    }

    // MARK: (1) The gesture's start takes both surfaces out of the shot

    func testACaptureGestureHidesTheCardAndClosesTheHistoryAtItsStart() {
        let card = openCard()
        openHistory()
        XCTAssertTrue(card.isVisible, "the strip the test stands on: the card is up")

        // The overlay's own hotkey: the capture gesture starts.
        controller.activate()

        XCTAssertFalse(card.isVisible, "R6b: the card hides while the capture gesture lasts")
        XCTAssertFalse(
            controller.isCaptureHistoryVisible,
            "R6b: the history closes when the press creates a capture")

        controller.deactivate(restoringFocus: false)

        XCTAssertTrue(card.isVisible, "R6b: the hidden card is back when the gesture leaves")
        XCTAssertFalse(
            controller.isCaptureHistoryVisible,
            "R6b: the history stays closed — its close is the press's own, not a mode of the gesture")
    }

    // MARK: (2) The shot: taken without the card or the history, both dealt
    // with at the tail

    func testTheShotIsTakenWithoutTheCardOrTheHistoryAndTheCardIsBackWhenItDelivers() {
        let card = openCard()
        openHistory()
        let stackCountAtStart = controller.captureCardsForTesting.openCards.count
        weak let controllerRef = controller
        var hiddenDuringTheShot: Bool?
        var historyDuringTheShot: Bool?
        fake.whenCapturing = {
            hiddenDuringTheShot = !card.isVisible
            historyDuringTheShot = controllerRef?.isCaptureHistoryVisible ?? true
        }

        controller.captureFullDisplay(displayID: realDisplayID)

        XCTAssertEqual(
            hiddenDuringTheShot, true,
            "the pixels are asked with the card already gone")
        XCTAssertEqual(
            historyDuringTheShot, false,
            "and with the history closed")
        XCTAssertTrue(card.isVisible, "the shot delivered: the card that was up is back")
        XCTAssertEqual(
            controller.captureCardsForTesting.openCards.count, stackCountAtStart + 1,
            "the capture's own card joined the stack")
        XCTAssertFalse(
            controller.isCaptureHistoryVisible,
            "and the history stays closed — the press closed it")
    }

    // MARK: (3) The focus hand-off the capture's own close parks

    func testTheCapturePressLeavesTheFocusHandoffToTheGesture() {
        openHistory()
        var focusRestores = 0
        controller.restorePreviousFrontmost = { focusRestores += 1 }

        controller.captureFullDisplay(displayID: realDisplayID)

        XCTAssertFalse(
            controller.isCaptureHistoryVisible,
            "the press closed the history")
        XCTAssertEqual(
            focusRestores, 0,
            "the capture's own close parks the history's focus hand-off: the gesture owns the "
                + "foreground (its remember/activate) and hands it back at its own exit — "
                + "a previous-app restore fired by the close would race the gesture's activation")
    }

    // MARK: (4) The picker's press: the surfaces are out before the choice,
    // and its Esc brings the cards back

    func testTheDisplayPickerPressHidesTheShotSurfacesAndItsEscRestoresTheCards() {
        let card = openCard()
        openHistory()
        injectDisplays([
            attached(realDisplayID, name: "Built-in", primary: true),
            attached(unknownDisplayID, name: "External", primary: false),
        ])

        AppDelegate.hotkeyHandlers(overlay: controller)[.captureFullDisplay]?()

        XCTAssertNotNil(controller.displayPickerController, "the chooser is up")
        XCTAssertFalse(card.isVisible, "the press hid the card before the choice")
        XCTAssertFalse(controller.isCaptureHistoryVisible, "and closed the history at the press")

        controller.displayPickerController?.cancel()

        XCTAssertTrue(card.isVisible, "Esc is an exit of the gesture: the card comes back")
        XCTAssertEqual(
            controller.captureCardsForTesting.cardsHiddenForCapture.count, 0,
            "the hold is released — nothing stays remembered behind a closed picker")
        XCTAssertFalse(
            controller.isCaptureHistoryVisible,
            "the history stays closed: the press was a capture press")
    }

    // MARK: (5) What comes back: kept open, where it was

    func testAKeptOpenCardComesBackKeptOpenWhereItWas() {
        let card = openCard()
        card.isKeptOpen = true
        let frameBefore = card.frame

        controller.activate()
        XCTAssertFalse(card.isVisible, "the gesture hid it like every card")
        controller.deactivate(restoringFocus: false)

        XCTAssertTrue(card.isVisible, "the card is back")
        XCTAssertTrue(card.isKeptOpen, "kept open comes back kept open")
        XCTAssertEqual(card.frame, frameBefore, "and where it was")
    }

    // MARK: (6) What does not come back: what is already gone

    func testACardClosedWhileHiddenNeverComesBack() {
        let card = openCard()
        controller.activate()
        XCTAssertFalse(card.isVisible)

        // Whatever takes the card out of the stack while it is hidden —
        // its own dismissal, a later capture's cap eviction — is a close
        // the restore may not undo.
        controller.captureCardsForTesting.dismiss(card)
        controller.deactivate(restoringFocus: false)

        XCTAssertFalse(
            controller.captureCardsForTesting.openCards.contains { $0 === card },
            "the stack no longer holds it")
        XCTAssertFalse(card.isVisible, "and the restore did not resurrect the window")
    }

    // MARK: (7) A capture that never becomes one: nothing stays hidden

    func testAFailedOneShotCaptureBringsTheCardsBack() {
        let card = openCard()
        fake.hasPermission = false

        controller.captureFullDisplay(displayID: realDisplayID)

        XCTAssertEqual(fake.captureCount, 0, "nothing was captured")
        XCTAssertTrue(card.isVisible, "no capture, no hold: the card is back")
        XCTAssertEqual(
            controller.captureCardsForTesting.cardsHiddenForCapture.count, 0,
            "and the hold is fully released")
    }

    // MARK: (8) The hidden card never expires behind the gesture's back

    func testTheHiddenCardsCountdownHoldsWhileTheCaptureRuns() {
        var now: TimeInterval = 100
        var closed = false
        let clockFiveSecondCard = CaptureCardView(
            image: image(), onOpen: {}, onClose: { closed = true }, clock: { now })

        now = 101
        clockFiveSecondCard.pauseCountdownForCapture()
        XCTAssertTrue(clockFiveSecondCard.isCountdownHeldForCapture, "the hold is on")

        // Twelve seconds later — the countdown would have been long gone.
        now = 113
        clockFiveSecondCard.resumeCountdownForCapture()
        XCTAssertFalse(closed, "the hidden card did not expire behind the capture's back")
        XCTAssertEqual(
            clockFiveSecondCard.countdownRing.shownFraction, 0.8, accuracy: 0.0001,
            "the 4 s it still had when it froze — not the floor, not nothing")
        XCTAssertFalse(clockFiveSecondCard.isCountdownHeldForCapture, "the hold is off")
    }

    // MARK: (9) The stack's own routes: exactly the visible, remembered once

    func testTheStackHidesAndRestoresExactlyTheVisibleCards() throws {
        try XCTSkipIf(NSScreen.main == nil, "needs a screen to place a card")
        let stack = CaptureCardController()
        stack.show(image(), on: NSScreen.main)
        let first = try XCTUnwrap(stack.cards.last)
        stack.show(image(), on: NSScreen.main)
        let second = try XCTUnwrap(stack.cards.last)

        let hidden = stack.hideForCapture()
        XCTAssertEqual(Set(hidden.map(ObjectIdentifier.init)),
                       Set([ObjectIdentifier(first), ObjectIdentifier(second)]),
                       "both visible cards were remembered")
        XCTAssertTrue(stack.hideForCapture().isEmpty, "a second hold adds nothing")
        XCTAssertFalse(first.isVisible)
        XCTAssertFalse(second.isVisible)

        stack.dismiss(first)
        stack.restoreAfterCapture()

        XCTAssertTrue(second.isVisible, "the card that was up is back")
        XCTAssertFalse(stack.openCards.contains { $0 === first },
                       "the card that left while it was hidden stays gone")
        XCTAssertTrue(stack.cardsHiddenForCapture.isEmpty, "the collection is empty again")
    }

    // MARK: (9b) the AREA route with the history open (owner, build 11)

    /// The owner's report against build 11: the history closes with ⌘⇧1 and
    /// ⌘⇧2 but not with his rebound Capture Area (⌘⇧3). The route hides first
    /// and then refuses nothing, so the test asks the code directly whether the
    /// history survives that press.
    func testTheAreaRouteClosesAnOpenHistory() throws {
        controller.toggleCaptureHistory()
        XCTAssertTrue(controller.isCaptureHistoryVisible, "the strip the test stands on: the history is up")

        controller.beginAreaCaptureFromShortcut()

        XCTAssertFalse(
            controller.isCaptureHistoryVisible,
            "R6b: the area press closes the history it would photograph")
    }

    /// The bar, and the press that keeps it: with a mode up the AREA shortcut is
    /// REFUSED by contract (R3-003) — nothing is captured and nothing is hidden,
    /// because Stare never starts a shot over its own live session. The owner's
    /// "si aparece la barra" is therefore a press Stare did not take: ⌘⇧3 is
    /// macOS's own screenshot key, which it consumes first (v0.8 R8), so macOS
    /// photographed the screen — Stare's bar included.
    func testTheAreaShortcutIsRefusedWhileAModeIsUpSoNothingIsHidden() {
        controller.activate()
        XCTAssertTrue(controller.isToolbarShowing, "the strip the test stands on: the bar is up")

        controller.beginAreaCaptureFromShortcut()

        XCTAssertTrue(controller.isActive, "the mode is not disturbed by the refused press")
        XCTAssertTrue(
            controller.isToolbarShowing,
            "a refused press hides nothing: Stare never photographed over its own session")
    }

    // MARK: (10) R6b second round (L8): the floating bar and the pins leave the shot

    /// L8, owner's words: the drawing mode's floating bar — «la barra flotante
    /// del modo dibujo» — hides while the capture lasts and comes back when the
    /// capture is taken; the pinned images get the same treatment. The drawing
    /// mode's own S press (one capture tail, fresh pixels) is the seam where
    /// both surfaces actually stand in the frame today: the mode is up, the bar
    /// is up, and any pin the user keeps floats beside it.
    @discardableResult
    private func pinOneImage() -> PinnedImageWindow {
        controller.pinnedImages.pin(solid(width: 60, height: 40), on: NSScreen.main)
        return controller.pinnedImages.windows.last!
    }

    func testTheDrawingModeSCaptureAsksForPixelsWithTheBarAndThePinsOut() throws {
        controller.activate() // drawing mode: the bar is up, exactly as it always is
        XCTAssertTrue(controller.isToolbarShowing, "the strip the test stands on: the bar is up")
        XCTAssertTrue(controller.isActive, "the strip the test stands on: the drawing mode is up")
        let pin = pinOneImage()
        XCTAssertTrue(pin.isVisible, "the strip the test stands on: the pin is up")
        weak var controllerRef = controller
        var barDuringPixels: Bool?
        var pinDuringPixels: Bool?
        fake.whenCapturing = {
            barDuringPixels = controllerRef?.isToolbarShowing
            pinDuringPixels = pin.isVisible
        }

        // The in-mode S press: the whole-display capture tail with fresh pixels.
        controller.capture(displayID: try XCTUnwrap(activeCanvasDisplayID()), area: nil)

        XCTAssertEqual(
            barDuringPixels, false,
            "R6b second round: the pixels are asked with the floating bar out of the screen")
        XCTAssertEqual(
            pinDuringPixels, false,
            "and with the pinned images out as well")
        XCTAssertTrue(
            pin.isVisible,
            "the capture is taken: the pin it hid comes back")
        XCTAssertFalse(
            controller.isActive,
            "the shot ends the drawing mode — the bar goes with it, as drawing mode always kept")
        XCTAssertFalse(
            controller.isToolbarShowing,
            "the mode is gone: its bar goes with it, never held past it")
    }

    func testAFailedInModeCaptureBringsTheBarAndThePinsBackWhereTheyWere() throws {
        controller.activate()
        XCTAssertTrue(controller.isToolbarShowing, "the strip the test stands on: the bar is up")
        let pin = pinOneImage()
        XCTAssertTrue(pin.isVisible, "the strip the test stands on: the pin is up")
        fake.hasPermission = false

        // The press hid its surfaces before the pixels could be asked; the
        // permission refused: nothing is captured, so nothing stays hidden.
        controller.capture(displayID: try XCTUnwrap(controller.firstCanvasDisplayID), area: nil)

        XCTAssertTrue(controller.isActive, "the mode survives the refusal")
        XCTAssertTrue(
            controller.isToolbarShowing,
            "no capture, no hold: the bar is back while the mode stands")
        XCTAssertTrue(
            pin.isVisible,
            "no capture, no hold: the pin is back too")
    }

    /// The display id one of the canvases the ACTIVATION actually built
    /// answers to — the scope preference (“active display only”) can leave a
    /// canvas out of the list the pointer's screen alone names.
    private func activeCanvasDisplayID() -> CGDirectDisplayID? {
        controller.firstCanvasDisplayID
    }

    // MARK: The picker helpers (the picker route tests' makers)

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

    /// A display id no connected screen answers to (the seam tests' maker).
    private var unknownDisplayID: CGDirectDisplayID {
        let used = Set(NSScreen.screens.compactMap(DisplayCanvas.displayID(of:)))
        for candidate in UInt32(1)... {
            let id = CGDirectDisplayID(candidate)
            if !used.contains(id) { return id }
        }
        fatalError("every display id is taken — impossible")
    }

    // MARK: (11) The wait's acknowledgement is honest (R6b/L9, build 11)

    /// The owner's L9, measured here: the window server lists a panel for a
    /// quarter of a second after AppKit's own `orderOut` reports it hidden —
    /// because AppKit hands an order-out to the server on the main thread's
    /// NEXT run-loop turn, and the bounded poll that used to sit right behind
    /// the hide pinned the main thread in `usleep`, starving the very commit
    /// its polls kept waiting for. The wait could therefore never succeed
    /// and every press paid the full cap. The panel's close hid AppKit-side
    /// (candidate 2 moot: `hide(suppression…)` orderOuts plainly) and the
    /// number it waits on is the server's own (candidate 1 moot: the number
    /// survives `orderOut` unchanged in the probe).

    /// The witness the wait tests stand on: a 1×1, alpha-0 panel placed in
    /// the screen's visible corner — invisible to the eye, but very real to
    /// the window server, which keeps its number on the on-screen list the
    /// same way it kept the history sheet's through L9's timeout.
    private func waitProbePanel() -> NSPanel {
        let corner = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 100, height: 100)
        let probe = NSPanel(
            contentRect: CGRect(origin: corner.origin, size: CGSize(width: 8, height: 8)),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false)
        probe.level = SurfaceLevel.sheet
        probe.isOpaque = false
        probe.backgroundColor = .clear
        probe.hasShadow = false
        probe.hidesOnDeactivate = false
        probe.isReleasedWhenClosed = false
        probe.animationBehavior = .none
        probe.contentView = NSView(frame: CGRect(origin: .zero, size: CGSize(width: 8, height: 8)))
        probe.alphaValue = 0
        return probe
    }

    private func onScreenNumbers() -> Set<Int> {
        let info = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID
        ) as? [[String: Any]] ?? []
        return Set(info.compactMap { $0[kCGWindowNumber as String] as? Int })
    }

    /// The wait that cannot succeed does not leave the reader guessing (the
    /// L9 dishonesty, fixed): it names the numbers it waited for and the ones
    /// the server still listed when the cap ran out — and it never hangs: it
    /// returns at its cap.
    func testTheShotSurfaceWaitReportsTheNumbersItWaitedForAndTheOnesStillOnTheServer() throws {
        let probe = waitProbePanel()
        defer { probe.orderOut(nil) }
        probe.orderFrontRegardless()
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        XCTAssertTrue(
            onScreenNumbers().contains(probe.windowNumber),
            "the strip the test stands on: the witness window is on the server's list")
        var reports: [String] = []
        controller.shotSurfaceWaitReport = { reports.append($0) }

        let started = Date()
        controller.awaitWindowServerDrop(of: [probe], cap: 0.05)
        let elapsed = Date().timeIntervalSince(started)

        XCTAssertEqual(reports.count, 1, "the outlived cap named itself exactly once")
        XCTAssertTrue(
            reports.first?.contains("did not acknowledge") == true,
            "the report still says what happened when read at a glance")
        XCTAssertTrue(
            reports.first?.contains("waited=") == true
                && reports.first?.contains("still=") == true,
            "the report names both sides: what it waited for and what remained")
        XCTAssertTrue(
            reports.first?.contains(String(probe.windowNumber)) == true,
            "the report carries the witness's own window number, so the L9 reader can tell what stayed")
        XCTAssertLessThan(elapsed, 2.0, "a press never hangs on the wait — bounded even in a starved environment")
    }

    /// The truthful half: when the hide actually reached the server, the wait
    /// CONFIRMS the drop inside its cap — no 0.25 s burn, no report. The
    /// order-out's commit needs the main run loop (the measured cause of L9),
    /// so the wait drives those turns itself and succeeds in the first of
    /// them, exactly as the press that hides the history needs it to.
    func testTheShotSurfaceWaitConfirmsADropTheServerActuallyCarriedBeforeTheCapExpires() throws {
        let probe = waitProbePanel()
        defer { probe.orderOut(nil) }
        probe.orderFrontRegardless()
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        XCTAssertTrue(
            onScreenNumbers().contains(probe.windowNumber),
            "the strip the test stands on: the witness window is on the server's list")
        var reports: [String] = []
        controller.shotSurfaceWaitReport = { reports.append($0) }

        // The history close's own shape: orderOut, then the bounded wait.
        probe.orderOut(nil)
        let started = Date()
        controller.awaitWindowServerDrop(of: [probe], cap: 0.25)
        let elapsed = Date().timeIntervalSince(started)

        XCTAssertTrue(
            reports.isEmpty,
            "the drop was acknowledged inside the cap — L9's silent timeout never happened")
        XCTAssertLessThan(elapsed, 0.25, "the confirmation paid no cap burn")
    }
}

/// The same in-memory store the seam tests and the picker route tests use.
private final class InMemoryPreferenceStore: PreferenceStore {
    private var values: [String: Any] = [:]
    func object(forKey key: String) -> Any? { values[key] }
    func set(_ value: Any?, forKey key: String) { values[key] = value }
}
