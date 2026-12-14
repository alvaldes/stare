import AppKit
import SwiftUI
import XCTest

@testable import Stare
import StareCore

/// S3: the capture editor's select tool — the drawing overlay's edit cursor
/// working over the marks the editor owns. The tests drive the real canvas
/// the way the editor's other tests do (synthesized window events through
/// `CaptureEditorCanvas` in a real borderless window) and judge through
/// `composedImage()` and the marks seam, never internals.
///
/// The selector's rules ride the same StareCore machinery the overlay uses:
/// `Stroke.isSelectedByCursor` for the hit, `MarkSelection` for the handles
/// and `MarkTransform` for the previews — no second editing model.
@MainActor
final class CaptureEditorSelectionTests: XCTestCase {

    private let canvasRect = CGRect(x: 0, y: 0, width: 300, height: 200)
    private let imageBounds = CGRect(x: 0, y: 0, width: 100, height: 100)

    // MARK: - Fixtures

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

    private struct Editor {
        let canvas: CaptureEditorCanvas
        let state: EditorState
        let window: NSWindow
    }

    private static func makeEditor(image: CGImage) -> Editor {
        let canvas = CaptureEditorCanvas(image: image)
        let state = EditorState()
        canvas.state = state
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 300, height: 200),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = canvas
        XCTAssertEqual(canvas.bounds.size, CGSize(width: 300, height: 200))
        return Editor(canvas: canvas, state: state, window: window)
    }

    private func event(_ type: NSEvent.EventType, at point: CGPoint, window: NSWindow,
                       modifiers: NSEvent.ModifierFlags = []) -> NSEvent? {
        NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: modifiers, timestamp: 0,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0,
            clickCount: 1, pressure: 1)
    }

    /// The canvas is a flipped view filling the window: a gesture point is
    /// written in the canvas's own top-down space (the space `EditorCropSpace`
    /// and every coordinate in this file name), and an event carries it as
    /// `locationInWindow`, which the flipped view reads as (x, height − y) —
    /// exactly the mapping the capture-history/real-window probes use.
    private func windowPoint(_ point: CGPoint, in editor: Editor) -> CGPoint {
        CGPoint(x: point.x, y: editor.window.contentView!.bounds.height - point.y)
    }

    private func down(_ editor: Editor, at point: CGPoint,
                      modifiers: NSEvent.ModifierFlags = []) throws {
        editor.canvas.mouseDown(with: try XCTUnwrap(
            event(.leftMouseDown, at: windowPoint(point, in: editor), window: editor.window,
                  modifiers: modifiers)))
    }

    private func dragged(_ editor: Editor, to point: CGPoint,
                         modifiers: NSEvent.ModifierFlags = []) throws {
        editor.canvas.mouseDragged(with: try XCTUnwrap(
            event(.leftMouseDragged, at: windowPoint(point, in: editor), window: editor.window,
                  modifiers: modifiers)))
    }

    private func up(_ editor: Editor, at point: CGPoint,
                    modifiers: NSEvent.ModifierFlags = []) throws {
        editor.canvas.mouseUp(with: try XCTUnwrap(
            event(.leftMouseUp, at: windowPoint(point, in: editor), window: editor.window,
                  modifiers: modifiers)))
    }

    private func drag(_ editor: Editor, from start: CGPoint, to end: CGPoint,
                      modifiers: NSEvent.ModifierFlags = []) throws {
        try down(editor, at: start, modifiers: modifiers)
        try dragged(editor, to: end, modifiers: modifiers)
        try up(editor, at: end, modifiers: modifiers)
    }

    private func tiff(_ image: CGImage) throws -> Data {
        try XCTUnwrap(NSBitmapImageRep(cgImage: image).tiffRepresentation)
    }

    /// The fit mapping of the whole 100×100 capture in the 300×200 canvas —
    /// the same mapping the canvas draws and hit-tests through.
    private func space(of editor: Editor) -> EditorCropSpace {
        EditorCropSpace.fitted(
            coverage: imageBounds, viewport: editor.canvas.viewportState, inCanvas: canvasRect)
    }

    // The fit display of a 100×100 capture in the 300×200 canvas is
    // (50, 0, 200, 200), so fit-view point `p` maps to image pixel
    // `(p.x - 50, p.y) / 2`.
    private let centreStart = CGPoint(x: 150, y: 100)
    private let centreEnd = CGPoint(x: 160, y: 100)

    /// One pen drag with the fit's mapping, giving the editor a mark to select.
    private func drawPen(_ editor: Editor, from start: CGPoint, to end: CGPoint) throws {
        editor.state.tool = .pen
        try drag(editor, from: start, to: end)
    }

    private func inkBoundingBox(_ image: CGImage) -> CGRect? {
        let rep = NSBitmapImageRep(cgImage: image)
        var minX = rep.pixelsWide, minY = rep.pixelsHigh, maxX = -1, maxY = -1
        for y in 0..<rep.pixelsHigh {
            for x in 0..<rep.pixelsWide {
                guard let colour = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
                if colour.redComponent < 0.92 || colour.greenComponent < 0.92 || colour.blueComponent < 0.92 {
                    minX = min(minX, x); minY = min(minY, y)
                    maxX = max(maxX, x); maxY = max(maxY, y)
                }
            }
        }
        guard maxX >= 0 else { return nil }
        return CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
    }

    // MARK: - tool-size-keys S1/S4: `[` and `]` in the editor

    func testTheBracketKeysSizeTheNextMarkAndResizeTheSelection() throws {
        let image = try XCTUnwrap(Self.solidImage(width: 100, height: 100))
        let editor = Self.makeEditor(image: image)
        editor.state.tool = .pen
        XCTAssertTrue(editor.canvas.resolvesArmedKey("]"))
        try drawPen(editor, from: centreStart, to: centreEnd)
        let mark = try XCTUnwrap(editor.canvas.marks.first)
        XCTAssertEqual(mark.weight, 1.5, "the pen's next mark is one step larger")

        editor.state.tool = .select
        try down(editor, at: centreStart)
        try up(editor, at: centreStart)
        XCTAssertTrue(editor.canvas.resolvesArmedKey("["))
        XCTAssertEqual(editor.canvas.marks.first?.weight, 1, "the selected mark is one step smaller")

        editor.canvas.undo()
        XCTAssertEqual(editor.canvas.marks.first?.weight, 1.5, "one undo step takes the resize back")
    }

    func testNineFillsTheSelectedShapeInTheEditor() throws {
        let image = try XCTUnwrap(Self.solidImage(width: 100, height: 100))
        let editor = Self.makeEditor(image: image)
        editor.state.tool = .rectangle
        try drag(editor, from: CGPoint(x: 120, y: 60), to: CGPoint(x: 180, y: 140))
        let mark = try XCTUnwrap(editor.canvas.marks.first)
        editor.state.tool = .select
        try down(editor, at: CGPoint(x: 120, y: 100))
        try up(editor, at: CGPoint(x: 120, y: 100))
        XCTAssertEqual(editor.canvas.selectedMarkID, mark.id)

        XCTAssertTrue(editor.canvas.resolvesArmedKey("9"))
        XCTAssertEqual(editor.canvas.marks.first?.isFilled, true)
        XCTAssertFalse(editor.state.shapesFilled, "the next shape's fill stays as armed")

        editor.canvas.undo()
        XCTAssertEqual(editor.canvas.marks.first?.isFilled, false)
    }

    // MARK: - S3: the select tool selects

    /// A select-tool click ON a committed mark picks it: the selection is
    /// armed (the seam the chrome and the drag read) and the mark itself is
    /// untouched — selection mints nothing.
    func testASelectClickOnAMarkSelectsIt() throws {
        let image = try XCTUnwrap(Self.solidImage(width: 100, height: 100))
        let editor = Self.makeEditor(image: image)
        try drawPen(editor, from: centreStart, to: centreEnd)
        let mark = try XCTUnwrap(editor.canvas.marks.first, "the pen drag committed a mark")

        editor.state.tool = .select
        try down(editor, at: centreStart)

        XCTAssertEqual(editor.canvas.selectedMarkID, mark.id, "the click on the mark's ink selects it")
    }

    /// A select drag MOVES the selected mark: the drag commits one transform,
    /// the ink lands at the dragged position and the old position lets go.
    /// The mark keeps its own identity (the drag is an edit of one mark).
    /// The press lands on the mark's midpoint — dead on the ink, outside any
    /// corner handle's reach — so one gesture grabs the body and moves it,
    /// the way a press inside a handle's reach arms the corner on the overlay.
    func testASelectDragMovesTheSelectedMark() throws {
        let image = try XCTUnwrap(Self.solidImage(width: 100, height: 100))
        let editor = Self.makeEditor(image: image)
        try drawPen(editor, from: centreStart, to: centreEnd)
        let mark = try XCTUnwrap(editor.canvas.marks.first)
        let before = try tiff(try XCTUnwrap(editor.canvas.composedImage()))
        let midpoint = try XCTUnwrap(
            mark.points.count >= 2
                ? CGPoint(x: (mark.points.first!.x + mark.points.last!.x) / 2,
                          y: (mark.points.first!.y + mark.points.last!.y) / 2)
                : nil,
            "the committed pen mark carries both endpoints")

        editor.state.tool = .select
        // Selection and move in one gesture (select-and-move is one gesture
        // on the overlay too): press on the mark, drag right and down, drop.
        let target = CGPoint(x: 200, y: 150)
        try down(editor, at: midpoint)
        try dragged(editor, to: target)
        try up(editor, at: target)

        let after = try tiff(try XCTUnwrap(editor.canvas.composedImage()))
        XCTAssertNotEqual(after, before, "the drag must move the mark's ink")
        XCTAssertEqual(
            editor.canvas.marks.count, 1,
            "the drag must not mint a second mark")
        // The dragged mark's ink must sit at the moved position: the ink in a
        // clean editor composed at the FIT is elsewhere than at the drag end.
        // The composed capture is judged in the CAPTURE's OWN pixels, so the
        // fit-display view points map through the same space the canvas
        // draws and saves through before the pixel scan.
        let movedSpace = space(of: editor)
        let grabbedPixel = movedSpace.pixelPoint(fromView: midpoint) // (50, 50)
        // No ink around the grabbed position any more (it moved).
        let rep = NSBitmapImageRep(cgImage: editor.canvas.composedImage()!)
        func hasInk(around pixel: CGPoint) -> Bool {
            for y in Int(pixel.y - 6)...Int(pixel.y + 6) {
                for x in Int(pixel.x - 6)...Int(pixel.x + 6) {
                    guard x >= 0, x < rep.pixelsWide, y >= 0, y < rep.pixelsHigh,
                        let colour = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
                    if colour.redComponent < 0.92 || colour.greenComponent < 0.92 || colour.blueComponent < 0.92 {
                        return true
                    }
                }
            }
            return false
        }
        XCTAssertFalse(hasInk(around: grabbedPixel), "the mark must have vacated the grabbed position")
        let targetPixel = movedSpace.pixelPoint(fromView: target) // (75, 75)
        XCTAssertTrue(hasInk(around: targetPixel), "the mark's ink must appear at the dragged position")
    }

    /// A select drag on a mark's corner handle ADJUSTS (uniform-scales) it:
    /// committed pixel geometry changes shape, the mark count unchanged.
    func testASelectDragOnTheCornerAdjustsTheMark() throws {
        let image = try XCTUnwrap(Self.solidImage(width: 100, height: 100))
        let editor = Self.makeEditor(image: image)
        try drawPen(editor, from: centreStart, to: centreEnd)
        let mark = try XCTUnwrap(editor.canvas.marks.first)

        editor.state.tool = .select
        // Select first (click on the ink), then grab the pen mark's corner
        // handles: the fit-view position of the mark's start point. The
        // mark's own recorded space IS the fit display's view space — that is
        // what `spaces[id]` stores when the drag begins — so its points are
        // fit-view points; the press lands in the corner handle's reach of
        // the mark's first endpoint, and the drag scales from the far corner.
        try down(editor, at: centreStart)
        XCTAssertEqual(editor.canvas.selectedMarkID, mark.id)
        try up(editor, at: centreStart)
        try down(editor, at: mark.points.first!)
        let startPixel = mark.points.first!, endPixel = mark.points.last!
        let viewStart = startPixel, viewEnd = endPixel
        try dragged(editor, to: CGPoint(x: viewStart.x + 40, y: viewStart.y + 30))
        try up(editor, at: CGPoint(x: viewStart.x + 40, y: viewStart.y + 30))

        XCTAssertEqual(
            editor.canvas.marks.count, 1, "an adjust drag must not mint a mark")
        let adjusted = editor.canvas.marks.first!
        XCTAssertNotEqual(
            adjusted.points, mark.points,
            "the corner drag must have rewritten the mark's geometry")
    }

    /// The select tool on empty canvas is a plain pointer route: no mark is
    /// ever minted, no journal step is eaten, and the empty click gives the
    /// selection up.
    func testSelectOnEmptyCanvasMintsNothingAndGivesTheSelectionUp() throws {
        let image = try XCTUnwrap(Self.solidImage(width: 100, height: 100))
        let editor = Self.makeEditor(image: image)
        try drawPen(editor, from: centreStart, to: centreEnd)
        let drawn = try tiff(try XCTUnwrap(editor.canvas.composedImage()))
        editor.state.tool = .select

        // Away from the pen mark (fit display starts at x=50; the mark lives
        // around view (150,100); the click here goes to pixels ~(5,10)).
        try drag(editor, from: CGPoint(x: 60, y: 20), to: CGPoint(x: 70, y: 30))

        XCTAssertEqual(editor.canvas.marks.count, 1, "the select drag must never mint")
        XCTAssertEqual(
            try tiff(try XCTUnwrap(editor.canvas.composedImage())), drawn,
            "and it must not repaint anything")
        XCTAssertNil(editor.canvas.selectedMarkID, "a click on empty canvas gives the selection up")
    }

    /// Shift-rotation parity: the knob drags turn the mark about its anchor —
    /// the pin keeps the editor's select from collapsing to move-only.
    func testARotateKnobDragRotatesTheSelectedMark() throws {
        let image = try XCTUnwrap(Self.solidImage(width: 100, height: 100))
        let editor = Self.makeEditor(image: image)
        try drawPen(editor, from: centreStart, to: centreEnd)
        let mark = try XCTUnwrap(editor.canvas.marks.first)

        editor.state.tool = .select
        try down(editor, at: centreStart)
        try up(editor, at: centreStart)
        // The rotation knob sits MarkSelection.defaultRotationHandleOffset
        // points above the top centre of the mark's box, in the mark's own
        // recorded space — the fit display's view space — which is where the
        // chrome draws it and where the press grabs it.
        let selection = MarkSelection(stroke: mark)
        let knob = selection.handlePoints(
            rotationHandleOffset: MarkSelection.defaultRotationHandleOffset
        )[.rotation]!
        let viewKnob = knob
        try down(editor, at: viewKnob)
        try dragged(editor, to: CGPoint(x: viewKnob.x - 30, y: viewKnob.y + 20))
        try up(editor, at: CGPoint(x: viewKnob.x - 30, y: viewKnob.y + 20))

        let rotated = try XCTUnwrap(editor.canvas.marks.first)
        XCTAssertNotEqual(
            rotated.rotation, mark.rotation,
            "the knob drag must rotate the mark about its anchor")
    }

    // MARK: - Round four S2: the drag moves the ink live, not only the chrome box

    /// "en el editor 'v' al movel se muevel el marco azul y despues la marca" —
    /// the defect: the dashed chrome box tracked the preview while the ink
    /// only dropped in at mouseUp, so the frame travelled alone. One preview
    /// replaces the committed mark on the drawn set for the whole drag — the
    /// frame and the ink land together, one movement per drag, and the drop
    /// journals exactly ONE step.
    func testADragMovesTheInkLiveUnderTheSelectionChromeDuringTheWholeDrag() throws {
        let image = try XCTUnwrap(Self.solidImage(width: 100, height: 100))
        let editor = Self.makeEditor(image: image)
        try drawPen(editor, from: centreStart, to: centreEnd)
        let mark = try XCTUnwrap(editor.canvas.marks.first)
        editor.state.tool = .select
        let midpoint = CGPoint(x: 155, y: 100)
        let target = CGPoint(x: 195, y: 140)

        try down(editor, at: midpoint)
        try dragged(editor, to: target)

        // Mid-drag, the LIVE view: the ink already sits at the dragged spot
        // and the grabbed spot is vacated — the frame (drawn from the same
        // preview) and the mark travel together, so just moving the frame is
        // no longer possible.
        let live = try XCTUnwrap(renderedLive(editor.canvas))
        XCTAssertFalse(
            liveContainsInk(live, canvas: editor.canvas, around: midpoint),
            "the ink left the grabbed position while the drag still runs")
        XCTAssertTrue(
            liveContainsInk(live, canvas: editor.canvas, around: target),
            "the ink landed at the dragged position while the drag still runs — the frame no longer travels alone")
        // Nothing has committed yet: one gesture, the drop lands it.
        XCTAssertEqual(editor.canvas.marks.count, 1, "the drag mints nothing")
        XCTAssertEqual(editor.canvas.marks.first?.points, mark.points, "the committed mark still stands before the drop")

        try up(editor, at: target)
        let moved = try XCTUnwrap(editor.canvas.marks.first)
        XCTAssertNotEqual(moved.points, mark.points, "the drop bakes the dragged geometry in")
        // ONE journal step per drag: the first ⌘Z hands the drag start back,
        // the second sees only the stroke's own commit step left.
        editor.canvas.undo()
        XCTAssertEqual(try XCTUnwrap(editor.canvas.marks.first).points, mark.points, "one ⌘Z undoes the whole drag")
        editor.canvas.undo()
        XCTAssertTrue(editor.canvas.marks.isEmpty, "the drag spent exactly one journal step")
    }

    /// Renders the canvas the way the editor shows it (the backdrop render
    /// tests' technique), so the ink probes read the visible picture.
    private func renderedLive(_ canvas: CaptureEditorCanvas) throws -> NSBitmapImageRep {
        let rep = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(canvas.bounds.width),
            pixelsHigh: Int(canvas.bounds.height), bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0))
        canvas.cacheDisplay(in: canvas.bounds, to: rep)
        return rep
    }

    /// Whether any pixel inside `radius` of `point` (canvas view points) reads
    /// as ink — the same predicate the composed-image ink scans use.
    private func liveContainsInk(_ rep: NSBitmapImageRep, canvas: CaptureEditorCanvas, around point: CGPoint) -> Bool {
        let scaleX = CGFloat(rep.pixelsWide) / canvas.bounds.width
        let scaleY = CGFloat(rep.pixelsHigh) / canvas.bounds.height
        let centre = CGPoint(x: point.x * scaleX, y: point.y * scaleY)
        for y in Int(centre.y - 6)...Int(centre.y + 6) {
            for x in Int(centre.x - 6)...Int(centre.x + 6) {
                guard x >= 0, x < rep.pixelsWide, y >= 0, y < rep.pixelsHigh,
                    let colour = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB)
                else { continue }
                if colour.redComponent < 0.92 || colour.greenComponent < 0.92 || colour.blueComponent < 0.92 {
                    return true
                }
            }
        }
        return false
    }

    // MARK: - Neighbouring behaviours the routing change touches

    /// The eraser's and the drawing tools' own routes share the same
    /// mouseDown the select flow now sits beside: a shape-tool drag still
    /// commits a mark, and the ⌥-canvas-layer grab still claims its layer.
    func testShapeToolsStillDrawAfterTheSelectRouteJoins() throws {
        let image = try XCTUnwrap(Self.solidImage(width: 100, height: 100))
        let editor = Self.makeEditor(image: image)
        let clean = try tiff(try XCTUnwrap(editor.canvas.composedImage()))

        editor.state.tool = .rectangle
        try drag(editor, from: CGPoint(x: 80, y: 40), to: CGPoint(x: 180, y: 120))

        let drawn = try tiff(try XCTUnwrap(editor.canvas.composedImage()))
        XCTAssertNotEqual(drawn, clean, "the rectangle tool must still commit after the select flow joined mouseDown")
    }

    // MARK: - S1–S6, S8: the multi-selection unit
    //
    // Three pen marks in fixed places of the fit display (50, 0, 200, 200):
    // the first around view (150, 100), the second around (60–80, 60), the
    // third around (80–100, 170) — far enough apart that one gesture never
    // touches its neighbours.

    /// Draws the three pen marks and returns their (id, points) pairs in
    /// draw order.
    private func threeMarks(_ editor: Editor) throws -> [(id: UUID, points: [CGPoint])] {
        editor.state.tool = .pen
        try drag(editor, from: CGPoint(x: 150, y: 100), to: CGPoint(x: 160, y: 100))
        try drag(editor, from: CGPoint(x: 60, y: 60), to: CGPoint(x: 80, y: 60))
        try drag(editor, from: CGPoint(x: 80, y: 170), to: CGPoint(x: 100, y: 170))
        XCTAssertEqual(editor.canvas.marks.count, 3, "the three pen drags committed three marks")
        return editor.canvas.marks.map { ($0.id, $0.points) }
    }

    /// S1/S8: a marquee selects the marks its rect touches — and only those:
    /// the untouched mark stays out.
    func testAMarqueeSelectsTheMarksItTouchesAndNotTheUntouched() throws {
        let image = try XCTUnwrap(Self.solidImage(width: 100, height: 100))
        let editor = Self.makeEditor(image: image)
        let marks = try threeMarks(editor)

        editor.state.tool = .select
        // Over the first two marks, clear of the third (y 170). The origin
        // sits well clear of any ink — a press within the ink's reach arms a
        // move drag, not the marquee.
        try drag(editor, from: CGPoint(x: 55, y: 15), to: CGPoint(x: 200, y: 150))

        XCTAssertEqual(
            editor.canvas.selectedMarkIDs, [marks[0].id, marks[1].id],
            "the marquee took the two marks it crossed, in draw order, primary first")
        XCTAssertEqual(editor.canvas.selectedMarkID, marks[0].id)
    }

    /// S1/S8: a drag shorter than the 4 px click threshold is still a click:
    /// it clears the selection exactly as a plain empty click always did.
    func testAShortDragStaysAClickAndClearsTheSelection() throws {
        let image = try XCTUnwrap(Self.solidImage(width: 100, height: 100))
        let editor = Self.makeEditor(image: image)
        let marks = try threeMarks(editor)

        editor.state.tool = .select
        try down(editor, at: CGPoint(x: 155, y: 100))
        try up(editor, at: CGPoint(x: 155, y: 100))
        XCTAssertEqual(editor.canvas.selectedMarkID, marks[0].id)

        try drag(editor, from: CGPoint(x: 60, y: 20), to: CGPoint(x: 65, y: 21))

        XCTAssertNil(
            editor.canvas.selectedMarkID,
            "a 5×1 drag is a click, and a click on empty canvas gives the selection up")
    }

    /// S1/S8: a grown marquee over nothing keeps the selection exactly as it
    /// was — it never throws the user's selection away.
    func testAGrownMarqueeOverNothingLeavesTheSelectionAsItWas() throws {
        let image = try XCTUnwrap(Self.solidImage(width: 100, height: 100))
        let editor = Self.makeEditor(image: image)
        let marks = try threeMarks(editor)

        editor.state.tool = .select
        try down(editor, at: CGPoint(x: 155, y: 100))
        try up(editor, at: CGPoint(x: 155, y: 100))
        XCTAssertEqual(editor.canvas.selectedMarkID, marks[0].id)

        // A grown sweep over the empty right edge: mark 3 (y 170) and the
        // rest sit far below-left of it.
        try drag(editor, from: CGPoint(x: 210, y: 10), to: CGPoint(x: 240, y: 40))

        XCTAssertEqual(
            editor.canvas.selectedMarkIDs, [marks[0].id],
            "the empty marquee moved nothing and kept the selection")
    }

    /// S2/S8: ⇧-click toggles a mark in and back out of the selection.
    func testShiftClickTogglesAMarkInOut() throws {
        let image = try XCTUnwrap(Self.solidImage(width: 100, height: 100))
        let editor = Self.makeEditor(image: image)
        let marks = try threeMarks(editor)
        let shift = NSEvent.ModifierFlags.shift

        editor.state.tool = .select
        // ⇧ on an unselected mark adds it (and becomes... it APPENDS, so the
        // primary stays the first-added one until the set reorders).
        try down(editor, at: CGPoint(x: 155, y: 100), modifiers: shift)
        try up(editor, at: CGPoint(x: 155, y: 100), modifiers: shift)
        XCTAssertEqual(editor.canvas.selectedMarkIDs, [marks[0].id])

        try down(editor, at: CGPoint(x: 70, y: 60), modifiers: shift)
        try up(editor, at: CGPoint(x: 70, y: 60), modifiers: shift)
        XCTAssertEqual(editor.canvas.selectedMarkIDs, [marks[0].id, marks[1].id])

        // ⇧ on a selected mark takes it back out.
        try down(editor, at: CGPoint(x: 70, y: 60), modifiers: shift)
        try up(editor, at: CGPoint(x: 70, y: 60), modifiers: shift)
        XCTAssertEqual(editor.canvas.selectedMarkIDs, [marks[0].id])
    }

    /// S2/S8: a ⇧-drag adds the marquee's catches to what was already
    /// selected. The first mark was selected alone; the additive sweep took
    /// only the second.
    func testShiftMarqueeAddsTheCatchesToTheSelection() throws {
        let image = try XCTUnwrap(Self.solidImage(width: 100, height: 100))
        let editor = Self.makeEditor(image: image)
        let marks = try threeMarks(editor)
        let shift = NSEvent.ModifierFlags.shift

        editor.state.tool = .select
        try down(editor, at: CGPoint(x: 155, y: 100))
        try up(editor, at: CGPoint(x: 155, y: 100))
        XCTAssertEqual(editor.canvas.selectedMarkIDs, [marks[0].id])

        // An additive sweep that catches ONLY the second (y 60): mark 3 (y
        // 170) stays out.
        try drag(editor, from: CGPoint(x: 55, y: 50), to: CGPoint(x: 95, y: 70),
                 modifiers: shift)

        XCTAssertEqual(
            editor.canvas.selectedMarkIDs, [marks[0].id, marks[1].id],
            "the additive marquee kept the first and added the second")
    }

    /// S2/S8: a plain click on a mark outside the selection collapses the
    /// selection to that mark — the board's own rule.
    func testAPlainClickOnAMarkOutsideASelectionCollapsesIt() throws {
        let image = try XCTUnwrap(Self.solidImage(width: 100, height: 100))
        let editor = Self.makeEditor(image: image)
        let marks = try threeMarks(editor)
        let shift = NSEvent.ModifierFlags.shift

        editor.state.tool = .select
        try down(editor, at: CGPoint(x: 155, y: 100))
        try up(editor, at: CGPoint(x: 155, y: 100))
        try down(editor, at: CGPoint(x: 70, y: 60), modifiers: shift)
        try up(editor, at: CGPoint(x: 70, y: 60), modifiers: shift)
        XCTAssertEqual(editor.canvas.selectedMarkIDs.count, 2)

        // A press on the third mark — never part of the selection — moves it
        // alone from a two-mark selection (the click collapses first).
        try down(editor, at: CGPoint(x: 90, y: 170))
        XCTAssertEqual(
            editor.canvas.selectedMarkIDs, [marks[2].id],
            "the press on the unselected mark collapsed the selection to it")
        // It also armed its immediate move: the drag ends with the mark moved.
        try dragged(editor, to: CGPoint(x: 120, y: 150))
        try up(editor, at: CGPoint(x: 120, y: 150))
        XCTAssertEqual(editor.canvas.marks.count, 3, "the collapse-drag minted nothing")
        let moved = try XCTUnwrap(editor.canvas.marks.first(where: { $0.id == marks[2].id }))
        XCTAssertEqual(
            moved.points.map(\.x), marks[2].points.map { $0.x + 30 },
            "the collapsed mark moved with its lone drag")
        XCTAssertEqual(
            moved.points.map(\.y), marks[2].points.map { $0.y - 20 },
            "the collapsed mark moved with its lone drag")
    }

    /// S3/S8: a drag on a member of a two-mark selection moves EVERY member
    /// by the same delta — the drag grabs the ink, not a handle (press at the
    /// midpoint, dead between the corner handles' reach like the one-mark drag
    /// tests do), so the gesture is the same one that moves a single mark.
    func testAGroupDragMovesEveryMemberByTheSameDelta() throws {
        let image = try XCTUnwrap(Self.solidImage(width: 100, height: 100))
        let editor = Self.makeEditor(image: image)
        let marks = try threeMarks(editor)
        let shift = NSEvent.ModifierFlags.shift

        editor.state.tool = .select
        try down(editor, at: CGPoint(x: 155, y: 100))
        try up(editor, at: CGPoint(x: 155, y: 100))
        try down(editor, at: CGPoint(x: 70, y: 60), modifiers: shift)
        try up(editor, at: CGPoint(x: 70, y: 60), modifiers: shift)
        XCTAssertEqual(editor.canvas.selectedMarkIDs.count, 2, "two marks in the group")

        let before = try XCTUnwrap(editor.canvas.marks.map { $0.points })
        try down(editor, at: CGPoint(x: 155, y: 100))
        // Mid-drag: the committed marks still stand (nothing moved until the
        // drop) — the one preview rule, extended to the group.
        XCTAssertEqual(editor.canvas.marks.map { $0.points }, before)
        try dragged(editor, to: CGPoint(x: 170, y: 120))
        try up(editor, at: CGPoint(x: 170, y: 120))

        let after = editor.canvas.marks
        XCTAssertEqual(after.count, 3, "the group drag minted nothing")
        let movedFirst = try XCTUnwrap(after.first(where: { $0.id == marks[0].id }))
        let movedSecond = try XCTUnwrap(after.first(where: { $0.id == marks[1].id }))
        // Both members moved by the SAME delta — the drag's start-to-end
        // travel (the marks are selected and drawn in one fit space, so the
        // member delta equals the pointer's).
        let travelFirst = zip(movedFirst.points, before[0]).map { after1, before1 in
            CGPoint(x: after1.x - before1.x, y: after1.y - before1.y)
        }
        let travelSecond = zip(movedSecond.points, before[1]).map { after1, before1 in
            CGPoint(x: after1.x - before1.x, y: after1.y - before1.y)
        }
        XCTAssertEqual(travelFirst, travelSecond, "every member followed the one delta")
        XCTAssertTrue(
            travelFirst.allSatisfy { $0 == CGPoint(x: 15, y: 20) },
            "the drag's whole travel landed on every member")
        XCTAssertEqual(
            editor.canvas.documentFingerprint().appliedSteps.count, 4,
            "the draw added three steps and the drag added exactly ONE more")
    }

    /// S4/S8: ONE undo after the group drag puts both marks back, in one
    /// step; ⇧⌘Z redoes the move in one step; the next undo still reaches the
    /// marks' own committed steps untouched.
    func testOneUndoRestoresTheGroupAndRedoReappliesIt() throws {
        let image = try XCTUnwrap(Self.solidImage(width: 100, height: 100))
        let editor = Self.makeEditor(image: image)
        try threeMarks(editor)
        let shift = NSEvent.ModifierFlags.shift

        editor.state.tool = .select
        try down(editor, at: CGPoint(x: 155, y: 100))
        try up(editor, at: CGPoint(x: 155, y: 100))
        try down(editor, at: CGPoint(x: 70, y: 60), modifiers: shift)
        try up(editor, at: CGPoint(x: 70, y: 60), modifiers: shift)
        let before = try XCTUnwrap(editor.canvas.marks.map { $0.points })
        try drag(editor, from: CGPoint(x: 155, y: 100), to: CGPoint(x: 170, y: 120))
        let moved = editor.canvas.marks.map { $0.points }
        XCTAssertNotEqual(moved, before, "the group drag moved the group")

        editor.canvas.undo()
        XCTAssertEqual(
            editor.canvas.marks.map { $0.points }, before,
            "ONE ⌘Z restored the whole group")
        XCTAssertEqual(editor.canvas.marks.count, 3, "all three marks stand — the batch touched two")

        editor.canvas.redo()
        XCTAssertEqual(
            editor.canvas.marks.map { $0.points }, moved,
            "⇧⌘Z re-applied the whole group in one step")

        // The gesture spent exactly ONE journal step: the next undo takes a
        // mark's own commit step, not another move step.
        editor.canvas.undo()
        XCTAssertEqual(editor.canvas.marks.count, 3)
        editor.canvas.undo()
        XCTAssertEqual(
            editor.canvas.marks.count, 2,
            "after the batch step the next undo is one mark's commit step")
    }

    /// S6/S8: ⌫ removes every selected mark in ONE step — one session entry and
    /// one journal step, so a single ⌘Z brings all of them back and one ⇧⌘Z
    /// takes them off again. Removing them one by one left one redo entry per
    /// mark and no journal step, and the next ⌘Z then undid an unrelated step
    /// (three marks, two selected, ⌫, ⌘Z left ZERO marks standing).
    func testDeleteRemovesTheWholeSelectionInOneUndoableStep() throws {
        let image = try XCTUnwrap(Self.solidImage(width: 100, height: 100))
        let editor = Self.makeEditor(image: image)
        try threeMarks(editor)
        let shift = NSEvent.ModifierFlags.shift

        editor.state.tool = .select
        try down(editor, at: CGPoint(x: 155, y: 100))
        try up(editor, at: CGPoint(x: 155, y: 100))
        try down(editor, at: CGPoint(x: 70, y: 60), modifiers: shift)
        try up(editor, at: CGPoint(x: 70, y: 60), modifiers: shift)

        XCTAssertTrue(editor.canvas.deleteSelectedMark(), "the ⌫ route fired on the two-mark selection")
        XCTAssertEqual(editor.canvas.marks.count, 1, "BOTH selected marks are gone, the untouched one stands")
        XCTAssertNil(editor.canvas.selectedMarkID, "the selection emptied with the marks")
        XCTAssertEqual(
            editor.canvas.documentFingerprint().appliedSteps.count, 4,
            "one press, one journal step: the delete is one step of the journal")

        editor.canvas.undo()
        XCTAssertEqual(editor.canvas.marks.count, 3, "ONE ⌘Z brings both deleted marks back")
        editor.canvas.redo()
        XCTAssertEqual(editor.canvas.marks.count, 1, "and one ⇧⌘Z takes them off again")
    }

    /// S6/S8: Escape gives the set up before anything else — the same
    /// first-Escape-clears rule the one-mark editor had.
    func testEscapeGivesTheSetUp() throws {
        let image = try XCTUnwrap(Self.solidImage(width: 100, height: 100))
        let editor = Self.makeEditor(image: image)
        try threeMarks(editor)
        let shift = NSEvent.ModifierFlags.shift

        editor.state.tool = .select
        try down(editor, at: CGPoint(x: 155, y: 100))
        try up(editor, at: CGPoint(x: 155, y: 100))
        try down(editor, at: CGPoint(x: 70, y: 60), modifiers: shift)
        try up(editor, at: CGPoint(x: 70, y: 60), modifiers: shift)
        XCTAssertEqual(editor.canvas.selectedMarkIDs.count, 2)

        let escape = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: editor.window.windowNumber, context: nil,
            characters: "\u{1B}", charactersIgnoringModifiers: "\u{1B}",
            isARepeat: false, keyCode: 53))
        editor.canvas.keyDown(with: escape)

        XCTAssertNil(
            editor.canvas.selectedMarkID,
            "the Escape gave the whole set up")
        XCTAssertEqual(editor.canvas.marks.count, 3, "Escape removed nothing")
    }
}
