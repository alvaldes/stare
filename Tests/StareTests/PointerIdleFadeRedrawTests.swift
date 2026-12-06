import AppKit
import XCTest
@testable import Stare
@testable import StareCore

/// The idle fade is computed when the highlight is drawn, so a still pointer
/// only fades if something asks the overlay to redraw. The pointer tick runs
/// at 60 fps whether or not the pointer moves; these pin that a tick with a
/// still pointer invalidates the highlight while the fade is falling, once
/// more when it lands, and never otherwise.
@MainActor
final class PointerIdleFadeRedrawTests: XCTestCase {
    /// Records the rects the overlay invalidates, the way the board's self
    /// test records its dirty rects.
    private final class RecordingOverlay: OverlayView {
        var invalidated: [NSRect] = []
        override func setNeedsDisplay(_ invalidRect: NSRect) {
            invalidated.append(invalidRect)
            super.setNeedsDisplay(invalidRect)
        }
    }

    private var now = Date(timeIntervalSinceReferenceDate: 0)
    private let spot = CGPoint(x: 200, y: 150)

    /// A pointer-mode overlay whose pointer just arrived at `spot` at time 0.
    private func makeOverlay(fadeWhenIdle: Bool = true) -> RecordingOverlay {
        let state = EditorState()
        state.pointerFadeWhenIdle = fadeWhenIdle
        let view = RecordingOverlay(frame: CGRect(x: 0, y: 0, width: 400, height: 300), state: state, onEscape: {})
        view.clock = { [unowned self] in self.now }
        view.showsOnlyPointer = true
        view.followPointer(at: spot)
        view.invalidated.removeAll()
        return view
    }

    private func tick(_ view: RecordingOverlay, at seconds: TimeInterval) {
        now = Date(timeIntervalSinceReferenceDate: seconds)
        view.followPointer(at: spot)
    }

    func testAStillPointerRedrawsWhileTheFadeFalls() {
        let view = makeOverlay()
        tick(view, at: PointerStyle.idleFadeDelay + PointerStyle.idleFadeRamp / 2)
        XCTAssertFalse(view.invalidated.isEmpty, "mid-ramp, the highlight must be drawn at its new alpha")
        view.invalidated.removeAll()
        tick(view, at: PointerStyle.idleFadeDelay + PointerStyle.idleFadeRamp * 0.75)
        XCTAssertFalse(view.invalidated.isEmpty, "every tick of the ramp moves the alpha")
    }

    func testTheFadeLandsOnceAndThenTheStillPointerRedrawsNothing() {
        let view = makeOverlay()
        tick(view, at: 3)
        XCTAssertFalse(view.invalidated.isEmpty, "the first tick past the ramp draws the landed alpha")
        view.invalidated.removeAll()
        tick(view, at: 3.5)
        tick(view, at: 10)
        XCTAssertTrue(view.invalidated.isEmpty, "a landed fade is not redrawn 60 times a second")
    }

    func testBeforeTheDelayAStillPointerRedrawsNothing() {
        let view = makeOverlay()
        tick(view, at: PointerStyle.idleFadeDelay / 2)
        XCTAssertTrue(view.invalidated.isEmpty)
    }

    func testWithTheFadeOffAStillPointerRedrawsNothing() {
        let view = makeOverlay(fadeWhenIdle: false)
        tick(view, at: PointerStyle.idleFadeDelay + PointerStyle.idleFadeRamp / 2)
        tick(view, at: 3)
        XCTAssertTrue(view.invalidated.isEmpty)
    }

    /// The behaviour the fix must keep: a move still redraws, and it brings
    /// the highlight back to full at once.
    func testAMoveAfterTheFadeRedrawsAndRestartsTheIdleClock() {
        let view = makeOverlay()
        tick(view, at: 3)
        view.invalidated.removeAll()
        now = Date(timeIntervalSinceReferenceDate: 4)
        view.followPointer(at: CGPoint(x: 220, y: 150))
        XCTAssertFalse(view.invalidated.isEmpty, "a move redraws")
        view.invalidated.removeAll()
        // Still for 0.5 s after the move: under the delay, nothing to redraw.
        now = Date(timeIntervalSinceReferenceDate: 4.5)
        view.followPointer(at: CGPoint(x: 220, y: 150))
        XCTAssertTrue(view.invalidated.isEmpty, "the idle clock restarted at the move")
    }
}
