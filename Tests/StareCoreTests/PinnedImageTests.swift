import AppKit
import CoreGraphics
import XCTest
@testable import StareCore

/// The pure decisions behind pinning the captured image (T4/S6): where the
/// floating window lands, how scroll resizes it, how opacity steps, the
/// click-through lock state machine, which pinned window a lock toggle
/// reaches, and where the hover controls sit. No AppKit here — the window is
/// thin glue over these decisions, covered in StareTests.
final class PinnedImageTests: XCTestCase {

    // MARK: - Initial size

    func testInitialSizeUsesTheNaturalPointSizeWhenItAlreadyFits() {
        let size = PinnedImageGeometry.initialSize(
            imageSize: CGSize(width: 400, height: 300),
            bounds: CGSize(width: 2000, height: 1200)
        )
        XCTAssertEqual(size, CGSize(width: 400, height: 300))
    }

    func testInitialSizeScalesAnOversizedImageDownAndKeepsTheAspect() {
        let size = PinnedImageGeometry.initialSize(
            imageSize: CGSize(width: 2240, height: 1680),
            bounds: CGSize(width: 2000, height: 1200)
        )
        XCTAssertEqual(size.width, PinnedImageGeometry.maxInitialSize.width, accuracy: 1)
        XCTAssertEqual(size.height, PinnedImageGeometry.maxInitialSize.height, accuracy: 1)
    }

    func testInitialSizeNeverExceedsTheScreenItWillLandOn() {
        let size = PinnedImageGeometry.initialSize(
            imageSize: CGSize(width: 2000, height: 1000),
            bounds: CGSize(width: 300, height: 200)
        )
        XCTAssertLessThanOrEqual(size.width, 300)
        XCTAssertLessThanOrEqual(size.height, 200)
        let aspect = Double(size.width) / Double(size.height)
        XCTAssertEqual(aspect, 2.0, accuracy: 0.05, "the resize keeps the image's aspect")
    }

    // MARK: - Initial placement

    // T4 corner fix: the human's report was that a pin centred on the display
    // "queda raro". The rule now: a pin opens against the same bottom-right
    // corner the capture card occupies, offset from the card's slot so both
    // are readable — it only reaches the middle of the display if the user
    // drags it there.
    func testInitialOriginNestsThePinBesideTheCaptureCardCorner() {
        let origin = PinnedImageGeometry.initialOrigin(
            size: CGSize(width: 300, height: 200),
            in: CGRect(x: 0, y: 0, width: 1000, height: 800)
        )
        // The card's corner inset plus its widest plate plus the gap kept
        // between the two — the pin's right edge sits left of that slot.
        XCTAssertEqual(
            origin.x,
            1000 - PinnedImageGeometry.cardCornerInset - PinnedImageGeometry.cardSlotWidth
                - PinnedImageGeometry.pinCardGap - 300)
        // The bottom edge aligns with the card's own bottom margin.
        XCTAssertEqual(origin.y, PinnedImageGeometry.cardCornerInset)
    }

    func testInitialOriginKeepsTheCornerRuleOnADisplayThatDoesNotStartAtTheOrigin() {
        // A second display's visible frame has nonzero insets; the rule is
        // about the corner, not about a zero origin.
        let origin = PinnedImageGeometry.initialOrigin(
            size: CGSize(width: 200, height: 150),
            in: CGRect(x: 1440, y: 30, width: 1000, height: 800)
        )
        XCTAssertEqual(
            origin.x,
            1440 + 1000 - PinnedImageGeometry.cardCornerInset
                - PinnedImageGeometry.cardSlotWidth - PinnedImageGeometry.pinCardGap - 200)
        XCTAssertEqual(origin.y, 30 + PinnedImageGeometry.cardCornerInset)
    }

    func testTheInitialPlacementNeverCoversTheCaptureCardSlot() {
        let bounds = CGRect(x: 100, y: 50, width: 1400, height: 900)
        let size = CGSize(width: 400, height: 300)
        let frame = CGRect(
            origin: PinnedImageGeometry.initialOrigin(size: size, in: bounds),
            size: size)
        // The widest card the controller can show, at the corner the
        // controller nests it in: inset from the edges, its own height.
        let cardSlot = CGRect(
            origin: CGPoint(
                x: bounds.maxX - PinnedImageGeometry.cardCornerInset - PinnedImageGeometry.cardSlotWidth,
                y: bounds.minY + PinnedImageGeometry.cardCornerInset),
            size: CGSize(
                width: PinnedImageGeometry.cardSlotWidth,
                height: PinnedImageGeometry.cardSlotHeight))
        XCTAssertFalse(
            frame.intersects(cardSlot),
            "\(frame) covers the card slot \(cardSlot) — the pin must sit beside it, both readable")
    }

    func testInitialOriginStaysInsideTheScreen() {
        let origin = PinnedImageGeometry.initialOrigin(
            size: CGSize(width: 900, height: 700),
            in: CGRect(x: 0, y: 0, width: 1000, height: 800)
        )
        let frame = CGRect(origin: origin, size: CGSize(width: 900, height: 700))
        XCTAssertTrue(CGRect(x: 0, y: 0, width: 1000, height: 800).contains(frame))
    }

    // MARK: - Opacity (R1)

    // R1 is a re-reading of the v0.7 two-steps complaint (L2): the owner wants
    // the scroll to take the pin to ANY percentage between the two ends — the
    // shipped step of a flat 0.1 per wheel event measured at the fix's RED run
    // as one gesture's burst sweeping the whole range and parking at an end.
    // The rule now: the alpha follows the scrolled points, so an intermediate
    // is a place the pin rests at.
    func testTheScrollMovesTheOpacityContinuouslyBetweenItsEnds() {
        var opacity = PinnedImageGeometry.continuousOpacity(1.0, delta: -5)
        XCTAssertEqual(opacity, 0.95, accuracy: 0.001, "a small scroll leaves full alpha behind")
        opacity = PinnedImageGeometry.continuousOpacity(opacity, delta: -20)
        XCTAssertEqual(opacity, 0.75, accuracy: 0.001, "any intermediate percentage is reachable exactly")
        for _ in 0..<60 { opacity = PinnedImageGeometry.continuousOpacity(opacity, delta: -5) }
        XCTAssertEqual(
            opacity, PinnedImageGeometry.minimumOpacity, accuracy: 0.001,
            "the floor is where casi invisible is")
        opacity = PinnedImageGeometry.continuousOpacity(opacity, delta: 24)
        XCTAssertEqual(opacity, 0.44, accuracy: 0.001, "the walk up reaches intermediates too")
        opacity = PinnedImageGeometry.continuousOpacity(opacity, delta: 5_000)
        XCTAssertEqual(opacity, 1.0, accuracy: 0.001, "the ceiling is fully visible")
    }

    func testASingleScrollEventCanNeverJumpAFullStepOfTheRange() {
        // The two-states defect: whatever the event's own magnitude, one event
        // moves the alpha by that magnitude's worth — never a flat tenth.
        let after = PinnedImageGeometry.continuousOpacity(1.0, delta: -2)
        XCTAssertEqual(after, 0.98, accuracy: 0.001)
        XCTAssertGreaterThan(
            after, PinnedImageGeometry.minimumOpacity,
            "one event alone cannot reach the floor from the top")
    }

    // MARK: - The fade curve (B6)

    // "float pin image needs a better fade step, now just have 2 steps and it
    // is not smooth." The window crossfades its alpha through this curve, so
    // the change of state has no visible start or stop instead of the two
    // flat steps invisible→visible it had. Smoothstep: zero slope at both
    // ends, the exact middle at half progress.
    func testTheFadeCurveStartsInvisibleEndsSolidAndIsHalfwayAtTheMiddle() {
        XCTAssertEqual(PinnedImageFade.alpha(atProgress: 0), 0, accuracy: 0.001, "the fade starts from nothing")
        XCTAssertEqual(PinnedImageFade.alpha(atProgress: 1), 1, accuracy: 0.001, "the pin ends all the way there")
        XCTAssertEqual(
            PinnedImageFade.alpha(atProgress: 0.5), 0.5, accuracy: 0.001,
            "the middle of the fade is the exact middle of the alpha")
    }

    func testTheFadeCurveNeverGoesBackwards() {
        var previous = PinnedImageFade.alpha(atProgress: 0)
        for step in 1...100 {
            let current = PinnedImageFade.alpha(atProgress: Double(step) / 100)
            XCTAssertGreaterThanOrEqual(
                current, previous,
                "at progress \(step)/100 the alpha went backwards — a fade that stutters is two steps again")
            previous = current
        }
    }

    func testTheFadeCurveClampsOutsideTheProgressRange() {
        XCTAssertEqual(
            PinnedImageFade.alpha(atProgress: -1), 0, accuracy: 0.001,
            "progress below the range holds at the invisible end")
        XCTAssertEqual(
            PinnedImageFade.alpha(atProgress: 2), 1, accuracy: 0.001,
            "progress above the range holds at the solid end")
    }

    func testTheFadeLastsLongEnoughToBeAFade() {
        XCTAssertGreaterThan(
            PinnedImageFade.duration, 0,
            "a zero-length fade is the blink the fade replaces")
    }

    // MARK: - One control, and it closes (B7)

    // The human's rule: "float pin image just need 1 btn and it is the close
    // one." The pinned badge and the lock went with it — a second control is
    // a second thing to explain, and the pin now has its own entry point in
    // the capture card and the history's context menu instead.
    func testTheOnlyControlAPinnedImageDrawsIsClose() {
        XCTAssertEqual(
            PinnedImageControls.Kind.allCases, [.close],
            "the pin draws exactly one control, and it is the close one")
        let bounds = CGRect(x: 0, y: 0, width: 300, height: 220)
        let close = PinnedImageControls.rect(for: .close, in: bounds)
        XCTAssertTrue(
            bounds.insetBy(dx: -1, dy: -1).contains(close),
            "\(close) outside \(bounds)")
        XCTAssertEqual(
            close.maxX, bounds.maxX - PinnedImageControls.cornerInset, accuracy: 0.5,
            "the one control rides the top-right corner")
        XCTAssertEqual(close.minY, PinnedImageControls.cornerInset, accuracy: 0.5)
        XCTAssertEqual(
            PinnedImageControls.rects(in: bounds), [close],
            "the clickable control area is that one rect and nothing else")
    }

    // The rest of the surface belongs to the drag: no invisible second target
    // may swallow a press the human meant as "move this out of the way".
    func testTheBodyOfThePinIsNotAControl() {
        let bounds = CGRect(x: 0, y: 0, width: 300, height: 220)
        let body = CGPoint(x: bounds.midX, y: bounds.midY)
        XCTAssertFalse(
            PinnedImageControls.rects(in: bounds).contains { $0.contains(body) },
            "the middle of the image is drag surface, not a button")
    }

    // MARK: - The percentage inside the pin, and air for the ✕ and the number (T6: R9, R10)

    // R9 as the owner closed it (backlog-v0.8 L29): "el porcentaje va en la
    // esquina superior izquierda" — the number takes the pin's own top-LEFT
    // corner, at the same inset the ✕ keeps on the right, sharing its row.
    func testTheReadoutSitsInTheTopLeftCornerOfThePin() {
        let bounds = CGRect(x: 0, y: 0, width: 300, height: 220)
        let close = PinnedImageControls.rect(for: .close, in: bounds)
        let readout = PinnedImageControls.readoutRect(in: bounds)
        // Both ride the top row at the same height...
        XCTAssertEqual(readout.minY, close.minY, accuracy: 0.5, "the percentage shares the ✕'s top row")
        XCTAssertLessThanOrEqual(readout.maxY, close.maxY + 0.5)
        // ...and the number sits in the left corner, as far from the pin's left
        // edge as the ✕ sits from its right one.
        XCTAssertEqual(
            readout.minX - bounds.minX, bounds.maxX - close.maxX, accuracy: 0.5,
            "the percentage takes the pin's top-left corner, mirroring the ✕'s inset")
        XCTAssertLessThanOrEqual(readout.maxX, close.minX - 0.5, "the number and the ✕ never overlap")
    }

    // The one-control contract (B7) is untouched: the percentage is a readout,
    // not a button — it owns no click area, and the ✕ is still the surface's
    // only control.
    func testThePercentageIsAReadoutNotAButton() {
        let bounds = CGRect(x: 0, y: 0, width: 300, height: 220)
        let readout = PinnedImageControls.readoutRect(in: bounds)
        XCTAssertEqual(
            PinnedImageControls.rects(in: bounds).count, 1,
            "the one-control contract stays: only the ✕ is a control")
        XCTAssertFalse(
            PinnedImageControls.rects(in: bounds).contains { $0.intersects(readout) },
            "the percentage is never a click target of its own")
    }

    // R10: "que en el % tambien tenga espacio" — the pill carries the widest
    // number the pin can say ("100 %") with air on both sides, the same metrics
    // the pill draws with (11 pt semibold).
    func testTheReadoutCarriesTheWidestPercentageWithoutSqueezingIt() {
        let bounds = CGRect(x: 0, y: 0, width: 300, height: 220)
        let readout = PinnedImageControls.readoutRect(in: bounds)
        let text = NSAttributedString(
            string: "100 %",
            attributes: [.font: NSFont.systemFont(ofSize: 11, weight: .semibold)])
        XCTAssertLessThanOrEqual(
            text.size().width,
            readout.width - 2 * PinnedImageControls.readoutTextPadding,
            "'100 %' at \(text.size().width) pt needs both its paddings inside '\(readout.width) pt'")
    }

    // Even the narrowest pin the resize floor allows holds the whole top row:
    // the pill keeps its corner inset and still clears the ✕, or the number
    // would collide with the close on a small pin (R9).
    func testTheTopRowFitsEvenOnTheNarrowestPin() {
        let bounds = CGRect(origin: .zero, size: CGSize(width: PinnedImageGeometry.minWidth, height: 90))
        let close = PinnedImageControls.rect(for: .close, in: bounds)
        let readout = PinnedImageControls.readoutRect(in: bounds)
        XCTAssertEqual(
            readout.minX - bounds.minX, PinnedImageControls.cornerInset, accuracy: 0.5,
            "the narrowest pin \(bounds.width) pt still holds the pill in its corner")
        XCTAssertLessThanOrEqual(
            readout.maxX, close.minX - PinnedImageControls.readoutGap + 0.5,
            "the pill still keeps its gap from the ✕ at the resize floor")
    }

    // MARK: - The ⌥⇧I rule (T4 closing fix)

    func testASecondKeyboardPinTakesTheTopmostPinDownInsteadOfPinningAnother() {
        XCTAssertEqual(
            PinnedImagePinRule.keyboardPin(hasPinnedImages: false, hasCaptures: true), .pin,
            "a clear screen pins the session's latest capture")
        XCTAssertEqual(
            PinnedImagePinRule.keyboardPin(hasPinnedImages: true, hasCaptures: true), .dismissTopmost,
            "the second press takes the frontmost pin down — never a stack")
        XCTAssertEqual(
            PinnedImagePinRule.keyboardPin(hasPinnedImages: true, hasCaptures: false), .dismissTopmost,
            "the keyboard reaches through the click-through lock")
        XCTAssertEqual(
            PinnedImagePinRule.keyboardPin(hasPinnedImages: false, hasCaptures: false), .nothingToPin,
            "nothing captured yet is reportable, never a silent key")
    }

    // MARK: - The no-op feedback (T4 closing fix)

    func testThePinShortcutsSaySomethingWhenTheyCannotAct() {
        XCTAssertEqual(PinnedImageFeedback.nothingCapturedYet.title, "Nothing captured yet")
    }

    // MARK: - The user resizes it (B8)

    // "float pin image should be able to resize it by the user, so can have
    // diferent sizes as need it." The whole perimeter is a resize band, the
    // body still moves the window, and the size the human chose is the size the
    // next pin opens with. The zone lives in the view's flipped, top-down space
    // (the same space `PinnedImageControls.rect` speaks), while the frame math
    // speaks AppKit screen coordinates, where y grows upward — so the drag
    // delta arrives in screen terms.
    private let desk = CGRect(x: 0, y: 0, width: 1440, height: 900)

    func testThePerimeterIsTheResizeBandAndTheMiddleIsNot() {
        let bounds = CGRect(x: 0, y: 0, width: 300, height: 200)
        XCTAssertEqual(PinnedImageResize.edge(at: CGPoint(x: 299, y: 100), in: bounds), .right)
        XCTAssertEqual(PinnedImageResize.edge(at: CGPoint(x: 1, y: 100), in: bounds), .left)
        XCTAssertEqual(PinnedImageResize.edge(at: CGPoint(x: 150, y: 1), in: bounds), .top)
        XCTAssertEqual(PinnedImageResize.edge(at: CGPoint(x: 150, y: 199), in: bounds), .bottom)
        XCTAssertEqual(PinnedImageResize.edge(at: CGPoint(x: 1, y: 1), in: bounds), .topLeft)
        XCTAssertEqual(PinnedImageResize.edge(at: CGPoint(x: 299, y: 1), in: bounds), .topRight)
        XCTAssertEqual(PinnedImageResize.edge(at: CGPoint(x: 1, y: 199), in: bounds), .bottomLeft)
        XCTAssertEqual(PinnedImageResize.edge(at: CGPoint(x: 299, y: 199), in: bounds), .bottomRight)
        XCTAssertNil(
            PinnedImageResize.edge(at: CGPoint(x: 150, y: 100), in: bounds),
            "the middle of the image drags the window, it never resizes it")
    }

    func testDraggingTheRightEdgeGrowsTheWidthAndTheHeightFollowsTheAspect() {
        let start = CGRect(x: 100, y: 100, width: 200, height: 100)
        let frame = PinnedImageResize.frame(
            from: start, edge: .right, drag: CGSize(width: 100, height: 0), in: desk)
        XCTAssertEqual(frame.width, 300, accuracy: 1, "the width follows the pointer")
        XCTAssertEqual(frame.height, 150, accuracy: 1, "the image is never squashed: the aspect holds")
        XCTAssertEqual(frame.minX, start.minX, accuracy: 1, "the opposite edge stays put")
    }

    func testDraggingTheLeftEdgeAnchorsTheRightEdge() {
        let start = CGRect(x: 100, y: 100, width: 200, height: 100)
        let frame = PinnedImageResize.frame(
            from: start, edge: .left, drag: CGSize(width: -100, height: 0), in: desk)
        XCTAssertEqual(frame.width, 300, accuracy: 1, "dragging left grows away from the anchored edge")
        XCTAssertEqual(frame.maxX, start.maxX, accuracy: 1, "the right edge is the anchor")
    }

    func testDraggingTheTopEdgeAnchorsTheBottomAndKeepsTheAspect() {
        let start = CGRect(x: 100, y: 100, width: 200, height: 100)
        let frame = PinnedImageResize.frame(
            from: start, edge: .top, drag: CGSize(width: 0, height: 50), in: desk)
        XCTAssertEqual(frame.height, 150, accuracy: 1)
        XCTAssertEqual(frame.width, 300, accuracy: 1, "the width still follows the image's own aspect")
        XCTAssertEqual(frame.minY, start.minY, accuracy: 1, "the bottom edge is the anchor")
    }

    func testACornerResizesOnTheLargerDragAndAnchorsTheOppositeCorner() {
        let start = CGRect(x: 100, y: 100, width: 200, height: 100)
        let byWidth = PinnedImageResize.frame(
            from: start, edge: .topRight, drag: CGSize(width: 100, height: 10), in: desk)
        XCTAssertEqual(byWidth.width, 300, accuracy: 1)
        XCTAssertEqual(byWidth.minX, start.minX, accuracy: 1)
        XCTAssertEqual(byWidth.minY, start.minY, accuracy: 1, "the opposite corner stays put")

        let byHeight = PinnedImageResize.frame(
            from: start, edge: .topRight, drag: CGSize(width: 10, height: 50), in: desk)
        XCTAssertEqual(byHeight.height, 150, accuracy: 1, "a mostly vertical drag grows the height")
        XCTAssertEqual(byHeight.width, 300, accuracy: 1)
    }

    func testResizingStopsAtTheFloorAndNeverLeavesTheScreen() {
        let start = CGRect(x: 100, y: 100, width: 200, height: 100)
        let tiny = PinnedImageResize.frame(
            from: start, edge: .right, drag: CGSize(width: -1_000, height: 0), in: desk)
        XCTAssertEqual(tiny.width, PinnedImageGeometry.minWidth, accuracy: 1, "an unreadable pin is not a size")

        let huge = PinnedImageResize.frame(
            from: start, edge: .left, drag: CGSize(width: -5_000, height: 0), in: desk)
        XCTAssertEqual(huge.width, desk.width, accuracy: 1, "a pin never grows wider than its screen")
        XCTAssertTrue(desk.contains(huge), "\(huge) left \(desk)")
        XCTAssertLessThanOrEqual(huge.height, desk.height)

        // A tall image hits the screen's height first, and the width follows.
        let tall = PinnedImageResize.frame(
            from: CGRect(x: 100, y: 100, width: 100, height: 200), edge: .right,
            drag: CGSize(width: 5_000, height: 0), in: desk)
        XCTAssertEqual(tall.height, desk.height, accuracy: 1)
        XCTAssertLessThanOrEqual(tall.width, desk.width)
        XCTAssertTrue(desk.contains(tall), "\(tall) left \(desk)")
    }

    func testTheRememberedSizeIsTheSizeTheNextPinOpensWith() {
        let image = CGSize(width: 1_000, height: 500)
        let bounds = CGSize(width: 1_440, height: 900)
        let first = PinnedImageGeometry.initialSize(imageSize: image, bounds: bounds)
        XCTAssertEqual(first, PinnedImageGeometry.initialSize(imageSize: image, bounds: bounds, remembered: nil))

        let chosen = CGSize(width: 700, height: 350)
        XCTAssertEqual(
            PinnedImageGeometry.initialSize(imageSize: image, bounds: bounds, remembered: chosen), chosen,
            "the size the human dragged is the size the next pin opens with")

        // A remembered size still fits a smaller screen, aspect included, and a
        // remembered width below the floor comes back to the floor.
        let small = PinnedImageGeometry.initialSize(
            imageSize: image, bounds: CGSize(width: 400, height: 300), remembered: chosen)
        XCTAssertLessThanOrEqual(small.width, 400)
        XCTAssertLessThanOrEqual(small.height, 300)
        XCTAssertEqual(small.width / small.height, 2, accuracy: 0.02)
        let floored = PinnedImageGeometry.initialSize(
            imageSize: image, bounds: bounds, remembered: CGSize(width: 10, height: 5))
        XCTAssertEqual(floored.width, PinnedImageGeometry.minWidth, accuracy: 1)
    }

    // MARK: - Hotkey defaults

    func testTheCaptureHistoryOwnsTheOneFixedShortcutThePinUsedToHave() {
        // ⌥⇧I opens the capture history now. The pin registers no global key of
        // its own any more — the card's pin button and the menu's Pin Image are
        // its path — so nothing else may claim the binding the history holds.
        let optionShiftI = HotkeyBinding(key: .i, modifiers: [.option, .shift])
        XCTAssertEqual(HotkeyAction.captureHistory.defaultBinding, optionShiftI)
        for action in HotkeyAction.allCases where action != .captureHistory {
            XCTAssertNotEqual(action.defaultBinding, optionShiftI)
        }
        // ⌘⇧0 stays reserved for the OCR gesture.
        XCTAssertNotEqual(HotkeyAction.captureHistory.defaultBinding.key, .o)
    }
}
