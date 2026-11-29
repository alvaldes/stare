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

    // MARK: - Scroll resize

    func testScrollGrowsTheWindowAndKeepsTheAspect() {
        let frame = PinnedImageGeometry.resizedFrame(
            CGRect(x: 100, y: 100, width: 300, height: 200),
            steps: 1,
            in: CGRect(x: 0, y: 0, width: 2000, height: 1200)
        )
        XCTAssertGreaterThan(frame.width, 300)
        XCTAssertLessThanOrEqual(frame.width, 2000)
        let aspect = Double(frame.width) / Double(frame.height)
        XCTAssertEqual(aspect, 1.5, accuracy: 0.02)
    }

    func testScrollShrinksTheWindowNeverBelowTheMinimumWidth() {
        var frame = CGRect(x: 100, y: 100, width: 200, height: 100)
        for _ in 0..<12 {
            frame = PinnedImageGeometry.resizedFrame(
                frame, steps: -1, in: CGRect(x: 0, y: 0, width: 2000, height: 1200))
        }
        XCTAssertGreaterThanOrEqual(
            frame.width, PinnedImageGeometry.minWidth,
            "shrinking stops at the floor instead of collapsing to nothing")
    }

    func testScrollGrowthNeverLeavesTheScreen() {
        var frame = CGRect(x: 100, y: 100, width: 400, height: 200)
        let bounds = CGRect(x: 0, y: 0, width: 800, height: 600)
        for _ in 0..<12 {
            frame = PinnedImageGeometry.resizedFrame(frame, steps: 1, in: bounds)
        }
        XCTAssertTrue(bounds.contains(frame), "\(frame) left \(bounds)")
    }

    func testAResizedWindowStaysInsideTheScreen() {
        let bounds = CGRect(x: 0, y: 0, width: 800, height: 600)
        // A window pinned near a corner grows toward the screen, not off it.
        let frame = PinnedImageGeometry.resizedFrame(
            CGRect(x: 650, y: 500, width: 140, height: 90),
            steps: 1,
            in: bounds
        )
        XCTAssertTrue(bounds.contains(frame), "\(frame) left \(bounds)")
    }

    // MARK: - Opacity

    func testOpacityStepsByATenthAndClampsAtBothEnds() {
        var opacity = PinnedImageGeometry.steppedOpacity(1.0, direction: 1)
        XCTAssertEqual(opacity, 1.0, accuracy: 0.001, "the ceiling is 1.0")
        opacity = PinnedImageGeometry.steppedOpacity(opacity, direction: -1)
        XCTAssertEqual(opacity, 0.9, accuracy: 0.001)
        for _ in 0..<20 { opacity = PinnedImageGeometry.steppedOpacity(opacity, direction: -1) }
        XCTAssertEqual(
            opacity, PinnedImageGeometry.minimumOpacity, accuracy: 0.001,
            "the floor is \(PinnedImageGeometry.minimumOpacity)")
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
