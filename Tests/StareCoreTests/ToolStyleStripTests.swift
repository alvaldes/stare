import XCTest
import StareCore

/// toolbar-style-strip S1/S2: the choices the strip offers per tool, what is
/// chosen, and the order a second press of the tool's key cycles through.
final class ToolStyleStripTests: XCTestCase {
    func testEachStyledToolOffersItsChoicesInTheCanvasOrder() {
        XCTAssertEqual(
            ToolStyleStrip.choices(for: .blur).map(\.title),
            ["Pixelate", "Secure", "Smooth", "Black Out"])
        XCTAssertEqual(ToolStyleStrip.choices(for: .arrow).map(\.title), ["Open head", "Filled head"])
        XCTAssertEqual(ToolStyleStrip.choices(for: .rectangle).map(\.title), ["Outline", "Filled"])
        XCTAssertEqual(ToolStyleStrip.choices(for: .ellipse).map(\.title), ["Outline", "Filled"])
    }

    func testToolsWithoutAStyleOfferNothing() {
        for tool in Tool.allCases where ![.blur, .arrow, .rectangle, .ellipse, .pen].contains(tool) {
            XCTAssertTrue(ToolStyleStrip.choices(for: tool).isEmpty, "\(tool) has no strip")
        }
    }

    func testTheBlurChoicesNameTheModesInFullInTheirHelp() {
        XCTAssertEqual(
            ToolStyleStrip.choices(for: .blur).map(\.help),
            ["Pixelate", "Blur (secure)", "Blur (smooth)", "Black Out"])
    }

    func testTheChosenChoiceReadsTheStyles() {
        let styles = ToolStyles(redaction: .secureBlur, head: .filled, filled: true)
        XCTAssertEqual(ToolStyleStrip.chosen(for: .blur, in: styles), .redaction(.secureBlur))
        XCTAssertEqual(ToolStyleStrip.chosen(for: .arrow, in: styles), .head(.filled))
        XCTAssertEqual(ToolStyleStrip.chosen(for: .ellipse, in: styles), .fill(true))
        XCTAssertNil(ToolStyleStrip.chosen(for: .highlighter, in: styles))
    }

    func testApplyingAChoiceChangesOnlyItsOwnStyle() {
        let styles = ToolStyles(redaction: .blur, head: .open, filled: false)
        XCTAssertEqual(
            ToolStyleStrip.applying(.redaction(.blackOut), to: styles),
            ToolStyles(redaction: .blackOut, head: .open, filled: false))
        XCTAssertEqual(
            ToolStyleStrip.applying(.head(.filled), to: styles),
            ToolStyles(redaction: .blur, head: .filled, filled: false))
        XCTAssertEqual(
            ToolStyleStrip.applying(.fill(true), to: styles),
            ToolStyles(redaction: .blur, head: .open, filled: true))
    }

    func testTheKeyAgainCyclesThroughEachToolsChoicesAndWraps() {
        // "B → Pixelate, Secure, Smooth, Black Out; A → open, filled; R or O → outline, filled."
        var styles = ToolStyles(redaction: .randomizedPixelate, head: .open, filled: false)
        var seen: [RedactionStyle] = []
        for _ in 0..<4 {
            styles = ToolStyleStrip.cycled(.blur, in: styles)
            seen.append(styles.redaction)
        }
        XCTAssertEqual(seen, [.secureBlur, .blur, .blackOut, .randomizedPixelate])

        styles = ToolStyleStrip.cycled(.arrow, in: styles)
        XCTAssertEqual(styles.head, .filled)
        styles = ToolStyleStrip.cycled(.arrow, in: styles)
        XCTAssertEqual(styles.head, .open)

        styles = ToolStyleStrip.cycled(.rectangle, in: styles)
        XCTAssertTrue(styles.filled)
        styles = ToolStyleStrip.cycled(.ellipse, in: styles)
        XCTAssertFalse(styles.filled, "the fill is one value both shapes share")
    }

    func testCyclingAToolWithoutAStyleChangesNothing() {
        let styles = ToolStyles(redaction: .blur, head: .open, filled: false)
        XCTAssertEqual(ToolStyleStrip.cycled(.highlighter, in: styles), styles)
    }
}
