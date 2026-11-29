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
