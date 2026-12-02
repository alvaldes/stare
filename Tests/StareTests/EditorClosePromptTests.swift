import AppKit
import StareCore
import UniformTypeIdentifiers
import XCTest

@testable import Stare

/// T3/S1 (odd/tasks/editor-redesign.md): "Cerrar no pierde trabajo."
///
/// Closing must stop throwing edits away. Today nothing knows whether an
/// editor holds unsaved edits, so Escape, ⌘W and the red button discard a
/// mark, a crop, a background pick or a pasted layer without a word. The
/// decided shape: the editor answers the value question "do I hold anything
/// the last Save (or Save As, or the opening) did not leave" — the applied
/// journal, the marks, the applied crop, the canvas layers and the backdrop
/// compared as ONE fingerprint, so undoing back to the opened state IS clean
/// again — and every close route (Escape without a selection, ⌘W through
/// `performClose`, the red button) asks the standard macOS sheet before it
/// closes. Save on that sheet runs the exact route ⌘S runs; a cancelled Save
/// As panel can never tear the edits away.
///
/// The sheet is never REALLY driven here: `presentClosePrompt` is the seam
/// (the same shape `presentSaveAsPanel` already has), answered synchronously
/// with one button, and its arguments carry the sheet's exact copy.
@MainActor
final class EditorClosePromptTests: XCTestCase {

    // MARK: - Harness

    private var tempRoots: [URL] = []

    override func tearDown() {
        for root in tempRoots {
            try? FileManager.default.removeItem(at: root)
        }
        tempRoots.removeAll()
        super.tearDown()
    }

    private func makeTempDir() -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("editor-close-prompt-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        tempRoots.append(root)
        return root
    }

    private func solid(_ width: Int, _ height: Int, red: CGFloat = 1, blue: CGFloat = 0) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(srgbRed: red, green: 0, blue: blue, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    /// A pen mark down the middle: the mark the dirty-state tests place on an
    /// otherwise pristine editor.
    private func mark() -> Stroke {
        Stroke(tool: .pen, ink: .red, points: [CGPoint(x: 16, y: 6), CGPoint(x: 24, y: 12)])
    }

    private func makeEditorWindow(
        image: CGImage,
        capture: CapturePreference = .standard,
        saveTarget: CaptureEditorSaveTarget = .capture,
        onCloseTail: @escaping () -> Void = {}
    ) -> CaptureEditorWindow {
        let window = CaptureEditorWindow(
            image: image, capture: capture, redactionStyle: .blur,
            onDeliver: nil, saveTarget: saveTarget, rewriteHistoryEntry: nil
        ) { _ in onCloseTail() }
        window.confineToPrimaryScreen()
        // One layout tick, so the canvas has the real frame the display
        // space fits into (the chrome tests' own idiom).
        window.contentView?.needsLayout = true
        window.contentView?.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        return window
    }

    private func escapeKey() throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: 0, context: nil,
            characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
            isARepeat: false, keyCode: 53))
    }

    private func mouse(
        _ type: NSEvent.EventType, at local: CGPoint,
        canvas: CaptureEditorCanvas, window: NSWindow
    ) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(
            with: type, location: canvas.convert(local, to: nil),
            modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
    }

    /// The staged crop is confirmed through the canvas's real event routes —
    /// the same drive the save-in-place tests run — so the confirmed crop is
    /// the journalled one, not a hand-planted value.
    private func stageAndConfirmCrop(_ window: CaptureEditorWindow) throws {
        let canvas = try XCTUnwrap(window.editorContent?.canvas)
        window.editorContent?.state.selectCrop()
        try XCTSkipUnless(
            canvas.bounds.width > 0 && canvas.bounds.height > 0,
            "no laid-out canvas to drive")
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        let space = EditorCropSpace.fitted(
            coverage: CGRect(x: 0, y: 0, width: canvas.image.width, height: canvas.image.height),
            inCanvas: canvas.bounds)
        let from = space.viewPoint(fromPixel: CGPoint(x: 12, y: 16))
        let to = space.viewPoint(fromPixel: CGPoint(x: 108, y: 64))
        canvas.mouseDown(with: try mouse(.leftMouseDown, at: from, canvas: canvas, window: window))
        canvas.mouseDragged(with: try mouse(.leftMouseDragged, at: to, canvas: canvas, window: window))
        canvas.mouseUp(with: try mouse(.leftMouseUp, at: to, canvas: canvas, window: window))
        XCTAssertTrue(canvas.showsCropHint, "the rectangle waits for Return")
        let returnKey = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: window.windowNumber, context: nil,
            characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))
        canvas.keyDown(with: returnKey)
        XCTAssertFalse(canvas.showsCropHint, "Return confirmed the crop")
    }

    /// One real pen drag over the picture (the pen is the editor's armed
    /// tool): the mark the drawing committed with, exactly as a hand would
    /// draw it — journalled like every real mark, so the undo tests undo
    /// what this drew. Returns the space the mark was driven in, so the
    /// selection test can click the ink at the same view point.
    @discardableResult
    private func drawMark(_ window: CaptureEditorWindow) throws -> EditorCropSpace {
        let canvas = try XCTUnwrap(window.editorContent?.canvas)
        let space = EditorCropSpace.fitted(
            coverage: CGRect(x: 0, y: 0, width: canvas.image.width, height: canvas.image.height),
            inCanvas: canvas.bounds)
        let from = space.viewPoint(fromPixel: CGPoint(x: 16, y: 6))
        let to = space.viewPoint(fromPixel: CGPoint(x: 24, y: 12))
        canvas.mouseDown(with: try mouse(.leftMouseDown, at: from, canvas: canvas, window: window))
        canvas.mouseDragged(with: try mouse(.leftMouseDragged, at: to, canvas: canvas, window: window))
        canvas.mouseUp(with: try mouse(.leftMouseUp, at: to, canvas: canvas, window: window))
        return space
    }

    // MARK: - S1: a fresh editor is clean; each kind of edit dirties it

    func testAFreshEditorOpensClean() throws {
        var tail = 0
        let window = makeEditorWindow(image: solid(40, 20)) { tail += 1 }
        defer { window.close() }
        let content = try XCTUnwrap(window.editorContent)

        XCTAssertFalse(content.hasUnsavedEdits, "S1: a just-opened editor holds nothing unsaved")
        XCTAssertFalse(window.isDocumentEdited, "S1: no dot on a clean editor")
        XCTAssertEqual(window.title, "Edit Capture", "S1: the opened title, nothing appended")
        XCTAssertEqual(tail, 0, "the window was never closed")
    }

    func testAMarkMakesTheEditorEdited() throws {
        let window = makeEditorWindow(image: solid(40, 20))
        defer { window.close() }
        let content = try XCTUnwrap(window.editorContent)
        content.canvas.seedMarks([mark()])

        XCTAssertTrue(content.hasUnsavedEdits, "S1: a mark is an unsaved edit")
        XCTAssertTrue(window.isDocumentEdited, "S1: the red button shows its dot")
        XCTAssertEqual(window.title, "Edit Capture — Edited")
    }

    func testACropMakesTheEditorEditedAndUndoingItIsCleanAgain() throws {
        var tail = 0
        let window = makeEditorWindow(image: solid(120, 80)) { tail += 1 }
        defer { window.close() }
        let content = try XCTUnwrap(window.editorContent)

        try stageAndConfirmCrop(window)
        XCTAssertTrue(content.hasUnsavedEdits, "S1: a confirmed crop is an unsaved edit")
        XCTAssertTrue(window.isDocumentEdited)
        XCTAssertEqual(window.title, "Edit Capture — Edited")

        content.canvas.undo()
        XCTAssertFalse(
            content.hasUnsavedEdits,
            "S1: undoing back to the opened state IS clean again — never a counter")
        XCTAssertFalse(window.isDocumentEdited)
        XCTAssertEqual(window.title, "Edit Capture")
        XCTAssertEqual(tail, 0)
    }

    func testABackgroundChangeMakesTheEditorEdited() throws {
        let window = makeEditorWindow(image: solid(40, 20))
        defer { window.close() }
        let content = try XCTUnwrap(window.editorContent)

        content.state.backdropCornerRadius = 24
        // The knob's publish is deferred one main-queue turn (the @Published
        // emission rides the assignment): pump, then judge.
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertTrue(content.hasUnsavedEdits, "S1: a background change is an unsaved edit")
        XCTAssertTrue(window.isDocumentEdited)
        XCTAssertEqual(window.title, "Edit Capture — Edited")
    }

    func testAPastedLayerMakesTheEditorEdited() throws {
        let window = makeEditorWindow(image: solid(40, 20))
        defer { window.close() }
        let content = try XCTUnwrap(window.editorContent)

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.declareTypes([.tiff], owner: nil)
        let rep = NSBitmapImageRep(cgImage: solid(12, 9, red: 0, blue: 1))
        XCTAssertTrue(pasteboard.setData(rep.tiffRepresentation, forType: .tiff))
        content.canvas.pasteFromClipboard()
        XCTAssertEqual(content.canvas.canvasLayers.count, 1, "the paste landed")

        XCTAssertTrue(content.hasUnsavedEdits, "S1: a pasted layer is an unsaved edit")
        XCTAssertTrue(window.isDocumentEdited)
        XCTAssertEqual(window.title, "Edit Capture — Edited")
    }

    func testUndoingAMarkBackToTheOpenedStateIsCleanAgain() throws {
        let window = makeEditorWindow(image: solid(40, 20))
        defer { window.close() }
        let content = try XCTUnwrap(window.editorContent)
        try drawMark(window)
        XCTAssertTrue(content.hasUnsavedEdits, "precondition: the mark made it dirty")

        content.canvas.undo()
        XCTAssertFalse(content.hasUnsavedEdits, "S1: the opened state is clean again")
        XCTAssertFalse(window.isDocumentEdited)
        XCTAssertEqual(window.title, "Edit Capture")
    }

    // MARK: - S1: clean closing — directly, exactly once, no sheet

    func testAWindowWithoutChangesClosesDirectlyThroughTheCloseTailOnPerformClose() throws {
        var tail = 0
        let window = makeEditorWindow(image: solid(40, 20)) { tail += 1 }
        let content = try XCTUnwrap(window.editorContent)
        var prompts: [EditorClosePrompt] = []
        content.presentClosePrompt = { prompts.append($0); return .cancel }

        window.performClose(nil)

        XCTAssertEqual(tail, 1, "S1: without changes the red button closes without asking")
        XCTAssertEqual(prompts.count, 0, "no sheet for a clean window")
        XCTAssertFalse(window.isVisible, "the window is gone")
    }

    func testAWindowWithoutChangesClosesDirectlyOnEscape() throws {
        var tail = 0
        let window = makeEditorWindow(image: solid(40, 20)) { tail += 1 }
        let content = try XCTUnwrap(window.editorContent)
        var prompts: [EditorClosePrompt] = []
        content.presentClosePrompt = { prompts.append($0); return .cancel }

        content.canvas.keyDown(with: try escapeKey())

        XCTAssertEqual(tail, 1, "S1: without changes Escape closes without asking")
        XCTAssertEqual(prompts.count, 0, "no sheet for a clean window")
        XCTAssertFalse(window.isVisible, "the window is gone")
    }

    // MARK: - S1: with changes, every close route asks first and does not close

    func testAnEditedEditorAsksBeforeClosingOnPerformClose() throws {
        var tail = 0
        let window = makeEditorWindow(image: solid(40, 20)) { tail += 1 }
        let content = try XCTUnwrap(window.editorContent)
        content.canvas.seedMarks([mark()])
        var prompts: [EditorClosePrompt] = []
        content.presentClosePrompt = { prompts.append($0); return .cancel }

        window.performClose(nil)

        XCTAssertEqual(prompts.count, 1, "S1: the red button asks with unsaved changes")
        XCTAssertEqual(tail, 0, "the window did not close")
        XCTAssertTrue(content.hasUnsavedEdits, "the edits still stand")
    }

    func testAnEditedEditorAsksBeforeClosingOnEscape() throws {
        var tail = 0
        let window = makeEditorWindow(image: solid(40, 20)) { tail += 1 }
        let content = try XCTUnwrap(window.editorContent)
        content.canvas.seedMarks([mark()])
        var prompts: [EditorClosePrompt] = []
        content.presentClosePrompt = { prompts.append($0); return .cancel }

        content.canvas.keyDown(with: try escapeKey())

        XCTAssertEqual(prompts.count, 1, "S1: Escape without a selection asks with unsaved changes")
        XCTAssertEqual(tail, 0, "the window did not close")
        XCTAssertTrue(content.hasUnsavedEdits, "the edits still stand")
    }

    /// The sheet's copy is exact by contract: the title names the file the
    /// save route would write, with the typographic quotes; the detail is
    /// the loss; the three buttons are Save, Don't Save, Cancel in order,
    /// Save the default.
    func testTheCloseSheetCarriesTheExactCopyAndButtonOrder() throws {
        let dir = makeTempDir()
        let url = dir.appendingPathComponent("editor-close-prompt.png")
        let window = makeEditorWindow(image: solid(40, 20), saveTarget: .storedFile(url))
        defer { window.close() }
        let content = try XCTUnwrap(window.editorContent)
        content.canvas.seedMarks([mark()])
        var prompts: [EditorClosePrompt] = []
        content.presentClosePrompt = { prompts.append($0); return .cancel }

        window.performClose(nil)

        let prompt = try XCTUnwrap(prompts.first, "the sheet was asked")
        XCTAssertEqual(
            prompt.title, "Save the changes to “editor-close-prompt.png”?",
            "S1: the exact sheet title, typographic quotes included")
        XCTAssertEqual(
            prompt.detail, "If you don't save, your marks are lost.",
            "S1: the exact detail line")
        XCTAssertEqual(
            prompt.buttons, ["Save", "Don't Save", "Cancel"],
            "S1: the three buttons, in order, Save first (the default)")
    }

    /// The sheet names a capture-backed editor by the ONE template name the
    /// folder save and the Save As panel render — the same name a Save (or
    /// a Save As confirm) would write the file under.
    func testTheSheetNamesAFolderBackedCaptureByItsTemplateName() throws {
        var preference = CapturePreference(format: .png, destination: .clipboard)
        preference.fileNameTemplate = "{app}"
        let window = makeEditorWindow(image: solid(40, 20), capture: preference, saveTarget: .capture)
        defer { window.close() }
        let content = try XCTUnwrap(window.editorContent)
        content.canvas.fileNameContext = CaptureEditorIdentity(app: "Xcode", displayName: nil)
        content.canvas.seedMarks([mark()])
        var prompts: [EditorClosePrompt] = []
        content.presentClosePrompt = { prompts.append($0); return .cancel }

        window.performClose(nil)

        let prompt = try XCTUnwrap(prompts.first, "the sheet was asked")
        XCTAssertEqual(
            prompt.title, "Save the changes to “Xcode.png”?",
            "the sheet names the capture by its template name")
    }

    // MARK: - S1: Save — the exact ⌘S route, and only a write closes

    func testChoosingSaveWritesThroughTheSaveRouteThenCloses() throws {
        let dir = makeTempDir()
        let url = dir.appendingPathComponent("editor-close-prompt.png")
        try CaptureFile.data(for: solid(40, 20, red: 0, blue: 1), format: .png)!.write(to: url)
        let before = try Data(contentsOf: url)
        var tail = 0
        let window = makeEditorWindow(image: solid(40, 20), saveTarget: .storedFile(url)) { tail += 1 }
        let content = try XCTUnwrap(window.editorContent)
        content.canvas.seedMarks([mark()])
        var prompts: [EditorClosePrompt] = []
        content.presentClosePrompt = { prompts.append($0); return .save }
        var saveAsPanelAsked = 0
        content.presentSaveAsPanel = { _ in saveAsPanelAsked += 1 }

        window.performClose(nil)

        XCTAssertEqual(prompts.count, 1, "the sheet was asked")
        XCTAssertEqual(tail, 1, "S1: Save, once it wrote, closes the window")
        XCTAssertFalse(window.isVisible)
        XCTAssertEqual(saveAsPanelAsked, 0, "the stored file needs no Save As panel")
        XCTAssertNotEqual(
            try Data(contentsOf: url), before,
            "S1: the sheet's Save overwrote the opened file")
        XCTAssertFalse(content.hasUnsavedEdits, "what was written is the saved state now")
        XCTAssertEqual(window.title, "Edit Capture", "the dot's title cleared with the save")
    }

    func testChoosingSaveThatNeedsTheSaveAsPanelLeavesTheWindowOpen() throws {
        var tail = 0
        // A clipboard destination has nothing on disk to overwrite — the
        // Save route's honest fallback is the Save As panel.
        var preference = CapturePreference(format: .png, destination: .clipboard)
        preference.fileNameTemplate = "{app}"
        let window = makeEditorWindow(image: solid(40, 20), capture: preference, saveTarget: .capture) { tail += 1 }
        defer { window.close() }
        let content = try XCTUnwrap(window.editorContent)
        content.canvas.seedMarks([mark()])
        var prompts: [EditorClosePrompt] = []
        content.presentClosePrompt = { prompts.append($0); return .save }
        var saveAsAsked: [CapturePreference] = []
        content.presentSaveAsPanel = { saveAsAsked.append($0) }

        window.performClose(nil)

        XCTAssertEqual(prompts.count, 1, "the sheet was asked")
        XCTAssertEqual(
            saveAsAsked.count, 1,
            "S1: the Save route asked for the Save As panel (nothing to overwrite)")
        XCTAssertEqual(tail, 0, "S1: with the Save As panel up (or cancelled), the window does NOT close")
        XCTAssertTrue(content.hasUnsavedEdits, "nothing was written: the editor stays dirty")
    }

    // MARK: - S1: Don't Save and Cancel

    func testChoosingDontSaveClosesWithoutWriting() throws {
        let dir = makeTempDir()
        let url = dir.appendingPathComponent("editor-close-prompt.png")
        try CaptureFile.data(for: solid(40, 20, red: 0, blue: 1), format: .png)!.write(to: url)
        let before = try Data(contentsOf: url)
        var tail = 0
        let window = makeEditorWindow(image: solid(40, 20), saveTarget: .storedFile(url)) { tail += 1 }
        let content = try XCTUnwrap(window.editorContent)
        content.canvas.seedMarks([mark()])
        var prompts: [EditorClosePrompt] = []
        content.presentClosePrompt = { prompts.append($0); return .dontSave }

        window.performClose(nil)

        XCTAssertEqual(prompts.count, 1)
        XCTAssertEqual(tail, 1, "S1: Don't Save closes the window")
        XCTAssertFalse(window.isVisible)
        XCTAssertEqual(try Data(contentsOf: url), before, "S1: Don't Save writes nothing")
    }

    func testChoosingCancelKeepsTheEditorOpenAndDirty() throws {
        var tail = 0
        let window = makeEditorWindow(image: solid(40, 20), saveTarget: .capture) { tail += 1 }
        defer { window.close() }
        let content = try XCTUnwrap(window.editorContent)
        content.canvas.seedMarks([mark()])
        var prompts: [EditorClosePrompt] = []
        content.presentClosePrompt = { prompts.append($0); return .cancel }

        window.performClose(nil)

        XCTAssertEqual(prompts.count, 1)
        XCTAssertEqual(tail, 0, "S1: Cancel closes nothing")
        XCTAssertTrue(content.hasUnsavedEdits, "S1: the edits stand, still dirty")
        XCTAssertTrue(window.isDocumentEdited, "the dot stays")
        XCTAssertEqual(window.title, "Edit Capture — Edited")
    }

    // MARK: - S1: Escape with a mark selected only clears the selection

    func testEscapeWithAMarkSelectedOnlyClearsTheSelectionFirst() throws {
        var tail = 0
        let window = makeEditorWindow(image: solid(40, 20)) { tail += 1 }
        defer { window.close() }
        let content = try XCTUnwrap(window.editorContent)
        let space = try drawMark(window)
        var prompts: [EditorClosePrompt] = []
        content.presentClosePrompt = { prompts.append($0); return .cancel }

        // Select the mark: the select tool, one click on the drawn mark —
        // at the same view point the drag's own space records the ink in,
        // the way a hand would click it (no drag, so the transform never
        // commits).
        content.state.tool = .select
        let canvas = content.canvas
        let onMark = space.viewPoint(fromPixel: CGPoint(x: 16, y: 6))
        canvas.mouseDown(with: try mouse(.leftMouseDown, at: onMark, canvas: canvas, window: window))
        XCTAssertTrue(content.hasUnsavedEdits, "precondition: the mark the selection rests on is dirty")

        canvas.keyDown(with: try escapeKey())
        XCTAssertEqual(
            tail, 0, "S1: Escape with a mark selected does not become a close request")
        XCTAssertEqual(prompts.count, 0)

        // The first Escape gave the selection up: the next Escape is a close
        // request, which is the proof the deselect really happened.
        canvas.keyDown(with: try escapeKey())
        XCTAssertEqual(prompts.count, 1, "the selection was cleared: the next Escape asks")
        XCTAssertEqual(tail, 0, "the sheet holds the window open")
    }

    // MARK: - S1: a successful save makes the editor clean again

    func testASaveMakesTheEditorCleanAgain() throws {
        let dir = makeTempDir()
        let url = dir.appendingPathComponent("editor-close-prompt.png")
        try CaptureFile.data(for: solid(40, 20, red: 0, blue: 1), format: .png)!.write(to: url)
        let window = makeEditorWindow(image: solid(40, 20), saveTarget: .storedFile(url))
        defer { window.close() }
        let content = try XCTUnwrap(window.editorContent)
        content.canvas.seedMarks([mark()])
        XCTAssertTrue(content.hasUnsavedEdits, "precondition: the mark made it dirty")

        XCTAssertEqual(content.saveInPlace(), .savedOverFile(url))
        XCTAssertFalse(content.hasUnsavedEdits, "S1: the save is the new saved state")
        XCTAssertFalse(window.isDocumentEdited, "the dot clears")
        XCTAssertEqual(window.title, "Edit Capture", "the title clears")
    }
}
