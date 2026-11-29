import AppKit
import CoreGraphics
import XCTest
@testable import Stare
@testable import StareCore

/// The pinned capture image window and its entry points (T4/S6). Every
/// window a test shows is placed inside the primary screen through
/// `PrimaryScreenTestWindow` and closed before the test ends — the rule L9
/// fixed for the whole suite, because the human watches the secondary
/// monitors while tests run.
@MainActor
final class PinnedImageWindowTests: XCTestCase {

    private var coordinator: PinnedImageCoordinator!

    override func setUp() {
        super.setUp()
        coordinator = PinnedImageCoordinator()
    }

    override func tearDown() {
        coordinator.closeAll()
        coordinator = nil
        super.tearDown()
    }

    private func solidImage(_ width: Int, _ height: Int) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    // The close fade (B6) makes every dismissal asynchronous: the window
    // leaves the screen and the coordinator's list only once its fade has
    // run. Waiting spins the run loop, which is what keeps the `NSAnimationContext`
    // fade itself alive, so the call sites below observe end states — the
    // window really gone, the list really emptied — instead of the animation.
    private func waitUntil(_ condition: @escaping () -> Bool, timeout: TimeInterval = 3) -> Bool {
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in condition() },
            object: nil)
        expectation.expectationDescription = "the pin's async fade finishes in time"
        return XCTWaiter.wait(for: [expectation], timeout: timeout) == .completed
    }

    private func mouseEvent(_ type: NSEvent.EventType, at point: CGPoint, window: NSWindow?) -> NSEvent {
        NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [], timestamp: 0,
            windowNumber: window?.windowNumber ?? 0, context: nil, eventNumber: 0,
            clickCount: 1, pressure: 1)!
    }

    // MARK: - Window shape

    func testAPinnedImageIsABorderlessAlwaysOnTopWindowThatNeverStealsFocus() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "the shape needs a real display")
        let image = try XCTUnwrap(solidImage(160, 120))
        coordinator.pin(image, on: NSScreen.screens.first)
        let window = try XCTUnwrap(coordinator.windows.first)
        XCTAssertEqual(window.styleMask, [.borderless, .nonactivatingPanel])
        XCTAssertEqual(window.level, .floating, "a pinned image floats above normal windows")
        XCTAssertFalse(window.hidesOnDeactivate, "it survives the app losing focus")
        XCTAssertFalse(
            window.isMovableByWindowBackground,
            "the surface moves itself, so the perimeter can resize instead of dragging the window")
        XCTAssertFalse(window.canBecomeKey, "it never steals typing focus from the app underneath")

        // The placement the coordinator chose sits wholly inside the screen it
        // was given — never on another display.
        if let primary = NSScreen.screens.first {
            XCTAssertTrue(primary.visibleFrame.contains(window.frame), "\(window.frame) outside \(primary.visibleFrame)")
        }
    }

    // MARK: - Several coexist, each closes on its own

    func testSeveralPinnedImagesCoexistAndCloseOnTheirOwn() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "coexistence needs a real display")
        let image = try XCTUnwrap(solidImage(120, 90))
        coordinator.pin(image, on: NSScreen.screens.first)
        coordinator.pin(image, on: NSScreen.screens.first)
        XCTAssertEqual(coordinator.windows.count, 2)
        let first = try XCTUnwrap(coordinator.windows.first)
        let second = try XCTUnwrap(coordinator.windows.last)

        first.closeSelf()
        XCTAssertTrue(first.isVisible, "a closing pin fades out, it does not blink away")
        XCTAssertEqual(coordinator.windows.count, 2, "the fading pin stays in the coordinator while its fade runs")
        XCTAssertTrue(
            waitUntil { !first.isVisible },
            "the closed one fades out to gone in time")
        XCTAssertFalse(first.isVisible, "the closed one stays closed")
        XCTAssertTrue(second.isVisible, "the other one is untouched")
        XCTAssertEqual(coordinator.windows.count, 1, "the closed one leaves the coordinator")
    }

    // MARK: - The corner placement (T4 pin fix)

    func testAPinnedImageOpensBesideTheCaptureCardNotCentred() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "the placement needs a real display")
        let image = try XCTUnwrap(solidImage(160, 120))
        let primary = try XCTUnwrap(NSScreen.screens.first)
        coordinator.pin(image, on: primary)
        let window = try XCTUnwrap(coordinator.windows.first)
        let visible = primary.visibleFrame

        // The card's corner inset + its widest plate + the gap kept between
        // them: the pin's right edge sits left of the card slot, bottom edge
        // on the card's own bottom margin — never the display's middle.
        XCTAssertEqual(
            window.frame.maxX,
            visible.maxX - PinnedImageGeometry.cardCornerInset
                - PinnedImageGeometry.cardSlotWidth - PinnedImageGeometry.pinCardGap,
            accuracy: 1)
        XCTAssertEqual(window.frame.minY, visible.minY + PinnedImageGeometry.cardCornerInset, accuracy: 1)
    }

    // MARK: - The ⌥⇧I toggle (T4 closing fix)

    func testASecondKeyboardPinTakesTheTopmostPinnedImageDown() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "the toggle needs a real display")
        let image = try XCTUnwrap(solidImage(120, 90))
        let history = CaptureHistory(capacity: 2)
        history.record(image, at: Date())

        coordinator.togglePin(from: history)
        XCTAssertEqual(coordinator.windows.count, 1, "a clear screen pins the latest capture")

        coordinator.togglePin(from: history)
        XCTAssertTrue(
            waitUntil { self.coordinator.windows.count == 0 },
            "the second press takes the pin down: the topmost fades out in time")
        XCTAssertEqual(coordinator.windows.count, 0, "the second press takes the pin down")

        coordinator.togglePin(from: history)
        XCTAssertEqual(coordinator.windows.count, 1, "the third press pins again")
    }

    func testTheKeyboardDismissTakesTheTopmostPinnedImageDown() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "the toggle needs a real display")
        let image = try XCTUnwrap(solidImage(120, 90))
        let history = CaptureHistory(capacity: 2)
        history.record(image, at: Date())
        coordinator.togglePin(from: history)
        XCTAssertEqual(coordinator.windows.count, 1, "a clear screen pins another capture")
        coordinator.togglePin(from: history)
        XCTAssertTrue(
            waitUntil { self.coordinator.windows.count == 0 },
            "the dismiss between the two pins fades the pin out in time")
        coordinator.togglePin(from: history)
        XCTAssertEqual(coordinator.windows.count, 1, "the toggle pairs pin and dismiss")

        coordinator.togglePin(from: history)
        XCTAssertTrue(
            waitUntil { self.coordinator.windows.count == 0 },
            "the press after that fades the frontmost pin down in time")
        XCTAssertEqual(coordinator.windows.count, 0, "the press after that takes the frontmost pin down")
    }

    // MARK: - The one control closes, the body drags (B7)

    // "float pin image just need 1 btn and it is the close one." One target,
    // and the whole rest of the surface is the window drag — so a press that
    // missed the ✕ moves the pin instead of closing it.
    func testTheCloseControlIsTheOnlyTargetAndTheBodyJustDrags() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "the control needs a real display")
        let image = try XCTUnwrap(solidImage(120, 90))
        coordinator.pin(image, on: NSScreen.screens.first)
        let window = try XCTUnwrap(coordinator.windows.first)
        let view = try XCTUnwrap(window.pinnedView)

        // Top-down control coordinates (the flipped surface's own space)
        // mapped onto the window coordinates the events speak.
        func windowPoint(topDown rect: CGRect) -> CGPoint {
            CGPoint(x: rect.midX, y: view.bounds.height - rect.midY)
        }
        let closePoint = windowPoint(topDown: PinnedImageControls.rect(for: .close, in: view.bounds))
        let bodyPoint = CGPoint(x: view.bounds.midX, y: view.bounds.height - view.bounds.midY)

        XCTAssertIdentical(view.hitTest(closePoint), view, "the ✕ takes the click")
        XCTAssertIdentical(view.hitTest(bodyPoint), view, "the body takes the click too: that is the drag")

        view.mouseDown(with: mouseEvent(.leftMouseDown, at: bodyPoint, window: window))
        XCTAssertEqual(coordinator.windows.count, 1, "a press on the image drags it, never closes it")

        view.mouseDown(with: mouseEvent(.leftMouseDown, at: closePoint, window: window))
        XCTAssertTrue(
            waitUntil { self.coordinator.windows.count == 0 },
            "the ✕ fades the pin out in time")
        XCTAssertEqual(coordinator.windows.count, 0, "the ✕ is the one way the pointer closes a pin")
    }

    // MARK: - The pinned badge and the always-visible controls (T4 pin fix)

    /// Renders the view into a bitmap and counts dark pixels inside a
    /// control's top-down rect — the honest observable of "stays visible":
    /// a drawn control is a dark disc over the capture. Drawn by hand: the
    /// view is layer-backed, so `cacheDisplay` never reaches `draw(_:)`.
    private func darkPixelCount(in rect: CGRect, of view: NSView) throws -> Int {
        let bounds = view.bounds
        let rep = try XCTUnwrap(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(bounds.width), pixelsHigh: Int(bounds.height),
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0),
            "the bitmap needs real pixel dimensions")
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let context = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: rep))
        NSGraphicsContext.current = context
        // The view is flipped: AppKit hands `draw(_:)` a top-down context.
        // The bitmap context counts from the bottom, so flip it to match.
        context.cgContext.translateBy(x: 0, y: bounds.height)
        context.cgContext.scaleBy(x: 1, y: -1)
        view.draw(bounds)
        var dark = 0
        // The view is flipped: AppKit hands `draw(_:)` a top-down context and
        // the manual flip above reproduces that, so a control at top-down y
        // paints the bitmap row y — `colorAt` indexes rows from the top, the
        // same convention.
        for x in Int(rect.minX)...Int(rect.maxX) {
            for dy in -(Int(rect.height / 2))...(Int(rect.height / 2)) {
                guard let color = rep.colorAt(x: x, y: Int(rect.midY) + dy) else { continue }
                let rgb = color.usingColorSpace(.sRGB)
                let white = rgb.map { 0.299 * $0.redComponent + 0.587 * $0.greenComponent + 0.114 * $0.blueComponent } ?? 1
                if white < 0.6 { dark += 1 }
            }
        }
        return dark
    }

    func testTheControlsStayDrawnWithoutAnyHoverSoAPinIsNeverUncloseable() throws {
        // The human's report: the pin read as something with no way to close
        // it, because the ✕ (and the locked badge) only drew while the
        // pointer hovered. The controls now draw always — floating, never
        // hovered, locked, in every state — so closing is visible at a glance.
        let image = try XCTUnwrap(solidImage(160, 120))
        let view = PinnedImageView(frame: CGRect(x: 0, y: 0, width: 160, height: 120), image: image)
        // Floating and never hovered: the pointer has not touched this view.
        for kind in PinnedImageControls.Kind.allCases {
            let rect = PinnedImageControls.rect(for: kind, in: view.bounds)
            let dark = try darkPixelCount(in: rect, of: view)
            XCTAssertGreaterThan(
                dark, 30,
                "\(kind.rawValue) must be drawn without any hover — an unhovered pin that hides its way out reads as uncloseable")
        }
    }

    // The badge that used to sit left of the ✕ is gone: the space it had is
    // drag surface like the rest of the image, so a press there moves the pin
    // instead of closing it. Its own entry point is the card and the history
    // menu now (B1), not a badge drawn on the pin.
    func testTheSpaceTheOldBadgeUsedIsDragSurfaceNow() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "the surface needs a real display")
        let image = try XCTUnwrap(solidImage(120, 90))
        coordinator.pin(image, on: NSScreen.screens.first)
        let window = try XCTUnwrap(coordinator.windows.first)
        let view = try XCTUnwrap(window.pinnedView)

        // Where the pinned badge used to be: two control slots left of the ✕.
        let slot = PinnedImageControls.controlSize + PinnedImageControls.cornerInset
        let close = PinnedImageControls.rect(for: .close, in: view.bounds)
        let oldBadge = CGPoint(
            x: close.midX - 2 * slot,
            y: view.bounds.height - close.midY)

        view.mouseDown(with: mouseEvent(.leftMouseDown, at: oldBadge, window: window))
        XCTAssertEqual(
            coordinator.windows.count, 1,
            "nothing is drawn there any more, so a press there drags the pin instead of closing it")
    }

    // MARK: - The no-op feedback (T4 closing fix)

    func testAPinWithoutACaptureSaysNothingCapturedYet() {
        var reported: [PinnedImageFeedback] = []
        coordinator.onFeedback = { reported.append($0) }
        let history = CaptureHistory(capacity: 1)

        coordinator.togglePin(from: history)
        XCTAssertEqual(reported, [.nothingCapturedYet], "the empty-session press says why")
        XCTAssertEqual(coordinator.windows.count, 0)
    }

    // MARK: - The user moves and resizes it (B8)

    /// The two points of one drag, in window coordinates. The surface derives
    /// the screen delta from the event itself, so a synthetic drag drives the
    /// real path.
    private func drag(
        _ view: PinnedImageView, in window: NSWindow,
        from start: CGPoint, to end: CGPoint
    ) {
        view.mouseDown(with: mouseEvent(.leftMouseDown, at: start, window: window))
        view.mouseDragged(with: mouseEvent(.leftMouseDragged, at: end, window: window))
        view.mouseUp(with: mouseEvent(.leftMouseUp, at: end, window: window))
    }

    // "float pin image should be able to resize it by the user": the body of the
    // image still moves the pin, exactly as it did through the window's own
    // background drag.
    func testDraggingTheBodyMovesThePin() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "the drag needs a real display")
        let image = try XCTUnwrap(solidImage(120, 90))
        coordinator.pin(image, on: NSScreen.screens.first)
        let window = try XCTUnwrap(coordinator.windows.first)
        let view = try XCTUnwrap(window.pinnedView)

        let before = window.frame
        let centre = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        drag(
            view, in: window,
            from: centre,
            to: CGPoint(x: centre.x + 40, y: centre.y - 30))

        XCTAssertEqual(window.frame.width, before.width, accuracy: 1, "a body drag never resizes")
        XCTAssertEqual(window.frame.origin.x, before.origin.x + 40, accuracy: 1)
        XCTAssertEqual(window.frame.origin.y, before.origin.y - 30, accuracy: 1)
    }

    // The corner is the resize band: dragging it changes the size, the image
    // keeps its aspect, and the size the human chose is the size the next pin
    // opens with — the "different sizes as need it" of B8.
    func testDraggingACornerResizesItAndTheNextPinOpensAtThatSize() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "the resize needs a real display")
        let image = try XCTUnwrap(solidImage(200, 100))
        let screen = try XCTUnwrap(NSScreen.screens.first)
        coordinator.pin(image, on: screen)
        let window = try XCTUnwrap(coordinator.windows.first)
        let view = try XCTUnwrap(window.pinnedView)

        let before = window.frame
        let aspect = before.width / before.height
        /// The bottom-right corner in the surface's flipped space, mapped onto
        /// the window coordinates the events are handed.
        let cornerTopDown = CGPoint(x: view.bounds.maxX - 2, y: 2)
        let corner = CGPoint(x: cornerTopDown.x, y: view.bounds.height - cornerTopDown.y)
        drag(
            view, in: window,
            from: corner,
            to: CGPoint(x: corner.x - 60, y: corner.y - 40))

        XCTAssertLessThan(window.frame.width, before.width, "dragging inward shrinks the pin")
        XCTAssertEqual(window.frame.width / window.frame.height, aspect, accuracy: 0.02, "the image is never squashed")
        XCTAssertEqual(window.frame.minX, before.minX, accuracy: 1, "the opposite edge is the anchor")
        XCTAssertGreaterThanOrEqual(window.frame.width, PinnedImageGeometry.minWidth)

        let chosen = window.frame.size
        coordinator.pin(image, on: screen)
        let next = try XCTUnwrap(coordinator.windows.last)
        XCTAssertEqual(next.frame.width, chosen.width, accuracy: 1, "the next pin opens at the size the human chose")
        XCTAssertEqual(next.frame.height, chosen.height, accuracy: 1)
    }

    // MARK: - Scroll resize and opacity

    func testScrollResizesTheWindowInsideItsScreen() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "the resize needs a real display")
        let image = try XCTUnwrap(solidImage(200, 100))
        coordinator.pin(image, on: NSScreen.screens.first)
        let window = try XCTUnwrap(coordinator.windows.first)
        let view = try XCTUnwrap(window.contentView as? PinnedImageView)
        let before = window.frame
        let bounds = NSScreen.screens.first!.visibleFrame

        view.handleScroll(deltaY: 4, optionDown: false)
        XCTAssertGreaterThan(window.frame.width, before.width, "scroll grows the image")

        for _ in 0..<15 { view.handleScroll(deltaY: -4, optionDown: false) }
        XCTAssertGreaterThanOrEqual(window.frame.width, PinnedImageGeometry.minWidth)
        XCTAssertLessThanOrEqual(window.frame.width, PinnedImageGeometry.resizedFrame(
            before, steps: 1_000, in: bounds).width + 1,
            "growth clamps at the screen, and the scroll walker stops at the floor it is given")
        XCTAssertTrue(bounds.contains(window.frame), "\(window.frame) left \(bounds)")
    }

    func testOptionScrollStepsTheWindowOpacityBetweenItsLimits() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "the opacity needs a real display")
        let image = try XCTUnwrap(solidImage(120, 90))
        coordinator.pin(image, on: NSScreen.screens.first)
        let window = try XCTUnwrap(coordinator.windows.first)
        let view = try XCTUnwrap(window.contentView as? PinnedImageView)

        // The pin fades in on open now (B6), so wait for that fade to settle
        // before stepping — the steps themselves are unchanged.
        XCTAssertTrue(
            waitUntil { window.isVisible && window.alphaValue == 1.0 },
            "the pin's opening fade settles at full alpha in time")

        view.handleScroll(deltaY: -1, optionDown: true)
        XCTAssertEqual(window.alphaValue, 0.9, accuracy: 0.001)
        for _ in 0..<20 { view.handleScroll(deltaY: -1, optionDown: true) }
        XCTAssertEqual(window.alphaValue, PinnedImageGeometry.minimumOpacity, accuracy: 0.001)
        for _ in 0..<20 { view.handleScroll(deltaY: 1, optionDown: true) }
        XCTAssertEqual(window.alphaValue, 1.0, accuracy: 0.001)
    }

    // MARK: - The close is a fade, not a blink (B6)

    // "float pin image needs a better fade step, now just have 2 steps and it
    // is not smooth." The two steps were visible→gone: `close()` was instant.
    // Now the ✕ starts a fade — the pin is still on screen right after the
    // press, and only once the fade has finished is it gone for good.
    func testClosingIsNotABlinkThePinFadesOutAndThenItIsGone() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "the fade needs a real display")
        let image = try XCTUnwrap(solidImage(120, 90))
        coordinator.pin(image, on: NSScreen.screens.first)
        let window = try XCTUnwrap(coordinator.windows.first)

        window.closeSelf()
        XCTAssertTrue(
            window.isVisible,
            "right after the press the pin is still on screen: closing fades, it does not blink")
        XCTAssertEqual(
            coordinator.windows.count, 1,
            "the fading pin has not left the coordinator yet")

        XCTAssertTrue(
            waitUntil { !window.isVisible },
            "the pin fades out to gone in time")
        XCTAssertFalse(window.isVisible, "the pin really is gone once its fade finishes")
        XCTAssertEqual(coordinator.windows.count, 0, "and it left the coordinator's list")
    }

    // MARK: - The capture card's pin action

    func testTheCardPinButtonFloatsTheImageAndTheRestOfTheCardStillOpens() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "the card needs a real display")
        let image = try XCTUnwrap(solidImage(120, 90))
        let card = CaptureCardController()
        var pinnedImages: [CGImage] = []
        card.onPin = { pinnedImage, _ in pinnedImages.append(pinnedImage) }

        var opened = 0
        card.onOpen = { _ in opened += 1 }
        let screen = try XCTUnwrap(NSScreen.screens.first)
        card.show(image, on: screen)
        let cardWindow = try XCTUnwrap(card.openCards.first)
        defer { cardWindow.close() }

        // The placement the controller chose is confined to the screen it was
        // given, exactly like the pinned window's.
        XCTAssertTrue(screen.visibleFrame.contains(cardWindow.frame), "\(cardWindow.frame) outside \(screen.visibleFrame)")

        let view = try XCTUnwrap(cardWindow.contentView as? CaptureCardView)
        // The card carries real buttons now, so the press goes to the pin
        // control itself instead of a hit-tested rect.
        let pinButton = try XCTUnwrap(
            view.subviews.compactMap { $0 as? NSButton }.first {
                $0.identifier?.rawValue == CaptureCardView.pinButtonIdentifier
            }
        )
        pinButton.performClick(nil)
        XCTAssertEqual(pinnedImages.count, 1, "the pin button floats the image")
        XCTAssertEqual(opened, 0, "the pin button never opens the editor")

        // The control's own place and click area, which performClick bypasses:
        // no sibling may cover the button's centre, and the controls must ride
        // the plate's top-right corner.
        let centre = NSPoint(x: pinButton.frame.midX, y: pinButton.frame.midY)
        let covering = view.subviews.last { !$0.isHidden && $0.frame.contains(centre) }
        XCTAssertTrue(
            covering === pinButton,
            "a press at the control's centre must land on the control, not on whatever sits over it"
        )
        XCTAssertGreaterThan(pinButton.frame.midX, view.bounds.midX, "the controls ride the plate's right edge")
        XCTAssertLessThan(pinButton.frame.midY, view.bounds.midY, "and its top edge")

        view.mouseDown(with: mouseEvent(.leftMouseDown, at: CGPoint(x: view.bounds.midX, y: view.bounds.midY), window: cardWindow))
        XCTAssertEqual(opened, 1, "a click anywhere else keeps opening the editor")
        XCTAssertEqual(pinnedImages.count, 1)
    }

    // MARK: - The card path through the controller

    func testThePinnedImageOutlivesTheDrawingSessionItWasCapturedIn() throws {
        let image = try XCTUnwrap(solidImage(120, 90))
        let history = CaptureHistory(capacity: 2)
        let controller = OverlayController(
            captureService: CaptureService(),
            history: history,
            editorHandoff: { _, _ in }
        )
        controller.pinLatestCapture()
        XCTAssertEqual(controller.pinnedImageCount, 0, "no capture yet, nothing floats")

        history.record(image, at: Date())
        controller.pinLatestCapture()
        XCTAssertEqual(controller.pinnedImageCount, 1, "the latest capture floats")

        let pinnedWindow = try XCTUnwrap(controller.pinnedImages.windows.first)
        // The pin lands on the screen the capture was pinned on, which on a
        // multi-display desk is often not the primary one: ask whether some
        // screen holds it instead of assuming the first.
        XCTAssertTrue(
            NSScreen.screens.contains { $0.visibleFrame.contains(pinnedWindow.frame) },
            "\(pinnedWindow.frame) outside every screen's visible frame"
        )

        // The drawing session's exits never touch the pinned image: the
        // coordinator's windows are not the canvases.
        controller.pinnedImages.closeAll()
        XCTAssertEqual(controller.pinnedImageCount, 0)
    }
}
