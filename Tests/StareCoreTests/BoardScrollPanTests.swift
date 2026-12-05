import Foundation
import XCTest

@testable import StareCore

/// Tests for the board's scroll gate (scrolling pans the board): a plain
/// scroll pans the page by the event's own content-directed delta on both
/// axes, ⌘ keeps belonging to the zoom, and the wind-down and momentum tail
/// of a zoom gesture pan nothing.
final class BoardScrollPanTests: XCTestCase {
    // MARK: A plain scroll pans

    func testAPlainVerticalScrollPansThePageByTheRawDelta() {
        let decision = BoardScrollPan.decide(for: BoardScrollPan.Event(deltaY: 12))
        XCTAssertEqual(decision, .pan(delta: CGSize(width: 0, height: 12)))
    }

    func testASidewaysScrollPansBothAxesWithoutAModifier() {
        let decision = BoardScrollPan.decide(for: BoardScrollPan.Event(deltaX: -7, deltaY: 3))
        XCTAssertEqual(decision, .pan(delta: CGSize(width: -7, height: 3)))
    }

    func testTheDeltaReachesThePanUnnormalised() {
        // The content-directed delta already carries the natural-scrolling
        // setting: the gate never negates it, so the number AppKit reports is
        // the number the page moves by.
        let decision = BoardScrollPan.decide(for: BoardScrollPan.Event(deltaX: 4, deltaY: -9))
        XCTAssertEqual(decision, .pan(delta: CGSize(width: 4, height: -9)))
    }

    // MARK: ⌘ stays the zoom

    func testCommandScrollBelongsToTheZoom() {
        XCTAssertEqual(BoardScrollPan.decide(for: BoardScrollPan.Event(deltaY: 12, commandHeld: true)), .zoom)
    }

    func testCommandMomentumIsStillTheZoomsToRefuse() {
        // The zoom gesture is the one that rejects momentum; this gate must
        // not swallow the event for it.
        let decision = BoardScrollPan.decide(
            for: BoardScrollPan.Event(deltaY: 400, momentumPhase: .continued, commandHeld: true))
        XCTAssertEqual(decision, .zoom)
    }

    // MARK: The wind-down of a zoom gesture pans nothing

    func testTheWindDownAfterCommandIsReleasedPansNothing() {
        let decision = BoardScrollPan.decide(
            for: BoardScrollPan.Event(deltaY: 12, zoomGestureLive: true))
        XCTAssertEqual(decision, .ignore)
    }

    func testMomentumWhileTheZoomGestureIsLivePansNothing() {
        let decision = BoardScrollPan.decide(
            for: BoardScrollPan.Event(deltaY: 200, momentumPhase: .continued, zoomGestureLive: true))
        XCTAssertEqual(decision, .ignore)
    }

    // MARK: Momentum

    func testAPlainScrollsMomentumTailCoastsThePan() {
        for phase in [ScrollZoom.MomentumPhase.begin, .continued, .end] {
            let decision = BoardScrollPan.decide(
                for: BoardScrollPan.Event(deltaY: -30, momentumPhase: phase))
            XCTAssertEqual(
                decision, .pan(delta: CGSize(width: 0, height: -30)),
                "the flick's tail keeps the page moving (momentum \(phase))"
            )
        }
    }

    func testTheMomentumTailOfAZoomFlickPansNothing() {
        for phase in [ScrollZoom.MomentumPhase.begin, .continued, .end] {
            let decision = BoardScrollPan.decide(
                for: BoardScrollPan.Event(deltaY: -30, momentumPhase: phase, coastedFromZoom: true))
            XCTAssertEqual(
                decision, .ignore,
                "a zoom flick's tail belongs to the zoom (momentum \(phase))"
            )
        }
    }

    func testALiveScrollAfterAZoomFlickPansAgain() {
        // The tail is refused, but the next real gesture is a pan: the flag
        // only covers the momentum phases.
        let decision = BoardScrollPan.decide(for: BoardScrollPan.Event(deltaY: -30, coastedFromZoom: true))
        XCTAssertEqual(decision, .pan(delta: CGSize(width: 0, height: -30)))
    }
}
