import AppKit
import CoreGraphics
import XCTest

@testable import Stare
import StareCore

/// crop-redesign S4, A2: the crop toolbar's rotate and flip. "Rotate Left"
/// turns the picture 90° counter-clockwise per click, "Flip Horizontal"
/// mirrors it; the marks and the canvas layers go with the picture, each is
/// ONE journal step, and "Revert to Original" undoes crop, rotation and flip
/// together. Judged through the composed pixels — what Copy and Save take.
@MainActor
final class EditorCropOrientationTests: XCTestCase {
    /// A white 100×60 capture with a red 10×10 patch at its top-left corner.
    private static func picture() -> CGImage {
        let context = CGContext(
            data: nil, width: 100, height: 60, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 100, height: 60))
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 50, width: 10, height: 10)) // bottom-left origin: the top rows
        return context.makeImage()!
    }

    private static func blueSquare() -> CGImage {
        let context = CGContext(
            data: nil, width: 20, height: 16, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 20, height: 16))
        return context.makeImage()!
    }

    private struct Editor {
        let canvas: CaptureEditorCanvas
        let state: EditorState
        let window: NSWindow
    }

    /// In a 300×200 window the unarmed fit is ×3: pixel (x, y) shows at view
    /// (3x, 10 + 3y).
    private static func makeEditor() -> Editor {
        let canvas = CaptureEditorCanvas(image: picture())
        let state = EditorState()
        canvas.state = state
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 300, height: 200),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = canvas
        return Editor(canvas: canvas, state: state, window: window)
    }

    /// The RGBA bytes of an image, top row first.
    private static func pixels(_ image: CGImage) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = CGContext(
            data: &bytes, width: image.width, height: image.height, bitsPerComponent: 8,
            bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return bytes
    }

    private enum Colour { case red, blue, black, white, other }

    private static func colour(_ image: CGImage, x: Int, y: Int) -> Colour {
        let bytes = pixels(image)
        let i = (y * image.width + x) * 4
        let (r, g, b) = (bytes[i], bytes[i + 1], bytes[i + 2])
        // A filled shape paints a translucent wash of its ink: black over
        // white reads as an even grey.
        let grey = r < 200 && max(r, g, b) - min(r, g, b) < 10
        switch (r > 200, g > 200, b > 200, grey) {
        case (true, false, false, _): return .red
        case (false, false, true, _): return .blue
        case (true, true, true, _): return .white
        case (_, _, _, true): return .black
        default: return .other
        }
    }

    private func composed(_ editor: Editor) throws -> CGImage {
        try XCTUnwrap(editor.canvas.composedImage())
    }

    /// A black filled rectangle (a grey wash inside) over pixels (80, 0)-(100, 20): the picture's
    /// top-right corner.
    private static func cornerMark() -> Stroke {
        Stroke(tool: .rectangle, ink: .black,
               points: [CGPoint(x: 240, y: 10), CGPoint(x: 300, y: 70)], fill: true)
    }

    // MARK: - Rotate and flip turn the picture (S4, A2)

    func testRotateLeftTurnsThePictureCounterClockwise() throws {
        let editor = Self.makeEditor()
        editor.canvas.rotateLeft()

        let image = try composed(editor)
        XCTAssertEqual(image.width, 60)
        XCTAssertEqual(image.height, 100, "W × H became H × W")
        XCTAssertEqual(Self.colour(image, x: 2, y: 97), .red, "the top-left corner went to the bottom-left")
        XCTAssertEqual(Self.colour(image, x: 2, y: 2), .white)
    }

    func testFlipHorizontalMirrorsThePicture() throws {
        let editor = Self.makeEditor()
        editor.canvas.flipHorizontal()

        let image = try composed(editor)
        XCTAssertEqual(image.width, 100)
        XCTAssertEqual(Self.colour(image, x: 97, y: 2), .red, "the top-left corner went to the top-right")
        XCTAssertEqual(Self.colour(image, x: 2, y: 2), .white)
    }

    func testFourRotationsAndTwoFlipsGiveTheOriginalBytesBack() throws {
        let editor = Self.makeEditor()
        editor.canvas.seedMarks([Self.cornerMark()])
        let original = Self.pixels(try composed(editor))
        for _ in 0..<4 { editor.canvas.rotateLeft() }
        XCTAssertEqual(Self.pixels(try composed(editor)), original)
        editor.canvas.flipHorizontal()
        editor.canvas.flipHorizontal()
        XCTAssertEqual(Self.pixels(try composed(editor)), original)
    }

    // MARK: - Marks and layers go with the picture (A2)

    func testAMarkAtACornerFollowsThePicture() throws {
        let editor = Self.makeEditor()
        editor.canvas.seedMarks([Self.cornerMark()])
        XCTAssertEqual(Self.colour(try composed(editor), x: 90, y: 10), .black)

        editor.canvas.rotateLeft()
        // Turned left, the top-right corner is the top-left.
        let turned = try composed(editor)
        XCTAssertEqual(Self.colour(turned, x: 10, y: 10), .black)
        XCTAssertEqual(Self.colour(turned, x: 10, y: 50), .white)

        editor.canvas.flipHorizontal()
        // Mirrored, the 60-wide turned picture's top-left goes to its top-right.
        XCTAssertEqual(Self.colour(try composed(editor), x: 50, y: 10), .black)
    }

    func testAMarkDrawnAfterATurnStaysWhereItWasDrawn() throws {
        let editor = Self.makeEditor()
        editor.canvas.rotateLeft()
        let before = Self.pixels(try composed(editor))
        // The turned 60×100 picture fits ×2 at view x 90: pixel (0, 0)-(10, 10)
        // is view (90, 0)-(110, 20).
        let mark = Stroke(tool: .rectangle, ink: .black,
                          points: [CGPoint(x: 90, y: 0), CGPoint(x: 110, y: 20)], fill: true)
        editor.canvas.seedMarks([mark])
        let marked = try composed(editor)
        XCTAssertNotEqual(Self.pixels(marked), before)
        XCTAssertEqual(Self.colour(marked, x: 5, y: 5), .black)
    }

    func testALayerFollowsThePicture() throws {
        let editor = Self.makeEditor()
        // Dropped centred on pixel (80, 10): it covers (70, 2)-(90, 18).
        let layer = try XCTUnwrap(editor.canvas.receiveCapture(Self.blueSquare(), atView: CGPoint(x: 240, y: 40)))
        XCTAssertEqual(layer.placement, CGRect(x: 70, y: 2, width: 20, height: 16))
        XCTAssertEqual(Self.colour(try composed(editor), x: 80, y: 10), .blue)

        editor.canvas.rotateLeft()

        let moved = try XCTUnwrap(editor.canvas.composition.layer(withID: layer.id))
        XCTAssertEqual(moved.placement, CGRect(x: 2, y: 10, width: 16, height: 20))
        let image = try composed(editor)
        XCTAssertEqual(Self.colour(image, x: 10, y: 20), .blue)
        XCTAssertEqual(Self.colour(image, x: 10, y: 50), .white)
    }

    func testTheCropRegionTurnsWithThePicture() throws {
        let editor = Self.makeEditor()
        editor.state.selectCrop()
        editor.canvas.setCropWidth(40) // (30, 0)-(70, 60)
        editor.canvas.confirmCrop()
        XCTAssertEqual(editor.canvas.croppedRegion, CGRect(x: 30, y: 0, width: 40, height: 60))

        editor.canvas.rotateLeft()

        XCTAssertEqual(editor.canvas.croppedRegion, CGRect(x: 0, y: 30, width: 60, height: 40))
        let image = try composed(editor)
        XCTAssertEqual(image.width, 60)
        XCTAssertEqual(image.height, 40)
    }

    func testWhileArmedTheStagedFrameTurnsWithThePicture() {
        let editor = Self.makeEditor()
        editor.state.selectCrop()
        editor.canvas.setCropWidth(40)

        editor.canvas.rotateLeft()

        XCTAssertTrue(editor.state.isCropMarked, "crop mode stays")
        XCTAssertEqual(editor.canvas.stagedCropRegion, CGRect(x: 0, y: 30, width: 60, height: 40))
        XCTAssertEqual(editor.state.cropDraft?.size, CGSize(width: 60, height: 40), "the W × H fields follow")
    }

    private func mouse(_ type: NSEvent.EventType, _ viewPoint: CGPoint, _ editor: Editor) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(
            with: type, location: CGPoint(x: viewPoint.x, y: editor.window.frame.height - viewPoint.y),
            modifierFlags: [], timestamp: 0, windowNumber: editor.window.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
    }

    private func drag(_ editor: Editor, from start: CGPoint, to end: CGPoint) throws {
        editor.canvas.mouseDown(with: try mouse(.leftMouseDown, start, editor))
        editor.canvas.mouseDragged(with: try mouse(.leftMouseDragged, end, editor))
        editor.canvas.mouseUp(with: try mouse(.leftMouseUp, end, editor))
    }

    /// A group move over a mark drawn before the turn and one drawn after it
    /// moves both by the same pixels on the turned picture.
    func testAGroupMoveCarriesMarksFromBeforeAndAfterATurnTogether() throws {
        let editor = Self.makeEditor()
        // Pixel (85, 10)-(95, 10) at the ×3 fit; turned left it is the
        // vertical (10, 15)-(10, 5).
        editor.canvas.seedMarks([Stroke(tool: .pen, ink: .black,
                                        points: [CGPoint(x: 255, y: 40), CGPoint(x: 285, y: 40)])])
        editor.canvas.rotateLeft()
        // At the turned ×2 fit (x from 90): pixel (30, 50)-(50, 50).
        editor.state.tool = .pen
        try drag(editor, from: CGPoint(x: 150, y: 100), to: CGPoint(x: 190, y: 100))
        XCTAssertEqual(editor.canvas.marks.count, 2)
        editor.state.tool = .select
        try drag(editor, from: CGPoint(x: 200, y: 150), to: CGPoint(x: 100, y: 20))
        XCTAssertEqual(editor.canvas.selectedMarkIDs.count, 2, "the marquee took both")

        // 40 pt down is 20 px down on the turned picture, for both.
        try drag(editor, from: CGPoint(x: 170, y: 100), to: CGPoint(x: 170, y: 140))

        let image = try composed(editor)
        XCTAssertNotEqual(Self.colour(image, x: 10, y: 30), .white, "the first mark moved 20 px down")
        XCTAssertEqual(Self.colour(image, x: 10, y: 10), .white)
        XCTAssertNotEqual(Self.colour(image, x: 40, y: 70), .white, "the second mark moved 20 px down")
        XCTAssertEqual(Self.colour(image, x: 40, y: 50), .white)
    }

    // MARK: - One journal step each (A2)

    func testRotateAndFlipAreOneUndoStepEachAndRestoreTheBytes() throws {
        let editor = Self.makeEditor()
        editor.canvas.seedMarks([Self.cornerMark()])
        _ = editor.canvas.receiveCapture(Self.blueSquare(), atView: CGPoint(x: 240, y: 40))
        let original = Self.pixels(try composed(editor))

        editor.canvas.rotateLeft()
        XCTAssertEqual(editor.state.historyAvailability.undoTarget, "Rotate Left")
        let turned = Self.pixels(try composed(editor))
        editor.canvas.flipHorizontal()
        XCTAssertEqual(editor.state.historyAvailability.undoTarget, "Flip Horizontal")
        let flipped = Self.pixels(try composed(editor))

        editor.canvas.undo()
        XCTAssertEqual(Self.pixels(try composed(editor)), turned)
        editor.canvas.undo()
        XCTAssertEqual(Self.pixels(try composed(editor)), original, "rotate + undo is the original, byte for byte")

        editor.canvas.redo()
        XCTAssertEqual(Self.pixels(try composed(editor)), turned)
        editor.canvas.redo()
        XCTAssertEqual(Self.pixels(try composed(editor)), flipped)
    }

    /// The turn shares the ONE journal with the marks: ⌘Z walks back in the
    /// order things happened.
    func testATurnBetweenTwoMarksUndoesInOrder() throws {
        let editor = Self.makeEditor()
        editor.state.tool = .pen
        try drag(editor, from: CGPoint(x: 60, y: 60), to: CGPoint(x: 120, y: 60))
        editor.canvas.rotateLeft()
        try drag(editor, from: CGPoint(x: 120, y: 100), to: CGPoint(x: 180, y: 100))
        XCTAssertEqual(editor.canvas.marks.count, 2)

        editor.canvas.undo()
        XCTAssertEqual(editor.canvas.marks.count, 1)
        XCTAssertEqual(try composed(editor).width, 60, "still turned")
        editor.canvas.undo()
        XCTAssertEqual(try composed(editor).width, 100, "the turn went back")
        XCTAssertEqual(editor.canvas.marks.count, 1)
        editor.canvas.undo()
        XCTAssertEqual(editor.canvas.marks.count, 0)
        XCTAssertFalse(editor.state.historyAvailability.canUndo)
    }

    func testAnOrientationMakesTheDocumentDirtyAndUndoingItCleansIt() {
        let editor = Self.makeEditor()
        let opened = editor.canvas.documentFingerprint()
        editor.canvas.rotateLeft()
        XCTAssertNotEqual(editor.canvas.documentFingerprint(), opened)
        editor.canvas.undo()
        XCTAssertEqual(editor.canvas.documentFingerprint(), opened)
    }

    // MARK: - Revert to Original (S4, A2)

    func testRevertToOriginalUndoesCropRotationAndFlipInOneStep() throws {
        let editor = Self.makeEditor()
        editor.canvas.seedMarks([Self.cornerMark()])
        let original = Self.pixels(try composed(editor))
        editor.state.selectCrop()
        editor.canvas.setCropWidth(40)
        editor.canvas.confirmCrop()
        editor.canvas.rotateLeft()
        editor.canvas.flipHorizontal()
        let edited = Self.pixels(try composed(editor))
        XCTAssertTrue(editor.state.cropCanRevert)
        editor.state.selectCrop()

        editor.canvas.revertCropToOriginal()

        XCTAssertNil(editor.canvas.croppedRegion)
        XCTAssertFalse(editor.state.cropCanRevert)
        XCTAssertTrue(editor.state.isCropMarked, "crop mode stays")
        XCTAssertEqual(editor.canvas.stagedCropRegion, CGRect(x: 0, y: 0, width: 100, height: 60))
        XCTAssertEqual(Self.pixels(try composed(editor)), original)
        XCTAssertEqual(editor.state.historyAvailability.undoTarget, "Revert to Original")

        editor.canvas.undo()
        XCTAssertEqual(Self.pixels(try composed(editor)), edited, "one ⌘Z brings crop, turn and flip back")
    }

    /// Without a turn or a flip nothing changes: the picture is the capture
    /// itself, Revert is the plain "Crop" step, and the document stays
    /// unturned.
    func testUnturnedTheCropBehavesAsBefore() throws {
        let editor = Self.makeEditor()
        XCTAssertTrue(editor.canvas.image === editor.canvas.composition.base, "the capture itself, no redraw")
        editor.state.selectCrop()
        editor.canvas.setCropWidth(40)
        editor.canvas.confirmCrop()
        editor.state.selectCrop()
        editor.canvas.revertCropToOriginal()
        XCTAssertEqual(editor.state.historyAvailability.undoTarget, "Crop")
        XCTAssertEqual(editor.canvas.documentFingerprint().orientation, .identity)
        editor.canvas.undo()
        XCTAssertEqual(editor.canvas.croppedRegion, CGRect(x: 30, y: 0, width: 40, height: 60))
        XCTAssertEqual(try composed(editor).width, 40)
    }

    func testAnOrientationAloneOffersRevert() {
        let editor = Self.makeEditor()
        XCTAssertFalse(editor.state.cropCanRevert)
        editor.canvas.flipHorizontal()
        XCTAssertTrue(editor.state.cropCanRevert)
        editor.canvas.flipHorizontal()
        XCTAssertFalse(editor.state.cropCanRevert, "two flips are the original again")
    }

    // MARK: - Cancel gives up what the crop mode did (owner, build 41)

    /// "arregla: cancel no deshace un giro": Cancel leaves the picture as it
    /// was when the crop was armed — every turn and flip made while armed
    /// goes, and none of them waits for Redo.
    func testCancelUndoesTheTurnsMadeWhileArmed() throws {
        let editor = Self.makeEditor()
        editor.canvas.seedMarks([Self.cornerMark()])
        let original = Self.pixels(try composed(editor))
        editor.state.selectCrop()
        editor.canvas.rotateLeft()
        editor.canvas.flipHorizontal()

        editor.canvas.cancelCrop()

        XCTAssertFalse(editor.state.isCropMarked)
        XCTAssertEqual(Self.pixels(try composed(editor)), original)
        XCTAssertFalse(editor.state.historyAvailability.canUndo)
        XCTAssertFalse(editor.state.historyAvailability.canRedo, "a cancelled turn is not redoable")
    }

    /// Revert to Original made while armed is crop-mode work too: Cancel
    /// brings the applied crop and the turn back.
    func testCancelUndoesARevertMadeWhileArmed() throws {
        let editor = Self.makeEditor()
        editor.state.selectCrop()
        editor.canvas.setCropWidth(40)
        editor.canvas.confirmCrop()
        editor.canvas.rotateLeft()
        let edited = Self.pixels(try composed(editor))
        let region = editor.canvas.croppedRegion

        editor.state.selectCrop()
        editor.canvas.revertCropToOriginal()
        editor.canvas.cancelCrop()

        XCTAssertEqual(editor.canvas.croppedRegion, region)
        XCTAssertEqual(Self.pixels(try composed(editor)), edited)
        XCTAssertEqual(editor.state.historyAvailability.undoTarget, "Rotate Left")
    }

    /// What was done before arming stays: Cancel only reaches back to the
    /// moment the crop was armed.
    func testCancelKeepsATurnMadeBeforeArming() throws {
        let editor = Self.makeEditor()
        editor.canvas.rotateLeft()
        let turned = Self.pixels(try composed(editor))
        editor.state.selectCrop()

        editor.canvas.cancelCrop()

        XCTAssertEqual(Self.pixels(try composed(editor)), turned)
        XCTAssertEqual(editor.state.historyAvailability.undoTarget, "Rotate Left")
    }

    /// Escape is the same Cancel.
    func testEscapeUndoesATurnMadeWhileArmed() throws {
        let editor = Self.makeEditor()
        let original = Self.pixels(try composed(editor))
        editor.state.selectCrop()
        editor.canvas.rotateLeft()

        let escape = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: editor.window.windowNumber, context: nil,
            characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53))
        editor.canvas.keyDown(with: escape)

        XCTAssertFalse(editor.state.isCropMarked)
        XCTAssertEqual(Self.pixels(try composed(editor)), original)
    }

    // MARK: - A new step forks the redo history (owner, build 41)

    /// "arregla el bug del trazo el recorte y el deshacer": undo a mark, then
    /// turn the picture — the turn is a new change, so Redo has nothing left
    /// and the undone mark stays gone.
    func testRedoAfterATurnDoesNotBringAnUndoneMarkBack() throws {
        let editor = Self.makeEditor()
        editor.state.tool = .pen
        try drag(editor, from: CGPoint(x: 60, y: 60), to: CGPoint(x: 120, y: 60))
        editor.canvas.undo()
        XCTAssertEqual(editor.canvas.marks.count, 0)

        editor.canvas.rotateLeft()
        XCTAssertFalse(editor.state.historyAvailability.canRedo)
        editor.canvas.redo()

        XCTAssertEqual(editor.canvas.marks.count, 0)
        XCTAssertEqual(try composed(editor).width, 60, "the turn stays")
    }

    func testRedoAfterACropDoesNotBringAnUndoneMarkBack() throws {
        let editor = Self.makeEditor()
        editor.state.tool = .pen
        try drag(editor, from: CGPoint(x: 60, y: 60), to: CGPoint(x: 120, y: 60))
        editor.canvas.undo()

        editor.state.selectCrop()
        editor.canvas.setCropWidth(50)
        editor.canvas.confirmCrop()
        XCTAssertFalse(editor.state.historyAvailability.canRedo)
        editor.canvas.redo()

        XCTAssertEqual(editor.canvas.marks.count, 0)
        XCTAssertNotNil(editor.canvas.croppedRegion, "the crop stays")
    }

    func testRedoAfterAPastedLayerDoesNotBringAnUndoneMarkBack() throws {
        let editor = Self.makeEditor()
        editor.state.tool = .pen
        try drag(editor, from: CGPoint(x: 60, y: 60), to: CGPoint(x: 120, y: 60))
        editor.canvas.undo()

        _ = editor.canvas.receiveCapture(Self.blueSquare(), atView: CGPoint(x: 240, y: 40))
        editor.canvas.redo()

        XCTAssertEqual(editor.canvas.marks.count, 0)
        XCTAssertEqual(editor.canvas.composition.layers.count, 1)
    }

    /// The fork only drops what was undone: an ordinary undo / redo of a
    /// mark still works after the fix.
    func testUndoThenRedoOfAMarkStillWorks() throws {
        let editor = Self.makeEditor()
        editor.state.tool = .pen
        try drag(editor, from: CGPoint(x: 60, y: 60), to: CGPoint(x: 120, y: 60))
        editor.canvas.undo()
        editor.canvas.redo()
        XCTAssertEqual(editor.canvas.marks.count, 1)
    }

    // MARK: - Text keeps reading (A2)

    /// A text mark's box follows the picture by its centre, its glyphs stay
    /// upright: a turn keeps its own rotation, a flip mirrors its tilt but
    /// never its letters.
    func testATextMarkMovesByItsCentreAndStaysReadable() {
        let picture = CGSize(width: 100, height: 60)
        let space = EditorCropSpace(
            display: CGRect(x: 0, y: 0, width: 100, height: 60),
            coverage: CGRect(x: 0, y: 0, width: 100, height: 60))
        let text = Stroke(tool: .text, ink: .black, points: [CGPoint(x: 70, y: 0)], text: "Hi",
                          textSize: CGSize(width: 30, height: 10), rotation: 0.3)
        let turn = EditorOrientation.identity.rotatedLeft()
        let turned = space.reoriented(by: turn, pictureSize: picture)
        // In a space over the turned 60×100 picture at 1 px per point.
        let after = EditorCropSpace(
            display: CGRect(x: 0, y: 0, width: 60, height: 100),
            coverage: CGRect(x: 0, y: 0, width: 60, height: 100))
        let moved = after.convert(text, from: turned)
        // The box's centre (85, 5) turned left is (5, 15); the box keeps 30×10.
        XCTAssertEqual(moved.textSize, CGSize(width: 30, height: 10))
        XCTAssertEqual(moved.points.first, CGPoint(x: -10, y: 10))
        XCTAssertEqual(moved.rotation, 0.3, "a turn keeps the text's own rotation")

        let mirrored = space.reoriented(by: EditorOrientation.identity.flippedHorizontally(), pictureSize: picture)
        let flipped = space.convert(text, from: mirrored)
        XCTAssertEqual(flipped.points.first, CGPoint(x: 0, y: 0), "centre (85, 5) mirrors to (15, 5)")
        XCTAssertEqual(flipped.rotation, -0.3, "a flip mirrors the tilt, not the letters")
    }
}
