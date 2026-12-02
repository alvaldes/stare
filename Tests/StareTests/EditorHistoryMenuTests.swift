import AppKit
import XCTest

@testable import Stare
import StareCore

/// E3/S3 (odd/tasks/editor-redesign.md): ⇧⌘Z redoes, a real Edit menu exists,
/// and Undo/Redo disable themselves on an empty stack while naming the step
/// they would reverse ("Undo Arrow", "Redo Clear All") in the button, its
/// tooltip and the menu.
///
/// The reported defect the specs start from: `case "z"` in the editor's
/// `keyDown` never looked at Shift, so ⌘Z and ⇧⌘Z both undid and redoing from
/// the keyboard was impossible.
///
/// S9 is the other half of every assertion here: the app-wide Edit menu and
/// the shared bar must leave the drawing overlay exactly as it was. The menu's
/// Undo and Redo carry the standard selectors, and `NSWindow` answers them, so
/// the overlay has to answer them itself with the route its own keys run —
/// otherwise installing the menu would silently take ⌘Z away from the canvas
/// that has always undone.
@MainActor
final class CaptureEditorHistoryMenuTests: XCTestCase {

    // MARK: - Fixtures

    private func solidImage(width: Int = 100, height: Int = 100) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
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

    private func mouse(_ type: NSEvent.EventType, at point: CGPoint, _ editor: Editor) throws -> NSEvent {
        try XCTUnwrap(
            NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: 0,
                windowNumber: editor.window.windowNumber, context: nil,
                eventNumber: 0, clickCount: 1, pressure: 1))
    }

    private func drag(_ editor: Editor, from origin: CGPoint, to end: CGPoint) throws {
        editor.canvas.mouseDown(with: try mouse(.leftMouseDown, at: origin, editor))
        editor.canvas.mouseDragged(with: try mouse(.leftMouseDragged, at: end, editor))
        editor.canvas.mouseUp(with: try mouse(.leftMouseUp, at: end, editor))
    }

    private func key(_ character: String, modifiers: NSEvent.ModifierFlags, keyCode: UInt16) throws -> NSEvent {
        try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: modifiers,
                timestamp: 0, windowNumber: 0, context: nil,
                characters: character, charactersIgnoringModifiers: character,
                isARepeat: false, keyCode: keyCode))
    }

    private func commandZ() throws -> NSEvent {
        try key("z", modifiers: [.command], keyCode: 6)
    }

    private func shiftCommandZ() throws -> NSEvent {
        try key("z", modifiers: [.command, .shift], keyCode: 6)
    }

    private func png(_ image: CGImage?) throws -> Data {
        let image = try XCTUnwrap(image, "the editor composes an image to compare")
        return try XCTUnwrap(
            NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
    }

    private func appMenu() -> NSMenu {
        _ = NSApplication.shared
        return AppDelegate.makeMainMenu(openSettings: SettingsShortcutMenuTarget {})
    }

    // MARK: - The keys

    /// ⇧⌘Z reverses what ⌘Z just did, through the canvas's own key handling.
    /// Before this, the editor read the letter alone and both keystrokes
    /// undid.
    func testShiftCommandZRedoesWhatCommandZUndid() throws {
        let editor = makeEditor()
        editor.state.tool = .arrow
        let pristine = try png(editor.canvas.composedImage())

        try drag(editor, from: CGPoint(x: 60, y: 60), to: CGPoint(x: 140, y: 120))
        let marked = try png(editor.canvas.composedImage())
        XCTAssertNotEqual(marked, pristine, "the arrow must paint for the comparison to mean anything")

        editor.canvas.keyDown(with: try commandZ())
        XCTAssertTrue(editor.state.historyAvailability.canRedo, "⌘Z put the step within redo's reach")
        editor.canvas.keyDown(with: try shiftCommandZ())
        XCTAssertEqual(
            try png(editor.canvas.composedImage()), marked,
            "⇧⌘Z must reapply the mark ⌘Z took away")
    }

    // MARK: - The menu

    /// The app carries a real Edit menu with the four items macOS puts there,
    /// keyed exactly and untargeted: each belongs to the responder chain, which
    /// is what lets the editor answer with its own journal and a text field
    /// answer with its own field editor.
    func testTheAppMenuCarriesAnEditMenuWithUndoRedoCopyAndPaste() throws {
        let menu = appMenu()
        let edit = try XCTUnwrap(
            menu.items.first { $0.submenu?.title == "Edit" }?.submenu,
            "the app menu must carry an Edit menu")

        let expected: [(title: String, action: Selector, key: String, modifiers: NSEvent.ModifierFlags)] = [
            ("Undo", NSSelectorFromString("undo:"), "z", [.command]),
            ("Redo", NSSelectorFromString("redo:"), "z", [.command, .shift]),
            ("Copy", NSSelectorFromString("copy:"), "c", [.command]),
            ("Paste", NSSelectorFromString("paste:"), "v", [.command]),
        ]
        XCTAssertEqual(edit.items.count, expected.count, "four items and nothing else")
        for (item, want) in zip(edit.items, expected) {
            XCTAssertEqual(item.title, want.title)
            XCTAssertEqual(item.action, want.action, "\(want.title) keeps the standard selector")
            XCTAssertEqual(item.keyEquivalent, want.key)
            XCTAssertEqual(item.keyEquivalentModifierMask, want.modifiers)
            XCTAssertNil(item.target, "\(want.title) belongs to the responder chain, never a fixed target")
        }
        // The app menu stays first, so ⌘, and the editor's ⌘S and ⌘W resolve
        // exactly as round three and four left them.
        XCTAssertEqual(menu.items.first?.submenu?.title, "Stare")
    }

    // MARK: - Disabled and named

    /// Undo and Redo disable themselves on an empty journal and name the step
    /// they would reverse — the menu says "Undo Arrow" and "Redo Arrow" the way
    /// the bar's tooltip does.
    func testTheEditMenuNamesAndDisablesUndoAndRedoFromTheJournal() throws {
        let editor = makeEditor()
        let undoItem = NSMenuItem(title: "Undo", action: #selector(CaptureEditorCanvas.undo(_:)), keyEquivalent: "z")
        let redoItem = NSMenuItem(title: "Redo", action: #selector(CaptureEditorCanvas.redo(_:)), keyEquivalent: "z")

        XCTAssertFalse(editor.canvas.validateMenuItem(undoItem), "nothing to undo is a disabled Undo")
        XCTAssertEqual(undoItem.title, "Undo")
        XCTAssertFalse(editor.canvas.validateMenuItem(redoItem), "nothing to redo is a disabled Redo")

        editor.state.tool = .arrow
        try drag(editor, from: CGPoint(x: 60, y: 60), to: CGPoint(x: 140, y: 120))
        XCTAssertTrue(editor.canvas.validateMenuItem(undoItem))
        XCTAssertEqual(undoItem.title, "Undo Arrow", "the item names the tool that minted the mark")
        XCTAssertFalse(editor.canvas.validateMenuItem(redoItem), "a fresh edit leaves redo empty")

        editor.canvas.undo()
        XCTAssertFalse(editor.canvas.validateMenuItem(undoItem), "the only step is gone")
        XCTAssertTrue(editor.canvas.validateMenuItem(redoItem))
        XCTAssertEqual(redoItem.title, "Redo Arrow", "redo names the step it would reapply")
    }

    /// The bar reads the same published value: disabled on an empty stack, and
    /// the tooltip names the step instead of the key.
    func testTheBarNamesAndDisablesUndoAndRedoFromThePublishedHistory() throws {
        let editor = makeEditor()
        let bar = ToolbarView(
            state: editor.state, onUndo: {}, onRedo: {}, onClear: {}, onDone: {})
        XCTAssertFalse(editor.state.historyAvailability.canUndo, "a fresh editor has nothing to undo")
        XCTAssertFalse(editor.state.historyAvailability.canRedo)
        XCTAssertEqual(bar.historyHelp(kind: .undo), "Undo (⌘Z)", "unnamed history keeps the key-bearing help")

        editor.state.tool = .arrow
        try drag(editor, from: CGPoint(x: 60, y: 60), to: CGPoint(x: 140, y: 120))
        XCTAssertTrue(editor.state.historyAvailability.canUndo)
        XCTAssertEqual(bar.historyHelp(kind: .undo), "Undo Arrow")

        editor.canvas.undo()
        XCTAssertFalse(editor.state.historyAvailability.canUndo)
        XCTAssertTrue(editor.state.historyAvailability.canRedo)
        XCTAssertEqual(bar.historyHelp(kind: .redo), "Redo Arrow")

        // The overlay's bar never publishes: it keeps today's all-enabled bar
        // with its key-bearing tooltips (S9).
        let overlayState = EditorState()
        let overlayBar = ToolbarView(
            state: overlayState, onUndo: {}, onRedo: {}, onClear: {}, onDone: {})
        XCTAssertTrue(overlayState.historyAvailability.canUndo)
        XCTAssertTrue(overlayState.historyAvailability.canRedo)
        XCTAssertEqual(overlayBar.historyHelp(kind: .undo), "Undo (⌘Z)")
        XCTAssertEqual(overlayBar.historyHelp(kind: .redo), "Redo (⇧⌘Z)")
    }

    // MARK: - The overlay keeps its own route (S9)

    /// The menu's Undo and Redo carry the standard selectors, and `NSWindow`
    /// answers both by handing them to its own undo manager — so the app-wide
    /// items would reach a drawing surface and do nothing. The overlay answers
    /// them itself with exactly the route its own ⌘Z runs, and keeps no claim
    /// on Copy or Paste, so those items stay out of its way.
    func testTheOverlayAnswersTheEditMenuWithItsOwnUndoAndRedoRoute() throws {
        let state = EditorState()
        let view = OverlayView(
            frame: CGRect(x: 0, y: 0, width: 200, height: 200), state: state, onEscape: {})
        view.session = DrawingSession.restoredUndoable(strokes: [
            Stroke(tool: .arrow, ink: .red, points: [CGPoint(x: 20, y: 20), CGPoint(x: 60, y: 60)])
        ])

        let undoSelector = NSSelectorFromString("undo:")
        let redoSelector = NSSelectorFromString("redo:")
        XCTAssertTrue(view.responds(to: undoSelector), "the overlay owns the menu's Undo")
        XCTAssertTrue(view.responds(to: redoSelector), "the overlay owns the menu's Redo")
        XCTAssertFalse(view.responds(to: NSSelectorFromString("copy:")))
        XCTAssertFalse(view.responds(to: NSSelectorFromString("paste:")))

        view.undo(nil)
        XCTAssertTrue(view.session.strokes.isEmpty, "the menu's Undo undoes the mark, as ⌘Z always did")
        view.redo(nil)
        XCTAssertEqual(view.session.strokes.count, 1, "the menu's Redo puts it back")
    }

    /// The editor window answers the same commands for the case the canvas
    /// cannot: a chrome control holding the focus, where the responder chain
    /// reaches the window before it reaches the canvas.
    func testTheEditorWindowForwardsTheEditMenuCommandsToItsCanvas() throws {
        var delivered = 0
        let window = CaptureEditorWindow(
            image: solidImage(), capture: .standard, redactionStyle: .blur,
            onDeliver: { _ in delivered += 1 }) { _ in }
        window.confineToPrimaryScreen()
        let undoItem = NSMenuItem(
            title: "Undo", action: #selector(CaptureEditorCanvas.undo(_:)), keyEquivalent: "z")

        XCTAssertFalse(
            window.validateMenuItem(undoItem),
            "the window answers with the canvas's own journal, not with a bare true")

        window.copy(nil)
        XCTAssertEqual(delivered, 1, "⌘C delivers the edited image, like the bar's Copy button")
    }
}
