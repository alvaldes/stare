import XCTest
import AppKit
import CoreGraphics
import SwiftUI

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

    /// pressure-pen S4: "al presionar 'p' se pase de uno al otro como en el
    /// blur" — the first P arms the pen, each next P toggles its pressure ink.
    func testPressingPAgainTogglesThePensPressureInk() {
        let state = EditorState()
        state.select(.arrow)
        state.pressToolKey(.pen)
        XCTAssertEqual(state.tool, .pen)
        XCTAssertFalse(state.penPressure, "the first press only arms the pen")
        state.pressToolKey(.pen)
        XCTAssertTrue(state.penPressure, "the second press switches to pressure ink")
        state.pressToolKey(.pen)
        XCTAssertFalse(state.penPressure, "and the third back to the plain pen")
        XCTAssertEqual(state.tool, .pen)
    }

    func testTheStripFollowsTheArmedTool() {
        let state = EditorState()
        state.select(.highlighter)
        XCTAssertNil(state.styleStripTool, "Highlighter has no style: no strip")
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

    // MARK: - L8: the strip opens on a click and leaves on hover-out

    private func runLoop(_ seconds: TimeInterval) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    func testArmingAToolDoesNotOpenTheStripAClickDoes() {
        let state = EditorState()
        state.select(.rectangle)
        XCTAssertNil(state.visibleStyleStripTool, "armed, not clicked: no strip")
        state.revealStyleStrip(for: .rectangle)
        XCTAssertEqual(state.visibleStyleStripTool, .rectangle)
    }

    func testTheKeyboardNeverOpensTheStrip() throws {
        let editor = makeEditor()
        editor.canvas.keyDown(with: try key(editor.window, "r"))
        editor.canvas.keyDown(with: try key(editor.window, "r"))
        XCTAssertEqual(editor.state.tool, .rectangle)
        XCTAssertNil(editor.state.visibleStyleStripTool)
    }

    func testLeavingTheToolAndTheStripClosesItAfterAShortGrace() {
        let state = EditorState()
        state.styleStripHideDelay = 0.05
        state.select(.blur)
        state.revealStyleStrip(for: .blur)
        state.setStyleAnchorHovered(false, for: .blur)
        XCTAssertEqual(state.visibleStyleStripTool, .blur, "the grace lets the pointer reach the strip")
        runLoop(0.15)
        XCTAssertNil(state.visibleStyleStripTool, "off the tool and off the strip: it closes")
    }

    func testMovingFromTheToolOntoTheStripKeepsItOpen() {
        let state = EditorState()
        state.styleStripHideDelay = 0.05
        state.select(.arrow)
        state.revealStyleStrip(for: .arrow)
        state.setStyleAnchorHovered(false, for: .arrow)
        state.setStyleStripHovered(true)
        runLoop(0.15)
        XCTAssertEqual(state.visibleStyleStripTool, .arrow, "on the strip: it stays")
        state.setStyleStripHovered(false)
        runLoop(0.15)
        XCTAssertNil(state.visibleStyleStripTool)
    }

    func testArmingAnotherToolDropsTheOpenStrip() {
        let state = EditorState()
        state.select(.rectangle)
        state.revealStyleStrip(for: .rectangle)
        state.select(.pen)
        XCTAssertNil(state.visibleStyleStripTool)
        state.select(.rectangle)
        XCTAssertNil(state.visibleStyleStripTool, "coming back by key or code does not reopen it")
    }

    func testAToolWithoutAStyleNeverOpensTheStrip() {
        let state = EditorState()
        state.select(.highlighter)
        state.revealStyleStrip(for: .highlighter)
        XCTAssertNil(state.visibleStyleStripTool)
    }

    // MARK: - L8: the arrow glyph sits in the middle of its cell

    func testTheArrowGlyphIsCentredInItsCell() throws {
        for filledHead in [false, true] {
            let renderer = ImageRenderer(
                content: ToolCellGlyph(glyph: .arrow(filledHead: filledHead), marked: true)
                    .frame(width: 28, height: 26)
                    .background(Color.black))
            renderer.scale = 2
            let image = try XCTUnwrap(renderer.cgImage)
            let width = image.width, height = image.height
            let context = try XCTUnwrap(CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            let pixels = try XCTUnwrap(context.data).bindMemory(to: UInt8.self, capacity: width * height * 4)
            var minX = width, maxX = 0, minY = height, maxY = 0
            for y in 0..<height {
                for x in 0..<width where pixels[(y * width + x) * 4] > 128 {
                    minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
                }
            }
            XCTAssertLessThan(minX, maxX, "the arrow drew something")
            let centreX = CGFloat(minX + maxX) / 2 / 2
            let centreY = CGFloat(minY + maxY) / 2 / 2
            XCTAssertEqual(centreX, 14, accuracy: 1, "horizontally centred (filled head: \(filledHead))")
            XCTAssertEqual(centreY, 13, accuracy: 1, "vertically centred (filled head: \(filledHead))")
        }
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

    private final class InMemoryStore: PreferenceStore {
        private var storage: [String: Any] = [:]
        func object(forKey key: String) -> Any? { storage[key] }
        func set(_ value: Any?, forKey key: String) { storage[key] = value }
    }

    /// A5 revised (owner, after build 48): the editor starts from the
    /// overlay's armed styles, and a style picked in the editor — on its strip
    /// or by pressing the key again — comes back to the overlay, whose mirror
    /// writes the blur mode to Settings. A tool pick still stays in the editor.
    func testAnEditorStylePickReachesTheOverlayAndSettings() throws {
        let model = PreferencesModel(store: InMemoryStore())
        let overlay = EditorState(preferences: model)
        overlay.arrowHeadStyle = .filled
        overlay.select(.pen)
        let window = CaptureEditorWindow(
            image: solidImage(), capture: .standard, redactionStyle: overlay.redactionStyle,
            toolStyles: overlay.toolStyles,
            persistToolStyles: { [weak overlay] styles in overlay?.toolStyles = styles },
            onClose: { _ in })
        defer { window.close() }
        let editor = try XCTUnwrap(window.contentView as? CaptureEditorContent).state
        XCTAssertEqual(editor.arrowHeadStyle, .filled, "the editor starts from the overlay's styles")

        editor.chooseStyle(.redaction(.secureBlur), for: .blur)
        XCTAssertEqual(overlay.redactionStyle, .secureBlur)
        XCTAssertEqual(model.redactionStyle, .secureBlur, "the blur mode lands in Settings")

        editor.pressToolKey(.arrow)
        editor.pressToolKey(.arrow)
        XCTAssertEqual(editor.arrowHeadStyle, .open)
        XCTAssertEqual(overlay.arrowHeadStyle, .open, "the key cycle comes back too")

        editor.chooseStyle(.fill(true), for: .rectangle)
        XCTAssertTrue(overlay.shapesFilled)
        XCTAssertEqual(overlay.tool, .pen, "a tool pick stays in the editor")
    }

    /// L8: a second click on the tool whose strip is open closes it; a click
    /// on a tool armed by its key opens it.
    func testASecondClickOnTheToolClosesItsStrip() {
        let state = EditorState()
        state.select(.arrow)
        state.toggleStyleStrip(for: .arrow)
        XCTAssertEqual(state.visibleStyleStripTool, .arrow, "first click: open")
        state.toggleStyleStrip(for: .arrow)
        XCTAssertNil(state.visibleStyleStripTool, "second click: closed")
        XCTAssertEqual(state.tool, .arrow, "the tool stays armed")
        state.toggleStyleStrip(for: .arrow)
        XCTAssertEqual(state.visibleStyleStripTool, .arrow, "a third click opens it again")
    }

    func testTheEditorStripShowsForAStyledToolUnderTheBar() throws {
        let content = CaptureEditorContent(image: solidImage(), capture: .standard, redactionStyle: .blur)
        content.fixedReduceMotion = .fixed(true)
        content.frame = CGRect(x: 0, y: 0, width: 900, height: 600)
        content.state.select(.pen)
        content.layoutSubtreeIfNeeded()
        content.layout()
        XCTAssertTrue(content.styleStrip.isHidden, "Pen: no strip")

        content.state.select(.blur)
        content.layout()
        XCTAssertTrue(content.styleStrip.isHidden, "armed by code, not clicked: no strip")
        content.state.revealStyleStrip(for: .blur)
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
