import AppKit
import SwiftUI
import XCTest
@testable import Stare
import StareCore

/// toolbar-style-strip S1 on the overlay and the board: the strip is its own
/// small panel beside the bar, a child of it, shown only for an armed tool
/// that has a style, never overlapping the bar, and gone whenever the bar is
/// gone or its extras panel is open (A1, A2).
@MainActor
final class ToolStylePanelTests: XCTestCase {
    private let anchorKeys = ["toolbarAnchor", "toolbarScreen"]
    private var savedDefaults: [(String, Any?)] = []

    override func setUp() {
        super.setUp()
        savedDefaults = anchorKeys.map { ($0, UserDefaults.standard.object(forKey: $0)) }
    }

    override func tearDown() {
        for (key, value) in savedDefaults {
            if let value {
                UserDefaults.standard.set(value, forKey: key)
            } else {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
        super.tearDown()
    }

    private func runLoopTurns(turns: Int = 10) {
        for _ in 0..<turns {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
    }

    private func makeOnScreenBar(_ state: EditorState) throws -> ToolbarPanel {
        let panel = ToolbarPanel(state: state, onUndo: {}, onRedo: {}, onClear: {}, onDone: {})
        let home = try XCTUnwrap(
            PrimaryScreenTestWindow.frame(for: panel.frame.size),
            "the primary screen cannot host the toolbar probe")
        panel.setFrameOrigin(home.origin)
        panel.orderFront(nil)
        runLoopTurns()
        return panel
    }

    func testAStyledToolOpensTheStripBesideTheBarAndAPlainOneClosesIt() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "the probe needs a real display")
        let state = EditorState()
        state.select(.pen)
        let bar = try makeOnScreenBar(state)
        defer { bar.orderOut(nil) }
        XCTAssertNotEqual(bar.styleStripPanel?.isVisible, true, "Pen has no style: no strip")

        state.select(.rectangle)
        runLoopTurns()
        XCTAssertNotEqual(bar.styleStripPanel?.isVisible, true, "armed, not clicked: no strip")
        state.revealStyleStrip(for: .rectangle)
        runLoopTurns()
        let strip = try XCTUnwrap(bar.styleStripPanel)
        XCTAssertTrue(strip.isVisible, "Rectangle clicked: the strip shows")
        XCTAssertEqual(strip.alphaValue, 1, accuracy: 0.01, "the entrance animation has finished")
        XCTAssertTrue(strip.parent === bar, "a child of the bar, so a dragged bar takes it along")
        XCTAssertFalse(strip.frame.intersects(bar.frame), "beside the bar, never over it")
        XCTAssertEqual(strip.strip.choices.map(\.title), ["Outline", "Filled"])
        XCTAssertFalse(strip.canBecomeKey)

        state.select(.pen)
        runLoopTurns()
        XCTAssertFalse(strip.isVisible, "Pen armed again: the strip goes, after its exit")
    }

    func testTheBarDoesNotMoveOrGrowWhenTheStripComes() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "the probe needs a real display")
        let state = EditorState()
        state.select(.pen)
        let bar = try makeOnScreenBar(state)
        defer { bar.orderOut(nil) }
        let before = bar.frame
        state.select(.arrow)
        state.revealStyleStrip(for: .arrow)
        runLoopTurns()
        XCTAssertEqual(bar.styleStripPanel?.isVisible, true)
        XCTAssertEqual(bar.frame, before)
    }

    func testTheStripLeavesWithTheBarAndStepsAsideForTheExtras() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "the probe needs a real display")
        let state = EditorState()
        state.select(.blur)
        let bar = try makeOnScreenBar(state)
        state.revealStyleStrip(for: .blur)
        runLoopTurns()
        let strip = try XCTUnwrap(bar.styleStripPanel)
        XCTAssertTrue(strip.isVisible)

        bar.isStyleStripSuppressed = true
        runLoopTurns()
        XCTAssertFalse(strip.isVisible, "the extras panel is open: the strip steps aside")
        bar.isStyleStripSuppressed = false
        runLoopTurns()
        XCTAssertTrue(strip.isVisible)

        bar.orderOut(nil)
        XCTAssertFalse(strip.isVisible, "the bar is gone: so is the strip")
    }

    func testHoverOutClosesTheStripWithItsExit() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "the probe needs a real display")
        let state = EditorState()
        state.styleStripHideDelay = 0.02
        state.select(.ellipse)
        let bar = try makeOnScreenBar(state)
        defer { bar.orderOut(nil) }
        state.revealStyleStrip(for: .ellipse)
        runLoopTurns()
        let strip = try XCTUnwrap(bar.styleStripPanel)
        XCTAssertTrue(strip.isVisible)
        state.setStyleAnchorHovered(false, for: .ellipse)
        runLoopTurns(turns: 20)
        XCTAssertFalse(strip.isVisible, "off the tool and the strip: gone")
    }

    /// L8 on the overlay and the board: the bar and the strip are non-key
    /// panels where SwiftUI hover never reports, so the bar reads the pointer
    /// itself. Over the cell or the strip it stays; anywhere else it goes.
    func testThePanelReadsThePointerAndClosesTheStripWhenItLeaves() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "the probe needs a real display")
        let state = EditorState()
        state.styleStripHideDelay = 0.02
        state.select(.blur)
        let bar = try makeOnScreenBar(state)
        defer { bar.orderOut(nil) }
        let cell = try XCTUnwrap(bar.styleAnchorScreenRect(for: .blur), "the cell reported its frame")
        bar.pointerLocation = { CGPoint(x: cell.midX, y: cell.midY) }
        state.revealStyleStrip(for: .blur)
        runLoopTurns()
        let strip = try XCTUnwrap(bar.styleStripPanel)
        XCTAssertTrue(strip.isVisible)

        let stripFrame = strip.frame
        bar.pointerLocation = { CGPoint(x: stripFrame.midX, y: stripFrame.midY) }
        runLoopTurns(turns: 15)
        XCTAssertTrue(strip.isVisible, "from the cell onto the strip: it stays")

        bar.pointerLocation = { CGPoint(x: -10_000, y: -10_000) }
        runLoopTurns(turns: 25)
        XCTAssertNil(state.revealedStyleTool)
        XCTAssertFalse(strip.isVisible, "off the tool and the strip: gone")
    }
}
