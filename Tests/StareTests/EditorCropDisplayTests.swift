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
}
