import AppKit
import XCTest

@testable import Stare
import StareCore

/// T6/odd/tasks/editor-redesign.md S5+E5: the capture editor resolves its
/// tool keys against the map the user edited in Settings, not the shipped
/// `.standard` one the detached state used to keep. The editor keeps
/// everything T8/S6 decided: its own armed tool and colour, nothing
/// persisted. The user's key wins over the editor's own keys (`G` and the
/// ink digits) and over the style digits (`9`/`0`) exactly as the drawing
/// overlay already behaves.
@MainActor
final class EditorShortcutMapTests: XCTestCase {

    // MARK: - Fixtures

    private func solid() -> CGImage {
        let context = CGContext(
            data: nil, width: 120, height: 80, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 120, height: 80))
        return context.makeImage()!
    }

    /// A map rebounded the way the Settings recorder builds one: the base
    /// shipped map mutated through the assigning seam, so what a test books
    /// here is exactly what an owner edit produces — a conflict-free
    /// bijection.
    private func rebound(_ character: Character, to tool: Tool) -> ToolShortcutMap {
        var map = ToolShortcutMap.standard
        map.assigning(character, to: tool)
        return map
    }

    private struct Editor {
        let canvas: CaptureEditorCanvas
        let state: EditorState
        let window: NSWindow
    }

    private func makeEditor(shortcuts: ToolShortcutMap) -> Editor {
        let canvas = CaptureEditorCanvas(image: solid())
        let state = EditorState()
        state.toolShortcuts = shortcuts
        canvas.state = state
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 300, height: 200),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = canvas
        return Editor(canvas: canvas, state: state, window: window)
    }

    private func key(_ editor: Editor, characters: String) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: editor.window.windowNumber,
            context: nil, characters: characters, charactersIgnoringModifiers: characters,
            isARepeat: false, keyCode: 0))
    }

    // MARK: S5: the rebound key arms the tool on the canvas

    /// A rebound tool key armed through a real key event on the canvas arms
    /// the tool it names — a letter the editor does not otherwise use
    /// (`W`), so the assertion can only mean the map routed it.
    func testAReboundToolKeyArmsTheToolOnTheCanvas() throws {
        let editor = makeEditor(shortcuts: rebound("w", to: .arrow))

        editor.canvas.keyDown(with: try key(editor, characters: "w"))

        XCTAssertEqual(editor.state.tool, .arrow, "the rebound key arms the rebound tool")
    }

    // MARK: S5: the user's key wins over the editor's own keys

    /// A tool rebound onto `g` keeps the key: the press arms the tool and
    /// the background panel stays shut, exactly the overlay's rule — a
    /// rebound tool entry keeps winning over what the surface owns.
    func testAUserKeyBoundToGArmsTheToolNotTheBackgroundPanel() throws {
        for character in ["g", "G"] {
            let editor = makeEditor(shortcuts: rebound(character.first!, to: .rectangle))

            editor.canvas.keyDown(with: try key(editor, characters: character))

            XCTAssertEqual(editor.state.tool, .rectangle, "the rebound \(character) arms the rectangle")
            XCTAssertFalse(editor.state.showsBackgroundPanel, "the rebound key must not open the background panel")
        }
    }

    /// A tool rebound onto `9` keeps the key: the press arms the tool and
    /// the fill toggle never runs.
    func testAUserKeyBoundToTheStyleDigitArmsTheToolNotTheFill() throws {
        let editor = makeEditor(shortcuts: rebound("9", to: .pen))

        editor.canvas.keyDown(with: try key(editor, characters: "9"))

        XCTAssertEqual(editor.state.tool, .pen, "the rebound 9 arms the rebound tool")
        XCTAssertFalse(editor.state.shapesFilled, "the rebound key must not toggle the fill")
    }

    // MARK: S5: the tooltip names the user's key

    /// The tooltip the bar builds for a tool names the user's bound key: a
    /// rebound Arrow reads "Arrow (W)", the shipped map keeps the familiar
    /// "Arrow (A)".
    func testTheToolTooltipNamesTheUsersKey() {
        XCTAssertEqual(
            ToolbarView.toolTooltip(for: .arrow, shortcuts: rebound("w", to: .arrow)),
            "Arrow (W)")
        XCTAssertEqual(
            ToolbarView.toolTooltip(for: .arrow, shortcuts: .standard),
            "Arrow (A)")
    }

    // MARK: S5: the overlay's own rule still holds (S9, non-regression)

    /// The overlay keeps the discipline the reorder must not break: an
    /// explicitly rebound tool entry wins over a plain digit — `9` stays a
    /// rebound tool's key and the fill toggle never runs.
    func testTheOverlayKeepsAReboundToolEntryAboveAPlainDigit() {
        let state = EditorState()
        state.toolShortcuts = rebound("9", to: .rectangle)
        let overlay = OverlayView(frame: CGRect(x: 0, y: 0, width: 120, height: 80), state: state, onEscape: {})
        let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: 0, context: nil,
            characters: "9", charactersIgnoringModifiers: "9",
            isARepeat: false, keyCode: 0)!

        overlay.keyDown(with: event)

        XCTAssertEqual(state.tool, .rectangle, "a rebound tool entry keeps winning over a plain digit")
        XCTAssertFalse(state.shapesFilled, "the rebound entry must never reach the fill toggle")
    }

    // MARK: S5: the overlay hands its own live map into the editor it opens

    /// The handoff threads the overlay's `EditorState.toolShortcuts` — the
    /// map the user edited in Settings — into the opened editor's state,
    /// and the rebound key then arms the tool inside that editor through a
    /// real key event. Nothing persists along the way: the editor's state
    /// is its own detached one.
    func testTheOverlayHandsItsLiveMapToTheEditorItOpens() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "no display: the editor window cannot be opened")
        let controller = OverlayController(captureService: CaptureService())
        let map = rebound("w", to: .arrow)
        controller.state.toolShortcuts = map
        defer { for window in controller.editorWindowsForTesting { window.close(); window.orderOut(nil) } }

        controller.openCaptureEditor(solid())
        let window = try XCTUnwrap(
            controller.editorWindowsForTesting.first, "the handoff opened the editor")
        let content = try XCTUnwrap(window.contentView as? CaptureEditorContent)

        XCTAssertEqual(
            content.state.toolShortcuts, map,
            "the editor resolves against the map the user edited, not the shipped standard one")

        let event = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: window.windowNumber, context: nil,
            characters: "w", charactersIgnoringModifiers: "w",
            isARepeat: false, keyCode: 0))
        content.canvas.keyDown(with: event)
        XCTAssertEqual(content.state.tool, .arrow, "the user's rebound key arms the tool in the editor")
    }
}
