import AppKit
import StareCore
import XCTest

@testable import Stare

/// S1: the card that appears after a capture carries a pin and a close, is
/// smaller than the plate it used to be, keeps floating above everything, and
/// a pinned card holds its spot — a later capture stacks next to the unpinned
/// ones and never moves it. These tests drive the real view and the real
/// controller: the buttons are the ones the user clicks, the dismiss policy is
/// the one the timer reads, and the stacking rule is the one the controller
/// applies.
@MainActor
final class CaptureCardTests: XCTestCase {
    /// The plate the card drew before S1, for a 1512×982 capture: the 260×170
    /// thumbnail cap plus the 8 pt backdrop on each side.
    private let oldPlate = CGSize(width: 276, height: 186)

    private func image(width: Int = 1512, height: Int = 982) -> CGImage {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.9, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    /// A solid flat capture in the given colour, for the border renders whose
    /// pixels are sampled.
    private func flat(_ fill: CGColor, width: Int = 190, height: Int = 126) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(fill)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    private func view(
        onOpen: @escaping () -> Void = {},
        onClose: @escaping () -> Void = {}
    ) -> CaptureCardView {
        CaptureCardView(image: image(), onOpen: onOpen, onClose: onClose)
    }

    private func button(_ identifier: String, in view: NSView) -> NSButton? {
        if let button = view as? NSButton, button.identifier?.rawValue == identifier { return button }
        for subview in view.subviews {
            if let found = button(identifier, in: subview) { return found }
        }
        return nil
    }

    // MARK: - The smaller plate

    /// "las card deben tener un tamaño uniforme" — every capture, wide, tall,
    /// tiny or ordinary, gets the same card, still smaller than the old plate.
    func testEveryCardHasTheSameSize() {
        let captures = [image(), image(width: 3000, height: 100), image(width: 100, height: 3000), image(width: 40, height: 20)]
        for capture in captures {
            let size = CaptureCardView.preferredSize(for: capture)
            XCTAssertEqual(size, CGSize(width: 190, height: 126), "a \(capture.width)×\(capture.height) capture")
            XCTAssertLessThan(size.width, oldPlate.width, "S1: the card must be smaller than the old plate")
            XCTAssertLessThan(size.height, oldPlate.height)
        }
    }

    /// "se rompe la imagen porque hace strech" — the capture is drawn whole,
    /// with its own proportions, centred; a small one is never enlarged.
    func testTheCaptureIsFittedIntoTheCardNeverStretched() {
        let card = CGRect(x: 0, y: 0, width: 190, height: 126)
        let wide = CaptureCardView.imageRect(imageSize: CGSize(width: 3000, height: 100), in: card)
        XCTAssertEqual(wide.width, 190, accuracy: 0.01)
        XCTAssertEqual(wide.height, 190.0 / 30, accuracy: 0.01, "the wide capture keeps its 30:1 shape")
        XCTAssertEqual(wide.midY, 63, accuracy: 0.01, "centred down the card")

        let tall = CaptureCardView.imageRect(imageSize: CGSize(width: 100, height: 3000), in: card)
        XCTAssertEqual(tall.height, 126, accuracy: 0.01)
        XCTAssertEqual(tall.width, 126.0 / 30, accuracy: 0.01, "the tall capture keeps its 1:30 shape")
        XCTAssertEqual(tall.midX, 95, accuracy: 0.01, "centred across the card")

        let tiny = CaptureCardView.imageRect(imageSize: CGSize(width: 40, height: 20), in: card)
        XCTAssertEqual(tiny.size, CGSize(width: 40, height: 20), "a capture smaller than the card is not enlarged")
        XCTAssertEqual(tiny.midX, 95, accuracy: 0.01)
        XCTAssertEqual(tiny.midY, 63, accuracy: 0.01)

        let same = CaptureCardView.imageRect(imageSize: CGSize(width: 1900, height: 1260), in: card)
        XCTAssertEqual(same, card, "a capture of the card's own shape fills it")
    }

    /// The room the fitted capture leaves is filled with the capture itself,
    /// softened and darkened — never transparent, never a stretched copy on top.
    func testTheRoomAroundAWideCaptureIsFilledNotTransparent() throws {
        let wide = flat(CGColor(srgbRed: 0.9, green: 0.2, blue: 0.2, alpha: 1), width: 600, height: 20)
        let card = CaptureCardView(image: wide, onOpen: {}, onClose: {})
        let rep = try renderedPixels(of: card)
        let scale = CGFloat(rep.pixelsWide) / rep.size.width
        let corner = try XCTUnwrap(rep.colorAt(x: rep.pixelsWide / 2, y: Int(12 * scale))?.usingColorSpace(.deviceRGB))
        XCTAssertGreaterThan(corner.alphaComponent, 0.99, "the band above the capture is painted")
        XCTAssertLessThan(corner.redComponent, 0.85, "and darker than the capture itself")
        XCTAssertGreaterThan(corner.redComponent, corner.greenComponent, "with the capture's own colour")
        let middle = try XCTUnwrap(rep.colorAt(x: rep.pixelsWide / 2, y: rep.pixelsHigh / 2)?.usingColorSpace(.deviceRGB))
        XCTAssertEqual(middle.redComponent, 0.9, accuracy: 0.03, "the capture itself is drawn untouched in the middle")
    }

    // MARK: - The borders (C3/S4)

    /// The capture colour the border renders sample against: light, so the
    /// old dark plate and the old near-opaque blue border both stand out of it.
    private static let borderFixture = CGColor(srgbRed: 0.9, green: 0.85, blue: 0.8, alpha: 1)

    /// Renders the card's own `draw` into an offscreen bitmap so the border
    /// tests measure pixels, not constants. The card's own painting is
    /// symmetric about its horizontal centre, so both horizontal edges are
    /// sampled and the bitmap's row order cannot matter.
    private func renderedPixels(of card: CaptureCardView) throws -> NSBitmapImageRep {
        let scale: CGFloat = 4
        let rep = try XCTUnwrap(
            NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: Int(card.bounds.width * scale),
                pixelsHigh: Int(card.bounds.height * scale),
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: NSColorSpaceName.deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
            )
        )
        rep.size = card.bounds.size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        card.draw(card.bounds)
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }

    /// The pixel `depth` points inside from one horizontal edge, mid-width.
    private func pixel(
        _ rep: NSBitmapImageRep,
        depth: CGFloat,
        fromTop: Bool
    ) throws -> (r: CGFloat, g: CGFloat, b: CGFloat) {
        let scale = CGFloat(rep.pixelsWide) / rep.size.width
        let offset = Int((depth * scale).rounded())
        let x = rep.pixelsWide / 2
        let y = fromTop ? offset : rep.pixelsHigh - 1 - offset
        let color = try XCTUnwrap(rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB))
        return (color.redComponent, color.greenComponent, color.blueComponent)
    }

    private func distance(
        _ a: (r: CGFloat, g: CGFloat, b: CGFloat),
        _ b: (CGFloat, CGFloat, CGFloat)
    ) -> CGFloat {
        let dr = (a.r - b.0) * (a.r - b.0)
        let dg = (a.g - b.1) * (a.g - b.1)
        let db = (a.b - b.2) * (a.b - b.2)
        return (dr + dg + db).squareRoot()
    }

    // MARK: - The two controls

    func testTheCardCarriesAPinAndACloseTheUserCanClick() {
        var closed = false
        let card = view(onClose: { closed = true })

        let pin = button(CaptureCardView.keepButtonIdentifier, in: card)
        let close = button(CaptureCardView.closeButtonIdentifier, in: card)
        XCTAssertNotNil(pin, "S1: the card must carry a pin")
        XCTAssertNotNil(close, "S1: the card must carry a close")

        close?.performClick(nil)
        XCTAssertTrue(closed, "clicking close dismisses the card")
    }

    func testClickingThePinTogglesThePinnedState() {
        let card = view()
        let pin = button(CaptureCardView.keepButtonIdentifier, in: card)
        XCTAssertEqual(card.isKeptOpen, false)

        pin?.performClick(nil)
        XCTAssertTrue(card.isKeptOpen, "S1: the pin fixes the card in place")
        pin?.performClick(nil)
        XCTAssertFalse(card.isKeptOpen, "the pin can be released again")
    }

    func testAClickOnTheCardItselfStillOpensTheEditor() {
        // The controls sit on the plate; they must not eat the click that
        // opens the editor on the rest of it. R19: a click is a press and its
        // release — the release is what delivers the entry, since the drag
        // begins from the same press.
        var opened = false
        let card = view(onOpen: { opened = true })
        let down = { (type: NSEvent.EventType, point: NSPoint) in
            NSEvent.mouseEvent(
                with: type,
                location: point,
                modifierFlags: [],
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                eventNumber: 0,
                clickCount: 1,
                pressure: type == .leftMouseDown || type == .leftMouseDragged ? 1 : 0
            )!
        }
        card.mouseDown(with: down(.leftMouseDown, CGPoint(x: 20, y: 20)))
        XCTAssertFalse(opened, "the press arms the entry; the release is the annotate click (R19)")
        card.mouseUp(with: down(.leftMouseUp, CGPoint(x: 20, y: 20)))
        XCTAssertTrue(opened)
    }

    // MARK: - The countdown (card redesign S4)

    /// A fresh card runs its 5 s down.
    func testTheCountdownRunsFiveSecondsFromTheCardAppearing() {
        let countdown = CaptureCardCountdown(startedAt: 100)
        XCTAssertEqual(CaptureCardCountdown.duration, 5)
        XCTAssertEqual(countdown.timeLeft(at: 100), 5)
        XCTAssertEqual(countdown.timeLeft(at: 102), 3)
        XCTAssertEqual(countdown.fraction(at: 102), 0.6, accuracy: 0.0001)
        XCTAssertEqual(countdown.timeLeft(at: 109), 0, "it never goes below zero")
    }

    /// "prefiero que siga desde donde se congelo." — the pointer freezes the
    /// countdown and leaving carries on from the same point, at the same speed.
    func testHoverFreezesTheCountdownAndLeavingCarriesOnFromThere() {
        var countdown = CaptureCardCountdown(startedAt: 100)
        countdown.freeze(at: 102)
        XCTAssertNil(countdown.timeLeft(at: 110), "frozen: nothing is counting down")
        XCTAssertEqual(countdown.fraction(at: 110), 0.6, accuracy: 0.0001, "the line stays where it stopped")

        countdown.resume(at: 110)
        XCTAssertEqual(countdown.timeLeft(at: 110), 3, "the 3 s that were left, not a fresh grace")
        XCTAssertEqual(countdown.timeLeft(at: 111), 2)
    }

    /// "si pon ese minimo" — leaving never gives less than 1.5 s.
    func testLeavingNeverResumesWithLessThanTheFloor() throws {
        var countdown = CaptureCardCountdown(startedAt: 100)
        countdown.freeze(at: 104.8)
        countdown.resume(at: 120)
        XCTAssertEqual(CaptureCardCountdown.resumeFloor, 1.5)
        XCTAssertEqual(try XCTUnwrap(countdown.timeLeft(at: 120)), 1.5, accuracy: 0.0001, "0.2 s left refills to the floor")
        XCTAssertEqual(countdown.fraction(at: 120), 0.3, accuracy: 0.0001, "and the line shows 1.5 of 5 s")
    }

    /// The lock: no countdown and a full line while kept open; letting it go
    /// gives the card its whole duration again.
    func testTheLockStopsTheCountdownAndShowsAFullLine() {
        var countdown = CaptureCardCountdown(startedAt: 100)
        countdown.setKeptOpen(true, at: 103)
        XCTAssertNil(countdown.timeLeft(at: 200), "kept open never closes by itself")
        XCTAssertEqual(countdown.fraction(at: 200), 1, "the line is full")

        countdown.setKeptOpen(false, at: 200)
        XCTAssertEqual(countdown.timeLeft(at: 200), 5, "released, it runs its whole duration")
    }

    /// The lock pressed and released while the pointer is over the card: the
    /// countdown stays frozen until the pointer leaves.
    func testReleasingTheLockUnderThePointerStaysFrozen() {
        var countdown = CaptureCardCountdown(startedAt: 100)
        countdown.freeze(at: 101)
        countdown.setKeptOpen(true, at: 102)
        countdown.setKeptOpen(false, at: 103)
        XCTAssertNil(countdown.timeLeft(at: 104), "still under the pointer, still frozen")
        countdown.resume(at: 104)
        XCTAssertEqual(countdown.timeLeft(at: 104), 5)
    }

    /// The card drives its border from the countdown: draining at rest, frozen
    /// and dimmed under the pointer, full and bright when kept open.
    func testTheBorderFollowsTheCountdown() throws {
        var now: TimeInterval = 100
        let card = CaptureCardView(image: image(), onOpen: {}, onClose: {}, clock: { now })
        let ring = card.countdownRing
        XCTAssertTrue(ring.isDraining, "a fresh card's border drains")
        XCTAssertEqual(ring.shownFraction, 1, accuracy: 0.0001)

        now = 102
        card.mouseEntered(with: enterExit(.mouseEntered))
        XCTAssertFalse(ring.isDraining, "the pointer freezes the border")
        XCTAssertEqual(ring.shownFraction, 0.6, accuracy: 0.0001)
        XCTAssertTrue(ring.isDimmed, "and dims it")

        card.isKeptOpen = true
        XCTAssertEqual(ring.shownFraction, 1, "the lock fills the border")
        XCTAssertFalse(ring.isDimmed, "and shows it at full strength")
        XCTAssertFalse(ring.isDraining)

        card.isKeptOpen = false
        now = 110
        card.mouseExited(with: enterExit(.mouseExited))
        XCTAssertTrue(ring.isDraining, "leaving starts the drain again")
        XCTAssertEqual(ring.shownFraction, 1, accuracy: 0.0001, "from the full duration the release gave back")
    }

    /// The line starts at the top-left corner, where Close sits, and runs
    /// clockwise: along the top edge first.
    func testTheBorderPathStartsTopLeftAndRunsClockwise() {
        let rect = CGRect(x: 0, y: 0, width: 190, height: 126)
        let path = CaptureCardCountdownRing.path(in: rect, radius: 8)
        var points: [CGPoint] = []
        path.applyWithBlock { element in
            let e = element.pointee
            if e.type == .moveToPoint || e.type == .addLineToPoint {
                points.append(e.points[0])
            }
        }
        XCTAssertEqual(points.first, CGPoint(x: 8, y: 0), "it starts just right of the top-left corner")
        XCTAssertEqual(points.dropFirst().first, CGPoint(x: 182, y: 0), "and runs along the top edge first")
    }

    private func enterExit(_ type: NSEvent.EventType) -> NSEvent {
        NSEvent.enterExitEvent(
            with: type, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: 0, context: nil,
            eventNumber: 0, trackingNumber: 0, userData: nil
        )!
    }

    // MARK: - What the card offers (card redesign S3)

    /// The labelled button names the step the delivery did not take, and Show
    /// in Finder only appears where a file exists.
    func testTheActionsFollowWhatTheDeliveryAlreadyDid() {
        let file = URL(fileURLWithPath: "/tmp/Stare-capture.png")
        let cases: [(CaptureCardDelivery, CaptureCardAction, CaptureCardAction)] = [
            (CaptureCardDelivery(copied: true, savedFile: nil), .save, .copyAgain),
            (CaptureCardDelivery(copied: false, savedFile: file), .copy, .showInFinder),
            (CaptureCardDelivery(copied: true, savedFile: file), .showInFinder, .copyAgain),
            (CaptureCardDelivery(copied: false, savedFile: nil), .save, .copy),
        ]
        for (delivery, primary, secondary) in cases {
            XCTAssertEqual(delivery.primaryAction, primary, "primary for \(delivery)")
            XCTAssertEqual(delivery.secondaryAction, secondary, "secondary for \(delivery)")
        }
        XCTAssertEqual(CaptureCardDelivery.clipboard, CaptureCardDelivery(copied: true, savedFile: nil))
    }

    // MARK: - Stacking

    func testTheStackStartsAtTheCornerMarginAndGrowsUpwards() {
        let visible = CGRect(x: 0, y: 0, width: 1512, height: 944)
        let card = CGSize(width: 202, height: 135)

        XCTAssertEqual(
            CaptureCardLayout.nextOrigin(visibleFrame: visible, cardSize: card, stackedHeight: 0, corner: .bottomRight),
            CGPoint(x: 1512 - 202 - CaptureCardLayout.margin, y: CaptureCardLayout.margin),
            "S1: the shipped default corner is bottom-right"
        )
        XCTAssertEqual(
            CaptureCardLayout.nextOrigin(
                visibleFrame: visible,
                cardSize: card,
                stackedHeight: 135 + CaptureCardLayout.gap,
                corner: .bottomRight
            ),
            CGPoint(
                x: 1512 - 202 - CaptureCardLayout.margin,
                y: CaptureCardLayout.margin + 135 + CaptureCardLayout.gap
            ),
            "S1: the second capture stacks above the first"
        )
    }

    /// S1 (owner's second pass): the stack is packed at all times. Pinning the
    /// newest card and letting the older ones go must drop the pinned card into
    /// the free slot at the bottom instead of leaving it hanging where the
    /// stack had grown to, and the next capture must land right above it.
    func testPinningTheNewestCardDropsItIntoTheFreeSlotWhenTheOthersGo() throws {
        try XCTSkipIf(NSScreen.main == nil, "needs a screen to place a card")
        let controller = CaptureCardController()
        let screen = try XCTUnwrap(NSScreen.main)

        for _ in 0..<4 { controller.show(image(), on: screen) }
        let pinned = try XCTUnwrap(controller.cards.last)
        // The slot is computed against the screen the card actually landed on, not
        // `NSScreen.main`: that one follows the key window, so on a desk with more
        // than one display it can answer with a different screen's frame between
        // the placement and this assertion, which read as the card being in the
        // wrong slot when it was not. Containment is asked of the card's centre, so
        // a card sitting on a shared edge still resolves to one screen.
        let centreOfCard = CGPoint(x: pinned.frame.midX, y: pinned.frame.midY)
        let cardScreen = try XCTUnwrap(
            NSScreen.screens.first { $0.visibleFrame.contains(centreOfCard) },
            "the pinned card has to land inside some screen's visible frame"
        )
        let bottomSlot = CaptureCardLayout.nextOrigin(
            visibleFrame: cardScreen.visibleFrame,
            cardSize: pinned.frame.size,
            stackedHeight: 0,
            corner: .bottomRight
        )
        XCTAssertGreaterThan(pinned.frame.origin.y, bottomSlot.y, "the fourth card starts higher up the stack")

        pinned.isKeptOpen = true
        for card in controller.cards where card !== pinned {
            controller.dismiss(card)
        }

        XCTAssertEqual(controller.cards.count, 1)
        XCTAssertEqual(pinned.frame.origin.y, bottomSlot.y, accuracy: 0.5, "S1: the pinned card drops into the free slot")

        controller.show(image(), on: screen)
        let next = try XCTUnwrap(controller.cards.last)
        XCTAssertGreaterThan(next.frame.origin.y, pinned.frame.origin.y, "the next capture stacks right above it")
        XCTAssertEqual(
            next.frame.origin.y,
            bottomSlot.y + pinned.frame.height + CaptureCardLayout.gap,
            accuracy: 0.5,
            "no hole is left between them"
        )
    }

    func testTheControllerNeverEvictsAPinnedCard() throws {
        try XCTSkipIf(NSScreen.main == nil, "needs a screen to place a card")
        let controller = CaptureCardController()
        let screen = try XCTUnwrap(NSScreen.main)

        controller.show(image(), on: screen)
        let pinned = try XCTUnwrap(controller.cards.first)
        pinned.isKeptOpen = true

        for _ in 0..<CaptureCardController.maximumUnpinnedCards {
            controller.show(image(), on: screen)
        }

        XCTAssertEqual(controller.cards.count, CaptureCardController.maximumUnpinnedCards + 1,
                       "S1: the cap counts the unpinned cards only")
        XCTAssertTrue(controller.cards.contains { $0 === pinned }, "S1: a pinned card is never evicted")
        XCTAssertEqual(
            pinned.level.rawValue,
            SurfaceLevel.captureCard.rawValue,
            "S1: the card stays above the palettes and the overlay"
        )
    }

    // MARK: - Placement (T1-T3, S1, S4)

    /// T1/S1: the corner is a parameter of the whole stack — with the
    /// bottom-left chosen, both cards grow from the left edge, the second
    /// above the first, gap apart.
    func testTheStackFollowsTheChosenCorner() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "needs a screen to place a card")
        let controller = CaptureCardController()
        controller.apply(
            preference: CardPreference(corner: .bottomLeft, display: .main, follow: .none)
        )
        let screen = try XCTUnwrap(NSScreen.screens.first)

        controller.show(image(), on: screen)
        controller.show(image(), on: screen)
        let cards = controller.openCards
        XCTAssertEqual(cards.count, 2)

        let expected = CaptureCardLayout.origins(
            sizes: cards.map { $0.frame.size },
            visibleFrame: screen.visibleFrame,
            corner: .bottomLeft
        )
        for (card, origin) in zip(cards, expected) {
            XCTAssertEqual(card.frame.origin, origin, "the whole stack moves with the chosen corner")
        }
    }

    /// T3/S7: a follow change repacks, never re-creates — the same card
    /// objects move, and their order and corner survive the trip.
    func testAFollowChangeRepacksInsteadOfRecreating() throws {
        try XCTSkipIf(NSScreen.screens.count < 2, "needs a second display to follow onto")
        let controller = CaptureCardController()
        let from = try XCTUnwrap(NSScreen.screens.first)
        let to = try XCTUnwrap(NSScreen.screens.last)
        controller.followTargetForTesting = { _ in to }

        controller.show(image(), on: from)
        controller.show(image(), on: from)
        let first = try XCTUnwrap(controller.cards.first)
        let second = try XCTUnwrap(controller.cards.last)

        controller.reposition(preference: CardPreference(follow: .focus))

        XCTAssertTrue(controller.cards.first === first, "same card — the stack is never re-created")
        XCTAssertTrue(controller.cards.last === second)
        let expected = CaptureCardLayout.origins(
            sizes: [first, second].map { $0.frame.size },
            visibleFrame: to.visibleFrame,
            corner: .bottomRight
        )
        XCTAssertEqual(first.frame.origin, expected[0], "oldest at the bottom, on the display followed to")
        XCTAssertEqual(second.frame.origin, expected[1], "order and gap survive")
    }

    /// T3/L5: a follow that resolves to the screen the stack is already on
    /// does nothing — no churn, no flicker.
    func testFollowResolvingToTheStacksOwnScreenDoesNothing() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "needs a screen to place a card")
        let controller = CaptureCardController()
        controller.show(image(), on: NSScreen.main)
        let card = try XCTUnwrap(controller.cards.first)
        let frame = card.frame
        controller.followTargetForTesting = { _ in card.screen }

        controller.reposition(preference: CardPreference(follow: .focus))

        XCTAssertEqual(card.frame, frame, "same screen: the repack never runs")
        XCTAssertTrue(controller.cards.first === card)
    }

    // MARK: - The cursor

    /// S1 (owner's second pass): neither the drawing overlay's crosshair nor
    /// the board's crosshair may leak onto a capture card — it is a result you
    /// click, not a canvas.
    func testThePointerOverTheCardIsTheArrowEvenWhileDrawing() {
        let card = view()
        NSCursor.crosshair.set()
        card.cursorUpdate(with: NSEvent())
        XCTAssertEqual(NSCursor.current, NSCursor.arrow, "the card answers with the arrow, not the tool's cursor")
    }

    // MARK: - The borders (C3/S4)

    /// The black border the card used to wear goes, and the picture runs to
    /// the card's edge. Where the border lived: `CaptureCardView.draw(_:)` —
    /// the old card painted `CGColor(gray: 0.08, alpha: 0.92)` over the plate
    /// inset by 1 pt, behind a thumbnail inset 6 pt more, and THAT dark
    /// backdrop read as the card's black border. Measured, not assumed.
    func testTheCardsBorderIsGoneAndThePictureRunsToTheEdge() throws {
        let card = CaptureCardView(image: flat(Self.borderFixture), onOpen: {}, onClose: {})
        let rep = try renderedPixels(of: card)
        let expected: (CGFloat, CGFloat, CGFloat) = (0.9, 0.85, 0.8)
        // Right at the edge the old card showed either the dark plate or the
        // 1 pt rim where it started; depth 0.5, 2 and 5 pt all sat inside the
        // dark backdrop (and the picture stopped 6 pt short). Now every one of
        // them is the capture's own colour, from both edges.
        for depth in [CGFloat(0.5), 2, 5] {
            for fromTop in [true, false] {
                let sampled = try pixel(rep, depth: depth, fromTop: fromTop)
                XCTAssertLessThan(
                    distance(sampled, expected), 0.05,
                    "at \(depth) pt from the \(fromTop ? "top" : "bottom") edge the picture is the capture, not a border"
                )
            }
        }
        // And nowhere does the old plate's dark colour survive.
        let deepSample = try pixel(rep, depth: 3, fromTop: false)
        XCTAssertGreaterThan(
            distance(deepSample, (0.08, 0.08, 0.08)), 0.25,
            "no dark plate is drawn anywhere near the edges"
        )
    }

    /// The kept-open stroke `draw(_:)` used to paint is gone: the countdown
    /// ring is now the only border, and a card kept open shows it full. The
    /// picture itself stays untouched to the edge.
    func testAKeptOpenCardPaintsNoSecondBorder() throws {
        let card = CaptureCardView(image: flat(Self.borderFixture), onOpen: {}, onClose: {})
        card.isKeptOpen = true
        let rep = try renderedPixels(of: card)
        let fixture: (CGFloat, CGFloat, CGFloat) = (0.9, 0.85, 0.8)
        for fromTop in [true, false] {
            let rim = try pixel(rep, depth: 0.5, fromTop: fromTop)
            XCTAssertLessThan(distance(rim, fixture), 0.05, "the picture runs to the edge, unstroked")
        }
        XCTAssertEqual(card.countdownRing.shownFraction, 1, "the ring is the kept-open border, full")
    }
}
