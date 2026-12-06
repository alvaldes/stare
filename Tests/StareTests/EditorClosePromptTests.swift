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

    /// The eraser's drive (blocker F1's tests): the eraser armed (set the
    /// state's tool before calling), one press–drag–lift over the drawn
    /// mark's ink — the same real event chain `drawMark` runs, pointed at
    /// the ink the mark lays down, so the erasure goes through the canvas's
    /// real erase routes like a hand would.
    private func eraseMark(_ window: CaptureEditorWindow) throws {
        let canvas = try XCTUnwrap(window.editorContent?.canvas)
        let space = EditorCropSpace.fitted(
            coverage: CGRect(x: 0, y: 0, width: canvas.image.width, height: canvas.image.height),
            inCanvas: canvas.bounds)
        let onInk = space.viewPoint(fromPixel: CGPoint(x: 16, y: 6))
        canvas.mouseDown(with: try mouse(.leftMouseDown, at: onInk, canvas: canvas, window: window))
        canvas.mouseDragged(with: try mouse(.leftMouseDragged, at: onInk, canvas: canvas, window: window))
        canvas.mouseUp(with: try mouse(.leftMouseUp, at: onInk, canvas: canvas, window: window))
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

    // MARK: - Blocker F1: the eraser must be visible to the dirty tracking

    /// An erasure of a SAVED mark changes the rendered document without a
    /// journal step. The fingerprint has to learn about it exactly the way
    /// every other mutation site publishes, so the close gate asks — and a
    /// close route can never throw an erasure away silently.
    func testErasingASavedMarkIsAnUnsavedEdit() throws {
        let dir = makeTempDir()
        let url = dir.appendingPathComponent("editor-close-prompt.png")
        try CaptureFile.data(for: solid(40, 20, red: 0, blue: 1), format: .png)!.write(to: url)
        let window = makeEditorWindow(image: solid(40, 20), saveTarget: .storedFile(url))
        defer { window.close() }
        let content = try XCTUnwrap(window.editorContent)
        try drawMark(window)
        XCTAssertTrue(content.hasUnsavedEdits, "precondition: the mark made it dirty")
        XCTAssertEqual(content.saveInPlace(), .savedOverFile(url))
        XCTAssertFalse(
            content.hasUnsavedEdits, "precondition: the save is the saved state again")
        XCTAssertFalse(window.isDocumentEdited, "precondition: the dot is off")
        let afterSave = try Data(contentsOf: url)

        content.state.tool = .eraser
        try eraseMark(window)

        XCTAssertTrue(
            content.hasUnsavedEdits,
            "S1: erasing a saved mark is an unsaved edit — no journal step, real pixels lost")
        XCTAssertTrue(window.isDocumentEdited, "S1: the dot shows after an erasure")
        XCTAssertEqual(window.title, "Edit Capture — Edited", "S1: the title follows the erasure")
        XCTAssertEqual(
            try Data(contentsOf: url), afterSave,
            "S1: the file on disk still holds exactly what was saved — the erasure lives only in the editor")
    }

    func testEscapeAfterErasingASavedMarkAsksFirst() throws {
        let dir = makeTempDir()
        let url = dir.appendingPathComponent("editor-close-prompt.png")
        try CaptureFile.data(for: solid(40, 20, red: 0, blue: 1), format: .png)!.write(to: url)
        var tail = 0
        let window = makeEditorWindow(image: solid(40, 20), saveTarget: .storedFile(url)) { tail += 1 }
        defer { window.close() }
        let content = try XCTUnwrap(window.editorContent)
        try drawMark(window)
        XCTAssertEqual(content.saveInPlace(), .savedOverFile(url))
        XCTAssertFalse(content.hasUnsavedEdits, "precondition: the save made it clean")

        content.state.tool = .eraser
        try eraseMark(window)
        var prompts: [EditorClosePrompt] = []
        content.presentClosePrompt = { prompts.append($0); return .cancel }

        content.canvas.keyDown(with: try escapeKey())

        XCTAssertEqual(
            prompts.count, 1,
            "S1: Escape after an erasure asks before throwing the erased mark away")
        XCTAssertEqual(tail, 0, "S1: the window did not close under the erasure")
        XCTAssertTrue(content.hasUnsavedEdits, "S1: the erased-and-lost mark still stands until the user answers")
    }

    /// S1 is a per-window answer: one window's dirty state and one window's
    /// sheet are never shared or borrowed — closing the clean one must not
    /// present the dirty one's sheet, and closing the dirty one must not
    /// touch the clean one's close seam.
    func testTwoWindowsKeepTheirOwnDirtyStateAndOwnSheet() throws {
        var tailClean = 0
        var tailDirty = 0
        let clean = makeEditorWindow(image: solid(40, 20)) { tailClean += 1 }
        defer { clean.close() }
        let dirty = makeEditorWindow(image: solid(40, 20)) { tailDirty += 1 }
        defer { dirty.close() }
        let cleanContent = try XCTUnwrap(clean.editorContent)
        let dirtyContent = try XCTUnwrap(dirty.editorContent)
        dirtyContent.canvas.seedMarks([mark()])
        var promptsClean: [EditorClosePrompt] = []
        var promptsDirty: [EditorClosePrompt] = []
        cleanContent.presentClosePrompt = { promptsClean.append($0); return .cancel }
        dirtyContent.presentClosePrompt = { promptsDirty.append($0); return .cancel }

        XCTAssertTrue(dirtyContent.hasUnsavedEdits, "the mark dirtied its own window only")
        XCTAssertFalse(cleanContent.hasUnsavedEdits, "the other window stayed clean")

        clean.performClose(nil)
        XCTAssertEqual(
            tailClean, 1, "S1: the clean window closed directly, without a sheet of its own")
        XCTAssertEqual(promptsClean.count, 0, "no sheet was presented for the clean window")
        XCTAssertEqual(
            promptsDirty.count, 0,
            "S1: the clean window's close never borrowed the dirty window's sheet")
        XCTAssertTrue(
            dirtyContent.hasUnsavedEdits,
            "S1: the dirty window's dirty state survived the other window's close untouched")

        dirty.performClose(nil)
        XCTAssertEqual(
            promptsDirty.count, 1, "S1: the dirty window asks with its OWN sheet")
        XCTAssertEqual(
            promptsClean.count, 0, "S1: the clean window's close seam was never touched")
        XCTAssertEqual(tailDirty, 0, "S1: Cancel keeps the dirty window's work and its window")
        XCTAssertTrue(dirtyContent.hasUnsavedEdits, "S1: the dirty window's work still stands")
    }

    // MARK: - A4: one close ask at a time

    /// A second ⌘W while the close sheet is already up re-enters
    /// `requestClose`, which must not queue a second prompt: the ask that
    /// re-enters while one is presented is silently declined (A4).
    func testASecondCloseWhileTheSheetIsUpAsksOnlyOnce() throws {
        var tail = 0
        let window = makeEditorWindow(image: solid(40, 20)) { tail += 1 }
        defer { window.close() }
        let content = try XCTUnwrap(window.editorContent)
        content.canvas.seedMarks([mark()])
        var prompts: [EditorClosePrompt] = []
        var reentered = false
        content.presentClosePrompt = { prompt in
            prompts.append(prompt)
            if !reentered {
                reentered = true
                // A ⌘W arriving while the sheet presented by the first one
                // is still up.
                window.performClose(nil)
            }
            return .cancel
        }

        window.performClose(nil)

        XCTAssertEqual(
            prompts.count, 1,
            "A4: the ⌘W that arrived while the sheet was up queued no second prompt")
        XCTAssertEqual(tail, 0, "A4: Cancel — twice landed or once — closed nothing")
        XCTAssertTrue(content.hasUnsavedEdits, "A4: the work still stands")
    }

    // MARK: - A3: the sheet's name is the write's name

    /// The sheet renders its name at prompt time; the save that follows used
    /// to render it again at write time (A3), so a template with time (the
    /// legacy name has seconds!) could name a file the save never wrote
    /// across the boundary. The close gate now freezes the name: the write
    /// follows the sheet, whatever the clock does between them.
    func testTheSaveFollowsTheNameTheSheetPromised() throws {
        let dir = makeTempDir()
        let folder = dir.appendingPathComponent("captures")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // No template: the legacy name, whose seconds make every later
        // instant render a different name.
        var preference = CapturePreference(format: .png, destination: .folder(path: folder.path))
        preference.fileNameTemplate = ""
        let window = makeEditorWindow(image: solid(40, 20), capture: preference, saveTarget: .capture)
        defer { window.close() }
        let content = try XCTUnwrap(window.editorContent)
        content.canvas.seedMarks([mark()])
        // The sheet's name, rendered by the prompt's clock...
        let early = Date(timeIntervalSinceReferenceDate: 740_000_000)
        let earlyName = CaptureEditorCanvas.savePanelFileName(
            preference: preference, at: early)
        let late = early.addingTimeInterval(61)
        let lateName = CaptureEditorCanvas.savePanelFileName(
            preference: preference, at: late)
        XCTAssertNotEqual(earlyName, lateName, "the boundary names two files apart")
        content.closePromptClock = { early }
        var promptTitle: String?
        content.presentClosePrompt = { prompt in
            promptTitle = prompt.title
            // ...then the minute boundary passes before the user answers.
            content.closePromptClock = { late }
            return .save
        }

        window.performClose(nil)

        XCTAssertEqual(
            promptTitle, "Save the changes to “\(earlyName)”?",
            "A3: the sheet named the file its own clock rendered")
        XCTAssertEqual(
            try FileManager.default.contentsOfDirectory(atPath: folder.path),
            [earlyName],
            "A3: Save wrote exactly the file the sheet named, not the wall clock's re-render")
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

    /// The bar's own close button is a fifth road in, and the owner found it
    /// closing an edited editor without a word while ⌘W asked: it must run
    /// the ONE gate too.
    func testAnEditedEditorAsksBeforeClosingFromTheBarsCloseButton() throws {
        var tail = 0
        let window = makeEditorWindow(image: solid(40, 20)) { tail += 1 }
        let content = try XCTUnwrap(window.editorContent)
        content.canvas.seedMarks([mark()])
        var prompts: [EditorClosePrompt] = []
        content.presentClosePrompt = { prompts.append($0); return .cancel }

        content.chrome.rootView.onClose()

        XCTAssertEqual(prompts.count, 1, "the bar's close button asks with unsaved changes")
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

    // MARK: - A5 (S1 extended by the owner: "si sumalo"): the quit road —
    // MARK: ⌘Q asks, it does not discard

    // ⌘Q is the FOURTH road out of the window, and it runs the same ask:
    // the delegate's applicationShouldTerminate never answered for unsaved
    // work — it threw the whole app's edits away silently. The decided
    // shape: the walk lists the dirty editors and, ONE WINDOW AT A TIME,
    // presents the SAME ONE sheet the close roads present, resolved
    // WITHOUT closing the window (the quit resolves in place so a
    // cancelled quit never shows a remnant it half-discarded). Cancel — or
    // a Save whose write never landed — keeps the app alive; a fully
    // resolved walk lets the termination proceed; a clean window and a
    // clean app terminate with zero prompts, because quitting must never
    // ask about work that does not exist.

    /// The delegate the quit tests drive: the delegate TYPE alone, as the
    /// app would build it at launch — `applicationDidFinishLaunching` never
    /// runs here (no menu, no hotkeys, no overlay) — with BOTH seams
    /// pointed at witnesses, so `applicationShouldTerminate(NSApp)` is
    /// driven directly and its answer reads without a real quit: the
    /// window list the walk asks, and the reply the walk resolves the
    /// termination with (true — the app may die; false — it stays alive).
    private func makeQuitDelegate(
        windows: [CaptureEditorWindow]
    ) -> (delegate: AppDelegate, replies: () -> [Bool]) {
        let delegate = AppDelegate()
        delegate.quitEditorWindows = { windows }
        var replies: [Bool] = []
        delegate.quitReply = { replies.append($0) }
        return (delegate, { replies })
    }

    func testAQuitWithADirtyEditorAsksOnceAndCancelKeepsTheAppAlive() throws {
        let dir = makeTempDir()
        let url = dir.appendingPathComponent("editor-close-prompt.png")
        try CaptureFile.data(for: solid(40, 20, red: 0, blue: 1), format: .png)!.write(to: url)
        let before = try Data(contentsOf: url)
        var tail = 0
        let window = makeEditorWindow(image: solid(40, 20), saveTarget: .storedFile(url)) { tail += 1 }
        defer { window.close() }
        let content = try XCTUnwrap(window.editorContent)
        content.canvas.seedMarks([mark()])
        XCTAssertTrue(content.hasUnsavedEdits, "precondition: the quit is about work that exists")
        let (delegate, replies) = makeQuitDelegate(windows: [window])
        var prompts: [EditorClosePrompt] = []
        content.presentClosePrompt = { prompts.append($0); return .cancel }

        let answer = delegate.applicationShouldTerminate(NSApp)

        XCTAssertEqual(
            answer, .terminateLater,
            "S1+⌘Q: a dirty editor holds the termination open — the app must not die before the answer is in")
        XCTAssertEqual(prompts.count, 1, "the quit presents the SAME ONE sheet the close roads present")
        XCTAssertEqual(replies(), [false], "Cancel answers the termination away: the app stays alive")
        XCTAssertEqual(tail, 0, "the quit resolves IN PLACE — it never tears a window down to ask another")
        XCTAssertTrue(content.hasUnsavedEdits, "S1+⌘Q: Cancel leaves the marks standing in the editor")
        XCTAssertEqual(try Data(contentsOf: url), before, "S1+⌘Q: Cancel leaves the file on disk exactly as it was")
    }

    func testAQuitAnsweredDontSaveTerminatesAndLeavesTheFileUntouched() throws {
        let dir = makeTempDir()
        let url = dir.appendingPathComponent("editor-close-prompt.png")
        try CaptureFile.data(for: solid(40, 20, red: 0, blue: 1), format: .png)!.write(to: url)
        let before = try Data(contentsOf: url)
        var tail = 0
        let window = makeEditorWindow(image: solid(40, 20), saveTarget: .storedFile(url)) { tail += 1 }
        defer { window.close() }
        let content = try XCTUnwrap(window.editorContent)
        content.canvas.seedMarks([mark()])
        let (delegate, replies) = makeQuitDelegate(windows: [window])
        var prompts: [EditorClosePrompt] = []
        content.presentClosePrompt = { prompts.append($0); return .dontSave }

        let answer = delegate.applicationShouldTerminate(NSApp)

        XCTAssertEqual(answer, .terminateLater, "the answers hold the termination until they are in")
        XCTAssertEqual(prompts.count, 1)
        XCTAssertEqual(replies(), [true], "an explicitly discarded document is resolved: the termination proceeds")
        XCTAssertEqual(try Data(contentsOf: url), before, "S1+⌘Q: Don't Save writes nothing")
        XCTAssertEqual(tail, 0, "the quit never closes the window under the walk")
    }

    func testAQuitAnsweredSaveTerminatesAfterTheSaveLands() throws {
        let dir = makeTempDir()
        let url = dir.appendingPathComponent("editor-close-prompt.png")
        try CaptureFile.data(for: solid(40, 20, red: 0, blue: 1), format: .png)!.write(to: url)
        let before = try Data(contentsOf: url)
        var tail = 0
        let window = makeEditorWindow(image: solid(40, 20), saveTarget: .storedFile(url)) { tail += 1 }
        defer { window.close() }
        let content = try XCTUnwrap(window.editorContent)
        content.canvas.seedMarks([mark()])
        let (delegate, replies) = makeQuitDelegate(windows: [window])
        var prompts: [EditorClosePrompt] = []
        content.presentClosePrompt = { prompts.append($0); return .save }

        let answer = delegate.applicationShouldTerminate(NSApp)

        XCTAssertEqual(answer, .terminateLater, "the answers hold the termination until they are in")
        XCTAssertEqual(prompts.count, 1)
        XCTAssertEqual(replies(), [true], "the save landed: the termination proceeds")
        XCTAssertNotEqual(
            try Data(contentsOf: url), before,
            "S1+⌘Q: the sheet's Save wrote the marks through the exact ⌘S route")
        XCTAssertFalse(content.hasUnsavedEdits, "what was written is the saved state now")
        XCTAssertEqual(tail, 0, "the quit never closes the window under the walk")
    }

    func testAQuitWithACleanEditorTerminatesWithZeroPrompts() throws {
        var tail = 0
        let window = makeEditorWindow(image: solid(40, 20)) { tail += 1 }
        defer { window.close() }
        let content = try XCTUnwrap(window.editorContent)
        XCTAssertFalse(content.hasUnsavedEdits, "precondition: the window is clean")
        var prompts: [EditorClosePrompt] = []
        content.presentClosePrompt = { prompts.append($0); return .cancel }
        let (delegate, replies) = makeQuitDelegate(windows: [window])

        let answer = delegate.applicationShouldTerminate(NSApp)

        XCTAssertEqual(
            answer, .terminateNow,
            "S1+⌘Q: quitting must never ask about work that does not exist")
        XCTAssertEqual(prompts.count, 0, "a clean editor gets no sheet of its own")
        XCTAssertEqual(replies(), [], "no ask stood, so no reply had to hold the app back")
    }

    func testAQuitWithNoEditorWindowAtAllTerminatesWithZeroPrompts() throws {
        let (delegate, replies) = makeQuitDelegate(windows: [])

        let answer = delegate.applicationShouldTerminate(NSApp)

        XCTAssertEqual(answer, .terminateNow, "no editor, no work, no ask — the app just quits")
        XCTAssertEqual(replies(), [])
    }

    func testAQuitWithTwoDirtyEditorsAsksBothInOrderBeforeTerminationResolves() throws {
        let dir = makeTempDir()
        let first = dir.appendingPathComponent("first.png")
        let second = dir.appendingPathComponent("second.png")
        try CaptureFile.data(for: solid(40, 20, red: 0, blue: 1), format: .png)!.write(to: first)
        try CaptureFile.data(for: solid(40, 20, red: 0, blue: 1), format: .png)!.write(to: second)
        var tailFirst = 0
        var tailSecond = 0
        let firstWindow = makeEditorWindow(
            image: solid(40, 20), saveTarget: .storedFile(first)) { tailFirst += 1 }
        defer { firstWindow.close() }
        let secondWindow = makeEditorWindow(
            image: solid(40, 20), saveTarget: .storedFile(second)) { tailSecond += 1 }
        defer { secondWindow.close() }
        let firstContent = try XCTUnwrap(firstWindow.editorContent)
        let secondContent = try XCTUnwrap(secondWindow.editorContent)
        firstContent.canvas.seedMarks([mark()])
        secondContent.canvas.seedMarks([mark()])
        let (delegate, replies) = makeQuitDelegate(windows: [firstWindow, secondWindow])
        var answers: [EditorClosePrompt.Choice] = [.dontSave, .dontSave]
        var asked: [String] = []
        firstContent.presentClosePrompt = { prompt in asked.append(prompt.title); return answers.removeFirst() }
        secondContent.presentClosePrompt = { prompt in asked.append(prompt.title); return answers.removeFirst() }

        let answer = delegate.applicationShouldTerminate(NSApp)

        XCTAssertEqual(answer, .terminateLater, "the walk holds the termination for BOTH windows")
        XCTAssertEqual(
            asked,
            [
                "Save the changes to \u{201C}first.png\u{201D}?",
                "Save the changes to \u{201C}second.png\u{201D}?",
            ],
            "S1+⌘Q: BOTH dirty windows are asked, one at a time, in the order the walk lists them")
        XCTAssertEqual(replies(), [true], "the termination resolves only after BOTH answers are in")
        XCTAssertEqual(tailFirst + tailSecond, 0, "the walk never closes a window to resolve it")
    }

    // MARK: The provider's review findings (non-blocking, fixed anyway)

    /// R1-button-index-assumption: the sheet draws the value's three buttons in
    /// the value's own order, and the value always carries three.
    func testTheClosePromptAlwaysCarriesTheThreeStandardButtons() throws {
        let window = makeEditorWindow(image: solid(40, 20))
        defer { window.close() }
        let content = try XCTUnwrap(window.editorContent)

        XCTAssertEqual(content.closePrompt().buttons, EditorClosePrompt.standardButtons)
        XCTAssertEqual(EditorClosePrompt.standardButtons, ["Save", "Don't Save", "Cancel"])
    }

    /// R3-unch1: the claim the sheet makes — a Save whose Save As panel is never
    /// confirmed tears nothing away — was not directly tested. Saving a
    /// `.capture` target with nothing on disk asks for the panel; the window
    /// must still stand, with its edits, when that path is taken.
    func testASheetSaveThatOnlyAsksForTheSaveAsPanelKeepsTheWindowAndTheEdits() throws {
        var tail = 0
        // A clipboard destination has no folder to overwrite, so Save falls
        // back to the Save As panel. The witness stands in for the panel
        // itself: what the test pins is the WINDOW's answer to "only asked,
        // never confirmed".
        var preference = CapturePreference.standard
        preference.copyToClipboard = true
        preference.saveToFile = false
        let window = makeEditorWindow(image: solid(40, 20), capture: preference) { tail += 1 }
        defer { window.close() }
        let content = try XCTUnwrap(window.editorContent)
        content.presentSaveAsPanel = { _ in }
        content.canvas.seedMarks([mark()])
        XCTAssertTrue(content.hasUnsavedEdits)
        content.presentClosePrompt = { _ in .save }

        window.performClose(nil)

        XCTAssertEqual(tail, 0, "an unconfirmed save panel closes nothing")
        XCTAssertTrue(content.hasUnsavedEdits, "the edits stand")
        XCTAssertTrue(window.isDocumentEdited, "and the dot still says so")
    }

    /// R1-deferred-publish-race / R3-unch2: the backdrop knob publishes one
    /// run-loop hop late, so a close arriving inside that hop used to read a
    /// clean document and skip the sheet, discarding the knob change. The gate
    /// settles the pending publish first, so the same-turn close asks.
    func testABackdropKnobTurnedAndClosedInTheSameTurnStillAsks() throws {
        let window = makeEditorWindow(image: solid(40, 20))
        defer { window.close() }
        let content = try XCTUnwrap(window.editorContent)
        var prompts: [EditorClosePrompt] = []
        content.presentClosePrompt = { prompts.append($0); return .cancel }

        // The knob writes through the state the editor owns, then the close
        // arrives in the SAME turn — before the deferred publish could run.
        content.state.backdropPadding = content.state.backdropPadding + 40
        window.performClose(nil)

        XCTAssertEqual(prompts.count, 1, "the knob change is an unsaved edit, even in the same turn")
    }

    /// R3-unch3: the sheet's question and the name its Save writes under come
    /// from ONE render, so a time-bearing template cannot name one file and
    /// write another across a minute boundary.
    func testTheSheetNamesTheFileTheSaveWouldWriteEvenAcrossAMinuteBoundary() throws {
        let window = makeEditorWindow(image: solid(40, 20))
        defer { window.close() }
        let content = try XCTUnwrap(window.editorContent)
        var tick = 0
        // Every read is a different minute: a second render would name another
        // file, and the notice would stop matching the write.
        content.closePromptClock = {
            tick += 1
            return Date(timeIntervalSince1970: 1_700_000_000 + TimeInterval(tick * 60))
        }

        let asked = content.closePromptAndName()

        XCTAssertTrue(
            asked.prompt.title.contains(asked.fileName),
            "the sheet asks about the very file the save writes, got \(asked.prompt.title) vs \(asked.fileName)"
        )
    }
}
