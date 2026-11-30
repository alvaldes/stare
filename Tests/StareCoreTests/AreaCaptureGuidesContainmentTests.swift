import CoreGraphics
import XCTest
@testable import StareCore

/// R14, the owner's duplicated guide: "con settings abierto en un monitor
/// aplico ⌘⇧4 en otro monitor y la guia funciona pero se imprime una guia en
/// la posicion donde estaba el cursor cuando se apreto la combinacion".
///
/// The clipping used to be per axis, so a pointer belonging to another display
/// still ruled this one on whichever axis happened to line up — one full-width
/// rule pinned at the height of the press. A display rules only while the
/// pointer is inside it.
final class AreaCaptureGuidesContainmentTests: XCTestCase {
    private let bounds = CGRect(x: 0, y: 0, width: 1_440, height: 900)

    func testAPointerBesideTheDisplayRulesNothingHere() {
        // The pointer is on the display to the right: out of bounds on x, and
        // its y is inside this display's span. That is the case that used to
        // paint a horizontal rule across this display.
        let beside = CGPoint(x: 2_100, y: 480)
        XCTAssertEqual(
            AreaCaptureGuides.guides(at: beside, bounds: bounds), [],
            "R14: a pointer on another display must not rule this one, not even on the axis that lines up")
    }

    func testAPointerAboveOrBelowTheDisplayRulesNothingHere() {
        XCTAssertEqual(
            AreaCaptureGuides.guides(at: CGPoint(x: 700, y: -120), bounds: bounds), [],
            "above: the y is out, the x lines up")
        XCTAssertEqual(
            AreaCaptureGuides.guides(at: CGPoint(x: 700, y: 1_400), bounds: bounds), [],
            "below: the same case on the other side")
    }

    func testAPointerInsideStillRulesBothAxes() {
        let inside = CGPoint(x: 700, y: 480)
        let guides = AreaCaptureGuides.guides(at: inside, bounds: bounds)
        XCTAssertEqual(guides.count, 2, "one rule per axis while the pointer is inside")
        XCTAssertTrue(guides.contains { $0.isVertical })
        XCTAssertTrue(guides.contains { $0.isHorizontal })
    }
}
