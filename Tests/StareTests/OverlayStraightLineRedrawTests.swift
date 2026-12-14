import AppKit
import XCTest
@testable import Stare
@testable import StareCore

/// Shift with the pen or the highlighter draws one straight line from the
/// start to the pointer. The whole line changes on every move, so every move
/// must repaint where the previous line was and where the new one is — a
/// repaint around the pointer alone left pieces of the old lines on screen
/// and the new one half drawn (the owner: "se ve una línea recta hasta cierto
/// punto y después se ven como que pinceles discontinuos").
@MainActor
final class OverlayStraightLineRedrawTests: XCTestCase {
    private final class RecordingOverlay: OverlayView {
        var invalidated: [NSRect] = []
        override func setNeedsDisplay(_ invalidRect: NSRect) {
            invalidated.append(invalidRect)
            super.setNeedsDisplay(invalidRect)
        }
    }

    private func event(_ type: NSEvent.EventType, _ point: CGPoint, shift: Bool) -> NSEvent {
        NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: shift ? [.shift] : [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0,
            context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
    }

    private func midpoint(_ points: [CGPoint]) -> CGPoint {
        CGPoint(x: (points[0].x + points[1].x) / 2, y: (points[0].y + points[1].y) / 2)
    }

    private func assertEachMoveRepaintsBothLines(tool: Tool, file: StaticString = #filePath, line: UInt = #line) {
        let state = EditorState()
        state.tool = tool
        let view = RecordingOverlay(frame: CGRect(x: 0, y: 0, width: 400, height: 300), state: state, onEscape: {})
        view.mouseDown(with: event(.leftMouseDown, CGPoint(x: 50, y: 50), shift: true))
        view.mouseDragged(with: event(.leftMouseDragged, CGPoint(x: 350, y: 250), shift: true))
        let previous = view.session.active?.points ?? []
        XCTAssertEqual(previous.count, 2, "Shift collapses the mark to a straight line", file: file, line: line)
        view.invalidated.removeAll()

        view.mouseDragged(with: event(.leftMouseDragged, CGPoint(x: 350, y: 60), shift: true))
        let current = view.session.active?.points ?? []
        XCTAssertEqual(current.count, 2, file: file, line: line)
        let repainted = view.invalidated
        XCTAssertTrue(
            repainted.contains { $0.contains(midpoint(previous)) },
            "where the previous line was is repainted, so none of it is left behind", file: file, line: line)
        XCTAssertTrue(
            repainted.contains { $0.contains(midpoint(current)) },
            "the whole new line is repainted, not only around the pointer", file: file, line: line)
    }

    func testAPenStraightLineRepaintsTheWholeLineOnEveryMove() {
        assertEachMoveRepaintsBothLines(tool: .pen)
    }

    func testAHighlighterStraightLineRepaintsTheWholeLineOnEveryMove() {
        assertEachMoveRepaintsBothLines(tool: .highlighter)
    }

    /// Shift pressed and released mid-drag, without moving the mouse: the line
    /// shows while it is held and the freehand path comes back at once when
    /// it is released — never a straight state left behind.
    func testShiftPressedAndReleasedMidDragSwitchesAtOnce() throws {
        let state = EditorState()
        state.tool = .pen
        let view = RecordingOverlay(frame: CGRect(x: 0, y: 0, width: 400, height: 300), state: state, onEscape: {})
        view.mouseDown(with: event(.leftMouseDown, CGPoint(x: 50, y: 50), shift: false))
        view.mouseDragged(with: event(.leftMouseDragged, CGPoint(x: 100, y: 80), shift: false))
        view.mouseDragged(with: event(.leftMouseDragged, CGPoint(x: 150, y: 40), shift: false))
        XCTAssertEqual(view.session.active?.points.count, 3)

        view.flagsChanged(with: try flags(shift: true))
        XCTAssertEqual(view.session.active?.points.count, 2, "Shift held: the straight line")
        view.flagsChanged(with: try flags(shift: false))
        XCTAssertEqual(view.session.active?.points.count, 3, "Shift released: the freehand path again")
    }

    /// The owner: "no puede pasar que se quede colgado el shift si no lo
    /// estoy presionando". The log showed the keyboard report Shift released
    /// while every mouse event after it still said Shift (a phantom right
    /// Shift in the HID state). What the keyboard last said wins: the marks
    /// after the release draw freehand.
    func testMouseEventsThatStillSayShiftAfterTheKeyboardReleasedItDrawFreehand() throws {
        let state = EditorState()
        state.tool = .pen
        let view = RecordingOverlay(frame: CGRect(x: 0, y: 0, width: 400, height: 300), state: state, onEscape: {})
        view.mouseDown(with: event(.leftMouseDown, CGPoint(x: 50, y: 50), shift: false))
        view.mouseDragged(with: event(.leftMouseDragged, CGPoint(x: 100, y: 80), shift: false))
        view.flagsChanged(with: try flags(shift: true))
        view.flagsChanged(with: try flags(shift: false))
        view.mouseDragged(with: event(.leftMouseDragged, CGPoint(x: 150, y: 40), shift: true))
        view.mouseUp(with: event(.leftMouseUp, CGPoint(x: 150, y: 40), shift: true))
        XCTAssertGreaterThan(view.session.strokes.last?.points.count ?? 0, 2, "Shift released: freehand")

        view.mouseDown(with: event(.leftMouseDown, CGPoint(x: 50, y: 150), shift: true))
        view.mouseDragged(with: event(.leftMouseDragged, CGPoint(x: 100, y: 180), shift: true))
        view.mouseDragged(with: event(.leftMouseDragged, CGPoint(x: 150, y: 140), shift: true))
        view.mouseUp(with: event(.leftMouseUp, CGPoint(x: 150, y: 140), shift: true))
        XCTAssertGreaterThan(view.session.strokes.last?.points.count ?? 0, 2, "the next mark too")
    }

    /// Shift held before the first press (nothing heard from the keyboard
    /// yet) still draws the line, from the press's own flags.
    func testShiftHeldBeforeThePressDrawsTheLine() {
        let state = EditorState()
        state.tool = .pen
        let view = RecordingOverlay(frame: CGRect(x: 0, y: 0, width: 400, height: 300), state: state, onEscape: {})
        view.mouseDown(with: event(.leftMouseDown, CGPoint(x: 50, y: 50), shift: true))
        view.mouseDragged(with: event(.leftMouseDragged, CGPoint(x: 100, y: 80), shift: true))
        view.mouseDragged(with: event(.leftMouseDragged, CGPoint(x: 150, y: 40), shift: true))
        view.mouseUp(with: event(.leftMouseUp, CGPoint(x: 150, y: 40), shift: true))
        XCTAssertEqual(view.session.strokes.last?.points.count, 2)
    }

    private func flags(shift: Bool) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(
            with: .flagsChanged, location: .zero, modifierFlags: shift ? [.shift] : [],
            timestamp: 0, windowNumber: 0, context: nil, characters: "",
            charactersIgnoringModifiers: "", isARepeat: false, keyCode: 56))
    }
}
