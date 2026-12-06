import AppKit
import CoreGraphics
import XCTest

@testable import Stare
import StareCore

/// crop-redesign S3/S4: while the crop is armed the editor's bar is the crop
/// toolbar — aspect presets ("Freeform ▾"), W × H fields with a swap, the live
/// "Image size: W × H px" readout, Cancel and Crop — and a footer carries
/// "Snap to edges" and "Revert to Original". The toolbar's controls route to
/// the canvas commands judged here through the canvas's own seams
/// (`stagedCropRegion`, `croppedRegion`, `composedImage()`), and the content
/// test pins that the real editor wires them.
@MainActor
final class EditorCropToolbarTests: XCTestCase {
    private static func image(width: Int, height: Int) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(gray: 0.5, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    private struct Editor {
        let canvas: CaptureEditorCanvas
        let state: EditorState
        let window: NSWindow
    }

    /// A 100×100 capture in a 300×200 window: the armed fit is ×2.
    private static func makeEditor(width: Int = 100, height: Int = 100) -> Editor {
        let canvas = CaptureEditorCanvas(image: image(width: width, height: height))
        let state = EditorState()
        canvas.state = state
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 300, height: 200),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = canvas
        return Editor(canvas: canvas, state: state, window: window)
    }

    private func mouse(
        _ type: NSEvent.EventType, _ viewPoint: CGPoint, _ editor: Editor,
        flags: NSEvent.ModifierFlags = []
    ) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(
            with: type, location: CGPoint(x: viewPoint.x, y: editor.window.frame.height - viewPoint.y),
            modifierFlags: flags, timestamp: 0, windowNumber: editor.window.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
    }

    private func drag(
        _ editor: Editor, from start: CGPoint, to end: CGPoint, flags: NSEvent.ModifierFlags = []
    ) throws {
        editor.canvas.mouseDown(with: try mouse(.leftMouseDown, start, editor, flags: flags))
        editor.canvas.mouseDragged(with: try mouse(.leftMouseDragged, end, editor, flags: flags))
        editor.canvas.mouseUp(with: try mouse(.leftMouseUp, end, editor, flags: flags))
    }

    // MARK: - Aspect presets (S4, A1)

    func testTheAspectPresetsAreTheSixNamedOnes() {
        XCTAssertEqual(CropAspect.allCases.map(\.title), [
            "Freeform", "Original", "Square (1:1)", "4:3", "3:2", "16:9",
        ])
        let original = CGSize(width: 200, height: 100)
        XCTAssertNil(CropAspect.freeform.ratio(original: original))
        XCTAssertEqual(CropAspect.original.ratio(original: original), 2)
        XCTAssertEqual(CropAspect.square.ratio(original: original), 1)
        XCTAssertEqual(CropAspect.fourThree.ratio(original: original), 4.0 / 3.0)
        XCTAssertEqual(CropAspect.threeTwo.ratio(original: original), 1.5)
        XCTAssertEqual(CropAspect.sixteenNine.ratio(original: original), 16.0 / 9.0)
    }

    func testChoosingAnAspectConstrainsTheStagedRectangle() {
        let editor = Self.makeEditor(width: 200, height: 100)
        editor.state.selectCrop()
        XCTAssertEqual(editor.state.cropAspect, .freeform, "the menu reads Freeform on arming")

        editor.canvas.applyCropAspect(.square)

        XCTAssertEqual(editor.state.cropAspect, .square)
        // The largest square inside the staged whole picture, centred.
        XCTAssertEqual(editor.canvas.stagedCropRegion, CGRect(x: 50, y: 0, width: 100, height: 100))
        XCTAssertEqual(editor.state.cropDraft, CGRect(x: 50, y: 0, width: 100, height: 100),
                       "the toolbar's fields read the constrained rectangle")
    }

    func testAResizeDragKeepsTheChosenAspect() throws {
        let editor = Self.makeEditor()
        editor.state.selectCrop()
        editor.canvas.applyCropAspect(.sixteenNine)
        let staged = try XCTUnwrap(editor.canvas.stagedCropRegion)
        XCTAssertEqual(staged.width / staged.height, 16.0 / 9.0, accuracy: 0.03)

        // Its right edge, at view x 250, dragged straight in by 40 pt.
        let viewMidY = staged.midY * 2
        try drag(editor, from: CGPoint(x: 250, y: viewMidY), to: CGPoint(x: 210, y: viewMidY))

        let resized = try XCTUnwrap(editor.canvas.stagedCropRegion)
        XCTAssertEqual(resized.width, 80, accuracy: 1, "the edge moved 20 px in")
        XCTAssertEqual(resized.width / resized.height, 16.0 / 9.0, accuracy: 0.03, "the 16:9 shape held")
    }

    // MARK: - W × H fields and the swap (S4)

    func testTheWidthAndHeightFieldsResizeTheStagedRectangleClampedToThePicture() {
        let editor = Self.makeEditor()
        editor.state.selectCrop()

        editor.canvas.setCropWidth(40)
        XCTAssertEqual(editor.canvas.stagedCropRegion, CGRect(x: 30, y: 0, width: 40, height: 100),
                       "the width shrinks about the rectangle's centre")
        editor.canvas.setCropHeight(500)
        XCTAssertEqual(editor.canvas.stagedCropRegion, CGRect(x: 30, y: 0, width: 40, height: 100),
                       "a height past the picture clamps to the picture")
        editor.canvas.setCropHeight(20)
        XCTAssertEqual(editor.canvas.stagedCropRegion, CGRect(x: 30, y: 40, width: 40, height: 20))
        XCTAssertEqual(editor.state.cropDraft, CGRect(x: 30, y: 40, width: 40, height: 20))
        let composed = editor.canvas.composedImage()
        XCTAssertEqual(composed?.width, 100, "a field edit only stages; nothing is cut")
    }

    func testTheSwapTurnsWidthByHeightIntoHeightByWidth() {
        let editor = Self.makeEditor()
        editor.state.selectCrop()
        editor.canvas.setCropWidth(40)
        editor.canvas.setCropHeight(20)

        editor.canvas.swapCropSize()

        XCTAssertEqual(editor.canvas.stagedCropRegion, CGRect(x: 40, y: 30, width: 20, height: 40))
    }

    // MARK: - The Image size readout (S3)

    func testTheImageSizeReadoutFollowsTheStagedRectangle() throws {
        XCTAssertEqual(
            EditorCropToolbar.imageSizeText(for: CGRect(x: 3, y: 4, width: 30, height: 40)),
            "Image size: 30 × 40 px")
        let editor = Self.makeEditor()
        editor.state.selectCrop()
        XCTAssertEqual(editor.state.cropDraft, CGRect(x: 0, y: 0, width: 100, height: 100))
        // A drag reshapes the staged rectangle; the readout's source follows.
        try drag(editor, from: CGPoint(x: 70, y: 40), to: CGPoint(x: 130, y: 120))
        XCTAssertEqual(editor.state.cropDraft, CGRect(x: 10, y: 20, width: 30, height: 40))
        editor.canvas.cancelCrop()
        XCTAssertNil(editor.state.cropDraft, "nothing staged once the crop is given up")
    }

    // MARK: - Cancel and Crop (S3)

    func testCancelLeavesCropModeLikeEscape() {
        let editor = Self.makeEditor()
        editor.state.selectCrop()
        editor.canvas.setCropWidth(40)

        editor.canvas.cancelCrop()

        XCTAssertFalse(editor.state.isCropMarked, "the mark goes back to the remembered tool")
        XCTAssertNil(editor.canvas.stagedCropRegion)
        XCTAssertNil(editor.canvas.croppedRegion)
        XCTAssertFalse(editor.state.historyAvailability.canUndo, "Cancel journals nothing")
        XCTAssertEqual(editor.canvas.composedImage()?.width, 100)
    }

    func testCropConfirmsLikeReturn() {
        let editor = Self.makeEditor()
        editor.state.selectCrop()
        editor.canvas.setCropWidth(40)

        editor.canvas.confirmCrop()

        XCTAssertFalse(editor.state.isCropMarked)
        XCTAssertEqual(editor.canvas.croppedRegion, CGRect(x: 30, y: 0, width: 40, height: 100))
        XCTAssertEqual(editor.canvas.composedImage()?.width, 40)
        XCTAssertEqual(editor.state.historyAvailability.undoTarget, "Crop", "one Crop step")
        editor.canvas.undo()
        XCTAssertNil(editor.canvas.croppedRegion)
        XCTAssertFalse(editor.state.historyAvailability.canUndo)
    }

    // MARK: - Revert to Original (S4)

    func testRevertToOriginalIsOneJournalStepAndKeepsCropMode() {
        let editor = Self.makeEditor()
        XCTAssertFalse(editor.state.cropCanRevert, "nothing to revert before a crop")
        editor.state.selectCrop()
        editor.canvas.setCropWidth(40)
        editor.canvas.confirmCrop()
        XCTAssertTrue(editor.state.cropCanRevert)
        editor.state.selectCrop()

        editor.canvas.revertCropToOriginal()

        XCTAssertNil(editor.canvas.croppedRegion, "the crop is gone")
        XCTAssertFalse(editor.state.cropCanRevert)
        XCTAssertTrue(editor.state.isCropMarked, "crop mode stays")
        XCTAssertEqual(editor.canvas.stagedCropRegion, CGRect(x: 0, y: 0, width: 100, height: 100),
                       "the whole picture is staged")
        XCTAssertEqual(editor.canvas.composedImage()?.width, 100)
        // One journal step: ⌘Z brings the crop back.
        editor.canvas.undo()
        XCTAssertEqual(editor.canvas.croppedRegion, CGRect(x: 30, y: 0, width: 40, height: 100))
        XCTAssertTrue(editor.state.cropCanRevert)
    }

    // MARK: - Snap to edges (S4, A4)

    /// "Snap to edges": with the checkbox on, or ⌘ held, a dragged edge
    /// snaps to the picture's thirds and edges; with neither it lands where
    /// the pointer put it.
    func testSnapToEdgesSnapsADraggedEdgeWhenOnOrWithCommand() throws {
        let editor = Self.makeEditor()
        // The whole picture's right edge (view x 250) dragged straight in to
        // view x 186 → pixel 68, 1.3 px from the 66.7 third (the reach is
        // 8 pt = 4 px at this fit).
        func dragRightEdge(flags: NSEvent.ModifierFlags = []) throws -> CGRect {
            editor.state.selectCrop()
            try drag(editor, from: CGPoint(x: 250, y: 100), to: CGPoint(x: 186, y: 100), flags: flags)
            let staged = try XCTUnwrap(editor.canvas.stagedCropRegion)
            editor.canvas.cancelCrop()
            return staged
        }

        XCTAssertEqual(try dragRightEdge().width, 68, "no snapping: the pointer decides")

        editor.state.cropSnapsToEdges = true
        XCTAssertEqual(try dragRightEdge().width, 100.0 * 2 / 3, accuracy: 0.001,
                       "the checkbox snaps the edge to the third")

        editor.state.cropSnapsToEdges = false
        XCTAssertEqual(try dragRightEdge(flags: .command).width, 100.0 * 2 / 3, accuracy: 0.001,
                       "holding ⌘ snaps it too")

        // A marquee's free corner snaps the same way: drawn from pixel
        // (10,10) to (31,59) — view (70,20)-(112,118) — its right side lands
        // on the 33.3 third; its bottom is out of every line's reach.
        editor.state.cropSnapsToEdges = true
        editor.state.selectCrop()
        try drag(editor, from: CGPoint(x: 70, y: 20), to: CGPoint(x: 112, y: 118))
        let marquee = try XCTUnwrap(editor.canvas.stagedCropRegion)
        XCTAssertEqual(marquee.maxX, 100.0 / 3, accuracy: 0.001)
        XCTAssertEqual(marquee.maxY, 59, accuracy: 0.001, "59 is 7 px from every line: unchanged")
    }

    // MARK: - The real editor wires the bar and the footer (S3/S4)

    func testWhileArmedTheEditorShowsTheCropToolbarAndTheFooter() throws {
        let content = CaptureEditorContent(
            image: Self.image(width: 300, height: 200), capture: .standard, redactionStyle: .blur)
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: content.preferredSize),
            styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.contentView = content
        content.layoutSubtreeIfNeeded()
        XCTAssertTrue(content.cropFooter.isHidden, "no footer while the crop is not armed")
        XCTAssertEqual(content.canvas.frame.minY, 0)

        content.chrome.rootView.onCrop()
        content.layoutSubtreeIfNeeded()

        XCTAssertTrue(content.state.isCropMarked)
        XCTAssertFalse(content.cropFooter.isHidden, "the footer shows while armed")
        XCTAssertEqual(content.cropFooter.frame.minY, 0, "docked at the bottom")
        XCTAssertGreaterThan(content.cropFooter.frame.height, 0)
        XCTAssertEqual(content.canvas.frame.minY, content.cropFooter.frame.maxY, "the canvas sits on the footer")
        XCTAssertEqual(content.chrome.frame.minY, content.canvas.frame.maxY, "the bar rides the canvas")
        XCTAssertEqual(EditorCropFooter.snapLabel, "Snap to edges")
        XCTAssertEqual(EditorCropFooter.snapHelp, "Hold Command ⌘ to enable snapping.")
        XCTAssertEqual(EditorCropFooter.revertLabel, "Revert to Original")

        // The bar's controls run the canvas commands.
        let bar = content.chrome.rootView
        bar.onCropWidth(120)
        XCTAssertEqual(content.canvas.stagedCropRegion?.width, 120)
        bar.onCropSwap()
        XCTAssertEqual(content.canvas.stagedCropRegion?.size, CGSize(width: 200, height: 120))
        bar.onCropHeight(100)
        XCTAssertEqual(content.canvas.stagedCropRegion?.height, 100)
        bar.onCropAspect(.square)
        XCTAssertEqual(content.state.cropAspect, .square)
        bar.onCropConfirm()
        XCTAssertFalse(content.state.isCropMarked)
        XCTAssertEqual(content.canvas.croppedRegion?.width, 100)
        content.layoutSubtreeIfNeeded()
        XCTAssertTrue(content.cropFooter.isHidden, "the footer leaves with the crop")
        XCTAssertEqual(content.canvas.frame.minY, 0)

        // Revert and Cancel from the bar and the footer.
        bar.onCrop()
        content.cropFooter.rootView.onRevert()
        XCTAssertNil(content.canvas.croppedRegion)
        XCTAssertTrue(content.state.isCropMarked)

        // Rotate Left and Flip Horizontal (A2) run the canvas's commands.
        bar.onCropRotate()
        XCTAssertEqual(content.canvas.composedImage()?.width, 200, "300 × 200 turned is 200 × 300")
        XCTAssertEqual(content.state.historyAvailability.undoTarget, "Rotate Left")
        bar.onCropFlip()
        XCTAssertEqual(content.state.historyAvailability.undoTarget, "Flip Horizontal")
        XCTAssertTrue(content.state.cropCanRevert)
        content.cropFooter.rootView.onRevert()
        XCTAssertEqual(content.canvas.composedImage()?.width, 300)
        XCTAssertFalse(content.state.cropCanRevert)
        XCTAssertEqual(EditorCropToolbar.rotateHelp, "Rotate Left")
        XCTAssertEqual(EditorCropToolbar.flipHelp, "Flip Horizontal")
        bar.onCropCancel()
        XCTAssertFalse(content.state.isCropMarked)
        withExtendedLifetime(window) {}
    }
}
