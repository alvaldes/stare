import AppKit
import XCTest
@testable import Stare
import StareCore

/// The remembered rectangle and the loupe at the view layer (S11, T2b slice
/// B): pressing `⇧S` again pre-loads the last confirmed area, a plain
/// `Return` confirms and captures it with no drag, starting a drag replaces
/// it, and deactivation clears it. The loupe itself is pixels — its geometry
/// is pinned in `AreaCaptureLoupeTests`; here only the wiring that decides
/// whether it can paint at all is exercised, plus a smoke render of the
/// drawing path. The windows these tests open are confined to the primary
/// screen (`PrimaryScreenTestWindow`), never the user's other monitors.
@MainActor
final class AreaCaptureLoupeViewTests: XCTestCase {
    private let size = CGSize(width: 900, height: 600)

    private func makeImage(width: Int, height: Int) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        return context.makeImage()!
    }

    /// A plain overlay canvas wired the way the controller wires a display:
    /// the freeze ask exists (a no-op here) and the canvas remembers its
    /// confirmed areas — both what the controller's display wiring gives a
    /// display canvas. Board canvases get the freeze ask too (R5), but never
    /// the memory (S11 kept.
    private func makeView(state: EditorState = EditorState()) -> OverlayView {
        let view = OverlayView(
            frame: CGRect(origin: .zero, size: size),
            state: state, onEscape: {})
        view.onAreaSelectionFrame = {}
        view.isAreaCaptureCanvas = true
        return view
    }

    private func mouseEvent(
        _ type: NSEvent.EventType, at viewPoint: CGPoint, window: NSWindow
    ) -> NSEvent {
        // The events speak window coordinates (bottom-left origin); the
        // flipped view converts them, so tests state points in view space.
        let windowPoint = CGPoint(x: viewPoint.x, y: size.height - viewPoint.y)
        return NSEvent.mouseEvent(
            with: type, location: windowPoint,
            modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 1,
            clickCount: 1, pressure: 1)!
    }

    private func returnKey() -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: 0, context: nil, characters: "\r",
            charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!
    }

    private func escapeKey() -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: 0, context: nil, characters: "",
            charactersIgnoringModifiers: "", isARepeat: false, keyCode: 53)!
    }

    private func dragRect(
        _ view: OverlayView, from: CGPoint, to: CGPoint, window: NSWindow
    ) {
        view.mouseDown(with: mouseEvent(.leftMouseDown, at: from, window: window))
        view.mouseDragged(with: mouseEvent(.leftMouseDragged, at: to, window: window))
        view.mouseUp(with: mouseEvent(.leftMouseUp, at: to, window: window))
    }

    private func render(_ view: NSView) throws -> NSBitmapImageRep {
        let rep = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width), pixelsHigh: Int(view.bounds.height),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep
    }

    // MARK: The remembered rectangle is visible and Return captures it

    /// Symptom report: after a capture, the second ⇧S shows nothing framed and
    /// Return does nothing. This arms the view with a remembered rect through
    /// a real drag, then asserts the preloaded marquee is actually drawn (the
    /// shroud covers everything but the remembered rect, and its border is
    /// stroked) and that a real Return key event captures exactly that rect.
    func testThePreloadedMarqueeIsDrawnAndReturnCapturesExactlyThatRect() throws {
        let view = makeView()
        let window = try hostWindow(view)
        defer { window.orderOut(nil) }
        var captures: [CGRect] = []
        view.onCaptureRequest = { captures.append($0 ?? .zero) }

        view.beginAreaSelection()
        dragRect(view, from: CGPoint(x: 100, y: 100), to: CGPoint(x: 400, y: 300), window: window)
        XCTAssertEqual(captures.count, 1)

        // ⇧S again: the remembered area must be on screen already, no drag.
        view.beginAreaSelection()
        // Land the armed chrome's pointer deterministically (its point is
        // seeded from the real screen pointer at arm time): place it at the
        // corner, where neither rule nor loupe reaches the sampled ranges.
        view.mouseMoved(with: mouseEvent(.mouseMoved, at: CGPoint(x: 20, y: 20), window: window))
        let rep = try render(view)

        // Inside the remembered rect: clear — the shroud's even-odd hole.
        let inside = try XCTUnwrap(rep.colorAt(x: 250, y: 200))
        XCTAssertLessThan(inside.alphaComponent, 0.05,
            "the preloaded marquee must be drawn: the shroud opens a hole over the remembered rect")

        // Far outside it: the armed shroud (the same even-odd shroud a drag
        // paints, since the preloaded rect exists).
        let outside = try XCTUnwrap(rep.colorAt(x: 50, y: 550))
        XCTAssertEqual(outside.alphaComponent, 0.32, accuracy: 0.08,
            "the armed drag's shroud covers the view outside the remembered rect")

        // The marquee's own border stroke on the rect's left edge.
        let border = try XCTUnwrap(rep.colorAt(x: 100, y: 200))
        XCTAssertGreaterThan(border.alphaComponent, 0.5,
            "the preloaded marquee's border must be visible on screen")

        // Return captures exactly the remembered rectangle.
        view.keyDown(with: returnKey())
        XCTAssertEqual(captures.count, 2, "Return confirms the preloaded marquee")
        XCTAssertEqual(captures[1], CGRect(x: 100, y: 100, width: 300, height: 200),
            "exactly the rectangle the user saw framed")
    }

    /// A primary-screen-confined window hosting `view`, ordered front and
    /// ordered out again when the test ends — the pattern L9 fixed for the
    /// whole suite (never a secondary monitor).
    private func hostWindow(_ view: NSView) throws -> NSWindow {
        try XCTSkipIf(NSScreen.screens.isEmpty, "no screen to host the probe")
        let window = NSWindow(
            contentRect: try XCTUnwrap(
                PrimaryScreenTestWindow.frame(for: size),
                "the primary screen cannot host the probe"),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = view
        window.orderFrontRegardless()
        return window
    }

    // MARK: Return before any area exists

    func testReturnWithoutARememberedRectangleCapturesNothing() throws {
        let view = makeView()
        let window = try hostWindow(view)
        defer { window.orderOut(nil) }
        var captures: [CGRect] = []
        view.onCaptureRequest = { captures.append($0 ?? .zero) }

        // Without a remembered rectangle the pre-loaded marquee never exists:
        // `⇧S` arms an empty drag and `Return` must not capture it.
        view.beginAreaSelection()
        view.keyDown(with: returnKey())
        XCTAssertTrue(captures.isEmpty)

        // And `Return` outside an area drag keeps today's fall-through.
        view.keyDown(with: returnKey())
        XCTAssertTrue(captures.isEmpty)
    }

    // MARK: Pre-load, confirm, replace

    func testAConfirmedDragIsRememberedAndReturnCapturesItWithNoDrag() throws {
        let view = makeView()
        let window = try hostWindow(view)
        defer { window.orderOut(nil) }
        var captures: [CGRect] = []
        view.onCaptureRequest = { captures.append($0 ?? .zero) }

        view.beginAreaSelection()
        dragRect(view, from: CGPoint(x: 100, y: 100), to: CGPoint(x: 400, y: 300), window: window)
        XCTAssertEqual(captures, [CGRect(x: 100, y: 100, width: 300, height: 200)])

        // `⇧S` again: the confirmed area is the starting marquee, and a plain
        // `Return` captures it — no dragging needed.
        view.beginAreaSelection()
        view.keyDown(with: returnKey())
        XCTAssertEqual(captures.count, 2)
        XCTAssertEqual(captures[1], captures[0], "the remembered rectangle, confirmed")
    }

    func testStartingADragReplacesTheRememberedRectangle() throws {
        let view = makeView()
        let window = try hostWindow(view)
        defer { window.orderOut(nil) }
        var captures: [CGRect] = []
        view.onCaptureRequest = { captures.append($0 ?? .zero) }

        view.beginAreaSelection()
        dragRect(view, from: CGPoint(x: 100, y: 100), to: CGPoint(x: 400, y: 300), window: window)

        view.beginAreaSelection()
        dragRect(view, from: CGPoint(x: 500, y: 500), to: CGPoint(x: 620, y: 570), window: window)
        XCTAssertEqual(captures[1], CGRect(x: 500, y: 500, width: 120, height: 70),
            "the drag's own rectangle, not the pre-loaded one")

        view.beginAreaSelection()
        view.keyDown(with: returnKey())
        XCTAssertEqual(captures.count, 3)
        XCTAssertEqual(captures[2], captures[1], "the newest confirmation is the one remembered")
    }

    func testReturnDoesNotConfirmWhileADragIsRunning() throws {
        let view = makeView()
        let window = try hostWindow(view)
        defer { window.orderOut(nil) }
        var captures: [CGRect] = []
        view.onCaptureRequest = { captures.append($0 ?? .zero) }

        view.beginAreaSelection()
        dragRect(view, from: CGPoint(x: 100, y: 100), to: CGPoint(x: 400, y: 300), window: window)

        view.beginAreaSelection()
        view.mouseDown(with: mouseEvent(.leftMouseDown, at: CGPoint(x: 200, y: 200), window: window))
        view.keyDown(with: returnKey())
        XCTAssertEqual(captures.count, 1, "mid-drag, `Return` keeps today's meaning")

        view.mouseDragged(with: mouseEvent(.leftMouseDragged, at: CGPoint(x: 300, y: 300), window: window))
        view.mouseUp(with: mouseEvent(.leftMouseUp, at: CGPoint(x: 300, y: 300), window: window))
        XCTAssertEqual(
            captures,
            [CGRect(x: 100, y: 100, width: 300, height: 200), CGRect(x: 200, y: 200, width: 100, height: 100)],
            "the drag itself still finishes exactly as before")
    }

    // MARK: Cancel and deactivate

    func testEscCancelsThePreloadedMarqueeWithoutCapturing() throws {
        let view = makeView()
        let window = try hostWindow(view)
        defer { window.orderOut(nil) }
        var captures: [CGRect] = []
        view.onCaptureRequest = { captures.append($0 ?? .zero) }

        view.beginAreaSelection()
        dragRect(view, from: CGPoint(x: 100, y: 100), to: CGPoint(x: 400, y: 300), window: window)

        view.beginAreaSelection()
        view.keyDown(with: escapeKey())
        view.keyDown(with: returnKey())
        XCTAssertEqual(captures.count, 1, "Esc cancelled the armed marquee; Return afterwards captures nothing")
    }

    func testDeactivationClearsTheMemory() throws {
        let view = makeView()
        let window = try hostWindow(view)
        defer { window.orderOut(nil) }
        var captures: [CGRect] = []
        view.onCaptureRequest = { captures.append($0 ?? .zero) }

        view.beginAreaSelection()
        dragRect(view, from: CGPoint(x: 100, y: 100), to: CGPoint(x: 400, y: 300), window: window)
        XCTAssertEqual(captures.count, 1)

        // `clear()` is the leaving-the-overlay path: deactivate runs clearAll.
        view.clear()
        view.beginAreaSelection()
        view.keyDown(with: returnKey())
        XCTAssertEqual(captures.count, 1, "the memory is session-scoped and dies with the overlay")
    }

    // MARK: The whiteboard gains nothing

    /// A canvas whose freeze ask does not exist remembers nothing (the
    /// memory follows `isAreaCaptureCanvas`, the display canvases only).
    /// The board's own route is pinned by
    /// `testABoardAreaDragFreezesOnThePageContentAndMagnifiesItThroughTheSharedLoupe`
    /// — the real open board through its controller: the freeze ask wired
    /// (R5) and the memory — `isAreaCaptureCanvas` — left off (S11 kept).

    func testACanvasWithoutTheFreezeWiringRemembersNothing() throws {
        // A board canvas's wiring: `onCaptureRequest` exists, the freeze ask
        // does not. Its area drag must capture as always and never remember.
        let view = OverlayView(
            frame: CGRect(origin: .zero, size: size),
            state: EditorState(), onEscape: {})
        let window = try hostWindow(view)
        defer { window.orderOut(nil) }
        var captures: [CGRect] = []
        view.onCaptureRequest = { captures.append($0 ?? .zero) }

        view.beginAreaSelection()
        dragRect(view, from: CGPoint(x: 100, y: 100), to: CGPoint(x: 400, y: 300), window: window)
        XCTAssertEqual(captures.count, 1, "the board's own area capture is untouched")

        view.beginAreaSelection()
        view.keyDown(with: returnKey())
        XCTAssertEqual(captures.count, 1, "no remembered rectangle on the board path")
    }

    // MARK: The loupe's paint path

    /// The loupe really paints during a drag — a bitmap assertion, not just a
    /// smoke render: the frozen frame here is magenta (min channel 0), so the
    /// loupe's bright-first ring and crosshair are the only near-white pixels
    /// in their neighbourhoods. Geometry: the last drag point (460, 310) in
    /// the 900×600 view fits below-right, so the loupe's frame is
    /// (484, 334, 120, 120) (`AreaCaptureLoupeTests` pins the plan).
    func testTheLoupePaintsItsRingAndCrosshairDuringADrag() throws {
        let view = makeView()
        let window = try hostWindow(view)
        defer { window.orderOut(nil) }

        view.beginAreaSelection()
        view.landAreaFrame(makeImage(width: 1800, height: 1200))
        view.mouseDown(with: mouseEvent(.leftMouseDown, at: CGPoint(x: 450, y: 300), window: window))
        view.mouseDragged(with: mouseEvent(.leftMouseDragged, at: CGPoint(x: 460, y: 310), window: window))

        let rep = try render(view)
        // The ring's top edge runs across the loupe frame's top.
        XCTAssertTrue(
            hasRingPixel(rep, near: CGPoint(x: 544, y: 335)),
            "the loupe's ring must paint during a drag")
        // The crosshair marks the pixel being chosen at the loupe's centre.
        XCTAssertTrue(
            hasRingPixel(rep, near: CGPoint(x: 544, y: 394)),
            "the loupe's crosshair must mark the pixel being chosen")

        // S5 ("un color mas gris no tan blanco en las lineas de la lupa"):
        // the brightest chrome pixel at both probes reads grey now (≈ 0.68
        // over the magenta frame), not the near-white 0.95 chrome L5 pinned,
        // while still clearing the 0.6 visibility threshold above — the dark
        // under-stroke unchanged.
        for probe in [CGPoint(x: 544, y: 335), CGPoint(x: 544, y: 394)] {
            var brightest: CGFloat = 0
            for x in Int(probe.x - 3)...Int(probe.x + 3) {
                for y in Int(probe.y - 3)...Int(probe.y + 3) where y >= 0 && x >= 0 {
                    guard x < rep.pixelsWide, y < rep.pixelsHigh,
                        let color = rep.colorAt(x: x, y: y)
                    else { continue }
                    brightest = max(
                        brightest,
                        min(color.redComponent, color.greenComponent, color.blueComponent))
                }
            }
            XCTAssertGreaterThan(brightest, 0.45, "S5: the grey loupe line still reads over the frame")
            XCTAssertLessThan(
                brightest, 0.85, "S5: grey, not the near-white chrome L5 pinned (0.95)")
        }
    }

    /// Whether the bitmap carries a near-bright chrome pixel within `radius`
    /// points of `point`: over a magenta frozen frame (min channel 0) nothing
    /// but the loupe's chrome can reach it. Re-derived under S5: the grey
    /// top stroke (grey 0.75/α 0.95, once the near-white 1.0 α 0.95 Chrome)
    /// reads its straight ring rows ≈ 0.76 and its crosshair's half-covered
    /// rows ≈ 0.49–0.54 in the 1× render, so the threshold is 0.45.
    private func hasRingPixel(_ rep: NSBitmapImageRep, near point: CGPoint, radius: CGFloat = 3) -> Bool {
        for x in Int(point.x - radius)...Int(point.x + radius) {
            for y in Int(point.y - radius)...Int(point.y + radius) {
                guard x >= 0, y >= 0, x < rep.pixelsWide, y < rep.pixelsHigh,
                    let color = rep.colorAt(x: x, y: y)
                else { continue }
                if min(color.redComponent, color.greenComponent, color.blueComponent) > 0.45 { return true }
            }
        }
        return false
    }

    /// `showAreaLoupe` off, through a real preferences model: the ring and the
    /// crosshair vanish, while the guides — the other piece of chrome — keep
    /// painting, so turning one off removes EXACTLY that piece.
    func testTurningTheLoupeOffRemovesOnlyTheLoupe() throws {
        let model = PreferencesModel(store: InMemoryPreferenceStore())
        model.capture.showAreaLoupe = false
        let state = EditorState(preferences: model)
        let view = makeView(state: state)
        let window = try hostWindow(view)
        defer { window.orderOut(nil) }

        view.beginAreaSelection()
        view.landAreaFrame(makeImage(width: 1800, height: 1200))
        view.mouseDown(with: mouseEvent(.leftMouseDown, at: CGPoint(x: 450, y: 300), window: window))
        view.mouseDragged(with: mouseEvent(.leftMouseDragged, at: CGPoint(x: 460, y: 310), window: window))

        let rep = try render(view)
        XCTAssertFalse(
            hasRingPixel(rep, near: CGPoint(x: 544, y: 335)),
            "with the preference off, no loupe ring paints where one did")
        XCTAssertFalse(
            hasRingPixel(rep, near: CGPoint(x: 544, y: 394)),
            "with the preference off, no loupe crosshair paints where one did")
        // The guides survive: the pointer's own vertical rule — the last
        // pointer point is (460, 310), so it runs at x = 460 through the
        // display — and its dim white dotted top stroke clears the 0.45
        // guide threshold there.
        XCTAssertTrue(
            hasGuideDot(rep, near: CGPoint(x: 460, y: 350)),
            "turning the loupe off must not take the guides down with it")
    }

    /// The guides' dimmer chrome threshold, re-derived under S5: the grey
    /// dotted top stroke (grey 0.75/α 0.9, once white α 0.8) reads its best
    /// sampled row ≈ 0.48 over content-free canvas and the wider probe
    /// (radius 4) always catches a dot of the 6.75 pitch; the bare scene
    /// stays below. (L5 pinned white at a 0.45 threshold.)
    private func hasGuideDot(_ rep: NSBitmapImageRep, near point: CGPoint, radius: CGFloat = 4) -> Bool {
        for x in Int(point.x - radius)...Int(point.x + radius) {
            for y in Int(point.y - radius)...Int(point.y + radius) {
                guard x >= 0, y >= 0, x < rep.pixelsWide, y < rep.pixelsHigh,
                    let color = rep.colorAt(x: x, y: y)
                else { continue }
                if min(color.redComponent, color.greenComponent, color.blueComponent) > 0.4 { return true }
            }
        }
        return false
    }
    // MARK: The board's own loupe (T3/R5): one system with the rest

    /// The board's area drag freezes on the page's OWN content through the
    /// same freeze lifecycle and the same `AreaCaptureLoupe` geometry, and
    /// never remembers — S11 kept — the exact wiring the open board's
    /// controller now gives its canvases: the freeze ask exists (R5), the
    /// memory flag does not. Asserted in pixels plus the frozen base itself:
    /// the loupe must magnify the page, not the desktop behind it (a display
    /// capture would exclude the board's own window and lie).
    func testABoardAreaDragFreezesOnThePageContentAndMagnifiesItThroughTheSharedLoupe() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "the board canvases need one")
        _ = NSApplication.shared
        let controller = OverlayController(captureService: CaptureService())
        controller.toggleBoard()
        guard controller.isBoardActive,
            let view = controller.selfTestViews.compactMap({ $0 as? WhiteboardView }).first
        else {
            controller.toggleBoard()
            throw XCTSkip("board canvas could not be created")
        }
        addTeardownBlock {
            if controller.isActive { controller.deactivate(restoringFocus: false) }
            if controller.isBoardActive { controller.toggleBoard() }
        }

        XCTAssertTrue(
            view.onAreaSelectionFrame != nil,
            "the board's canvases carry the freeze ask: the chrome is one system (R5)")
        XCTAssertFalse(
            view.isAreaCaptureCanvas,
            "the board draws the chrome but never remembers (S11 kept)")

        // ⇧S on the board: the freeze is the board's own composition, ready
        // at arm time — no Screen Recording, no capture latency to wait out.
        view.beginAreaSelection()
        let base = try XCTUnwrap(view.frozenAreaBase, "the board's drag freezes on its own content")
        try XCTAssertEqual(
            centreMinChannel(base),
            centreMinChannel(try XCTUnwrap(view.board.currentPage.background.captureBase(
                width: base.width, height: base.height, isDark: view.isDarkAppearance))),
            accuracy: 0.05,
            "the frozen base is the page's own background, not the desktop behind it")
        let quietRep = try render(view)
        XCTAssertGreaterThan(alphaMax(quietRep), 0.9,
            "the frozen base composes opaque page content, never transparent desktop")

        // The loupe is the shared geometry for the same pointer. The events
        // speak window coordinates for THIS view's own height (the shared
        // helper assumes the class's 900×600 probe; the board view is
        // display-sized).
        let window = try XCTUnwrap(view.window)
        let height = view.bounds.height
        func boardEvent(_ type: NSEvent.EventType, at viewPoint: CGPoint) -> NSEvent {
            NSEvent.mouseEvent(
                with: type, location: CGPoint(x: viewPoint.x, y: height - viewPoint.y),
                modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 1,
                clickCount: 1, pressure: 1)!
        }
        view.mouseDown(with: boardEvent(.leftMouseDown, at: CGPoint(x: 300, y: 200)))
        view.mouseDragged(with: boardEvent(.leftMouseDragged, at: CGPoint(x: 300, y: 200)))
        // The bounds are the FLIPPED view's own space — top-left origin —
        // the one spatial convention the shared chrome speaks.
        let pointer = CGPoint(x: 300, y: 200)
        XCTAssertEqual(
            view.loupePlan?.frame,
            AreaCaptureLoupe.frame(around: pointer, bounds: CGRect(origin: .zero, size: view.bounds.size)),
            "the board's loupe hangs where the shared geometry answers: same side, same gap")
        // And the ring is in the rendered pixels.
        let plan = try XCTUnwrap(view.loupePlan)
        let rep = try render(view)
        XCTAssertTrue(
            hasRingPixel(rep, near: CGPoint(x: plan.frame.maxX - 20, y: plan.frame.minY + 1)),
            "the board's drag paints the loupe's ring in pixels, like every other capture")

        view.mouseUp(with: boardEvent(.leftMouseUp, at: CGPoint(x: 300, y: 200)))
        XCTAssertNil(view.frozenAreaBase, "released with the drag, exactly like the ⇧S drag's frame")
    }

    /// The min colour channel at the centre of one image, so the frozen base
    /// can be told from any other content by its own pixels.
    private func centreMinChannel(_ image: CGImage) throws -> CGFloat {
        let width = image.width, height = image.height
        let context = try XCTUnwrap(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let bytes = try XCTUnwrap(context.data!).assumingMemoryBound(to: UInt8.self)
        let index = (height / 2) * width * 4 + (width / 2) * 4
        return CGFloat(min(bytes[index], bytes[index + 1], bytes[index + 2])) / 255
    }

    /// The maximum alpha component anywhere in a rendered rep — whether the
    /// view painted anything at all.
    private func alphaMax(_ rep: NSBitmapImageRep) -> CGFloat {
        var largest: CGFloat = 0
        for y in stride(from: 0, to: rep.pixelsHigh, by: 7) {
            for x in stride(from: 0, to: rep.pixelsWide, by: 7) {
                guard let color = rep.colorAt(x: x, y: y) else { continue }
                largest = max(largest, color.alphaComponent)
            }
        }
        return largest
    }
}

/// The same in-memory store the settings render tests use, so the probe never
/// touches the user's real preferences.
private final class InMemoryPreferenceStore: PreferenceStore {
    private var values: [String: Any] = [:]
    func object(forKey key: String) -> Any? { values[key] }
    func set(_ value: Any?, forKey key: String) { values[key] = value }
}
