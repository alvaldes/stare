import AppKit
import CoreGraphics
import XCTest

@testable import Stare
import StareCore

/// The owner: "revisa que hace bien el crop porque en los ultimos build no
/// recorta bien recorta otra cosa y no lo que esta marcado". The saved bytes
/// were right; the canvas showed another part of the picture once a crop was
/// applied — the bitmap was flipped about the display's centre instead of its
/// own, and with a background on, the live ground still wrapped the whole
/// capture instead of the cropped one.
@MainActor
final class EditorCropDisplayTests: XCTestCase {
    private struct Editor {
        let canvas: CaptureEditorCanvas
        let state: EditorState
        let window: NSWindow
    }

    /// A 100×100 capture in a 300×200 window fits at (50, 0, 200, 200), 2 pt
    /// a pixel. Its visual top half is black, its bottom half white.
    private func makeEditor() throws -> Editor {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 100, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 100, height: 50))
        context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 50, width: 100, height: 50))
        let canvas = CaptureEditorCanvas(image: try XCTUnwrap(context.makeImage()))
        let state = EditorState()
        canvas.state = state
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 300, height: 200),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.confineToPrimaryScreen()
        window.contentView = canvas
        window.orderFrontRegardless()
        return Editor(canvas: canvas, state: state, window: window)
    }

    private func mouse(_ type: NSEvent.EventType, _ point: CGPoint, _ editor: Editor) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(
            with: type, location: CGPoint(x: point.x, y: editor.window.frame.height - point.y),
            modifierFlags: [], timestamp: 0, windowNumber: editor.window.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
    }

    /// Crops the visual top half: arming stages the whole picture (the view's
    /// (50, 0)–(250, 200)), and its bottom edge is dragged straight up to
    /// view y 100. `bottomEdge` is the picture's bottom edge in view points —
    /// a backdrop's padding pulls it inside the canvas.
    private func cropTheTopHalf(_ editor: Editor, bottomEdge: CGFloat = 200) throws {
        editor.state.selectCrop()
        editor.canvas.mouseDown(with: try mouse(.leftMouseDown, CGPoint(x: 150, y: bottomEdge), editor))
        editor.canvas.mouseDragged(with: try mouse(.leftMouseDragged, CGPoint(x: 150, y: 100), editor))
        editor.canvas.mouseUp(with: try mouse(.leftMouseUp, CGPoint(x: 150, y: 100), editor))
        let enter = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: editor.window.windowNumber, context: nil, characters: "\r",
            charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))
        editor.canvas.keyDown(with: enter)
    }

    private func colour(_ editor: Editor, at point: CGPoint) throws -> NSColor {
        let canvas = editor.canvas
        let rep = try XCTUnwrap(canvas.bitmapImageRepForCachingDisplay(in: canvas.bounds))
        canvas.cacheDisplay(in: canvas.bounds, to: rep)
        let scale = CGFloat(rep.pixelsWide) / canvas.bounds.width
        return try XCTUnwrap(rep.colorAt(x: Int(point.x * scale), y: Int(point.y * scale))?
            .usingColorSpace(.deviceRGB))
    }

    func testTheCanvasShowsTheRegionThatWasCropped() throws {
        let editor = try makeEditor()
        defer { editor.window.orderOut(nil) }
        try cropTheTopHalf(editor)
        let saved = try XCTUnwrap(editor.canvas.composedImage())
        XCTAssertEqual(saved.height, 50, "the saved bytes are the top half")
        // The 100×50 crop fits the 300×200 canvas at (0, 25, 300, 150).
        let shown = try colour(editor, at: CGPoint(x: 150, y: 100))
        XCTAssertLessThan(shown.redComponent, 0.2, "the canvas shows the black top half that was cropped")
    }

    func testWithABackgroundTheCroppedPictureSitsInsideItsPadding() throws {
        let editor = try makeEditor()
        defer { editor.window.orderOut(nil) }
        editor.state.backdropBackground = try XCTUnwrap(CaptureBackdropBackground(token: "colour:#FF0000"))
        editor.state.backdropPadding = 40
        // Armed, the canvas fits the 180×180 ground (picture plus padding)
        // at 10/9 pt per px: the picture spans view y 44.4...155.6.
        try cropTheTopHalf(editor, bottomEdge: 155.5)
        // The cropped 100×50 picture plus 40 px of padding keeps its 2:1
        // shape: a 260×130 ground fitted at (0, 25, 300, 150), the picture at
        // view y 71...129. Below it is padding, never more picture.
        let saved = try XCTUnwrap(editor.canvas.composedImage())
        XCTAssertEqual(saved.width, 260)
        XCTAssertEqual(saved.height, 130)
        let picture = try colour(editor, at: CGPoint(x: 150, y: 100))
        XCTAssertLessThan(picture.redComponent, 0.2, "the picture is the black top half")
        let padding = try colour(editor, at: CGPoint(x: 150, y: 150))
        XCTAssertGreaterThan(padding.redComponent, 0.8, "below the picture is the red padding")
        XCTAssertLessThan(padding.greenComponent, 0.2, "not the white rest of the capture")
    }

    // MARK: Marks over the whole canvas (editor-canvas-tools T1)

    /// A green 40 px padding around the 100×100 capture: the 180×180 ground
    /// fits the 300×200 canvas at (50, 0, 200, 200), 10/9 pt a pixel, the
    /// picture at view x 94.4...205.6. View x 70 is the left padding.
    private func padInGreen(_ editor: Editor, padding: Int = 40) throws {
        editor.state.backdropBackground = try XCTUnwrap(CaptureBackdropBackground(token: "colour:#00FF00"))
        editor.state.backdropPadding = padding
    }

    /// A pen stroke straight down the left padding, at view x 70.
    private func penDownTheLeftPadding(_ editor: Editor) throws {
        editor.state.tool = .pen
        editor.canvas.mouseDown(with: try mouse(.leftMouseDown, CGPoint(x: 70, y: 20), editor))
        for y in stride(from: 30, through: 180, by: 10) {
            editor.canvas.mouseDragged(with: try mouse(.leftMouseDragged, CGPoint(x: 70, y: CGFloat(y)), editor))
        }
        editor.canvas.mouseUp(with: try mouse(.leftMouseUp, CGPoint(x: 70, y: 180), editor))
    }

    private func pixel(_ image: CGImage, x: Int, y: Int) throws -> NSColor {
        let rep = NSBitmapImageRep(cgImage: image)
        return try XCTUnwrap(rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB))
    }

    /// S1/S2: "se puedan anotar fuera de esto" — a mark drawn on the padding
    /// shows on the canvas, not only on the capture.
    func testAMarkOnThePaddingShowsOnTheCanvas() throws {
        let editor = try makeEditor()
        defer { editor.window.orderOut(nil) }
        try padInGreen(editor)
        try penDownTheLeftPadding(editor)
        XCTAssertEqual(editor.canvas.marks.count, 1)
        let shown = try colour(editor, at: CGPoint(x: 70, y: 100))
        XCTAssertLessThan(shown.greenComponent, 0.5, "the ink covers the green padding")
        let untouched = try colour(editor, at: CGPoint(x: 60, y: 100))
        XCTAssertGreaterThan(untouched.greenComponent, 0.8, "the padding beside the stroke stays green")
    }

    /// S2: the same mark lands in what copy, Save and history deliver, at the
    /// pixel the canvas showed it on — view x 70 is ground pixel 18.
    func testAMarkOnThePaddingLandsInTheDeliveredImage() throws {
        let editor = try makeEditor()
        defer { editor.window.orderOut(nil) }
        try padInGreen(editor)
        try penDownTheLeftPadding(editor)
        let saved = try XCTUnwrap(editor.canvas.composedImage())
        XCTAssertEqual(saved.width, 180)
        XCTAssertEqual(saved.height, 180)
        XCTAssertLessThan(try pixel(saved, x: 18, y: 90).greenComponent, 0.5, "the ink is in the file")
        XCTAssertGreaterThan(try pixel(saved, x: 8, y: 90).greenComponent, 0.8, "beside it, the padding")
    }

    /// S4 (option 1): every mark follows the capture. Growing the padding
    /// from 40 to 60 moves the capture 20 px right and down in the file, and
    /// the padding's stroke 26 px left of it moves with it, to pixel 34.
    func testAMarkOnThePaddingFollowsTheCaptureWhenThePaddingChanges() throws {
        let editor = try makeEditor()
        defer { editor.window.orderOut(nil) }
        try padInGreen(editor)
        try penDownTheLeftPadding(editor)
        editor.state.backdropPadding = 60
        let saved = try XCTUnwrap(editor.canvas.composedImage())
        XCTAssertEqual(saved.width, 220)
        XCTAssertLessThan(try pixel(saved, x: 38, y: 110).greenComponent, 0.5, "the ink moved with the capture")
        XCTAssertGreaterThan(try pixel(saved, x: 18, y: 110).greenComponent, 0.8, "not left behind")
    }
}
