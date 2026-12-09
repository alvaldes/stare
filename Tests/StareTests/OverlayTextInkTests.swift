import AppKit
import XCTest
@testable import Stare
import StareCore

/// The text tool follows the palette ink. The remembered text style keeps the
/// last text's size only: the palette already persists the ink, so a second
/// copy of it must never outvote the colour the user just picked.
final class OverlayTextInkTests: XCTestCase {
    private let size = CGSize(width: 400, height: 300)

    private func makeOverlay() -> (OverlayView, EditorState, NSWindow) {
        let state = EditorState()
        state.tool = .text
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

    private func click(_ view: OverlayView, at point: CGPoint, in window: NSWindow) throws {
        let event = try XCTUnwrap(NSEvent.mouseEvent(
            with: .leftMouseDown, location: view.convert(point, to: nil), modifierFlags: [],
            timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0,
            clickCount: 1, pressure: 1))
        view.mouseDown(with: event)
    }

    private func openField(_ view: OverlayView) throws -> NSTextField {
        try XCTUnwrap(view.subviews.compactMap { $0 as? NSTextField }.first, "a text field must be open")
    }

    private func type(_ text: String, into field: NSTextField) {
        field.currentEditor()?.string = text
        field.stringValue = text
    }

    func testANewTextUsesThePaletteInkPickedAfterTheLastText() throws {
        let (view, state, window) = makeOverlay()
        defer { window.close() }

        try click(view, at: CGPoint(x: 40, y: 40), in: window)
        type("first", into: try openField(view))
        view.finishPendingTextEditing()
        XCTAssertEqual(view.session.strokes.last?.ink, .red)

        state.ink = .blue
        try click(view, at: CGPoint(x: 40, y: 140), in: window)
        let field = try openField(view)
        XCTAssertEqual(field.textColor, NSColor(cgColor: Ink.blue.cgColor()),
                       "the field shows the ink picked in the palette")
        type("second", into: field)
        view.finishPendingTextEditing()
        XCTAssertEqual(view.session.strokes.last?.ink, .blue,
                       "the committed text carries the palette ink, not the last text's")
    }

    func testANewTextStillStartsAtTheLastTextsSize() throws {
        let (view, _, window) = makeOverlay()
        defer { window.close() }

        try click(view, at: CGPoint(x: 40, y: 40), in: window)
        let first = try openField(view)
        let size = try XCTUnwrap(first.font?.pointSize)
        type("first", into: first)
        view.finishPendingTextEditing()

        try click(view, at: CGPoint(x: 40, y: 140), in: window)
        XCTAssertEqual(try openField(view).font?.pointSize, size, "the size memory still holds")
    }

    func testChangingTheInkWhileTypingRecolorsTheOpenText() throws {
        let (view, state, window) = makeOverlay()
        defer { window.close() }

        try click(view, at: CGPoint(x: 40, y: 40), in: window)
        let field = try openField(view)
        type("live", into: field)

        state.ink = .green
        view.applyInkToPendingText()
        XCTAssertTrue(view.subviews.contains(field), "an ink change keeps the text open")
        XCTAssertEqual(field.textColor, NSColor(cgColor: Ink.green.cgColor()))

        view.finishPendingTextEditing()
        XCTAssertEqual(view.session.strokes.last?.ink, .green, "the mark commits in the new ink")
        XCTAssertEqual(view.session.strokes.last?.text, "live")
    }

    func testApplyingTheInkWithNoOpenTextChangesNothing() {
        let (view, state, window) = makeOverlay()
        defer { window.close() }
        state.ink = .purple
        view.applyInkToPendingText()
        XCTAssertTrue(view.session.strokes.isEmpty)
        XCTAssertNil(view.session.active)
    }
}
