import XCTest
@testable import StareCore

/// Sliders step in ticks: the slider snaps to a step that fits its range,
/// and a dot under the track marks the stops — every stop when they fit with
/// air, otherwise every few stops, never more than `SliderSteps.maxDots`.
final class SliderStepsTests: XCTestCase {
    // MARK: Snapping

    func testADragSnapsToTheNearestStop() {
        let steps = SliderSteps(range: 0...128, step: 2)
        XCTAssertEqual(steps.snapped(6.9), 6)
        XCTAssertEqual(steps.snapped(7.1), 8)
        XCTAssertEqual(steps.snapped(0.4), 0)
    }

    func testStopsCountFromTheLowerBoundNotFromZero() {
        let steps = SliderSteps(range: 32...240, step: 4)
        XCTAssertEqual(steps.snapped(33.9), 32)
        XCTAssertEqual(steps.snapped(34.1), 36)
    }

    func testAValueOutsideTheRangeClampsToItsEnd() {
        let steps = SliderSteps(range: 0...64, step: 1)
        XCTAssertEqual(steps.snapped(-5), 0)
        XCTAssertEqual(steps.snapped(90), 64)
    }

    func testTheUpperBoundIsReachableWhenTheStepDoesNotDivideTheRange() {
        // 0...10 in steps of 4: stops 0, 4, 8 — and the end, 10.
        let steps = SliderSteps(range: 0...10, step: 4)
        XCTAssertEqual(steps.snapped(9.5), 10)
        XCTAssertEqual(steps.snapped(8.5), 8)
    }

    func testFractionalStopsLandExactlyOnTheBoundsTheLabelsCompare() {
        // The glow label says "Off" at exactly 0 and "Full" at exactly 1.
        let steps = SliderSteps(range: 0...1, step: 0.05)
        XCTAssertEqual(steps.snapped(0.01), 0)
        XCTAssertEqual(steps.snapped(0.99), 1)
        XCTAssertEqual(steps.snapped(0.31), 0.3, accuracy: 1e-9)
    }

    // MARK: Dots

    func testEveryStopGetsADotWhenTheyFit() {
        // Opacity 25...100 % in 5 % steps: 16 stops.
        let steps = SliderSteps(range: 0.25...1, step: 0.05)
        XCTAssertEqual(steps.dotFractions.count, 16)
    }

    func testTooManyStopsGetADotEveryFewStopsWithBothEndsMarked() {
        // Padding 0...128 in 2 px steps: 65 stops, a dot every 8 px — 17 dots.
        let steps = SliderSteps(range: 0...128, step: 2)
        XCTAssertEqual(steps.dotFractions.count, 17)
        XCTAssertEqual(steps.dotFractions.first, 0)
        XCTAssertEqual(steps.dotFractions.last, 1)
        XCTAssertEqual(steps.dotFractions[1], 8.0 / 128, accuracy: 1e-9)
    }

    func testDotsNeverExceedTheMaximum() {
        let ranges: [(ClosedRange<Double>, Double)] = [
            (0...128, 1), (0...360, 1), (32...240, 4), (0...2, 0.05), (0.08...0.5, 0.02), (0...1000, 1),
        ]
        for (range, step) in ranges {
            let dots = SliderSteps(range: range, step: step).dotFractions
            XCTAssertLessThanOrEqual(dots.count, SliderSteps.maxDots, "\(range) by \(step)")
            XCTAssertGreaterThanOrEqual(dots.count, 2, "\(range) by \(step)")
        }
    }

    func testDotsAreEvenlySpacedWhenAStrideDividesTheStops() {
        // Size 32...240 in 4 pt steps: 52 intervals; a stride of 4 divides
        // them, so the last dot lands on the end with no short gap.
        let dots = SliderSteps(range: 32...240, step: 4).dotFractions
        let gaps = zip(dots.dropFirst(), dots).map { $0 - $1 }
        for gap in gaps {
            XCTAssertEqual(gap, gaps[0], accuracy: 1e-9)
        }
        XCTAssertEqual(dots.last, 1)
    }

    func testEveryDotSitsOnAStop() {
        let steps = SliderSteps(range: 0...360, step: 5)
        for fraction in steps.dotFractions {
            let value = 360 * fraction
            XCTAssertEqual(steps.snapped(value), value, accuracy: 1e-9)
        }
    }
}
