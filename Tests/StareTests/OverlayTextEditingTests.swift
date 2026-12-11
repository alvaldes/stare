import AppKit
import XCTest
@testable import Stare
import StareCore

/// The text tool editing pass (odd/tasks/text-editing.md): a new text starts
/// where the user clicked (S3), the editor grows and shrinks with what is
/// typed and Shift+Enter starts a new line (S4), and an existing text is
/// edited in place from the text tool or a select-tool double-click (S1, S2)
/// as one history step (S5).
final class OverlayTextEditingTests: XCTestCase {
    private let size = CGSize(width: 600, height: 400)

    private func makeOverlay(tool: Tool = .text) -> (OverlayView, EditorState, NSWindow) {
        let state = EditorState()
        state.tool = tool
        state.ink = .red
        let view = OverlayView(frame: CGRect(origin: .zero, size: size), state: state, onEscape: {})
        // Never ordered front: the field editor works in an offscreen window.
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: size),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        return (view, state, window)
    }

    private func click(
        _ view: OverlayView, at point: CGPoint, in window: NSWindow, count: Int = 1
    ) throws {
        let event = try XCTUnwrap(NSEvent.mouseEvent(
            with: .leftMouseDown, location: view.convert(point, to: nil), modifierFlags: [],
            timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0,
            clickCount: count, pressure: 1))
        view.mouseDown(with: event)
        let up = try XCTUnwrap(NSEvent.mouseEvent(
            with: .leftMouseUp, location: view.convert(point, to: nil), modifierFlags: [],
            timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0,
            clickCount: count, pressure: 0))
        view.mouseUp(with: up)
    }

    private func openField(_ view: OverlayView) throws -> NSTextField {
        try XCTUnwrap(view.subviews.compactMap { $0 as? NSTextField }.first, "a text field must be open")
    }

    private func editor(_ field: NSTextField) throws -> NSTextView {
        try XCTUnwrap(field.currentEditor() as? NSTextView, "the field must be editing")
    }

    /// Types the way a keystroke does: through the field editor, so the
    /// field hears about the change.
    private func type(_ text: String, into field: NSTextField) throws {
        let textView = try editor(field)
        textView.insertText(text, replacementRange: textView.selectedRange())
    }

    private func pressReturn(_ view: OverlayView, _ field: NSTextField) throws {
        let textView = try editor(field)
        _ = view.control(field, textView: textView, doCommandBy: #selector(NSResponder.insertNewline(_:)))
    }

    /// Where the first line of the field's text sits, in overlay coordinates:
    /// the first glyph's left edge and the line box.
    private func firstLine(of field: NSTextField, in view: OverlayView) throws -> (glyphX: CGFloat, line: CGRect) {
        let textView = try editor(field)
        let layout = try XCTUnwrap(textView.layoutManager)
        let container = try XCTUnwrap(textView.textContainer)
        layout.ensureLayout(for: container)
        let origin = textView.textContainerOrigin
        let glyph = layout.boundingRect(forGlyphRange: NSRange(location: 0, length: 1), in: container)
        let line = layout.lineFragmentRect(forGlyphAt: 0, effectiveRange: nil)
        return (
            view.convert(CGPoint(x: glyph.minX + origin.x, y: 0), from: textView).x,
            view.convert(line.offsetBy(dx: origin.x, dy: origin.y), from: textView)
        )
    }

    private func commitText(_ text: String, at point: CGPoint, in view: OverlayView, _ window: NSWindow) throws -> Stroke {
        try click(view, at: point, in: window)
        try type(text, into: try openField(view))
        view.finishPendingTextEditing()
        return try XCTUnwrap(view.session.strokes.last)
    }

    // MARK: - S3 the click anchors the text

    func testANewTextStartsWhereTheUserClicked() throws {
        let (view, _, window) = makeOverlay()
        defer { window.close() }
        let point = CGPoint(x: 120, y: 150)

        try click(view, at: point, in: window)
        let field = try openField(view)
        try type("Hg", into: field)
        let typed = try firstLine(of: field, in: view)
        XCTAssertEqual(typed.glyphX, point.x, accuracy: 1.5, "the text starts at the click's x")
        XCTAssertEqual(typed.line.midY, point.y, accuracy: 1.5,
                       "the line sits on the click the way the I-beam's centre does, never below it")

        view.finishPendingTextEditing()
        let mark = try XCTUnwrap(view.session.strokes.last)
        let origin = try XCTUnwrap(mark.points.first)
        XCTAssertEqual(origin.x, point.x, accuracy: 1.5, "the committed text starts at the click too")
        XCTAssertEqual(origin.y, typed.line.minY, accuracy: 1.5,
                       "the committed text lands exactly where it was typed")
    }

    // MARK: - S4 growing editor and new lines

    func testTheEditorGrowsAndShrinksWithEachKeypress() throws {
        let (view, _, window) = makeOverlay()
        defer { window.close() }

        try click(view, at: CGPoint(x: 40, y: 60), in: window)
        let field = try openField(view)
        try type("Hi", into: field)
        let short = field.frame.width

        let long = "This sentence is far longer than the old fixed box was wide"
        try type(long, into: field)
        let grown = field.frame.width
        let font = try XCTUnwrap(field.font)
        let measured = ("Hi" + long as NSString).size(withAttributes: [.font: font]).width
        XCTAssertGreaterThan(grown, short, "typing more widens the box")
        XCTAssertGreaterThanOrEqual(grown, measured, "the whole text fits: nothing scrolls out of sight")

        let textView = try editor(field)
        textView.selectAll(nil)
        textView.insertText("Hi", replacementRange: textView.selectedRange())
        XCTAssertEqual(field.frame.width, short, accuracy: 1, "deleting text narrows the box again")
    }

    func testShiftReturnStartsANewLineAndReturnConfirms() throws {
        XCTAssertEqual(OverlayView.textCommand(for: #selector(NSResponder.insertNewline(_:)), modifiers: [.shift]),
                       .lineBreak, "Shift+Return breaks the line")
        XCTAssertEqual(OverlayView.textCommand(for: #selector(NSResponder.insertNewline(_:)), modifiers: []),
                       .commit, "Return alone still confirms")
        XCTAssertEqual(OverlayView.textCommand(for: #selector(NSResponder.cancelOperation(_:)), modifiers: []),
                       .cancel)

        let (view, _, window) = makeOverlay()
        defer { window.close() }
        try click(view, at: CGPoint(x: 40, y: 60), in: window)
        let field = try openField(view)
        try type("one", into: field)
        let oneLine = field.frame.height

        view.breakTextLine(in: try editor(field))
        try type("two", into: field)
        XCTAssertTrue(view.subviews.contains(field), "a line break keeps the text open")
        XCTAssertGreaterThan(field.frame.height, oneLine * 1.6, "the box grows a line for the new line")

        try pressReturn(view, field)
        XCTAssertFalse(view.subviews.contains(field), "Return confirms")
        let mark = try XCTUnwrap(view.session.strokes.last)
        XCTAssertEqual(mark.text, "one\ntwo")
        let size = try XCTUnwrap(mark.textSize)
        XCTAssertGreaterThan(size.height, oneLine * 1.6, "the mark measures both lines")
        XCTAssertEqual(OverlayView.textFont(for: mark).pointSize, try XCTUnwrap(field.font).pointSize, accuracy: 0.5,
                       "a multi-line mark draws at the size it was typed at, sized from its widest line")
    }

    // MARK: - S2 / S1 editing an existing text

    func testTheTextToolEditsTheTextUnderTheClick() throws {
        let (view, _, window) = makeOverlay()
        defer { window.close() }
        let original = try commitText("hello", at: CGPoint(x: 100, y: 100), in: view, window)

        try click(view, at: CGPoint(x: original.bounds.midX, y: original.bounds.midY), in: window)
        let field = try openField(view)
        XCTAssertEqual(try editor(field).string, "hello", "the existing text opens in the editor")
        XCTAssertEqual(view.editingTextID, original.id)
        XCTAssertEqual(field.font?.pointSize ?? 0, OverlayView.textFont(for: original).pointSize, accuracy: 0.5,
                       "the editor shows the mark's own size")

        try type(" world", into: field)
        try pressReturn(view, field)
        XCTAssertEqual(view.session.strokes.count, 1, "no second text is created")
        let edited = try XCTUnwrap(view.session.strokes.first)
        XCTAssertEqual(edited.id, original.id, "the same mark is edited")
        XCTAssertEqual(edited.text, "hello world")
        XCTAssertEqual(edited.points.first, original.points.first, "the text stays where it was")
        XCTAssertEqual(edited.ink, original.ink)
        XCTAssertNil(view.editingTextID)
    }

    func testASelectDoubleClickEditsTheTextUnderIt() throws {
        let (view, state, window) = makeOverlay()
        defer { window.close() }
        let original = try commitText("hello", at: CGPoint(x: 100, y: 100), in: view, window)

        state.tool = .select
        let center = CGPoint(x: original.bounds.midX, y: original.bounds.midY)
        try click(view, at: center, in: window, count: 1)
        XCTAssertNil(view.editingTextID, "a single click only selects")
        try click(view, at: center, in: window, count: 2)
        let field = try openField(view)
        XCTAssertEqual(try editor(field).string, "hello", "the double-click opens the text for editing")
        XCTAssertEqual(view.editingTextID, original.id)

        try type("!", into: field)
        try pressReturn(view, field)
        XCTAssertEqual(view.session.strokes.map(\.text), ["hello!"])
    }

    func testTheEditedTextIsHiddenWhileItsEditorIsOpen() throws {
        let (view, _, window) = makeOverlay()
        defer { window.close() }
        let original = try commitText("hello", at: CGPoint(x: 100, y: 100), in: view, window)
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 600, height: 400, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let everywhere = CGRect(origin: .zero, size: size)
        XCTAssertTrue(view.drawCommittedMark(original, in: context, pageDirty: everywhere))

        try click(view, at: CGPoint(x: original.bounds.midX, y: original.bounds.midY), in: window)
        XCTAssertFalse(view.drawCommittedMark(original, in: context, pageDirty: everywhere),
                       "the editor shows the text; the mark under it would double it")
    }

    // MARK: - S5 one history step

    func testAnEditIsOneUndoStep() throws {
        let (view, _, window) = makeOverlay()
        defer { window.close() }
        let original = try commitText("hello", at: CGPoint(x: 100, y: 100), in: view, window)
        var transformed: [Stroke] = []
        view.onTransform = { transformed.append($0) }

        try click(view, at: CGPoint(x: original.bounds.midX, y: original.bounds.midY), in: window)
        try type("!", into: try openField(view))
        view.finishPendingTextEditing()
        XCTAssertEqual(transformed.map(\.text), ["hello!"], "the edit reaches the global history once")

        XCTAssertTrue(view.session.undo())
        XCTAssertEqual(view.session.strokes.map(\.text), ["hello"], "one undo restores the previous text")
        XCTAssertTrue(view.session.redo())
        XCTAssertEqual(view.session.strokes.map(\.text), ["hello!"], "redo reapplies the edit")
    }

    func testAnUnchangedEditRecordsNothing() throws {
        let (view, _, window) = makeOverlay()
        defer { window.close() }
        let original = try commitText("hello", at: CGPoint(x: 100, y: 100), in: view, window)
        let before = view.session
        var transformed = 0
        view.onTransform = { _ in transformed += 1 }

        try click(view, at: CGPoint(x: original.bounds.midX, y: original.bounds.midY), in: window)
        view.finishPendingTextEditing()
        XCTAssertEqual(view.session, before, "opening and confirming without a change is not an edit")
        XCTAssertEqual(transformed, 0)
    }

    func testEmptyingAnEditedTextDeletesIt() throws {
        let (view, _, window) = makeOverlay()
        defer { window.close() }
        let original = try commitText("hello", at: CGPoint(x: 100, y: 100), in: view, window)
        var deleted: [UUID] = []
        view.onDelete = { deleted.append($0) }

        try click(view, at: CGPoint(x: original.bounds.midX, y: original.bounds.midY), in: window)
        let field = try openField(view)
        let textView = try editor(field)
        textView.selectAll(nil)
        textView.deleteBackward(nil)
        try pressReturn(view, field)
        XCTAssertTrue(view.session.strokes.isEmpty, "an emptied text goes away")
        XCTAssertEqual(deleted, [original.id], "through the same path ⌫ takes, so the history can bring it back")
    }

    func testEscapeLeavesTheEditedTextAsItWas() throws {
        let (view, _, window) = makeOverlay()
        defer { window.close() }
        let original = try commitText("hello", at: CGPoint(x: 100, y: 100), in: view, window)
        let before = view.session

        try click(view, at: CGPoint(x: original.bounds.midX, y: original.bounds.midY), in: window)
        let field = try openField(view)
        try type(" world", into: field)
        _ = view.control(field, textView: try editor(field), doCommandBy: #selector(NSResponder.cancelOperation(_:)))
        XCTAssertFalse(view.subviews.contains(field))
        XCTAssertEqual(view.session, before, "Escape cancels the edit")
        XCTAssertNil(view.editingTextID, "and the mark shows again")
    }

    /// The text tool still starts a new text on empty canvas next to a text.
    func testTheTextToolOnEmptyCanvasStillStartsANewText() throws {
        let (view, _, window) = makeOverlay()
        defer { window.close() }
        _ = try commitText("hello", at: CGPoint(x: 100, y: 100), in: view, window)
        _ = try commitText("second", at: CGPoint(x: 100, y: 250), in: view, window)
        XCTAssertEqual(view.session.strokes.map(\.text), ["hello", "second"])
    }
}
