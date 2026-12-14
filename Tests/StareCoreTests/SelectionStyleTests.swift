import CoreGraphics
import XCTest

@testable import StareCore

/// `9`/`0` over a selection restyle the selected marks.
final class SelectionStyleTests: XCTestCase {
    private func mark(_ tool: Tool, filled: Bool = false, head: ArrowHeadStyle = .open) -> Stroke {
        var stroke = Stroke(tool: tool, ink: .red, points: [CGPoint(x: 0, y: 0), CGPoint(x: 40, y: 30)])
        stroke.isFilled = filled
        stroke.arrowHead = head
        return stroke
    }

    func testNineFillsTheSelectedShapesWhenAnyIsAnOutline() throws {
        let filled = mark(.rectangle, filled: true)
        let outline = mark(.ellipse)
        let changed = try XCTUnwrap(SelectionStyle.toggledFill([filled, outline, mark(.pen)]))
        XCTAssertEqual(changed.map(\.id), [outline.id], "only the outline changes; the pen is not a shape")
        XCTAssertEqual(changed.first?.isFilled, true)
    }

    func testNineEmptiesTheSelectedShapesWhenEveryOneIsFilled() throws {
        let changed = try XCTUnwrap(SelectionStyle.toggledFill([mark(.rectangle, filled: true), mark(.ellipse, filled: true)]))
        XCTAssertEqual(changed.map(\.isFilled), [false, false])
    }

    func testZeroCyclesTheSelectedArrowsHeads() throws {
        let open = mark(.arrow)
        let closed = mark(.arrow, head: .filled)
        XCTAssertEqual(try XCTUnwrap(SelectionStyle.cycledArrowHead([open, closed])).map(\.id), [open.id])
        XCTAssertEqual(try XCTUnwrap(SelectionStyle.cycledArrowHead([closed])).first?.arrowHead, .open)
    }

    func testASelectionWithoutThatKindOfMarkIsNotRestyled() {
        XCTAssertNil(SelectionStyle.toggledFill([mark(.pen), mark(.arrow)]))
        XCTAssertNil(SelectionStyle.cycledArrowHead([mark(.rectangle)]))
    }
}
