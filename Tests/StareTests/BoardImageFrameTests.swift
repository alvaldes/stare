import AppKit
import CoreGraphics
import XCTest

@testable import Stare
import StareCore

/// T2/S1+S2: a selected capture wears the frame a mark wears — the same
/// `MarkSelection` chrome (dashed box, corner handles, rotation knob), the
/// same colours and weights, drawn by the same code path the mark frame
/// paints with — and dragging the knob turns the layer live: the recorded
/// rotation changes and the corners the paint derives move with it, the exact
/// geometry `BoardImage.rotation` carries. A capture that never turned paints
/// its image exactly where the mapping says, as it did before this change.
@MainActor
final class BoardImageFrameTests: XCTestCase {
    private let size = CGSize(width: 900, height: 600)

    // MARK: Helpers

    private func solid(_ width: Int, _ height: Int, _ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> CGImage {
        context(4 * width, height).flatMap { c in
            c.setFillColor(CGColor(srgbRed: red, green: green, blue: blue, alpha: 1))
            c.fill(CGRect(x: 0, y: 0, width: width, height: height))
            return c.makeImage()
        }!
    }

    /// A capture-shaped image with two bands: the TOP half `top`, the BOTTOM
    /// half `bottom`, in the image's own top-down sense. The bitmap context is
    /// bottom-left, so the bottom band is the one drawn at y = 0.
    private func bands(
        _ width: Int, _ height: Int,
        top: (CGFloat, CGFloat, CGFloat),
        bottom: (CGFloat, CGFloat, CGFloat)
    ) -> CGImage {
        context(4 * width, height).flatMap { c in
            c.setFillColor(CGColor(srgbRed: bottom.0, green: bottom.1, blue: bottom.2, alpha: 1))
            c.fill(CGRect(x: 0, y: 0, width: width, height: height / 2))
            c.setFillColor(CGColor(srgbRed: top.0, green: top.1, blue: top.2, alpha: 1))
            c.fill(CGRect(x: 0, y: height / 2, width: width, height: height - height / 2))
            return c.makeImage()
        }!
    }

    private func context(_ bytesPerRow: Int, _ height: Int) -> CGContext? {
        CGContext(
            data: nil,
            width: bytesPerRow / 4,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
    }

    /// A colour in VIEW space (top-left origin, the flipped view's own) read
    /// off a cached display. `NSBitmapImageRep.colorAt` row 0 is the visual
    /// TOP, and a flipped view's cache maps view y straight onto it.
    private func viewColour(
        _ rep: NSBitmapImageRep, view: NSView, at point: CGPoint
    ) -> (red: CGFloat, green: CGFloat, blue: CGFloat) {
        let scale = CGFloat(rep.pixelsWide) / view.bounds.width
        let x = min(max(Int((point.x) * scale), 0), rep.pixelsWide - 1)
        let y = min(max(Int((point.y) * scale), 0), rep.pixelsHigh - 1)
        let colour = rep.colorAt(x: x, y: y)!.usingColorSpace(.deviceRGB)!
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        colour.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return (red, green, blue)
    }

    /// A colour in a CGImage, top-left origin like the page and the picture.
    private func imagePixel(
        _ image: CGImage, x: Int, y: Int
    ) -> (red: CGFloat, green: CGFloat, blue: CGFloat) {
        let rep = NSBitmapImageRep(cgImage: image)
        let colour = rep.colorAt(x: x, y: y)!.usingColorSpace(.deviceRGB)!
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        colour.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return (red, green, blue)
    }

    private func cachedDisplay(_ view: WhiteboardView) throws -> NSBitmapImageRep {
        view.displayIfNeeded()
        let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep
    }

    /// Whether a sampled pixel is the selection accent (0.25, 0.55, 1): blue
    /// dominant over red by a margin neither the white chrome fill nor the
    /// page colour nor a red image ever reaches.
    private func isAccent(_ c: (red: CGFloat, green: CGFloat, blue: CGFloat)) -> Bool {
        c.blue > 0.7 && c.red < 0.5
    }

    private func buttonEvent(
        _ type: NSEvent.EventType, at point: CGPoint, window: NSWindow
    ) -> NSEvent? {
        NSEvent.mouseEvent(
            with: type,
            location: CGPoint(x: point.x, y: size.height - point.y),
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 1,
            clickCount: 1, pressure: 1
        )
    }

    private func turnGesture(
        _ view: WhiteboardView, window: NSWindow, from start: CGPoint, to end: CGPoint
    ) {
        view.mouseDown(with: buttonEvent(.leftMouseDown, at: start, window: window)!)
        view.mouseDragged(with: buttonEvent(.leftMouseDragged, at: end, window: window)!)
        view.mouseUp(with: buttonEvent(.leftMouseUp, at: end, window: window)!)
    }

    /// The real view in a real window, on the select tool, with a capture
    /// pasted into the visible area (the paste takes the selection itself).
    private func makeBoardView() throws
        -> (view: WhiteboardView, board: WhiteboardPages, window: NSWindow)
    {
        try XCTSkipIf(NSScreen.main == nil, "no display: the window-backed gesture paths cannot run")
        let state = EditorState()
        state.tool = .select
        let board = WhiteboardPages()
        let view = WhiteboardView(
            frame: CGRect(origin: .zero, size: size), state: state, board: board, onEscape: {}
        )
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: size),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = view
        window.showForTest()
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        return (view, board, window)
    }

    /// The layer the tests walk, pasted into the default page's white
    /// background at the paste's centred placement (page space == view space
    /// at the default transform).
    private func pasted(_ image: CGImage, view: WhiteboardView) throws -> BoardImage {
        view.pasteImage(image)
        return try XCTUnwrap(view.board.currentPage.images.last)
    }

    /// The mark frame geometry the capture's selection answers with: the
    /// `MarkSelection` the model itself derives, drawn exactly as a mark's is.
    private func markFrame(for layer: BoardImage) -> MarkSelection { layer.markSelection }

    // MARK: S1 — one frame, out of the marks' chrome

    /// The handles and the knob are exactly where `MarkSelection` computes
    /// them for this rect, the dashed mark frame is drawn (its [5,4] dash
    /// along the box's own top edge), and the OLD capture rectangle — inset
    /// one point out, dash [4,3] — is gone from the band only it painted.
    func testASelectedCaptureWearsTheMarksHandlesAndKnobAndNoOldRect() throws {
        let (view, board, window) = try makeBoardView()
        defer { window.orderOut(nil) }

        view.pasteImage(solid(100, 80, 1, 0, 0))
        let layer = try XCTUnwrap(board.currentPage.images.last)
        XCTAssertTrue(view.isBoardImageSelected)
        XCTAssertEqual(view.selectedImageIndex, 0)

        let frame = markFrame(for: layer)
        let points = frame.handlePoints(
            rotationHandleOffset: MarkSelection.defaultRotationHandleOffset)
        let rect = layer.rect

        view.displayIfNeeded()
        let rep = try cachedDisplay(view)

        func assertAccent(at point: CGPoint, _ name: String) {
            let c = viewColour(rep, view: view, at: point)
            XCTAssertTrue(
                isAccent(c),
                "\(name) is not the mark frame's accent at \(point): \(c)")
        }
        // The four corner handles, probed on their top or bottom edge strokes
        // (the square's fill is white on the white page; the stroke is not).
        assertAccent(at: CGPoint(x: points[.topLeft]!.x + 3.3, y: points[.topLeft]!.y), "top-left handle")
        assertAccent(at: CGPoint(x: points[.topRight]!.x - 3.3, y: points[.topRight]!.y), "top-right handle")
        assertAccent(at: CGPoint(x: points[.bottomLeft]!.x + 3.3, y: points[.bottomLeft]!.y), "bottom-left handle")
        assertAccent(at: CGPoint(x: points[.bottomRight]!.x - 3.3, y: points[.bottomRight]!.y), "bottom-right handle")
        // The rotation knob: the accent ring at the knob point, reached along
        // the horizontal so the probe is on the drawn circle, not the fill.
        let knob = try XCTUnwrap(points[.rotation])
        assertAccent(at: CGPoint(x: knob.x + MarkSelection.defaultRotationHandleOffset / 4, y: knob.y), "knob ring")
        // And the handle squares stand at the rect's own (page == view at the
        // default transform) corners — the positions the frame geometry names.
        XCTAssertEqual(points[.topLeft], CGPoint(x: rect.minX, y: rect.minY))
        XCTAssertEqual(points[.topRight], CGPoint(x: rect.maxX, y: rect.minY))
        XCTAssertEqual(points[.bottomLeft], CGPoint(x: rect.minX, y: rect.maxY))
        XCTAssertEqual(points[.bottomRight], CGPoint(x: rect.maxX, y: rect.maxY))

        // The mark frame's dashed box paints its top edge (the dash runs over
        // most of its period, so some of these samples must be accent).
        let boxEdge = rect.minY
        var boxAccent = false
        var x: CGFloat = rect.minX + 10
        while x < rect.maxX - 10 {
            if isAccent(viewColour(rep, view: view, at: CGPoint(x: x, y: boxEdge))) { boxAccent = true }
            x += 0.5
        }
        XCTAssertTrue(boxAccent, "the mark frame's dashed box is not drawn on the capture")

        // The OLD capture frame is gone: its rectangle sat inset one point out
        // — a top segment through y = rect.minY - 1.6 that the mark frame's
        // box (on the rect's own edge, to the rect's own width) and its knob
        // (above at minY - 20 ± 5) never draw. Every sample of that band must
        // be accent-free now.
        var oldBand = false
        x = rect.minX + 10
        while x < rect.maxX - 10 {
            if isAccent(viewColour(rep, view: view, at: CGPoint(x: x, y: rect.minY - 1.6))) { oldBand = true }
            x += 0.5
        }
        XCTAssertFalse(oldBand, "the old dashed capture rectangle still draws above the layer")
    }

    // MARK: S2 — the knob turns the layer, live

    /// Press the knob above the top centre, drag it to the right of the
    /// centre: the layer's recorded rotation carries the angle travelled, the
    /// drag is already applied while the pointer moves (live, before the
    /// release), the corners the paint derives land where the turn moves
    /// them, and a pixel outside the turned shape shows the page again.
    func testDraggingTheKnobRotatesTheLayerLiveWithItsPaintedCorners() throws {
        let (view, board, window) = try makeBoardView()
        defer { window.orderOut(nil) }

        view.pasteImage(solid(100, 80, 1, 0, 0))
        let layer = try XCTUnwrap(board.currentPage.images.last)
        let frame = markFrame(for: layer)

        // The unturned guard: inside the rect the image is red...
        XCTAssertEqual(layer.rotation, 0)
        view.displayIfNeeded()
        let before = try cachedDisplay(view)
        let insideGuard = viewColour(before, view: view, at: CGPoint(x: 495, y: 300))
        XCTAssertGreaterThan(insideGuard.red, 0.5, "the guard point is inside the unrotated image")
        XCTAssertLessThan(insideGuard.blue, 0.1)

        // The knob sits above the top centre ((450, 240)) at the default
        // transform, where MarkSelection puts it; the drag ends east of the
        // centre, so the pointer sweeps from its own angle (-π/2) to 0 and
        // the layer turns exactly +π/2.
        let knob = try XCTUnwrap(frame.handlePoints(
            rotationHandleOffset: MarkSelection.defaultRotationHandleOffset)[.rotation])
        let dragEnd = CGPoint(x: 480, y: 300)
        view.mouseDown(with: buttonEvent(.leftMouseDown, at: knob, window: window)!)
        view.mouseDragged(with: buttonEvent(.leftMouseDragged, at: dragEnd, window: window)!)

        // LIVE: while the drag runs, the rotation is already on the layer.
        var moving = try XCTUnwrap(board.currentPage.images.last)
        XCTAssertEqual(moving.rotation, .pi / 2, accuracy: 1e-6,
            "the knob drag carries the travelled angle onto the layer mid-drag")

        view.mouseUp(with: buttonEvent(.leftMouseUp, at: dragEnd, window: window)!)
        moving = try XCTUnwrap(board.currentPage.images.last)
        XCTAssertEqual(moving.rotation, .pi / 2, accuracy: 1e-6,
            "the release keeps the turn the drag carried")
        XCTAssertEqual(moving.id, layer.id, "the turn lands on the layer it grabbed, not a replacer")
        XCTAssertEqual(moving.rect, layer.rect, "a pure turn never moves the placement")
        XCTAssertEqual(moving.centre, layer.centre, "the centre is the pivot and it does not move")

        // The corners the paint and the chrome derive move with the turn —
        // the quarter turn from the mark's own shared map.
        let map = Stroke.rotationTransform(around: layer.centre, by: moving.rotation)
        let expectedTopLeft = CGPoint(x: layer.rect.minX, y: layer.rect.minY).applying(map)
        XCTAssertEqual(moving.corners[0].x, expectedTopLeft.x, accuracy: 1e-9)
        XCTAssertEqual(moving.corners[0].y, expectedTopLeft.y, accuracy: 1e-9)
        XCTAssertNotEqual(moving.corners[0].x, layer.rect.minX, accuracy: 0.5,
            "the corner actually moved with the turn")

        // And the paint follows: the point that was inside the unrotated image
        // is outside the turned shape's box now — the page colour again.
        view.displayIfNeeded()
        let after = try cachedDisplay(view)
        let turned = viewColour(after, view: view, at: CGPoint(x: 495, y: 300))
        // The page is white and the capture is red: after the quarter turn that
        // point is page again, so the two colours swapped places.
        XCTAssertGreaterThan(turned.green, 0.5,
            "the turned image no longer paints at the unrotated image's edge: \(turned)")
        XCTAssertGreaterThan(turned.blue, 0.5,
            "the turned image no longer paints at the unrotated image's edge: \(turned)")
    }

    // MARK: rotation zero — exactly the paint it always had

    /// A capture that never turned paints its image where the mapping says —
    /// its whole frame at the view rect, top band at the top edge and bottom
    /// band at the bottom edge of the rect — at the identity transform and at
    /// a zoom, at no rotation, so nothing a user ever sees moves.
    func testACaptureAtRotationZeroStillPaintsItsImageAtTheMappedRect() throws {
        let (view, board, window) = try makeBoardView()
        defer { window.orderOut(nil) }

        let red: (CGFloat, CGFloat, CGFloat) = (1, 0, 0), blue: (CGFloat, CGFloat, CGFloat) = (0, 0, 1)
        view.pasteImage(bands(100, 80, top: red, bottom: blue))
        let layer = try XCTUnwrap(board.currentPage.images.last)
        XCTAssertEqual(layer.rotation, 0)
        XCTAssertEqual(layer.rect, CGRect(x: 400, y: 260, width: 100, height: 80))

        func assertPainted(at frame: CGRect, _ name: String) throws {
            view.displayIfNeeded()
            let rep = try cachedDisplay(view)
            let top = viewColour(rep, view: view, at: CGPoint(x: frame.midX, y: frame.minY + frame.height * 0.25))
            let bottom = viewColour(rep, view: view, at: CGPoint(x: frame.midX, y: frame.minY + frame.height * 0.75))
            XCTAssertGreaterThan(top.red, 0.5, "\(name): the rect's upper band is the image's top band \(top)")
            XCTAssertGreaterThan(bottom.blue, 0.5, "\(name): the rect's lower band is the image's bottom band \(bottom)")
        }

        // At the default transform the frame is the unrotated rect itself.
        let atRest = layer.viewRect(for: board.viewTransform)
        XCTAssertEqual(atRest, layer.rect)
        try assertPainted(at: atRest, "identity transform")

        // At a zoom the frame is exactly the mapped rect — the image follows
        // the page transform, never twice it.
        view.applyZoom(2, anchoredAt: CGPoint(x: 450, y: 300))
        let zoomed = try XCTUnwrap(board.currentPage.images.last).viewRect(for: board.viewTransform)
        XCTAssertEqual(zoomed, board.viewTransform.rect(fromPage: layer.rect))
        XCTAssertEqual(zoomed.width, layer.rect.width * 2, "the zoom maps the rect once")
        try assertPainted(at: zoomed, "zoomed transform")
    }

    // MARK: S4 — the composed capture follows the turn

    /// A quarter-turned capture composites its pixels where the view paints
    /// them: the band that was on top ends up on the right. Clipping is the
    /// turned shape's bounds, so the corners are not cut.
    func testTheComposedCaptureFollowsTheTurn() throws {
        let view = bands(200, 200, top: (1, 0, 0), bottom: (0, 0, 1))
        let canvas = CGRect(x: 0, y: 0, width: 400, height: 400)
        var layer = BoardImage.pasted(view, inView: canvas, transform: BoardTransform())
        layer.rect = CGRect(x: 100, y: 100, width: 200, height: 200)
        let base = BoardBackground.white.captureBase(width: 400, height: 400, isDark: false)!

        let straight = try XCTUnwrap(layer.composited(over: base, transform: BoardTransform(), scale: 1))
        let topOfStraight = imagePixel(straight, x: 200, y: 140)
        XCTAssertGreaterThan(topOfStraight.red, 0.5, "the red band is on top before the turn")

        layer.rotation = .pi / 2
        let turned = try XCTUnwrap(layer.composited(over: base, transform: BoardTransform(), scale: 1))
        // A clockwise quarter turn in page space (y down) carries the top band
        // to the right edge; the left edge is where the bottom band lands.
        let rightOfTurned = imagePixel(turned, x: 260, y: 200)
        XCTAssertGreaterThan(rightOfTurned.red, 0.5, "the red band turned with the layer")
        let leftOfTurned = imagePixel(turned, x: 140, y: 200)
        XCTAssertGreaterThan(leftOfTurned.blue, 0.5, "and the blue band took its place")
    }

    // MARK: S5 — the turn rides in the stack the undo seam restores

    /// A rotation is not a separate edit: it lives in the layer, so the stack
    /// the undo stream already snapshots and restores puts the angle back
    /// exactly. No second journal, no special case.
    func testTheUndoSeamRestoresTheAngle() throws {
        let board = WhiteboardPages()
        let canvas = CGRect(x: 0, y: 0, width: 400, height: 400)
        let image = bands(100, 80, top: (1, 0, 0), bottom: (0, 0, 1))
        _ = board.paste(image, inView: canvas)
        let before = board.currentPage.images
        let index = try XCTUnwrap(before.indices.last)

        XCTAssertTrue(board.rotatePageImage(onLayer: index, to: .pi / 2))
        XCTAssertEqual(board.currentPage.images[index].rotation, .pi / 2, accuracy: 1e-9)

        XCTAssertTrue(board.restorePageImages(before, at: 0))
        XCTAssertEqual(board.currentPage.images[index].rotation, 0, accuracy: 1e-9,
            "undo puts the angle back with the stack")
    }

    // MARK: S3 — the clamp follows the turned shape

    /// A quarter-turned capture is kept inside the visible area by its TURNED
    /// bounds: the unrotated box fits at x = 330, but the turned shape would hang
    /// 20 points over the right edge, so the placement has to move. Clamping the
    /// box instead left it hanging there.
    func testATurnedLayerIsClampedOnItsTurnedShape() throws {
        let board = WhiteboardPages()
        let canvas = CGRect(x: 0, y: 0, width: 400, height: 400)
        _ = board.paste(bands(100, 80, top: (1, 0, 0), bottom: (0, 0, 1)), inView: canvas)
        XCTAssertTrue(board.rotatePageImage(onLayer: 0, to: .pi / 2))

        XCTAssertTrue(board.placePageImage(
            onLayer: 0, at: CGRect(x: 330, y: 100, width: 100, height: 80), clampedTo: canvas
        ))

        let layer = board.currentPage.images[0]
        XCTAssertLessThanOrEqual(layer.displayBounds.maxX, canvas.maxX + 0.001,
            "the turned shape stops at the edge: \(layer.displayBounds)")
        XCTAssertGreaterThanOrEqual(layer.displayBounds.minX, canvas.minX - 0.001)
        XCTAssertGreaterThanOrEqual(layer.displayBounds.minY, canvas.minY - 0.001)
        XCTAssertLessThanOrEqual(layer.displayBounds.maxY, canvas.maxY + 0.001)
        XCTAssertEqual(layer.rotation, .pi / 2, accuracy: 1e-9, "clamping never turns the layer")
        XCTAssertEqual(layer.rect.size, CGSize(width: 100, height: 80), "and never resizes it")
    }
}
