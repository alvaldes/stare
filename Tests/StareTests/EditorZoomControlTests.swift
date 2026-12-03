import AppKit
import XCTest

@testable import Stare
import StareCore

/// T7/S7 (odd/tasks/editor-redesign.md): the zoom control at the bottom-right
/// corner of the canvas — a "−" element, the readout, a "+" element, always
/// visible. The readout says "Fit" at the fit (zoom 1) and the percentage
/// relative to the fitted size otherwise ("250%"); a click on the readout
/// goes back to fit exactly like ⌘0; the range is `EditorViewport`'s 1×–8×.
///
/// The control is a SECOND door to the zoom state the canvas already owns
/// (⌘+, ⌘−, ⌘0, pinch, ⌘ + scroll): the control only calls the canvas's own
/// zoom routes and invents no state of its own. A click on any of its three
/// regions is hit-tested in `mouseDown` before any drawing or crop gesture,
/// so it can never leave a mark.
@MainActor
final class EditorZoomControlTests: XCTestCase {

    // MARK: - Fixtures (the editor-click pattern of EditorClearUndoTests)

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
        // A borderless window held offscreen-sized but never ordered front:
        // a test run must never leave a full-screen window on screen.
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 300, height: 200),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = canvas
        // The person's real mouse is never part of a test: by default the
        // pointer sits far from this window. A test that needs it over the
        // canvas says where.
        canvas.pointerScreenLocation = { CGPoint(x: -10_000, y: -10_000) }
        return Editor(canvas: canvas, state: state, window: window)
    }

    private func mouse(_ type: NSEvent.EventType, at point: CGPoint, _ editor: Editor) throws -> NSEvent {
        try XCTUnwrap(
            NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: 0,
                windowNumber: editor.window.windowNumber, context: nil,
                eventNumber: 0, clickCount: 1, pressure: 1))
    }

    /// Synthetic mouse events take WINDOW coordinates (bottom-left origin)
    /// while the canvas's rects live in the flipped view's coordinates — the
    /// same conversion the canvas runs on `locationInWindow`.
    private func windowPoint(from viewPoint: CGPoint, in window: NSWindow) -> CGPoint {
        CGPoint(x: viewPoint.x, y: window.frame.height - viewPoint.y)
    }

    /// A full down/up click at `viewPoint` — the control's hit test has to
    /// swallow both (and its mouseUp must not commit anything either way).
    private func click(_ editor: Editor, at viewPoint: CGPoint) throws {
        let point = windowPoint(from: viewPoint, in: editor.window)
        editor.canvas.mouseDown(with: try mouse(.leftMouseDown, at: point, editor))
        editor.canvas.mouseUp(with: try mouse(.leftMouseUp, at: point, editor))
    }

    private func png(_ image: CGImage?) throws -> Data {
        let image = try XCTUnwrap(image, "the editor composes an image to compare")
        return try XCTUnwrap(
            NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
    }

    // MARK: - The readout (S7)

    /// A fresh canvas stands at the fit: the readout says exactly "Fit".
    func testAFreshCanvasReadsFit() {
        let editor = makeEditor()
        XCTAssertEqual(
            editor.canvas.zoomControlReadout, "Fit",
            "a fresh canvas at 1× reads Fit, not a percentage")
    }

    /// One zoom in is one `EditorViewport.zoomStep`, relative to the fit —
    /// 1.25 → "125%". Driven to the ceiling the readout is exactly "800%"
    /// and never above it; back at the minimum it reads "Fit" again.
    func testTheReadoutIsTheRelativePercentageWithinTheOneToEightRange() throws {
        let editor = makeEditor()

        editor.canvas.zoomIn()
        XCTAssertEqual(
            editor.canvas.zoomControlReadout, "125%",
            "one zoom step is 1.25× the fit, so 125% — not Fit, not pixels")

        for _ in 0..<15 { editor.canvas.zoomIn() }
        XCTAssertEqual(
            editor.canvas.viewportState.zoom, EditorViewport.maxZoom,
            "the viewport clamps at EditorViewport.maxZoom (8×)")
        XCTAssertEqual(
            editor.canvas.zoomControlReadout, "800%",
            "at the ceiling the readout is 800%, never above it")

        for _ in 0..<20 { editor.canvas.zoomOut() }
        XCTAssertEqual(
            editor.canvas.viewportState.zoom, EditorViewport.minZoom, accuracy: 0.0001,
            "zoomOut can never pass the floor: the extra steps clamp at 1×")
        XCTAssertEqual(
            editor.canvas.zoomControlReadout, "Fit",
            "back at the minimum the readout is Fit again")
    }

    // MARK: - The three regions (S7)

    /// Clicking "+" zooms in one step and clicking "−" zooms out one step —
    /// and neither click leaves a mark on the canvas: the committed strokes
    /// and the composed pixels are unchanged.
    func testClickingPlusAndMinusStepsTheSameViewportAndNeverLeavesAMark() throws {
        let editor = makeEditor()
        editor.state.tool = .arrow
        let rects = editor.canvas.zoomControlRects
        let pristine = try png(editor.canvas.composedImage())

        try click(editor, at: CGPoint(x: rects.plus.midX, y: rects.plus.midY))
        XCTAssertEqual(
            editor.canvas.viewportState.zoom, EditorViewport.zoomStep, accuracy: 0.0001,
            "the + region zooms in exactly one step, the same step ⌘+ uses")
        XCTAssertEqual(editor.canvas.marks.count, 0, "clicking the control must not leave a mark")

        try click(editor, at: CGPoint(x: rects.minus.midX, y: rects.minus.midY))
        XCTAssertEqual(
            editor.canvas.viewportState, EditorViewport.identity,
            "the − region zooms out the same step back to the fit")
        XCTAssertEqual(editor.canvas.marks.count, 0)
        XCTAssertEqual(
            try png(editor.canvas.composedImage()), pristine,
            "no click on the control may paint a pixel")
    }

    /// With the pointer where it really is during a click — on the control,
    /// in the canvas corner — + then − still lands exactly back on the fit.
    /// Anchoring the buttons at the pointer left the image shifted at "Fit".
    func testThePlusAndMinusButtonsReturnToTheFitWithThePointerOnTheControl() throws {
        let editor = makeEditor()
        editor.state.tool = .arrow
        let rects = editor.canvas.zoomControlRects
        let onPlus = editor.window.convertPoint(
            toScreen: windowPoint(from: CGPoint(x: rects.plus.midX, y: rects.plus.midY), in: editor.window))
        editor.canvas.pointerScreenLocation = { onPlus }

        try click(editor, at: CGPoint(x: rects.plus.midX, y: rects.plus.midY))
        XCTAssertEqual(editor.canvas.viewportState.zoom, EditorViewport.zoomStep, accuracy: 0.0001)
        try click(editor, at: CGPoint(x: rects.minus.midX, y: rects.minus.midY))
        XCTAssertEqual(
            editor.canvas.viewportState, EditorViewport.identity,
            "+ then − returns to the fit itself, not a shifted image that reads Fit")
        XCTAssertEqual(editor.canvas.zoomControlReadout, "Fit")
    }

    /// The readout itself is the ⌘0 door: whether zoomed or panned, a click
    /// on it resets pan and zoom together, and then the readout says "Fit".
    func testClickingTheReadoutReturnsToFitLikeCommandZero() throws {
        let editor = makeEditor()
        editor.state.tool = .arrow
        editor.canvas.applyZoom(3, anchoredAt: CGPoint(x: 150, y: 100))
        editor.canvas.pan(byPointerDelta: CGSize(width: 30, height: -20))
        XCTAssertNotEqual(
            editor.canvas.viewportState, EditorViewport.identity,
            "the fixture must start away from the fit for the reset to mean anything")
        let rects = editor.canvas.zoomControlRects

        try click(editor, at: CGPoint(x: rects.label.midX, y: rects.label.midY))
        XCTAssertEqual(
            editor.canvas.viewportState, EditorViewport.identity,
            "clicking the readout resets the viewport exactly like ⌘0: pan and zoom together")
        XCTAssertEqual(
            editor.canvas.zoomControlReadout, "Fit",
            "after returning to fit the readout says Fit again")
        XCTAssertEqual(editor.canvas.marks.count, 0, "the readout's click never starts a drawing gesture")
    }

    // MARK: - The geometry (S7)

    /// The control sits in the canvas's BOTTOM-RIGHT corner (the view is
    /// flipped: maxY is the visual bottom) and its three regions do not
    /// overlap — the seams drawing and hit testing share, pinned so neither
    /// can ever disagree about where a click lands.
    func testTheControlSitsInTheBottomRightCornerWithNonOverlappingRegions() throws {
        let editor = makeEditor()
        let rects = editor.canvas.zoomControlRects
        let bounds = editor.canvas.bounds

        XCTAssertLessThanOrEqual(rects.bar.maxX, bounds.maxX)
        XCTAssertLessThanOrEqual(rects.bar.maxY, bounds.maxY)
        XCTAssertGreaterThan(rects.bar.minX, rects.bar.minY * 0 + bounds.midX,
            "the bar sits in the right half of the flipped view")
        XCTAssertGreaterThan(rects.bar.minY, bounds.midY,
            "the bar sits in the visual bottom half (the view is flipped, so maxY is the bottom)")

        for (name, rect) in [("minus", rects.minus), ("label", rects.label), ("plus", rects.plus)] {
            XCTAssertTrue(
                rects.bar.contains(rect),
                "\(name) must sit inside the bar: \(rect) vs \(rects.bar)")
        }
        XCTAssertLessThanOrEqual(rects.minus.maxX, rects.label.minX,
            "− and the readout must not overlap")
        XCTAssertLessThanOrEqual(rects.label.maxX, rects.plus.minX,
            "the readout and + must not overlap")
        XCTAssertFalse(rects.minus.intersects(rects.plus))
    }
}
