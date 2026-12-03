import AppKit
import XCTest

@testable import Stare
import StareCore

/// E2/S2 (odd/tasks/editor-redesign.md): the editor's Clear all marks is ONE
/// undoable step of the shared journal that ⌘Z reverses whole, the pill says
/// "Cleared N marks" (singular "Cleared 1 mark") with an "Undo" link and stays
/// up 4 s, the clear button says "Clear all marks" with no key and disables
/// itself with no marks.
///
/// The reported defect the specs start from: `clearMarks()` ran
/// `session.clear()` and `record.clearMarkHistory()`, so the clear destroyed
/// the whole mark history and ⌘Z after a clear did nothing — an accidental
/// Clear threw the whole session's work away.
///
/// S9 is the other half of every bar assertion here: the drawing overlay
/// shares `ToolbarView`, and its Clear keeps its own tooltip and behaviour —
/// its Escape really does clear the marks, so "(esc)" stays true there.
@MainActor
final class EditorClearUndoTests: XCTestCase {

    // MARK: - Fixtures

    private func solidImage(width: Int = 100, height: Int = 100) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    private struct Editor {
        let canvas: CaptureEditorCanvas
        let state: EditorState
        let window: NSWindow
    }

    private func makeEditor() -> Editor {
        let canvas = CaptureEditorCanvas(image: solidImage())
        let state = EditorState()
        canvas.state = state
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 300, height: 200),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = canvas
        return Editor(canvas: canvas, state: state, window: window)
    }

    private func mouse(_ type: NSEvent.EventType, at point: CGPoint, _ editor: Editor) throws -> NSEvent {
        try XCTUnwrap(
            NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: 0,
                windowNumber: editor.window.windowNumber, context: nil,
                eventNumber: 0, clickCount: 1, pressure: 1))
    }

    private func drag(_ editor: Editor, from origin: CGPoint, to end: CGPoint) throws {
        editor.canvas.mouseDown(with: try mouse(.leftMouseDown, at: origin, editor))
        editor.canvas.mouseDragged(with: try mouse(.leftMouseDragged, at: end, editor))
        editor.canvas.mouseUp(with: try mouse(.leftMouseUp, at: end, editor))
    }

    /// Synthetic mouse events take WINDOW coordinates (bottom-left origin)
    /// while the pill's rects live in the flipped view's coordinates — the
    /// same conversion the canvas runs on `locationInWindow`.
    private func windowPoint(from viewPoint: CGPoint, in window: NSWindow) -> CGPoint {
        CGPoint(x: viewPoint.x, y: window.frame.height - viewPoint.y)
    }

    /// Clicks the view point `at`, mouseDown only — enough for the pill's
    /// link hit test and for starting (never committing) a canvas gesture.
    private func click(_ editor: Editor, at viewPoint: CGPoint) throws {
        editor.canvas.mouseDown(
            with: try mouse(.leftMouseDown, at: windowPoint(from: viewPoint, in: editor.window), editor))
    }

    private func png(_ image: CGImage?) throws -> Data {
        let image = try XCTUnwrap(image, "the editor composes an image to compare")
        return try XCTUnwrap(
            NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
    }

    // MARK: - The clear is one undoable step (S2)

    /// Two marks, one Clear, ONE ⌘Z: both marks come back pixel-identical.
    /// This is exactly the clause today's code loses — `session.clear()` plus
    /// `record.clearMarkHistory()` left undo with nothing to restore.
    func testClearIsOneUndoableStepThatRestoresBothMarksPixelIdentical() throws {
        let editor = makeEditor()
        editor.state.tool = .arrow
        let pristine = try png(editor.canvas.composedImage())

        try drag(editor, from: CGPoint(x: 60, y: 60), to: CGPoint(x: 140, y: 120))
        try drag(editor, from: CGPoint(x: 100, y: 60), to: CGPoint(x: 190, y: 120))
        let marked = try png(editor.canvas.composedImage())
        XCTAssertNotEqual(marked, pristine, "the arrows must paint for the comparison to mean anything")

        editor.canvas.clearMarks()
        XCTAssertEqual(
            try png(editor.canvas.composedImage()), pristine,
            "the clear must leave the canvas pristine")

        editor.canvas.undo()
        XCTAssertEqual(
            try png(editor.canvas.composedImage()), marked,
            "one ⌘Z after a clear must restore BOTH marks, pixel-identical")
    }

    // MARK: - The pill (S2)

    /// "Cleared N marks", singular at one. The seam is the same one
    /// `EditorSaveInPlace` reads its save pill through.
    func testTheClearPillReportsTheMarkCount() throws {
        let editor = makeEditor()
        editor.state.tool = .arrow

        try drag(editor, from: CGPoint(x: 60, y: 60), to: CGPoint(x: 140, y: 120))
        editor.canvas.clearMarks()
        XCTAssertEqual(
            editor.canvas.transientHintMessage, "Cleared 1 mark",
            "one removed mark reads singular")

        let again = makeEditor()
        again.state.tool = .arrow
        try drag(again, from: CGPoint(x: 60, y: 60), to: CGPoint(x: 140, y: 120))
        try drag(again, from: CGPoint(x: 100, y: 60), to: CGPoint(x: 190, y: 120))
        again.canvas.clearMarks()
        XCTAssertEqual(
            again.canvas.transientHintMessage, "Cleared 2 marks",
            "two removed marks read plural")
    }

    /// The clear pill holds 4 s — the save/copy pill's 2.4 s would be gone
    /// before the link could be clicked. The seam records the seconds the
    /// last hint was given, so the clock is never waited on.
    func testTheClearPillStaysFourSecondsWhileTheSavePillKeepsTwoPointFour() throws {
        let editor = makeEditor()
        editor.canvas.clearMarks() // no marks: no pill at all
        XCTAssertNil(editor.canvas.lastTransientHintSeconds, "nothing removed, nothing shown")

        editor.canvas.showTransientHint("Saved to the capture history")
        XCTAssertEqual(
            editor.canvas.lastTransientHintSeconds, 2.4,
            "the save/copy pill keeps today's 2.4 s")

        editor.state.tool = .arrow
        try drag(editor, from: CGPoint(x: 60, y: 60), to: CGPoint(x: 140, y: 120))
        editor.canvas.clearMarks()
        XCTAssertEqual(
            editor.canvas.lastTransientHintSeconds, 4,
            "the clear pill is the 4 s hint, not 2.4")
    }

    // MARK: - The pill's Undo link (S2)

    /// The pill carries an "Undo" link inside its own rect that runs the
    /// canvas's own undo — and the region is dead once the hint expires.
    func testTheUndoLinkUndoesAndDiesWhenTheHintExpires() throws {
        let editor = makeEditor()
        editor.state.tool = .arrow
        let pristine = try png(editor.canvas.composedImage())

        try drag(editor, from: CGPoint(x: 60, y: 60), to: CGPoint(x: 140, y: 120))
        try drag(editor, from: CGPoint(x: 100, y: 60), to: CGPoint(x: 190, y: 120))
        let marked = try png(editor.canvas.composedImage())

        // The real expiry path, on a short pill: the 4 s itself is pinned by
        // the test above, so this one does not wait it out.
        editor.canvas.clearPillDuration = 0.5
        editor.canvas.clearMarks()
        XCTAssertEqual(
            try png(editor.canvas.composedImage()), pristine,
            "the clear must leave the canvas pristine before the link can undo it")
        let link = try XCTUnwrap(editor.canvas.transientHintLinkRect, "the clear pill carries an Undo link")

        try click(editor, at: CGPoint(x: link.midX, y: link.midY))
        XCTAssertEqual(
            try png(editor.canvas.composedImage()), marked,
            "clicking the pill's link runs the canvas's own undo")

        // The expiry is the real one the pill schedules — the wait runs the
        // main queue's timer until the hint leaves on its own.
        let deadline = Date().addingTimeInterval(6)
        while editor.canvas.transientHintMessage != nil, Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.01))
        }
        XCTAssertNil(editor.canvas.transientHintMessage, "the hint expires on its own")
        XCTAssertNil(
            editor.canvas.transientHintLinkRect,
            "the link is dead once the hint expires")

        // A mouseDown where the link was is now just the canvas: it undoes
        // nothing — the restored marks stay exactly where they are. No
        // mouseUp: an unfinished gesture commits nothing either way.
        try click(editor, at: CGPoint(x: link.midX, y: link.midY))
        XCTAssertEqual(
            try png(editor.canvas.composedImage()), marked,
            "an expired link's rect undoes nothing")
    }

    // MARK: - Disabled without marks, named "Clear All" (S2/S3)

    /// A fresh editor has no marks to clear, so the clear button's state is
    /// false; one mark makes it true; after the clear it goes false again.
    /// The step enters the shared journal named "Clear All", so the bar and
    /// the Edit menu read "Undo Clear All" / "Redo Clear All".
    func testAFreshEditorCannotClearAndTheClearStepIsNamedClearAll() throws {
        let editor = makeEditor()
        XCTAssertFalse(
            editor.state.historyAvailability.canClear,
            "a fresh editor has no marks to clear")

        editor.state.tool = .arrow
        try drag(editor, from: CGPoint(x: 60, y: 60), to: CGPoint(x: 140, y: 120))
        XCTAssertTrue(
            editor.state.historyAvailability.canClear,
            "one mark is a clear worth offering")

        editor.canvas.clearMarks()
        XCTAssertFalse(
            editor.state.historyAvailability.canClear,
            "nothing is left to clear")
        XCTAssertEqual(
            editor.state.historyAvailability.undoTarget, "Clear All",
            "the clear step is named Clear All")

        let bar = ToolbarView(
            state: editor.state, onUndo: {}, onRedo: {}, onClear: {}, onDone: {})
        XCTAssertEqual(bar.historyHelp(kind: .undo), "Undo Clear All", "the bar names the step")

        let undoItem = NSMenuItem(
            title: "Undo", action: #selector(CaptureEditorCanvas.undo(_:)), keyEquivalent: "z")
        XCTAssertTrue(editor.canvas.validateMenuItem(undoItem))
        XCTAssertEqual(undoItem.title, "Undo Clear All", "the Edit menu names the step")

        editor.canvas.undo()
        XCTAssertEqual(
            editor.state.historyAvailability.redoTarget, "Clear All",
            "redo would reapply the clear")
        XCTAssertTrue(editor.state.historyAvailability.canClear, "the marks came back")
        editor.canvas.redo()
        XCTAssertFalse(editor.state.historyAvailability.canClear, "redo re-cleared them")
    }

    // MARK: - The two bars (S9)

    /// The editor's bar says "Clear all marks" with no key; the overlay's
    /// bar — a plain EditorState it never publishes history into — keeps the
    /// shipped "Clear all (esc)", where Escape really does clear the marks.
    func testTheBarClearTooltipIsTheEditorStringAndTheOverlayKeepsItsOwn() throws {
        let content = CaptureEditorContent(
            image: solidImage(width: 300, height: 200), capture: .standard, redactionStyle: .blur)
        XCTAssertEqual(
            content.chrome.rootView.chromeToolbar.clearHelp, "Clear all marks",
            "the editor's clear tooltip carries no key: Escape closes the window")

        let overlayState = EditorState()
        let overlayBar = ToolbarView(
            state: overlayState, onUndo: {}, onRedo: {}, onClear: {}, onDone: {})
        XCTAssertEqual(overlayBar.clearHelp, "Clear all (esc)", "the overlay's clear keeps its key")
        XCTAssertTrue(overlayState.historyAvailability.canClear, "the overlay's clear never disables")
    }
}
