import AppKit
import XCTest

@testable import Stare
import StareCore

/// T2/S2 (E9): every mark the editor owns is an accessibility element on the
/// canvas — labelled "<type>, <ink>[, filled], N of M", in the order it was
/// drawn, with its frame on screen (zoom and pan included) — and every mark
/// and pasted layer carries Select (the cursor pick's effect) and Delete
/// (the ⌫ route). A canvas with no marks announces "Capture, <w>×<h>".
///
/// The tests read what VoiceOver reads: `accessibilityChildren()`, each
/// element's label, frame and custom actions, and what a performed action does
/// to the document (`marks`, `canvasLayers`, the selection seams). A frame
/// claim is asserted against the geometry the view itself publishes
/// (`contentAccessibilityFrames`, the `zoomControlRects` precedent), converted
/// to screen through the same AppKit calls the element's frame rides — never
/// against the test's own arithmetic.
@MainActor
final class EditorMarksAccessibilityTests: XCTestCase {

    private let canvasRect = CGRect(x: 0, y: 0, width: 300, height: 200)

    // MARK: - Fixtures

    private struct Editor {
        let canvas: CaptureEditorCanvas
        let state: EditorState
        let window: NSWindow
    }

    private static func solidImage(width: Int, height: Int) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    private static func makeEditor() -> Editor {
        let canvas = CaptureEditorCanvas(image: solidImage(width: 100, height: 100)!)
        let state = EditorState()
        canvas.state = state
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 300, height: 200),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = canvas
        return Editor(canvas: canvas, state: state, window: window)
    }

    private func event(
        _ type: NSEvent.EventType, at point: CGPoint, window: NSWindow
    ) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(
            with: type, location: windowPoint(point, in: window), modifierFlags: [],
            timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0,
            clickCount: 1, pressure: 1))
    }

    /// The canvas is a flipped view filling the window: a point written in the
    /// canvas's own top-down space is carried as `locationInWindow`.
    private func windowPoint(_ point: CGPoint, in window: NSWindow) -> CGPoint {
        CGPoint(x: point.x, y: window.contentView!.bounds.height - point.y)
    }

    private func drag(_ editor: Editor, from start: CGPoint, to end: CGPoint) throws {
        editor.canvas.mouseDown(with: try event(.leftMouseDown, at: start, window: editor.window))
        editor.canvas.mouseDragged(with: try event(.leftMouseDragged, at: end, window: editor.window))
        editor.canvas.mouseUp(with: try event(.leftMouseUp, at: end, window: editor.window))
    }

    /// One pen drag: the pen tool armed by its own key, then the drag (the
    /// tool stays armed after another tool's drag, so every draw states its tool).
    private func drawPen(_ editor: Editor, from start: CGPoint, to end: CGPoint) throws {
        try pressKey(editor, characters: "p")
        try drag(editor, from: start, to: end)
    }

    private func pressKey(_ editor: Editor, characters: String) throws {
        editor.canvas.keyDown(with: try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: editor.window.windowNumber,
            context: nil, characters: characters, charactersIgnoringModifiers: characters,
            isARepeat: false, keyCode: 0)))
    }

    /// One numbered badge: the number tool armed by its own key, then a drag.
    private func drawNumber(_ editor: Editor, from start: CGPoint, to end: CGPoint) throws {
        try pressKey(editor, characters: "c")
        try drag(editor, from: start, to: end)
    }

    /// The content elements the canvas publishes: the marks and pasted layers
    /// first, then the drawn zoom control's three regions.
    private func contentElements(_ editor: Editor) throws -> [NSAccessibilityElement] {
        let all = try XCTUnwrap(editor.canvas.accessibilityChildren() as? [NSAccessibilityElement])
        XCTAssertEqual(
            all.count, editor.canvas.contentAccessibilityFrames.count + 3,
            "the published tree is the content elements plus the 3 zoom regions")
        return Array(all.dropLast(3))
    }

    private func allElements(_ editor: Editor) throws -> [NSAccessibilityElement] {
        try XCTUnwrap(editor.canvas.accessibilityChildren() as? [NSAccessibilityElement])
    }

    private func action(_ element: NSAccessibilityElement, named name: String) throws
        -> NSAccessibilityCustomAction {
        try XCTUnwrap(
            element.accessibilityCustomActions()?.first(where: { $0.name == name }),
            "the element carries the \"\(name)\" action")
    }

    private func sameRect(_ lhs: CGRect, _ rhs: CGRect) -> Bool {
        abs(lhs.minX - rhs.minX) < 0.6 && abs(lhs.minY - rhs.minY) < 0.6
            && abs(lhs.width - rhs.width) < 0.6 && abs(lhs.height - rhs.height) < 0.6
    }

    // MARK: S2: the wording

    func testTheWordingSpeaksTypeInkFillPlaceAndTheCaptureItself() {
        XCTAssertEqual(
            EditorAccessibility.markLabel(
                .rectangle, ink: .red, filled: true, stepNumber: nil, index: 1, total: 3),
            "Rectangle, red, filled, 2 of 3",
            "S2: type, ink, filled and the place of the total")
        XCTAssertEqual(
            EditorAccessibility.markLabel(
                .number, ink: .blue, filled: false, stepNumber: 1, index: 2, total: 3),
            "Numbered step 1, blue, 3 of 3",
            "S2: a numbered mark speaks its step")
        XCTAssertEqual(
            EditorAccessibility.markLabel(
                .pen, ink: .black, filled: false, stepNumber: nil, index: 0, total: 1),
            "Pen, black, 1 of 1",
            "S2: no \"filled\" clause on a mark that never fills")
        XCTAssertEqual(
            EditorAccessibility.pastedImageLabel(index: 0, total: 1),
            "Pasted image, 1 of 1",
            "S2: a pasted layer speaks the example's exact string")
        XCTAssertEqual(
            EditorAccessibility.captureLabel(width: 512, height: 384),
            "Capture, 512×384",
            "S2: the empty canvas announces the capture")
        XCTAssertEqual(EditorAccessibility.selectActionName, "Select")
        XCTAssertEqual(EditorAccessibility.deleteActionName, "Delete")
    }

    // MARK: S2: every mark is an element, in draw order, with its frame

    func testTheCanvasPublishesEachMarkInDrawOrderWithItsOnScreenFrame() throws {
        let editor = Self.makeEditor()
        try drawPen(editor, from: CGPoint(x: 110, y: 30), to: CGPoint(x: 140, y: 60))
        try drawNumber(editor, from: CGPoint(x: 160, y: 110), to: CGPoint(x: 200, y: 150))
        try drawPen(editor, from: CGPoint(x: 60, y: 150), to: CGPoint(x: 90, y: 180))
        XCTAssertEqual(editor.canvas.marks.count, 3)

        let elements = try contentElements(editor)
        XCTAssertEqual(elements.count, 3, "S2: every mark is an element")
        let frames = editor.canvas.contentAccessibilityFrames
        XCTAssertEqual(frames.count, 3, "S2: the frames ride the same list")
        for (element, entry) in zip(elements, frames) {
            XCTAssertEqual(element.accessibilityLabel(), entry.label)
            XCTAssertTrue(
                sameRect(
                    element.accessibilityFrame(),
                    editor.window.convertToScreen(editor.canvas.convert(entry.rect, to: nil))),
                "S2: \"\(entry.label)\"'s frame is the view's published geometry, on screen")
        }
        XCTAssertEqual(frames[0].label, "Pen, red, 1 of 3", "S2: the marks speak in draw order")
        XCTAssertEqual(
            frames[1].label, "Numbered step 1, red, 2 of 3",
            "S2: a numbered mark speaks its step on the live canvas")
        XCTAssertEqual(frames[2].label, "Pen, red, 3 of 3")
        // The zoom control is still published behind the content, in the ONE tree.
        let all = try allElements(editor)
        XCTAssertEqual(
            all.suffix(3).first?.accessibilityLabel(), EditorAccessibility.zoomOutLabel,
            "S2: the content joins the canvas's ONE accessibility tree, zoom control last")
    }

    func testTheFrameRespectsZoomAndPan() throws {
        let editor = Self.makeEditor()
        try drawPen(editor, from: CGPoint(x: 110, y: 30), to: CGPoint(x: 140, y: 60))

        let atFit = editor.canvas.contentAccessibilityFrames[0].rect
        XCTAssertTrue(
            sameRect(
                try contentElements(editor)[0].accessibilityFrame(),
                editor.window.convertToScreen(editor.canvas.convert(atFit, to: nil))),
            "S2: at the fit the element's frame is the published geometry on screen")

        editor.canvas.applyZoom(
            2, anchoredAt: CGPoint(x: editor.canvas.bounds.midX, y: editor.canvas.bounds.midY))
        let zoomed = editor.canvas.contentAccessibilityFrames[0].rect
        XCTAssertNotEqual(zoomed, atFit, "S2: zoom moves the published frame")
        XCTAssertTrue(
            sameRect(
                try contentElements(editor)[0].accessibilityFrame(),
                editor.window.convertToScreen(editor.canvas.convert(zoomed, to: nil))),
            "S2: after a zoom the element still points at the published geometry")

        editor.canvas.pan(byPointerDelta: CGSize(width: -20, height: 10))
        let panned = editor.canvas.contentAccessibilityFrames[0].rect
        XCTAssertNotEqual(panned, zoomed, "S2: pan moves the published frame")
        XCTAssertTrue(
            sameRect(
                try contentElements(editor)[0].accessibilityFrame(),
                editor.window.convertToScreen(editor.canvas.convert(panned, to: nil))),
            "S2: after a pan the element still points at the published geometry")
    }

    // MARK: S2: Select and Delete

    func testSelectDoesWhatTheCursorPickDoesWithoutAGesture() throws {
        let editor = Self.makeEditor()
        try drawPen(editor, from: CGPoint(x: 110, y: 30), to: CGPoint(x: 140, y: 60))
        try drawPen(editor, from: CGPoint(x: 60, y: 150), to: CGPoint(x: 90, y: 180))
        let elements = try contentElements(editor)

        let select = try action(elements[1], named: "Select")
        let ranSelect = try XCTUnwrap(select.handler?(), "the Select action runs")
        XCTAssertTrue(ranSelect)
        XCTAssertEqual(
            editor.canvas.selectedMarkID, editor.canvas.marks[1].id,
            "S2: Select arms the mark the cursor pick would arm")
        XCTAssertEqual(editor.canvas.marks.count, 2, "S2: Select changed nothing else")

        // The routes agree: the cursor's own pick over the second mark answers
        // the same selection the action had set.
        try pressKey(editor, characters: "v")
        try drag(editor, from: CGPoint(x: 60, y: 150), to: CGPoint(x: 70, y: 175))
        XCTAssertEqual(
            editor.canvas.selectedMarkID, editor.canvas.marks[1].id,
            "S2: the cursor pick selects the same mark the Select action did")
    }

    func testDeleteRunsTheBackspaceRouteOnTheSelectedMark() throws {
        let editor = Self.makeEditor()
        try drawPen(editor, from: CGPoint(x: 110, y: 30), to: CGPoint(x: 140, y: 60))
        try drawPen(editor, from: CGPoint(x: 60, y: 150), to: CGPoint(x: 90, y: 180))
        let elements = try contentElements(editor)
        let firstID = editor.canvas.marks[0].id

        let delete = try action(elements[0], named: "Delete")
        let ranDelete = try XCTUnwrap(delete.handler?(), "the Delete action runs")
        XCTAssertTrue(ranDelete)
        XCTAssertEqual(editor.canvas.marks.count, 1, "S2: Delete took the selected mark away")
        XCTAssertFalse(
            editor.canvas.marks.contains(where: { $0.id == firstID }),
            "S2: the deleted mark is exactly the one the element pointed at")

        // The remaining mark's element answers the same route.
        let remaining = try contentElements(editor).first
        let secondDelete = try action(try XCTUnwrap(remaining), named: "Delete")
        XCTAssertTrue(try XCTUnwrap(secondDelete.handler?()))
        XCTAssertTrue(editor.canvas.marks.isEmpty, "S2: the last mark leaves the same way")
    }

    func testTheListFollowsDrawUndoAndRedo() throws {
        let editor = Self.makeEditor()
        try drawPen(editor, from: CGPoint(x: 110, y: 30), to: CGPoint(x: 140, y: 60))
        XCTAssertEqual(try contentElements(editor).count, 1, "S2: drawing adds the element")

        editor.canvas.undo()
        XCTAssertEqual(
            try contentElements(editor).count, 0, "S2: undo takes the element off the list")
        XCTAssertTrue(
            editor.canvas.isAccessibilityElement(),
            "S2: the capture announcement comes back when the marks leave")

        editor.canvas.redo()
        XCTAssertEqual(try contentElements(editor).count, 1, "S2: redo puts the element back")
        XCTAssertEqual(
            try contentElements(editor).first?.accessibilityLabel(), "Pen, red, 1 of 1")
    }

    // MARK: S2: pasted layers

    func testAPastedLayerAnswersWithTheSameActionsAndTheSameDeleteRoute() throws {
        let editor = Self.makeEditor()
        let image = try XCTUnwrap(Self.solidImage(width: 40, height: 40))
        XCTAssertNotNil(editor.canvas.receiveCapture(image))
        XCTAssertNotNil(editor.canvas.receiveCapture(image))
        XCTAssertEqual(editor.canvas.canvasLayers.count, 2)

        let elements = try contentElements(editor)
        let labels = try XCTUnwrap(
            elements.compactMap { $0.accessibilityLabel() } as [String]?)
        XCTAssertEqual(
            labels, ["Pasted image, 1 of 2", "Pasted image, 2 of 2"],
            "S2: the layers speak their place of their own total")

        let select = try action(elements[1], named: "Select")
        XCTAssertTrue(try XCTUnwrap(select.handler?()))
        XCTAssertEqual(
            editor.canvas.selectedCanvasLayer, editor.canvas.canvasLayers[1],
            "S2: a layer's Select claims it, the ⌥-click's effect")

        let delete = try action(elements[1], named: "Delete")
        XCTAssertTrue(try XCTUnwrap(delete.handler?()))
        XCTAssertEqual(
            editor.canvas.canvasLayers.count, 1, "S2: Delete took the selected layer away")

        editor.canvas.undo()
        XCTAssertEqual(
            editor.canvas.canvasLayers.count, 2,
            "S2: the layer's Delete is one step of the ONE journal, like ⌫")
    }

    // MARK: S2: the empty canvas

    func testTheEmptyCanvasAnnouncesTheCaptureItselfAndContentSilencesIt() throws {
        let editor = Self.makeEditor()
        XCTAssertTrue(
            editor.canvas.isAccessibilityElement(),
            "S2: with no marks the canvas is the one element VoiceOver lands on")
        XCTAssertEqual(
            editor.canvas.accessibilityLabel(), "Capture, 100×100",
            "S2: the empty canvas announces the capture's own size")
        let elements = try allElements(editor)
        XCTAssertEqual(
            elements.count, 3,
            "S2: no content elements — the zoom control is all the tree holds")

        try drawNumber(editor, from: CGPoint(x: 110, y: 30), to: CGPoint(x: 140, y: 60))
        XCTAssertFalse(
            editor.canvas.isAccessibilityElement(),
            "S2: with marks the canvas is the container and the marks are the list")
        XCTAssertNil(
            editor.canvas.accessibilityLabel(),
            "S2: the capture announcement stands down when the marks speak")

        try drawPen(editor, from: CGPoint(x: 60, y: 150), to: CGPoint(x: 90, y: 180))
        editor.canvas.undo()
        editor.canvas.undo()
        XCTAssertTrue(
            editor.canvas.isAccessibilityElement(),
            "S2: the announcement comes back when the marks leave")
        XCTAssertEqual(
            editor.canvas.accessibilityLabel(), "Capture, 100×100",
            "S2: the same capture, announced again")
    }
}
