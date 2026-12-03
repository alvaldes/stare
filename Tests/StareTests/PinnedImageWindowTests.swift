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
    // Polls every 10 ms: `XCTNSPredicateExpectation` re-evaluates only about
    // once a second, which made every fade wait cost a full second.
    private func waitUntil(_ condition: @escaping () -> Bool, timeout: TimeInterval = 3) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            guard Date() < deadline else { return false }
            RunLoop.current.run(until: Date().addingTimeInterval(0.01))
        }
        return true
    }

    private func mouseEvent(_ type: NSEvent.EventType, at point: CGPoint, window: NSWindow?) -> NSEvent {
        NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [], timestamp: 0,
            windowNumber: window?.windowNumber ?? 0, context: nil, eventNumber: 0,
            clickCount: 1, pressure: 1)!
    }

    // Top-down view coordinates mapped onto the window coordinates the events
    // speak (the surface is flipped).
    private func windowPoint(_ topDown: CGPoint, in view: NSView) -> CGPoint {
        CGPoint(x: topDown.x, y: view.bounds.height - topDown.y)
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
        // The pin CAN hold the key, and only for the pointer's sake: macOS
        // honours a window's own cursors only while it is key, so with a
        // never-key panel the owner saw the plain arrow over a pin whose own
        // answer was the open hand (R16, measured: `key=false active=true`).
        // It is still a `.nonactivatingPanel` — taking the key never activates
        // Stare — and the view gives the key back when the pointer leaves, which
        // is the half that keeps typing reaching the app underneath.
        XCTAssertTrue(
            window.canBecomeKey,
            "the pin holds the key while the pointer is on it, so its cursors are honoured")
        XCTAssertTrue(
            window.styleMask.contains(.nonactivatingPanel),
            "and it never activates Stare to do it")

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

    // The ✕'s own air (R10): "no se ve bien la x no tiene sufiencete espacio
    // corrigelo" — the glyph keeps air from the disc's rim: no bright pixel
    // anywhere near the edge, the glyph living inside the inner circle.
    func testTheCloseGlyphKeepsItsAirInsideTheDisc() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "the render needs a real display")
        let image = try XCTUnwrap(solidImage(160, 120))
        let view = PinnedImageView(frame: CGRect(x: 0, y: 0, width: 160, height: 120), image: image)
        let rect = PinnedImageControls.rect(for: .close, in: view.bounds)
        let rep = try XCTUnwrap(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width), pixelsHigh: Int(view.bounds.height),
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0))
        NSGraphicsContext.saveGraphicsState()
        let context = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: rep))
        NSGraphicsContext.current = context
        context.cgContext.translateBy(x: 0, y: view.bounds.height)
        context.cgContext.scaleBy(x: 1, y: -1)
        view.draw(view.bounds)
        NSGraphicsContext.restoreGraphicsState()

        // rep pixel coordinates are the view's top-down ones (the flip above).
        let radius = rect.width / 2
        let centre = CGPoint(x: rect.midX, y: rect.midY)
        func brightness(_ x: Int, _ y: Int) -> CGFloat? {
            guard let color = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return nil }
            return 0.299 * color.redComponent + 0.587 * color.greenComponent + 0.114 * color.blueComponent
        }
        var glyphPixels = 0
        for y in Int(rect.minY)...Int(rect.maxY) {
            for x in Int(rect.minX)...Int(rect.maxX) {
                guard let white = brightness(x, y), white > 0.6 else { continue }
                let distance = hypot(CGFloat(x) + 0.5 - centre.x, CGFloat(y) + 0.5 - centre.y)
                // The disc's own rim: between the 2.5 pt margin and the disc's
                // last rendered ring there may be no bright pixel — the
                // outmost ring itself is the disc's antialiasing against the
                // capture (it reads bright over a white one), so it is left
                // out. Beyond the disc the capture's light is not the glyph's.
                if distance <= radius - 1.25, distance >= radius - 2.5 {
                    XCTFail("a bright pixel at \(distance) pt of \(radius) pt: the glyph touches the disc's rim")
                    return
                }
                if distance < radius - 2.5 { glyphPixels += 1 }
            }
        }
        XCTAssertGreaterThan(
            glyphPixels, 10,
            "the glyph is drawn: bright pixels inside the disc, \(glyphPixels) counted")
    }

    // MARK: - The band hands the resize cursor (T7: R11)

    // R11: "no se muestra el cursor de cambiar tamaño (el de las flechas) en los
    // bordes del float". The band hands the frame-resize cursor of its own axis,
    // answered off the same zone function the resize uses — the cursor and the
    // behaviour cannot disagree. Corners get the diagonal ones.
    func testTheBandHandsTheResizeCursorOfItsOwnAxis() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "the cursor needs a real display")
        let image = try XCTUnwrap(solidImage(200, 100))
        coordinator.pin(image, on: NSScreen.screens.first)
        let view = try XCTUnwrap(coordinator.windows.first?.pinnedView)
        let b = view.bounds
        let leftRight = NSCursor.frameResize(position: .left, directions: .all)
        let upDown = NSCursor.frameResize(position: .top, directions: .all)
        let diagonalNWSE = NSCursor.frameResize(position: .topLeft, directions: .all)
        let diagonalNESW = NSCursor.frameResize(position: .topRight, directions: .all)

        XCTAssertTrue(view.cursor(at: CGPoint(x: 2, y: b.midY)) === leftRight, "the left band points left-right")
        XCTAssertTrue(view.cursor(at: CGPoint(x: b.maxX - 2, y: b.midY)) === leftRight, "the right band points left-right too")
        XCTAssertTrue(view.cursor(at: CGPoint(x: b.midX, y: 2)) === upDown, "the top band points up-down")
        XCTAssertTrue(view.cursor(at: CGPoint(x: b.midX, y: b.maxY - 2)) === upDown, "the bottom band points up-down too")
        XCTAssertTrue(view.cursor(at: CGPoint(x: 2, y: 2)) === diagonalNWSE, "the top-left corner points NW-SE")
        XCTAssertTrue(view.cursor(at: CGPoint(x: b.maxX - 2, y: b.maxY - 2)) === diagonalNWSE, "so does the bottom-right one")
        XCTAssertTrue(view.cursor(at: CGPoint(x: b.maxX - 2, y: 2)) === diagonalNESW, "the top-right corner points NE-SW")
        XCTAssertTrue(view.cursor(at: CGPoint(x: 2, y: b.maxY - 2)) === diagonalNESW, "so does the bottom-left one")
        // The three cursor shapes are distinct: an all-one-cursor band would be
        // lying about the axis it resizes.
        XCTAssertFalse(leftRight === upDown)
        XCTAssertFalse(leftRight === diagonalNWSE)
        XCTAssertFalse(upDown === diagonalNWSE)
        XCTAssertFalse(diagonalNWSE === diagonalNESW)
    }

    // R12: "en el interior del float se debe de ver el cursor hand y cuando se
    // mueva el hand que agarra" — the body is the open hand, and while its drag
    // is under way, the closed hand; a resize drag keeps its own cursor.
    func testTheBodySaysTheOpenHandAndADragOfItTheClosedHand() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "the drag needs a real display")
        let image = try XCTUnwrap(solidImage(160, 120))
        coordinator.pin(image, on: NSScreen.screens.first)
        let window = try XCTUnwrap(coordinator.windows.first)
        let view = try XCTUnwrap(window.pinnedView)
        let centre = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        func windowPoint(_ topDown: CGPoint) -> CGPoint {
            CGPoint(x: topDown.x, y: view.bounds.height - topDown.y)
        }

        XCTAssertTrue(view.cursor(at: centre) === NSCursor.openHand, "the body is the open hand")

        view.mouseDown(with: mouseEvent(.leftMouseDown, at: windowPoint(centre), window: window))
        XCTAssertTrue(view.cursor(at: centre) === NSCursor.closedHand, "while the body is being dragged, the hand is closed")
        view.mouseUp(with: mouseEvent(.leftMouseUp, at: windowPoint(centre), window: window))
        XCTAssertTrue(view.cursor(at: centre) === NSCursor.openHand, "once the drag is over the hand opens again")

        // A resize drag keeps its own cursor out there: the closed hand is the
        // body's answer, not every drag's answer.
        let band = CGPoint(x: view.bounds.midX, y: 2)
        view.mouseDown(with: mouseEvent(.leftMouseDown, at: windowPoint(band), window: window))
        XCTAssertTrue(
            view.cursor(at: band) === NSCursor.frameResize(position: .top, directions: .all),
            "while the band is being dragged its own cursor stays")
        view.mouseUp(with: mouseEvent(.leftMouseUp, at: windowPoint(band), window: window))
    }

    // The ✕ answers the arrow: a press there closes, it never resizes, so the
    // cursor must say so — the cursor rule reads the control before the band,
    // exactly as the press does.
    func testTheCloseControlAnswersTheArrow() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "the control needs a real display")
        let image = try XCTUnwrap(solidImage(160, 120))
        coordinator.pin(image, on: NSScreen.screens.first)
        let view = try XCTUnwrap(coordinator.windows.first?.pinnedView)
        let close = PinnedImageControls.rect(for: .close, in: view.bounds)
        XCTAssertTrue(
            view.cursor(at: CGPoint(x: close.midX, y: close.midY)) === NSCursor.arrow,
            "the ✕ is a button: the pointer over it is the arrow, never a resize or hand")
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

    // MARK: - Scroll opacity and resize

    // R1: "la card de la captura flotando tiene que pasar por mas valores de
    // opacidad, ahora solo tiene 2 visible completamente y casi invisible pero
    // con el scrool debe de controlarse el % de opacidad intermedio entre esos
    // 2 estados." The scroll itself is the opacity gesture now: it puts the pin
    // on any percentage between the almost-invisible floor and full alpha —
    // measured at the fix's RED run, the shipped branch put a fixed 0.1 on
    // every wheel EVENT, so one gesture's event burst swept the whole range and
    // parked at an end (the measured trajectory: [1.0, 0.9 … 0.2, stays 0.2]).
    func testTheScrollMovesTheOpacityContinuouslyBetweenItsTwoEnds() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "the opacity needs a real display")
        let image = try XCTUnwrap(solidImage(120, 90))
        coordinator.pin(image, on: NSScreen.screens.first)
        let window = try XCTUnwrap(coordinator.windows.first)
        let view = try XCTUnwrap(window.contentView as? PinnedImageView)
        XCTAssertTrue(
            waitUntil { window.isVisible && window.alphaValue == 1.0 },
            "the pin's opening fade settles at full alpha in time")

        // A small scroll moves the pin to an intermediate percentage — never
        // one flat step, and no longer a resize.
        view.handleScroll(deltaY: -5)
        XCTAssertEqual(window.alphaValue, 0.95, accuracy: 0.001)
        // Walking down reaches any percentage in the middle, exactly.
        for _ in 0..<9 { view.handleScroll(deltaY: -5) }
        XCTAssertEqual(window.alphaValue, 0.5, accuracy: 0.001)
        // The floor is where casi invisible is, and the walk up picks
        // intermediates again.
        for _ in 0..<6 { view.handleScroll(deltaY: -5) }
        XCTAssertEqual(window.alphaValue, PinnedImageGeometry.minimumOpacity, accuracy: 0.001)
        view.handleScroll(deltaY: 24)
        XCTAssertEqual(window.alphaValue, 0.44, accuracy: 0.001)
    }

    // The trackpad's momentum tail keeps scrolling long after the hand let
    // go: the alpha it sets is the hardware's residual, not the user's
    // request, so the pin holds where the hand left it instead of drifting
    // toward an end.
    func testAMomentumTailCannotMoveTheOpacity() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "the opacity needs a real display")
        let image = try XCTUnwrap(solidImage(120, 90))
        coordinator.pin(image, on: NSScreen.screens.first)
        let window = try XCTUnwrap(coordinator.windows.first)
        let view = try XCTUnwrap(window.contentView as? PinnedImageView)
        XCTAssertTrue(
            waitUntil { window.isVisible && window.alphaValue == 1.0 },
            "the pin's opening fade settles at full alpha in time")

        view.handleScroll(deltaY: -5, momentum: true)
        XCTAssertEqual(window.alphaValue, 1.0, accuracy: 0.001, "the coasting tail changes nothing")
        view.handleScroll(deltaY: -5)
        XCTAssertEqual(window.alphaValue, 0.95, accuracy: 0.001, "the hand's own scroll still fades")
    }

    // The percentage has to be readable by the human the moment he sets it —
    // not a number he must hunt for: the pill rides its own full-alpha child
    // panel, so it shows even when the pin itself is at 20 % (a pill on the
    // pin's own surface would fade away with it).
    func testWhileItIsScrolledThePinSaysThePercentageItIsAt() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "the readout needs a real display")
        let image = try XCTUnwrap(solidImage(120, 90))
        coordinator.pin(image, on: NSScreen.screens.first)
        let window = try XCTUnwrap(coordinator.windows.first)
        let view = try XCTUnwrap(window.contentView as? PinnedImageView)
        XCTAssertTrue(
            waitUntil { window.isVisible && window.alphaValue == 1.0 },
            "the pin's opening fade settles at full alpha in time")

        view.handleScroll(deltaY: -5)
        let readout = try XCTUnwrap(window.opacityReadout, "the pin says what it is at while scrolled")
        XCTAssertEqual(readout.text, "95 %")
        XCTAssertTrue(readout.isVisible, "the readout is on screen while the pin is being faded")
        XCTAssertEqual(readout.alphaValue, 1.0, accuracy: 0.001, "the number never carries the pin's own alpha")
        XCTAssertTrue(window.childWindows?.contains(readout) == true, "the pill rides the pin itself")

        for _ in 0..<16 { view.handleScroll(deltaY: -5) }
        XCTAssertEqual(window.opacityReadout?.text, "20 %", "the pill says where the floor is")

        // Closing the pin takes the pill with it — no second window lingers.
        view.mouseDown(with: mouseEvent(.leftMouseDown, at: CGPoint(
            x: PinnedImageControls.rect(for: .close, in: view.bounds).midX,
            y: view.bounds.height - PinnedImageControls.rect(for: .close, in: view.bounds).midY
        ), window: window))
        XCTAssertTrue(
            waitUntil { !window.isVisible && (window.opacityReadout == nil || !window.opacityReadout!.isVisible) },
            "the closed pin takes its readout down with it")
        XCTAssertEqual(coordinator.windows.count, 0)
    }

    // The gesture map the scroll becomes: opacity by scroll, resize by drag —
    // the pin's size never follows a wheel event any more (R1), while the
    // v0.7 drag-resize B8 contract stays (the corner-drag test beside this
    // one).
    func testTheScrollIsNeverAResizeThePerimeterIs() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "the gesture map needs a real display")
        let image = try XCTUnwrap(solidImage(200, 100))
        coordinator.pin(image, on: NSScreen.screens.first)
        let window = try XCTUnwrap(coordinator.windows.first)
        let view = try XCTUnwrap(window.contentView as? PinnedImageView)
        XCTAssertTrue(
            waitUntil { window.isVisible && window.alphaValue == 1.0 },
            "the pin's opening fade settles at full alpha in time")
        let before = window.frame

        for _ in 0..<10 { view.handleScroll(deltaY: 4) }
        for _ in 0..<10 { view.handleScroll(deltaY: -4) }
        XCTAssertEqual(window.frame.size, before.size, "the wheel never changes the size")
    }

    // MARK: - The percentage inside the pin (T6: R9, R10)

    // R9, as the owner closed it (backlog-v0.8 L29: "el porcentaje va en la
    // esquina superior izquierda"): the number lived in a corner OUTSIDE the
    // pin — its panel rode above the pin's top-left. Now it lives INSIDE the
    // pin, in the pin's own top-LEFT corner, on the ✕'s row and at the ✕'s inset.
    func testTheReadoutRidesInsideThePinsTopLeftCorner() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "the readout needs a real display")
        let image = try XCTUnwrap(solidImage(120, 90))
        coordinator.pin(image, on: NSScreen.screens.first)
        let window = try XCTUnwrap(coordinator.windows.first)
        let view = try XCTUnwrap(window.contentView as? PinnedImageView)
        XCTAssertTrue(
            waitUntil { window.isVisible && window.alphaValue == 1.0 },
            "the pin's opening fade settles at full alpha in time")

        view.handleScroll(deltaY: -5)
        let readout = try XCTUnwrap(window.opacityReadout, "the pin says what it is at while scrolled")

        // Inside the pin: every edge of the pill lies within the pin's own frame
        // — a scrolled pin carries its number, it never carries it beside itself.
        XCTAssertTrue(
            window.frame.insetBy(dx: -1, dy: -1).contains(readout.frame),
            "\(readout.frame) must live inside the pin \(window.frame), not outside it again (R9)")

        // The left corner: as far from the pin's left edge as the ✕ sits from
        // its right one, and never reaching it.
        let closeTopDown = PinnedImageControls.rect(for: .close, in: view.bounds)
        let closeOnScreen = CGRect(
            x: window.frame.minX + closeTopDown.minX,
            y: window.frame.maxY - closeTopDown.maxY,
            width: closeTopDown.width, height: closeTopDown.height)
        XCTAssertEqual(
            readout.frame.minX - window.frame.minX, PinnedImageControls.cornerInset, accuracy: 1,
            "the percentage takes the pin's top-left corner (R9)")
        XCTAssertLessThanOrEqual(
            readout.frame.maxX, closeOnScreen.minX + 0.5,
            "the number never reaches the ✕'s own slot (R9)")

        // And on the top row: the pill's row is the ✕'s row, the pin's own top
        // strip, not a corner floating free of the pin (R9).
        XCTAssertEqual(
            readout.frame.minY, closeOnScreen.minY, accuracy: 1,
            "the pill rides the ✕'s own top row")
        XCTAssertEqual(
            readout.frame.height, closeOnScreen.height, accuracy: 1,
            "the pill is row-sized, not a detached pill beside the pin")
    }

    // The percentage is a readout, not a button (the one-control contract): a
    // press where the pill floats falls through to the pin's body and moves the
    // pin — the readout eats no press and owns no click target of its own.
    func testThePercentageStaysDragSurfaceThePillEatsNoPress() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "the readout needs a real display")
        let image = try XCTUnwrap(solidImage(120, 90))
        coordinator.pin(image, on: NSScreen.screens.first)
        let window = try XCTUnwrap(coordinator.windows.first)
        let view = try XCTUnwrap(window.contentView as? PinnedImageView)
        XCTAssertTrue(
            waitUntil { window.isVisible && window.alphaValue == 1.0 },
            "the pin's opening fade settles at full alpha in time")

        view.handleScroll(deltaY: -5)
        let readout = try XCTUnwrap(window.opacityReadout)

        // The press lands where the pill floats — the pill ignores the mouse,
        // so a press there is a press on the pin's body beneath it.
        let pillPoint = CGPoint(
            x: readout.frame.midX - window.frame.minX,
            y: window.frame.maxY - readout.frame.midY)
        let before = window.frame
        drag(
            view, in: window,
            from: pillPoint,
            to: CGPoint(x: pillPoint.x + 40, y: pillPoint.y - 20))

        XCTAssertEqual(coordinator.windows.count, 1, "the pill's spot never closes or floats the pin")
        XCTAssertEqual(window.frame.width, before.width, accuracy: 1, "and never resizes it there either")
        XCTAssertEqual(window.frame.origin.x, before.origin.x + 40, accuracy: 1,
                       "the pill's spot is drag surface: the readout is not clickable")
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

    // MARK: - The capture card's lock and Pin to screen (R3)

    // R3: "el pin de la capture card es independite del de float por eso se
    // pusieron los 2 btnes, cuando se presione pin no debe sacar tambien float
    // solo pinerar si el usuario quiere float que toque el btn de float." One
    // button, one thing — after the redesign the card's keep is the lock and
    // the float is Pin to screen: the lock only keeps the CARD, Pin to screen
    // is the only road to a floating image — never both from one press. This
    // drives the real controller wiring, so the observed effect is a pin count.
    func testTheCardButtonsDoExactlyOneThingEach() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "the card needs a real display")
        let image = try XCTUnwrap(solidImage(120, 90))
        let controller = OverlayController(
            captureService: CaptureService(),
            history: CaptureHistory(capacity: 2),
            editorHandoff: { _, _ in }
        )
        let cards = controller.captureCardsForTesting
        let screen = try XCTUnwrap(NSScreen.screens.first)
        cards.show(image, on: screen)
        let cardWindow = try XCTUnwrap(cards.openCards.first)
        let view = try XCTUnwrap(cardWindow.contentView as? CaptureCardView)
        // The commands ride the card's hover layer, so the search walks down.
        func button(_ identifier: String, in root: NSView? = nil) -> NSButton? {
            let root = root ?? view
            if let button = root as? NSButton, button.identifier?.rawValue == identifier { return button }
            for child in root.subviews {
                if let found = button(identifier, in: child) { return found }
            }
            return nil
        }

        // Lock: the card stays, kept open — and no floating image appears.
        let pin = try XCTUnwrap(button(CaptureCardView.keepButtonIdentifier))
        pin.performClick(nil)
        XCTAssertTrue(view.isKeptOpen, "the pin fixes the card")
        XCTAssertEqual(cards.openCards.count, 1, "the card is still there")
        XCTAssertEqual(controller.pinnedImageCount, 0, "the pin never floats: the image stays off the screen")

        // Float on a PINNED card (R13): the image still floats — the float is
        // the only press that floats — but the pinned card stays, exactly where
        // the user left it, still pinned. Pinned closes on its timer or its ✕,
        // never on a float press.
        let float = try XCTUnwrap(button(CaptureCardView.pinToScreenButtonIdentifier))
        float.performClick(nil)
        XCTAssertEqual(controller.pinnedImageCount, 1, "the float is the one way to float")
        XCTAssertEqual(cards.openCards.count, 1, "a pinned card survives the float press")
        XCTAssertTrue(view.isKeptOpen, "the float does not unpin the card either")

        // Unpin: still one thing each — a pin press never floats anything.
        pin.performClick(nil)
        XCTAssertFalse(view.isKeptOpen, "the pin releases the card again")
        XCTAssertEqual(cards.openCards.count, 1, "an unpinned card still waits for its own exit")
        XCTAssertEqual(controller.pinnedImageCount, 1, "the unpin press floats nothing")

        // Float now that the card is unpinned: the float is the road out — the
        // image floats and the card goes.
        float.performClick(nil)
        XCTAssertEqual(controller.pinnedImageCount, 2, "the second float floats again")
        XCTAssertEqual(cards.openCards.count, 0, "the float takes the UNPINNED card away")

        controller.pinnedImages.closeAll()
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

    // MARK: - The percentage rides the pin, centred, in its own corner (T10: R15)

    // R15: "cuando muevo el pin el % se queda fijo donde estaba y no se va con
    // el pin. ademas no esta centrado con su fondo negro ni en la esquina
    // izquierda el pin."

    // The pill's slot on screen, derived from the pin's CURRENT frame the same
    // way the readout derives its panel: the top row, in the slot left of the
    // ✕ (the corner R9 settled), mapped out of the pin's own top-down space.
    private func readoutSlot(onScreenFor pinFrame: CGRect) -> CGRect {
        let row = PinnedImageControls.readoutRect(in: CGRect(origin: .zero, size: pinFrame.size))
        return CGRect(
            x: pinFrame.minX + row.minX,
            y: pinFrame.maxY - row.minY - row.height,
            width: row.width,
            height: row.height)
    }

    private func assertPillRides(
        _ readout: PinnedImageOpacityReadout, at slot: CGRect,
        _ message: String
    ) {
        XCTAssertEqual(readout.frame.minX, slot.minX, accuracy: 0.5, message)
        XCTAssertEqual(readout.frame.minY, slot.minY, accuracy: 0.5, message)
        XCTAssertEqual(readout.frame.width, slot.width, accuracy: 0.5, message)
        XCTAssertEqual(readout.frame.height, slot.height, accuracy: 0.5, message)
    }

    // The pin moves — by the everyday body drag and by a corner resize — and
    // the percentage must ride EVERY new frame, standing in the pin's top row
    // of the CURRENT frame, and it must be there again at the pin's current
    // corner after the pill hid and the pin moved on. The pill's origin was
    // captured once, at its panel's creation, and only ever re-SAYn, never
    // re-placed, so today it stays where it appeared while the pin leaves.
    func testTheReadoutRidesThePinToEveryNewFrameAndSitsAtItsOwnCornerThere() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "the readout needs a real display")
        let image = try XCTUnwrap(solidImage(120, 90))
        coordinator.pin(image, on: NSScreen.screens.first)
        let window = try XCTUnwrap(coordinator.windows.first)
        let view = try XCTUnwrap(window.contentView as? PinnedImageView)
        XCTAssertTrue(
            waitUntil { window.isVisible && window.alphaValue == 1.0 },
            "the pin's opening fade settles at full alpha in time")

        view.handleScroll(deltaY: -5)
        let readout = try XCTUnwrap(window.opacityReadout, "the pin says what it is at while scrolled")
        assertPillRides(readout, at: readoutSlot(onScreenFor: window.frame), "the pill starts in the pin's own top row")

        // The everyday move: a body drag. The pin goes where the hand goes, and
        // the number has to go with it — never stay where it was (R15).
        let centre = windowPoint(CGPoint(x: view.bounds.midX, y: view.bounds.midY), in: view)
        drag(
            view, in: window,
            from: centre,
            to: CGPoint(x: centre.x + 40, y: centre.y - 30))
        XCTAssertEqual(window.frame.width, try XCTUnwrap(coordinator.windows.first).frame.width)
        XCTAssertTrue(readout.isVisible, "the pill rides along, visible, not left behind")
        assertPillRides(
            readout, at: readoutSlot(onScreenFor: window.frame),
            "the body drag carried the pill with the pin (R15: it never stays where it was)")

        // A corner drag resizes: the pin's frame changes size, and the pill
        // has to keep its corner place in the top row OF THE NEW frame — not
        // hold an offset from some corner the pin no longer has.
        let cornerTopDown = CGPoint(x: view.bounds.maxX - 2, y: 2)
        let corner = windowPoint(cornerTopDown, in: view)
        let widthBeforeResizing = window.frame.width
        drag(
            view, in: window,
            from: corner,
            to: CGPoint(x: corner.x - 60, y: corner.y - 40))
        XCTAssertLessThan(window.frame.width, widthBeforeResizing, "sanity: the drag really resized")
        XCTAssertTrue(readout.isVisible)
        assertPillRides(
            readout, at: readoutSlot(onScreenFor: window.frame),
            "the resized pin's top row still holds the pill: its corner moved with the frame (R15)")

        // The round trip the report describes end to end: the pill's stay runs
        // out and it hides (the auto-hide the owner kept is untouched); the
        // pin moves again; the next scroll speaks. What comes back has to
        // stand at the pin's CURRENT corner — the pill's origin was captured
        // once at creation and never re-derived, so today it comes back at
        // the place the pin already left.
        XCTAssertTrue(
            waitUntil { !readout.isVisible },
            "the pill's stay runs out and it hides, as the auto-hide always did")
        let centreAfterMove = windowPoint(CGPoint(x: view.bounds.midX, y: view.bounds.midY), in: view)
        drag(
            view, in: window,
            from: centreAfterMove,
            to: CGPoint(x: centreAfterMove.x + 30, y: centreAfterMove.y))
        view.handleScroll(deltaY: -5)
        XCTAssertEqual(readout.text, "90 %", "the reshowed pill says the percentage it is at")
        assertPillRides(
            readout, at: readoutSlot(onScreenFor: window.frame),
            "the pill came back at the pin's current corner, never at its first appearance (R15)")
    }

    // R15: "no esta centrado con su fondo negro" — the number is centred
    // inside its own dark pill on both axes. Measured on the pixels that are
    // drawn, not a flag: the white text's rendered bounds are compared
    // against the pill's bounds.
    func testThePercentageIsCentredInsideItsDarkPillOnBothAxes() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "the render needs a real display")
        let image = try XCTUnwrap(solidImage(120, 90))
        coordinator.pin(image, on: NSScreen.screens.first)
        let window = try XCTUnwrap(coordinator.windows.first)
        let view = try XCTUnwrap(window.contentView as? PinnedImageView)
        XCTAssertTrue(
            waitUntil { window.isVisible && window.alphaValue == 1.0 },
            "the pin's opening fade settles at full alpha in time")

        view.handleScroll(deltaY: -5)
        let readout = try XCTUnwrap(window.opacityReadout)
        readout.say(percentage: 73)

        let pill = try XCTUnwrap(readout.contentView, "the number is drawn on the pill's own surface")
        let rep = try XCTUnwrap(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(pill.bounds.width), pixelsHigh: Int(pill.bounds.height),
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0),
            "the bitmap needs real pixel dimensions")
        NSGraphicsContext.saveGraphicsState()
        let context = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: rep))
        NSGraphicsContext.current = context
        // The pill is flipped: AppKit hands `draw(_:)` a top-down context, and
        // the manual flip reproduces it so `colorAt`'s rows are top-down too.
        context.cgContext.translateBy(x: 0, y: pill.bounds.height)
        context.cgContext.scaleBy(x: 1, y: -1)
        pill.draw(pill.bounds)
        NSGraphicsContext.restoreGraphicsState()

        var bright = [CGPoint]()
        for y in 0..<Int(pill.bounds.height) {
            for x in 0..<Int(pill.bounds.width) {
                guard let color = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                let white = 0.299 * color.redComponent + 0.587 * color.greenComponent + 0.114 * color.blueComponent
                if white > 0.6 { bright.append(CGPoint(x: x, y: y)) }
            }
        }
        XCTAssertGreaterThan(bright.count, 20, "the number is drawn: bright pixels on the dark pill")

        let textBounds = bright.reduce(
            (minX: CGFloat.greatestFiniteMagnitude, maxX: -CGFloat.greatestFiniteMagnitude,
             minY: CGFloat.greatestFiniteMagnitude, maxY: -CGFloat.greatestFiniteMagnitude)
        ) { box, point in
            (minX: min(box.minX, point.x), maxX: max(box.maxX, point.x),
             minY: min(box.minY, point.y), maxY: max(box.maxY, point.y))
        }
        let textRect = CGRect(
            x: textBounds.minX, y: textBounds.minY,
            width: textBounds.maxX - textBounds.minX, height: textBounds.maxY - textBounds.minY)
        XCTAssertEqual(
            textRect.midX, pill.bounds.midX, accuracy: 1.5,
            "the number is centred on the pill's own bounds horizontally (R15)")
        XCTAssertEqual(
            textRect.midY, pill.bounds.midY, accuracy: 1.5,
            "and vertically (R15): the number sits in the middle of its dark background")
        XCTAssertEqual(
            textRect.minX - pill.bounds.minX, pill.bounds.maxX - textRect.maxX, accuracy: 2.0,
            "equal air to the pill's two ends: nothing clumps the number to one side")
    }

    // MARK: - The cursors survive losing and regaining the focus (T11: R16)

    // R16: "funciona pero cuando pierde el foco y regreso al pin ya no salen
    // los cursores."
    //
    // Measured against today's tree, two candidates are out by the code itself:
    // nothing removes the local event monitor on resign (its one removal path
    // is the view leaving its window, which a focus change is not), and no
    // cursor state is stored for the focus change to stale. What the pin is
    // missing is what every other cursor surface of this app has — the overlay
    // canvas, the toolbar bar and panel, the cards, the editor canvas: the
    // `.activeAlways` tracking area, the delivery AppKit itself honours on a
    // never-key window regardless of what app owns the focus, and the
    // re-assertion that comes back with the app's own reactivation.
    func testTheCursorDeliveryRidesTheActiveAlwaysAreaEveryOtherSurfaceUses() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "the area needs a real display")
        let image = try XCTUnwrap(solidImage(120, 90))
        coordinator.pin(image, on: NSScreen.screens.first)
        let view = try XCTUnwrap(coordinator.windows.first?.pinnedView)
        view.updateTrackingAreas()

        let area = try XCTUnwrap(
            view.trackingAreas.first { $0.owner === view && $0.options.contains(.cursorUpdate) },
            "the pin answers its cursors through the area delivery every other cursor surface uses, not only through the event monitor's stream")
        XCTAssertTrue(
            area.options.contains(.activeAlways),
            "the area answers even while another app owns the focus: .activeAlways is the one delivery that survives a focus round trip on a never-key window")
        XCTAssertTrue(
            area.options.contains(.mouseEnteredAndExited),
            "the pointer's crossing back into the pin re-answers it")
        XCTAssertTrue(
            area.options.contains(.mouseMoved),
            "the pin's hover answers on the move as well, the way the overlay canvas gets its moves")
    }

    // The answers come back. The pin answers a real delivered cursor update at
    // the edge; the focus goes to another app (the state a loss leaves behind:
    // the system arrow); the app regains the focus (the notification NSApp
    // itself posts when it is reactivated) — and the pin's cursors answer
    // again, standing at an edge, over the body and over the ✕.
    //
    // What this harness cannot do: swap the window-server focus the way the
    // owner's hand does. The test drives exactly what that swap posts — the
    // app's own resign/become notifications — and the real delivered entry
    // points in between; the system-level round trip itself is the owner's
    // observation, not something reproducible headless.
    func testTheCursorAnswersComeBackAfterTheAppLosesAndRegainsTheFocus() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "the round trip needs a real display")
        let image = try XCTUnwrap(solidImage(120, 90))
        coordinator.pin(image, on: NSScreen.screens.first)
        let window = try XCTUnwrap(coordinator.windows.first)
        let view = try XCTUnwrap(window.pinnedView)
        let b = view.bounds
        let edgeTopDown = CGPoint(x: 2, y: b.midY)
        let bodyTopDown = CGPoint(x: b.midX, y: b.midY)
        let closeRect = PinnedImageControls.rect(for: .close, in: view.bounds)
        let closeTopDown = CGPoint(x: closeRect.midX, y: closeRect.midY)

        // The three answers the pin owns stand right now (T7's contract).
        XCTAssertTrue(
            view.cursor(at: edgeTopDown) === NSCursor.frameResize(position: .left, directions: .all),
            "the edge is the frame-resize cursor")
        XCTAssertTrue(view.cursor(at: bodyTopDown) === NSCursor.openHand, "the body is the open hand")
        XCTAssertTrue(view.cursor(at: closeTopDown) === NSCursor.arrow, "the ✕ is the arrow")

        // The pin answered the pointer at the edge, the way every real press
        // answers it: a press onto the band sets its cursor (and stores where
        // it answered), then the press lifts. A synthesized `.cursorUpdate`
        // event is not constructible headless — AppKit owns that one — so the
        // answer is delivered through the press, the surface's own route.
        view.mouseDown(with: mouseEvent(.leftMouseDown, at: windowPoint(edgeTopDown, in: view), window: window))
        view.mouseUp(with: mouseEvent(.leftMouseUp, at: windowPoint(edgeTopDown, in: view), window: window))
        XCTAssertEqual(
            NSCursor.current === NSCursor.frameResize(position: .left, directions: .all), true,
            "the pointer was carrying the pin's own answer when the focus left")
        XCTAssertTrue(
            NSCursor.current === NSCursor.frameResize(position: .left, directions: .all),
            "the pointer was carrying the pin's own answer when the focus left")

        // The focus goes to another app...
        NotificationCenter.default.post(name: NSApplication.didResignActiveNotification, object: NSApp)
        NSCursor.arrow.set()
        // ... and comes back onto the pin.
        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: NSApp)
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))

        XCTAssertTrue(
            NSCursor.current === NSCursor.frameResize(position: .left, directions: .all),
            "after the round trip the pin answered again: the cursors come back with the focus (R16)")
        XCTAssertTrue(
            view.cursor(at: edgeTopDown) === NSCursor.frameResize(position: .left, directions: .all),
            "the edge still answers the resize cursor after the trip")
        XCTAssertTrue(
            view.cursor(at: bodyTopDown) === NSCursor.openHand,
            "the body still answers the open hand after the trip")
        XCTAssertTrue(
            view.cursor(at: closeTopDown) === NSCursor.arrow,
            "the ✕ still answers the arrow after the trip")
    }

    private func cursorUpdateEvent(at point: CGPoint, windowNumber: Int) -> NSEvent {
        NSEvent.otherEvent(
            with: .cursorUpdate, location: point, modifierFlags: [], timestamp: 0,
            windowNumber: windowNumber, context: nil, subtype: 0, data1: 0, data2: 0)!
    }
}
