import AppKit
import SwiftUI
import XCTest

@testable import Stare
@testable import StareCore

/// T5/S6: the shape tools' armed style in the capture editor. Rectangle and
/// Ellipse share ONE fill value (`EditorState.shapesFilled`, the one key `9`
/// toggles) and both icons draw filled when it is on; the Arrow icon shows
/// the chosen head (`EditorState.arrowHeadStyle`). `9` and `0` work in the
/// editor exactly as in the overlay, and the minted mark carries the armed
/// style. The style menus' chevrons gave way to the style strip
/// (toolbar-style-strip S1, `ToolStyleStripStateTests`).
@MainActor
final class EditorShapeStyleTests: XCTestCase {
    // MARK: - Fixtures

    private func solidImage(width: Int = 300, height: Int = 200) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(gray: 0.5, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    private struct Editor {
        let canvas: CaptureEditorCanvas
        let state: EditorState
        let window: NSWindow
    }

    /// A real canvas over a real capture — never ordered front, no full-screen
    /// window can appear from a test.
    private func makeEditor() -> Editor {
        let canvas = CaptureEditorCanvas(image: solidImage())
        let state = EditorState()
        canvas.state = state
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 300, height: 200),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = canvas
        return Editor(canvas: canvas, state: state, window: window)
    }

    private func key(_ editor: Editor, characters: String) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: editor.window.windowNumber, context: nil,
            characters: characters, charactersIgnoringModifiers: characters,
            isARepeat: false, keyCode: 0))
    }

    /// A real mark drag through the canvas, answering the committed stroke.
    private func dragMark(_ editor: Editor) throws -> Stroke {
        func event(_ type: NSEvent.EventType, at point: CGPoint) throws -> NSEvent {
            try XCTUnwrap(NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: 0,
                windowNumber: editor.window.windowNumber, context: nil,
                eventNumber: 0, clickCount: 1, pressure: 1))
        }
        let inset = CGRect(x: 90, y: 60, width: 120, height: 80)
        editor.canvas.mouseDown(with: try event(.leftMouseDown, at: inset.origin))
        editor.canvas.mouseDragged(with: try event(.leftMouseDragged, at: CGPoint(x: inset.maxX, y: inset.maxY)))
        editor.canvas.mouseUp(with: try event(.leftMouseUp, at: CGPoint(x: inset.maxX, y: inset.maxY)))
        return try XCTUnwrap(
            editor.canvas.marks.first { $0.tool == editor.state.tool }, "the drag must commit a mark")
    }

    // MARK: - The style menus themselves (S6)

    // MARK: - One fill value shared by Rectangle and Ellipse (S6)

    func testTheStyleGlyphSeamNamesTheVariantsTheBarDraws() throws {
        XCTAssertEqual(
            ToolbarView.styleGlyph(for: .rectangle, shapesFilled: false, arrowHeadStyle: .open, redactionStyle: .blur),
            .symbol("rectangle"), "the outline rectangle keeps today's silhouette")
        XCTAssertEqual(
            ToolbarView.styleGlyph(for: .arrow, shapesFilled: false, arrowHeadStyle: .open, redactionStyle: .blur),
            .arrow(filledHead: false), "the open-head arrow keeps today's silhouette")
        XCTAssertEqual(
            ToolbarView.styleGlyph(for: .arrow, shapesFilled: false, arrowHeadStyle: .filled, redactionStyle: .blur),
            .arrow(filledHead: true), "the icon shows the chosen head")
        XCTAssertNil(
            ToolbarView.styleGlyph(for: .pen, shapesFilled: true, arrowHeadStyle: .filled, redactionStyle: .blur),
            "every other tool keeps `tool.symbolName`")
    }

    // MARK: - `9` and `0` in the editor, as in the overlay (S6)

    func testNineTogglesTheFillThroughARealKeyToTheCanvas() throws {
        let editor = makeEditor()
        editor.canvas.keyDown(with: try key(editor, characters: "9"))
        XCTAssertEqual(editor.state.shapesFilled, true)
        editor.canvas.keyDown(with: try key(editor, characters: "9"))
        XCTAssertEqual(editor.state.shapesFilled, false)
    }

    func testZeroCyclesTheHeadThroughARealKeyToTheCanvas() throws {
        let editor = makeEditor()
        editor.canvas.keyDown(with: try key(editor, characters: "0"))
        XCTAssertEqual(editor.state.arrowHeadStyle, .filled)
        editor.canvas.keyDown(with: try key(editor, characters: "0"))
        XCTAssertEqual(editor.state.arrowHeadStyle, .open)
    }

    // MARK: - The minted mark carries the armed style (S6)

    func testARectangleMintedAfterChoosingFilledCarriesTheFill() throws {
        let editor = makeEditor()
        editor.state.tool = .pen
        // The user arms Rectangle and picks "Filled" on the style strip;
        // then the drag mints.
        editor.state.select(.rectangle)
        ToolStyleStripView(state: editor.state, vertical: false).pick(.fill(true))
        XCTAssertEqual(editor.state.tool, .rectangle)
        let mark = try dragMark(editor)
        XCTAssertEqual(mark.tool, .rectangle)
        XCTAssertTrue(mark.isFilled, "the mark carries the armed fill")
    }

    func testAMarkAlreadyDrawnKeepsItsStyle() throws {
        // "A mark already drawn keeps its style; the strip sets what the next
        // mark uses."
        let editor = makeEditor()
        editor.state.select(.rectangle)
        let strip = ToolStyleStripView(state: editor.state, vertical: false)
        strip.pick(.fill(true))
        let first = try dragMark(editor)
        strip.pick(.fill(false))
        XCTAssertEqual(editor.canvas.marks.first { $0.id == first.id }?.isFilled, true)
    }

    func testAnArrowMintedAfterChoosingFilledHeadCarriesTheHead() throws {
        let editor = makeEditor()
        editor.state.tool = .pen
        editor.state.select(.arrow)
        ToolStyleStripView(state: editor.state, vertical: false).pick(.head(.filled))
        XCTAssertEqual(editor.state.tool, .arrow)
        let mark = try dragMark(editor)
        XCTAssertEqual(mark.tool, .arrow)
        XCTAssertEqual(mark.arrowHead, .filled, "the mark carries the armed head")
    }

    func testAnUnstyledDragKeepsOutlineAndOpen() throws {
        let editor = makeEditor()
        editor.state.tool = .rectangle
        let mark = try dragMark(editor)
        XCTAssertEqual(mark.tool, .rectangle)
        XCTAssertFalse(mark.isFilled, "no style picked: the mark stays outline")
    }

    // MARK: - S9: the shared bar keeps today's behaviour by default

    // MARK: - The editor's chrome opts in (S9)

}
