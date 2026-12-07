import XCTest
@testable import StareCore

/// The bar's overflow control (`⁞`): the pure values the toolbar view draws
/// from, so the glyph, the axis and what the control says about the active
/// tool can be pinned without spinning up SwiftUI.
final class ToolbarOverflowSpecTests: XCTestCase {
    func testTheCollapsedControlDrawsThreeDotsThatFollowTheBarsAxis() {
        XCTAssertEqual(ToolbarOverflowSpec.glyph, "ellipsis")
        // A vertical bar stacks the dots, a horizontal one lays them out:
        // the same symbol, turned.
        XCTAssertEqual(ToolbarOverflowSpec.rotationDegrees(isVertical: true), 90)
        XCTAssertEqual(ToolbarOverflowSpec.rotationDegrees(isVertical: false), 0)
    }

    func testTheActiveToolBehindTheControlGetsAGuestCell() {
        let hidden: [Tool] = [.line, .number, .blur, .spotlight, .laser]
        // S6 + L9: the bar always says which tool is active, even the one you
        // picked from behind the `⁞`: it gets a guest cell, and the `⁞` keeps
        // its dots.
        XCTAssertEqual(ToolbarOverflowSpec.guestTool(selected: .spotlight, hidden: hidden), .spotlight)
        XCTAssertEqual(ToolbarOverflowSpec.guestTool(selected: .blur, hidden: hidden), .blur)
        // A tool that is on the bar marks itself there: no guest.
        XCTAssertNil(ToolbarOverflowSpec.guestTool(selected: .pen, hidden: hidden))
        XCTAssertNil(ToolbarOverflowSpec.guestTool(selected: nil, hidden: hidden))
        // Nothing behind it: no guest, never a stale tool.
        XCTAssertNil(ToolbarOverflowSpec.guestTool(selected: .spotlight, hidden: []))
    }

    func testTheControlListsWhatWaitsBehindItAndNamesTheActiveHiddenTool() {
        let hidden: [Tool] = [.line, .number, .blur, .spotlight, .laser]
        XCTAssertEqual(
            ToolbarOverflowSpec.help(selected: .pen, hidden: hidden),
            "More tools: Line, Numbered step, Blur, Spotlight, Laser pointer"
        )
        XCTAssertEqual(
            ToolbarOverflowSpec.help(selected: .spotlight, hidden: hidden),
            "Spotlight is active and hidden · More tools: Line, Numbered step, Blur, Spotlight, Laser pointer"
        )
        XCTAssertEqual(ToolbarOverflowSpec.help(selected: nil, hidden: []), "No hidden tools")
    }
}
