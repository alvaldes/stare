import AppKit
import CoreGraphics
import XCTest

@testable import Stare
import StareCore

/// editor-canvas-tools S5: "los cambios en background no se puden deshacer con
/// undo/redo que eso no debe ser". A background change is one step of the
/// editor's ONE journal: ⌘Z reverses it, ⇧⌘Z reapplies it, a slider drag or a
/// preset is a single step, and undoing back to the opened look leaves no
/// unsaved change.
@MainActor
final class EditorBackdropUndoTests: XCTestCase {
    private func makeEditor() -> (canvas: CaptureEditorCanvas, state: EditorState) {
        let context = CGContext(
            data: nil, width: 40, height: 30, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(gray: 0.5, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
        let canvas = CaptureEditorCanvas(image: context.makeImage()!)
        let state = EditorState()
        canvas.state = state
        return (canvas, state)
    }

    /// The backdrop observers publish one main-queue hop after the value
    /// lands; the journal hears of the change in that hop.
    private func settle() {
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    }

    func testABackgroundChangeUndoesAndRedoes() {
        let (canvas, state) = makeEditor()
        state.backdropPadding = 40
        settle()
        XCTAssertEqual(state.historyAvailability.undoTarget, "Background")

        canvas.undo()
        settle()
        XCTAssertEqual(state.backdropPadding, 0, "undo restores the padding it had")
        XCTAssertEqual(state.historyAvailability.redoTarget, "Background")

        canvas.redo()
        settle()
        XCTAssertEqual(state.backdropPadding, 40, "redo reapplies it")
    }

    func testASliderDragIsOneStep() {
        let (canvas, state) = makeEditor()
        state.isTuningBackdrop = true
        for padding in stride(from: 4, through: 64, by: 4) {
            state.backdropPadding = padding
            settle()
        }
        state.isTuningBackdrop = false
        settle()
        XCTAssertEqual(canvas.documentFingerprint().appliedSteps.count, 1, "the whole drag is one step")

        canvas.undo()
        settle()
        XCTAssertEqual(state.backdropPadding, 0, "one undo reverses the whole drag")
    }

    func testAPresetIsOneStepThatRestoresEveryDial() {
        let (canvas, state) = makeEditor()
        let style = CaptureBackdropStyle(
            background: CaptureBackdropBackground(kind: .gradient, index: 3),
            padding: 80, inset: 10, cornerRadius: 12, shadowStrength: 0.5)
        state.applyBackdropPreset(CaptureBackdropPreset(name: "Look", style: style))
        settle()
        XCTAssertEqual(canvas.documentFingerprint().appliedSteps.count, 1)

        canvas.undo()
        settle()
        XCTAssertEqual(state.backdropPadding, 0)
        XCTAssertEqual(state.backdropInset, 0)
        XCTAssertEqual(state.backdropCornerRadius, 0)
        XCTAssertEqual(state.backdropBackground, .none)
        XCTAssertFalse(state.backdropShadow)
    }

    func testUndoingBackToTheOpenedLookLeavesNoUnsavedChange() {
        let (canvas, state) = makeEditor()
        let opened = canvas.documentFingerprint()
        state.backdropPadding = 40
        settle()
        XCTAssertNotEqual(canvas.documentFingerprint(), opened)
        canvas.undo()
        settle()
        XCTAssertEqual(canvas.documentFingerprint(), opened)
    }

    func testANewBackgroundChangeAfterUndoForgetsTheRedo() {
        let (canvas, state) = makeEditor()
        state.backdropPadding = 40
        settle()
        canvas.undo()
        settle()
        state.backdropCornerRadius = 8
        settle()
        XCTAssertNil(state.historyAvailability.redoTarget)
        XCTAssertEqual(state.backdropPadding, 0, "the undone padding does not come back")
    }

    /// Cancelling a crop rolls back what the crop mode did, never a
    /// background change made while it was armed — and that change stays
    /// one undo away.
    func testCancellingACropKeepsABackgroundChangeMadeMeanwhile() {
        let (canvas, state) = makeEditor()
        state.selectCrop()
        settle()
        state.backdropPadding = 40
        settle()
        canvas.cancelCrop()
        settle()
        XCTAssertEqual(state.backdropPadding, 40, "the cancel keeps the background")
        canvas.undo()
        settle()
        XCTAssertEqual(state.backdropPadding, 0, "and it still undoes")
    }
}
