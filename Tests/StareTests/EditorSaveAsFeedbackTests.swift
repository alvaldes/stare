import AppKit
import StareCore
import UniformTypeIdentifiers
import XCTest

@testable import Stare

/// E4/S4 (odd/tasks/editor-redesign.md): "Copy y Save As avisan. Copy muestra
/// 'Copied to the clipboard'. Save As muestra 'Saved to <carpeta>/<archivo>'
/// al éxito y un error en rojo con causa al fallar ('Couldn't save to
/// Desktop: the disk is full'); se elimina el try? silencioso. ⌘C copia la
/// imagen editada cuando no hay una capa seleccionada. Misma pastilla que
/// Save (abajo al centro, 2.4 s; la de Clear se queda 4 s por el link)."
///
/// The judged shape: the ONE pill (`CaptureEditorCanvas.showTransientHint`)
/// grew a tone (neutral / failure) — never a second feedback surface — and
/// Save As grew ONE write (`CaptureEditorContent.saveAs(to:)`) both the real
/// panel's completion and these tests drive, so a failing Save As can never
/// complete silently again. The success and failure messages are built in
/// ONE place (`saveAsHintMessage`) from the URL the panel handed over.
@MainActor
final class EditorSaveAsFeedbackTests: XCTestCase {
    // MARK: - Fixtures (EditorSaveInPlace's own idiom)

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
            .appendingPathComponent("editor-save-as-\(UUID().uuidString)", isDirectory: true)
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

    /// A pen mark, so a Save As must prove the composition landed, not a
    /// re-encode of the pixels the editor opened with.
    private func mark() -> Stroke {
        Stroke(tool: .pen, ink: .red, points: [CGPoint(x: 16, y: 6), CGPoint(x: 24, y: 12)])
    }

    private func makeEditorWindow(
        image: CGImage, capture: CapturePreference = .standard,
        saveTarget: CaptureEditorSaveTarget = .capture
    ) -> CaptureEditorWindow {
        let window = CaptureEditorWindow(
            image: image, capture: capture, redactionStyle: .blur,
            onDeliver: nil, saveTarget: saveTarget, rewriteHistoryEntry: nil
        ) { _ in }
        // Short-lived small window: confined, and closed in the caller's
        // defer — never left on screen (the whole-suite hard rule).
        window.confineToPrimaryScreen()
        window.contentView?.needsLayout = true
        window.contentView?.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        return window
    }

    private func decode(from url: URL) throws -> CGImage {
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil), "the file decodes")
        return try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
    }

    // MARK: - S4: Copy says what happened in the same pill

    func testCopyShowsTheExactClipboardPill() throws {
        let editor = makeEditorWindow(image: solid(40, 20))
        defer { editor.orderOut(nil); editor.close() }
        let content = try XCTUnwrap(editor.editorContent)
        content.canvas.seedMarks([mark()])

        content.copyDocument()

        XCTAssertEqual(
            content.canvas.transientHintMessage, "Copied to the clipboard",
            "S4: Copy names what it did, exactly")
        XCTAssertEqual(
            content.canvas.lastTransientHintSeconds, 2.4,
            "S4: the copy pill is the save pill's 2.4 s, not the clear pill's 4 s")
        XCTAssertEqual(
            content.canvas.transientHintTone, .neutral,
            "a copy that landed is not a failure pill")
        XCTAssertNotNil(
            NSPasteboard.general.data(forType: .png),
            "the pill must not lie: the clipboard really carries the composed image")
    }

    /// "⌘C copia la imagen editada cuando no hay una capa seleccionada" —
    /// the Edit menu's Copy and the bar's button are ONE route
    /// (`CaptureEditorContent.copyDocument`), so the key gets the same pill
    /// the button shows.
    func testTheMenusCommandCRunsTheSameCopyRoute() throws {
        let editor = makeEditorWindow(image: solid(40, 20))
        defer { editor.orderOut(nil); editor.close() }
        let content = try XCTUnwrap(editor.editorContent)
        content.canvas.seedMarks([mark()])

        content.canvas.copy(nil) // the Edit menu's ⌘C, with no canvas layer selected

        XCTAssertEqual(content.canvas.transientHintMessage, "Copied to the clipboard")
        XCTAssertNotNil(NSPasteboard.general.data(forType: .png), "the key really copied the edited image")
    }

    // MARK: - S4: Save As success names folder and file

    func testSaveAsSuccessNamesTheFolderAndTheFileAndWritesTheBytes() throws {
        let dir = makeTempDir()
        let url = dir.appendingPathComponent("shot.png")
        let editor = makeEditorWindow(image: solid(40, 20))
        defer { editor.orderOut(nil); editor.close() }
        let content = try XCTUnwrap(editor.editorContent)
        content.canvas.seedMarks([mark()])
        var delivered: [CGImage] = []
        content.onDeliver = { delivered.append($0) }

        let landed = content.completeSaveAs(to: url)

        XCTAssertTrue(landed, "a real temporary directory takes the write")
        let composed = try decode(from: url)
        XCTAssertEqual(composed.width, 40)
        XCTAssertEqual(composed.height, 20)
        XCTAssertEqual(
            content.canvas.transientHintMessage, "Saved to \(dir.lastPathComponent)/shot.png",
            "S4: the pill names folder AND file, not just the file name")
        XCTAssertEqual(content.canvas.lastTransientHintSeconds, 2.4, "the save pill keeps today's 2.4 s")
        XCTAssertEqual(content.canvas.transientHintTone, .neutral)
        XCTAssertEqual(delivered.count, 1, "a landed Save As still delivers its copy (L7)")
        XCTAssertFalse(content.hasUnsavedEdits, "a landed Save As re-stamps the saved state (`onSaved`)")
    }

    // MARK: - S4: Save As failure says the cause, in red, and writes nothing

    /// The unwritable location is a path whose parent is a regular FILE —
    /// deterministic, no chmod, never the user's Downloads or Desktop.
    /// The cause in the pill is the underlying error's OWN description, so
    /// the test reproduces the write once and asks the error for it; the
    /// pill must carry exactly that, never a made-up string.
    func testSaveAsFailureNamesTheFolderAndTheCauseInRedAndWritesNothing() throws {
        let dir = makeTempDir()
        let occupied = dir.appendingPathComponent("occupied")
        try Data("a plain file, not a directory".utf8).write(to: occupied)
        let url = occupied.appendingPathComponent("shot.png")
        // The cause is the error's own description for THIS location.
        var cause = ""
        do { try Data("probe".utf8).write(to: url) } catch { cause = error.localizedDescription }
        XCTAssertFalse(cause.isEmpty, "the location is genuinely unwritable")

        let editor = makeEditorWindow(image: solid(40, 20))
        defer { editor.orderOut(nil); editor.close() }
        let content = try XCTUnwrap(editor.editorContent)
        content.canvas.seedMarks([mark()])
        var delivered: [CGImage] = []
        content.onDeliver = { delivered.append($0) }

        let landed = content.completeSaveAs(to: url)

        XCTAssertFalse(landed, "a failing Save As refuses")
        XCTAssertFalse(
            FileManager.default.fileExists(atPath: url.path),
            "the failed write left no file")
        XCTAssertEqual(delivered.count, 0, "`onSaved` never runs for a write that did not land")
        XCTAssertTrue(content.hasUnsavedEdits, "a failed Save As never re-stamps the saved state")
        XCTAssertEqual(
            content.canvas.transientHintMessage, "Couldn't save to \(occupied.lastPathComponent): \(cause)",
            "S4: the cause is the underlying error's own description, never a made-up string")
        XCTAssertEqual(content.canvas.lastTransientHintSeconds, 2.4)
        XCTAssertEqual(content.canvas.transientHintTone, .failure, "S4: the failure pill reads red")
    }

    /// The silent `try? data.write(to: url)` is GONE from the source: the
    /// only write left is `saveAs(to:)`'s, which reports. This canary reads
    /// the exact file the claus writes about, the way the other specs' canaries do.
    func testTheSilentFailuresAreGoneFromTheSavePanel() throws {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<3 { url.deleteLastPathComponent() }
        let source = try String(
            contentsOf: url.appendingPathComponent("Sources/Stare/CaptureEditor.swift"),
            encoding: .utf8)
        XCTAssertFalse(
            source.contains("try? data.write(to: url)"),
            "S4: the silent try? inside savePanel(preference:onSaved:) disappears — a failed Save As is reported, never swallowed")
    }

    // MARK: - S9: the Clear pill keeps its 4 s and its Undo link

    func testTheClearPillKeepsItsFourSecondsAndItsUndoLink() throws {
        let editor = makeEditorWindow(image: solid(40, 20))
        defer { editor.orderOut(nil); editor.close() }
        let content = try XCTUnwrap(editor.editorContent)
        content.canvas.seedMarks([mark()])
        content.canvas.clearMarks()
        XCTAssertEqual(content.canvas.transientHintMessage, "Cleared 1 mark")
        XCTAssertEqual(content.canvas.lastTransientHintSeconds, 4, "S2: the clear pill keeps its 4 s")
        XCTAssertNotNil(content.canvas.transientHintLinkRect, "S2: the clear pill keeps its Undo link")
        XCTAssertEqual(content.canvas.transientHintTone, .neutral)
    }
}
