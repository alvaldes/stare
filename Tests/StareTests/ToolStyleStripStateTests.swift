import XCTest
import AppKit
import CoreGraphics

@testable import Stare
import StareCore

/// toolbar-style-strip S1/S2 without a window on screen: the armed state the
/// strip reads and writes, the key that cycles a tool's style, the strip's
/// own buttons, the glyph the bar draws, and the editor's strip placement.
@MainActor
final class ToolStyleStripStateTests: XCTestCase {
    private func solidImage(width: Int = 300, height: Int = 200) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    private struct Editor {
        let canvas: CaptureEditorCanvas
        let state: EditorState
        let window: NSWindow
    }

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

    private func key(_ window: NSWindow, _ characters: String) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil,
            characters: characters, charactersIgnoringModifiers: characters,
            isARepeat: false, keyCode: 0))
    }

    // MARK: - S2: the key again cycles the style

    func testTheFirstPressArmsAndTheSecondCyclesInTheEditor() throws {
        let editor = makeEditor()
        editor.state.redactionStyle = .randomizedPixelate
        editor.state.select(.pen)

        editor.canvas.keyDown(with: try key(editor.window, "b"))
        XCTAssertEqual(editor.state.tool, .blur)
        XCTAssertEqual(editor.state.redactionStyle, .randomizedPixelate, "the first press only arms")
        editor.canvas.keyDown(with: try key(editor.window, "b"))
        XCTAssertEqual(editor.state.redactionStyle, .secureBlur, "B again: Pixelate → Secure")

        editor.canvas.keyDown(with: try key(editor.window, "a"))
        XCTAssertEqual(editor.state.arrowHeadStyle, .open)
        editor.canvas.keyDown(with: try key(editor.window, "a"))
        XCTAssertEqual(editor.state.arrowHeadStyle, .filled, "A again: open → filled")

        editor.canvas.keyDown(with: try key(editor.window, "r"))
        editor.canvas.keyDown(with: try key(editor.window, "r"))
        XCTAssertTrue(editor.state.shapesFilled, "R again: outline → filled")
        editor.canvas.keyDown(with: try key(editor.window, "o"))
        XCTAssertTrue(editor.state.shapesFilled, "switching to O only arms it")
        editor.canvas.keyDown(with: try key(editor.window, "o"))
        XCTAssertFalse(editor.state.shapesFilled, "O again: filled → outline")
    }

    func testAToolWithoutAStyleIgnoresTheSecondPress() throws {
        let editor = makeEditor()
        editor.canvas.keyDown(with: try key(editor.window, "p"))
        editor.canvas.keyDown(with: try key(editor.window, "p"))
        XCTAssertEqual(editor.state.tool, .pen)
        XCTAssertEqual(editor.state.toolStyles, ToolStyles(redaction: .blur, head: .open, filled: false))
    }

    func testTheOverlayCyclesOnTheSecondPressToo() throws {
        let state = EditorState()
        state.redactionStyle = .blackOut
        state.select(.pen)
        let view = OverlayView(frame: CGRect(x: 0, y: 0, width: 200, height: 200), state: state, onEscape: {})
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 200, height: 200),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = view
        view.keyDown(with: try key(window, "b"))
        XCTAssertEqual(state.tool, .blur)
        XCTAssertEqual(state.redactionStyle, .blackOut)
        view.keyDown(with: try key(window, "b"))
        XCTAssertEqual(state.redactionStyle, .randomizedPixelate, "Black Out wraps to Pixelate")
    }

    // MARK: - S1: the state the strip reads and writes

    func testTheStripFollowsTheArmedTool() {
        let state = EditorState()
        state.select(.pen)
        XCTAssertNil(state.styleStripTool, "Pen has no style: no strip")
        state.select(.blur)
        XCTAssertEqual(state.styleStripTool, .blur)
        state.selectCrop()
        XCTAssertNil(state.styleStripTool, "the crop armed: no tool, no strip")
    }

    func testChoosingAChoiceArmsItsToolAndItsStyle() {
        let state = EditorState()
        state.select(.pen)
        state.chooseStyle(.fill(true), for: .ellipse)
        XCTAssertEqual(state.tool, .ellipse)
        XCTAssertTrue(state.shapesFilled)
        state.chooseStyle(.redaction(.blackOut), for: .blur)
        XCTAssertEqual(state.redactionStyle, .blackOut)
        XCTAssertTrue(state.shapesFilled, "a choice touches only its own style")
    }

    func testTheStripViewOffersTheArmedToolsChoicesAndPicks() {
        let state = EditorState()
        state.select(.blur)
        let strip = ToolStyleStripView(state: state, vertical: false)
        XCTAssertEqual(strip.choices.map(\.title), ["Pixelate", "Secure", "Smooth", "Black Out"])
        strip.pick(.redaction(.secureBlur))
        XCTAssertEqual(state.redactionStyle, .secureBlur)
        XCTAssertTrue(strip.isChosen(.redaction(.secureBlur)))
        XCTAssertFalse(strip.isChosen(.redaction(.blur)))

        state.select(.text)
        XCTAssertTrue(strip.choices.isEmpty)
    }

    // MARK: - S1: the bar's glyph shows the chosen style, on every bar

    func testTheGlyphShowsTheChosenStyle() {
        XCTAssertEqual(
            ToolbarView.styleGlyph(for: .rectangle, shapesFilled: true, arrowHeadStyle: .open, redactionStyle: .blur),
            .symbol("rectangle.fill"))
        XCTAssertEqual(
            ToolbarView.styleGlyph(for: .arrow, shapesFilled: false, arrowHeadStyle: .filled, redactionStyle: .blur),
            .arrow(filledHead: true))
        let blurGlyphs = RedactionStyle.menuOrder.map {
            ToolbarView.styleGlyph(for: .blur, shapesFilled: false, arrowHeadStyle: .open, redactionStyle: $0)
        }
        XCTAssertEqual(Set(blurGlyphs).count, 4, "each mode draws its own glyph")
        XCTAssertNil(ToolbarView.styleGlyph(for: .pen, shapesFilled: true, arrowHeadStyle: .filled, redactionStyle: .blur))
    }

    func testTheEditorChromeNoLongerDrawsChevrons() {
        let content = CaptureEditorContent(image: solidImage(), capture: .standard, redactionStyle: .blur)
        XCTAssertNil(
            EditorAccessibility.toolHint(for: .rectangle, shortcuts: .standard).range(of: "Chevron"),
            "the hint no longer points at a chevron")
        _ = content
    }

    // MARK: - S1: the editor's strip floats under the bar

    func testTheEditorStripShowsForAStyledToolUnderTheBar() throws {
        let content = CaptureEditorContent(image: solidImage(), capture: .standard, redactionStyle: .blur)
        content.frame = CGRect(x: 0, y: 0, width: 900, height: 600)
        content.state.select(.pen)
        content.layoutSubtreeIfNeeded()
        content.layout()
        XCTAssertTrue(content.styleStrip.isHidden, "Pen: no strip")

        content.state.select(.blur)
        content.layout()
        XCTAssertFalse(content.styleStrip.isHidden)
        let strip = content.styleStrip.frame
        XCTAssertLessThanOrEqual(strip.maxY, content.chrome.frame.minY, "the strip sits under the bar")
        XCTAssertGreaterThanOrEqual(strip.minX, 0)
        XCTAssertLessThanOrEqual(strip.maxX, content.bounds.maxX)
        XCTAssertEqual(
            content.canvas.frame.maxY, content.chrome.frame.minY,
            "the strip floats over the canvas: the picture does not move")

        content.state.selectCrop()
        content.layout()
        XCTAssertTrue(content.styleStrip.isHidden, "the crop hides the strip")
    }
}
