import AppKit
import Combine
import SwiftUI
import StareCore
import UniformTypeIdentifiers

/// The capture's {app}/{display} naming identity (S5), one value pair one
/// capture was resolved with: the capture tail resolves it once at
/// delivery — exactly where a folder save resolves it — and the editor's
/// save panel renders and writes through the same pair, so a template can
/// never be previewed under one name and written under another. The type
/// lives with the editor because the editor is where the pair is honoured.
/// `.unknown` is the honest absent case: an identity no capture exists
/// for — this editor's own composed variant, a capture evicted from the
/// bounded ledger or reopened from a previous session — and both paths
/// then agree on the same refusal into the prefix-name fallback the
/// Settings preview documents.
struct CaptureEditorIdentity: Equatable {
    var app: String?
    var displayName: String?

    static let unknown = CaptureEditorIdentity(app: nil, displayName: nil)
}

/// Where an editor's `Save` overwrites (editor-save-in-place S1/S2): the
/// provenance the opening hands it, threaded through the ONE
/// `openCaptureEditor` handoff the overlay keeps. Save overwrites the image
/// being edited; `Save As…` — the app's existing export through the save
/// panel — stays beside it and keeps its copy behaviour untouched.
enum CaptureEditorSaveTarget: Equatable {
    /// A file on disk (the Finder's Open With, or a shortcut that hands a
    /// URL): Save writes that file, in its own format, through the writer
    /// the app already uses for captures.
    case storedFile(URL)
    /// A persisted history entry (the history sheet's Edit): Save rewrites
    /// that entry's stored PNG and refreshes the entry — never a second
    /// entry or a second file.
    case historyEntry(UUID)
    /// A delivered capture (the card's click, a history's reopen): Save
    /// takes the folder save a capture would take when the preference
    /// remembers one (v3 S4/IA: `saveToFile` and a usable `folder`); a
    /// copy-only preference has nothing to overwrite, so
    /// the save falls back to the Save As panel and the button never lies.
    case capture
}

/// What one in-place `Save` did — the outcome the chrome button, the ⌘S
/// menu route and the tests share.
enum CaptureEditorSaveOutcome: Equatable {
    case savedOverFile(URL)
    case savedHistoryEntry
    case savedToFolder(URL)
    /// Nothing to overwrite: the Save As panel was asked for instead.
    case savePanelRequested
    /// There was something to overwrite but the write said no — the honest
    /// failure the button's hint reports.
    case refused
}

/// The sheet the close gate asks with (T3/S1): the standard macOS
/// Save / Don't Save / Cancel document sheet, the ONE ask the editor ever
/// puts on closing. The copy is exact by contract — the title names the
/// file, the detail names the loss — and a test reads it through
/// `CaptureEditorContent.presentClosePrompt`, the same witness seam the
/// Save As panel has.
struct EditorClosePrompt: Equatable {
    /// `Save the changes to “<file>”?` — the file name the save route would
    /// write, or the name the Save As panel previews.
    var title: String
    /// `If you don't save, your marks are lost.`
    var detail: String
    /// The buttons in order; the first one is the sheet's default.
    var buttons: [String]

    /// The three buttons this sheet always shows, in this order (S1): Save is
    /// the default. A sheet is drawn from these when a caller hands in a
    /// shorter list, so a wrong value can never index past the end of the
    /// array (finding R1-button-index-assumption).
    static let standardButtons = ["Save", "Don't Save", "Cancel"]

    /// What the sheet answered with.
    enum Choice: Equatable {
        /// Save — the exact route ⌘S runs; only a really written file closes.
        case save
        /// Don't Save — the window closes, nothing is written.
        case dontSave
        /// Cancel — the window stays, the edits stay.
        case cancel
    }
}

/// Editing a capture: the image with the tools on top, crop, copy and save.
/// The capture arrives with its marks already composed, so this is a second layer
/// over a real picture. The save panel's default name and format come from the
/// persisted capture preference (T11/S6), handed in by the overlay — the
/// editor never loads the blob itself, staying detached from app state.
final class CaptureEditorController {
    private var windows: [CaptureEditorWindow] = []

    /// Fires with the composed image every time the user takes one out of the
    /// editor — a copy or a completed save (L7). The overlay wires it to the
    /// same recording its own captures go through, so an edited variant lands
    /// in the history like any other capture instead of vanishing with the
    /// window.
    var onDeliver: ((CGImage) -> Void)?

    /// E8/S8: fires with the composed image when the user pins it to the
    /// screen — the same closure the overlay wires onto its card route
    /// (`OverlayController.pinImage(_\:on\:)`), so the editor pins exactly
    /// what the card pins and keeps no pin implementation of its own. nil in
    /// detached use and tests that don't pin.
    var onPin: ((CGImage) -> Void)?

    /// The windows this controller opened, open or closed on screen — the seam
    /// a test needs to reach the content it built.
    var windowsForTesting: [CaptureEditorWindow] { windows }

    /// Whether any editor window stands open (round four S7): the question
    /// the capture history's close asks before choosing where key focus
    /// goes. The same list the Dock reflection owns, so the two can never
    /// disagree about the count.
    var hasOpenWindow: Bool { !windows.isEmpty }

    /// The standing window the focus hand-off brings forward (round four
    /// S7): the visible one first, any open window otherwise. The closure
    /// that actually keys it lives on the overlay (the activation seam),
    /// so both the destination decision and the activation ride one route.
    var frontmostWindow: CaptureEditorWindow? {
        windows.first(where: { $0.isVisible }) ?? windows.first
    }

    /// Round four S10 (the ONE policy rule, widening S6's editor-only
    /// census at the owner's second report "settings tambien tiene que tener
    /// icono en el dock como el editor"): decided from the count of the
    /// app's USER-FACING windows open — an editor, a Settings window, or
    /// both — whatever kind they are, so one number decides it and two rules
    /// can never fight. No windows, the accessory menu-bar app Stare has
    /// always been (the LSUIElement launch contract untouched); any one of
    /// them brings the Dock icon; the last of all closing returns the
    /// accessory contract atomically.
    static func dockActivationPolicy(forUserWindowCount count: Int) -> NSApplication.ActivationPolicy {
        count == 0 ? .accessory : .regular
    }

    /// Round four S10: the census of the app's OTHER user-facing windows —
    /// the Settings window's 0/1 — provided by the owner that sees both
    /// kinds (the app delegate). The ONE reflection below counts them WITH
    /// the editor windows, so one number decides the policy whatever kind
    /// the open windows are. A bare controller (tests, detached use) counts
    /// only its own windows.
    var otherUserWindowCount: () -> Int = { 0 }

    /// Round four S10: the ONE reflection any census change re-runs — the
    /// Settings window's open/close rides it, exactly as the editor's own
    /// open/close already do.
    func refreshDockPresence() {
        reflectDockPresence()
    }

    private var userWindowCount: Int { windows.count + otherUserWindowCount() }

    private func reflectDockPresence() {
        NSApp?.setActivationPolicy(Self.dockActivationPolicy(forUserWindowCount: userWindowCount))
    }

    /// The history-rewrite seam (editor-save-in-place S2): the ONE
    /// `CaptureHistoryStore` call an in-place history save makes, wired once
    /// by the overlay to the shared store, so the save can never add a
    /// second entry — and every editor window this controller opens routes
    /// its entry target through the same call. Tests inject a witness.
    var rewriteHistoryEntry: ((CGImage, UUID) -> Bool)?

    func open(
        image: CGImage, capture: CapturePreference = .standard, redactionStyle: RedactionStyle = .blur,
        app: String? = nil, displayName: String? = nil,
        saveTarget: CaptureEditorSaveTarget = .capture,
        persistPresets: (([CaptureBackdropPreset]) -> Void)? = nil,
        toolShortcuts: ToolShortcutMap = .standard,
        pinToScreen: ((CGImage) -> Void)? = nil,
        toolStyles: ToolStyles? = nil,
        persistToolStyles: ((ToolStyles) -> Void)? = nil
    ) {
        let window = CaptureEditorWindow(
            image: image,
            capture: capture,
            redactionStyle: redactionStyle,
            app: app,
            displayName: displayName,
            onDeliver: onDeliver,
            pinToScreen: pinToScreen,
            saveTarget: saveTarget,
            rewriteHistoryEntry: rewriteHistoryEntry,
            persistPresets: persistPresets,
            toolShortcuts: toolShortcuts,
            toolStyles: toolStyles,
            persistToolStyles: persistToolStyles,
        ) { [weak self] closing in
            self?.editorWindowDidClose(closing)
        }
        windows.append(window)
        reflectDockPresence()
        window.center()
        window.makeFirstResponder(window.contentView?.subviews.first { $0 is CaptureEditorCanvas })
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        // The user may have come from an inactive accessory app: raise the editor
        // above the frontmost application's windows, not just above our own.
        window.orderFrontRegardless()
        Diag.log("editor opened \(image.width)x\(image.height)")
    }

    /// The close tail (round four S6): the reflection runs after the removal,
    /// so the last editor closing returns the accessory policy as the window
    /// leaves.
    private func editorWindowDidClose(_ window: CaptureEditorWindow) {
        windows.removeAll { $0 === window }
        reflectDockPresence()
    }
}

final class CaptureEditorWindow: NSWindow {
    override var canBecomeKey: Bool { true }

    /// R5: ONE background for the whole editor. The canvas paints
    /// `underPageBackgroundColor` behind the image, while the strip the chrome
    /// sits on fell back to the window's default white — the two tones the
    /// owner photographed. The window carries the same colour the canvas does,
    /// so anywhere nothing else paints is the canvas's own grey.
    private func paintOneBackground() {
        backgroundColor = .underPageBackgroundColor
    }

    init(
        image: CGImage,
        capture: CapturePreference,
        redactionStyle: RedactionStyle = .blur,
        app: String? = nil,
        displayName: String? = nil,
        onDeliver: ((CGImage) -> Void)? = nil,
        pinToScreen: ((CGImage) -> Void)? = nil,
        saveTarget: CaptureEditorSaveTarget = .capture,
        rewriteHistoryEntry: ((CGImage, UUID) -> Bool)? = nil,
        persistPresets: (([CaptureBackdropPreset]) -> Void)? = nil,
        // S5: the tool-shortcut map the editor resolves its keys against —
        // the overlay hands its own live map in, so the editor routes the
        // keys the user edited in Settings while never seeing the
        // preferences model itself. Detached callers keep the shipped
        // `.standard` map, exactly the T8/S6 contract.
        toolShortcuts: ToolShortcutMap = .standard,
        // toolbar-style-strip A5 (revised): the styles the overlay has armed,
        // and the ONE route an editor style pick (strip or key-again) takes
        // back to them — the blur mode then lands in Settings, as the
        // overlay's own strip does. Detached callers keep the shipped styles
        // and persist nothing.
        toolStyles: ToolStyles? = nil,
        persistToolStyles: ((ToolStyles) -> Void)? = nil,
        onClose: @escaping (CaptureEditorWindow) -> Void
    ) {
        let content = CaptureEditorContent(
            image: image, capture: capture, redactionStyle: redactionStyle,
            app: app, displayName: displayName,
            saveTarget: saveTarget, rewriteHistoryEntry: rewriteHistoryEntry,
            persistBackdropPresets: persistPresets,
            toolShortcuts: toolShortcuts)
        content.onDeliver = onDeliver
        content.onPin = pinToScreen
        if let toolStyles { content.state.toolStyles = toolStyles }
        content.persistToolStyles = persistToolStyles
        super.init(
            contentRect: CGRect(origin: .zero, size: content.preferredSize),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        paintOneBackground()

        title = Self.openTitle
        isReleasedWhenClosed = false
        // Windows do not accept mouse-moved events by default; the canvas's
        // per-move cursor re-assertion (S7) needs them, the same opt-in the
        // toolbar monitor relies on for its moves.
        acceptsMouseMovedEvents = true
        self.onClose = { onClose($0) }
        contentView = content
        self.editorContent = content
        // T3/S1: the dot and the " — Edited" title follow the content's ONE
        // unsaved-changes answer. The content announces before this wiring
        // exists (its init runs first), so the last value is seeded here.
        content.onEditedChange = { [weak self] edited in self?.reflectDocumentEdit(edited) }
        reflectDocumentEdit(content.hasUnsavedEdits)
        setContentSize(content.preferredSize)
        // E11/S5: the window carries the content's floor — the bar's fitting
        // width, the bar's fitting height + 200 pt of canvas — so no resize
        // can squeeze the bar or drop the canvas under 200 pt.
        contentMinSize = content.minimumContentSize
    }

    /// The content this window was built around — the seam the key route
    /// reads the canvas through.
    private(set) var editorContent: CaptureEditorContent?

    /// S4: the armed-item keys ('b', 'v', the ink digits) belong to the
    /// editor, not to whichever control happens to hold the focus. When the
    /// canvas IS the first responder its own keyDown consumes them first and
    /// this route is never reached; when a chrome control took the focus —
    /// the background fields, a click on the palette — the responder chain
    /// declines and the window routes the press to the same resolver the
    /// canvas uses, so the key works exactly as it does on the drawing
    /// overlay, where the floating bar never takes the keyboard.
    override func keyDown(with event: NSEvent) {
        if case let canvas? = editorContent?.canvas,
            canvas.handlesArmedItemKey(with: event) {
            return
        }
        super.keyDown(with: event)
    }

    private var onClose: ((CaptureEditorWindow) -> Void)?

    // MARK: - S3: the Edit menu

    /// S3: the app-wide Edit menu reaches ⌘Z, ⇧⌘Z, ⌘C and ⌘V through the
    /// responder chain. With the canvas as first responder the chain finds
    /// the canvas's own answers first; with a chrome control holding the
    /// focus — a palette click, the background fields — the chain reaches
    /// this window, which forwards to the one editor those commands act on,
    /// the same way `keyDown` already forwards the armed-item keys (S4). The
    /// menu never becomes a second editor.
    @objc func undo(_ sender: Any?) {
        editorContent?.canvas.undo(sender)
    }

    @objc func redo(_ sender: Any?) {
        editorContent?.canvas.redo(sender)
    }

    @objc func copy(_ sender: Any?) {
        editorContent?.canvas.copy(sender)
    }

    @objc func paste(_ sender: Any?) {
        editorContent?.canvas.paste(sender)
    }

    /// S3: the menu items disable themselves and name their step on this
    /// window's route exactly as they do on the canvas's, so an empty journal
    /// is a disabled Undo whichever control holds the focus.
    override func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if let canvas = editorContent?.canvas { return canvas.validateMenuItem(item) }
        return super.validateMenuItem(item)
    }

    override func close() {
        onClose?(self)
        onClose = nil
        super.close()
    }

    // MARK: - The close gate (T3/S1)

    /// The window's titles (T3/S1): the opened one, and the edited one the
    /// dot rides beside.
    static let openTitle = "Edit Capture"
    static let editedTitle = "Edit Capture — Edited"

    /// The ONE close gate: ⌘W rides here (the app menu's `Close Editor`
    /// target performs the close, and this is the standard close button's
    /// own route) and the canvas's Escape hands in through `requestClose`.
    /// `close()` stays the tail below — it runs once and never prompts.
    override func performClose(_ sender: Any?) {
        requestClose()
    }

    /// The ask-before-losing-the-work gate (T3/S1): with the document
    /// against its last save, the window does NOT close — the standard
    /// Save / Don't Save / Cancel sheet asks. The route is now exactly the
    /// one seam the quit road runs too (S1 extended on the owner's "si
    /// sumalo": one rule, one sheet, four roads in — Escape through here,
    /// ⌘W and the red button through `performClose`, ⌘Q through the
    /// termination walk): `requestClose` is "resolve through the ONE
    /// `resolveUnsavedEdits` ask — same prompt, same frozen name, same
    /// re-entry guard — and close when resolved".
    func requestClose() {
        // A4: one ask at a time. A second ⌘W arriving while the close sheet
        // is already up re-enters here — it must not queue a second prompt;
        // the ask stands, answered by whatever the user does with it.
        guard !isPresentingClosePrompt else { return }
        resolveUnsavedEdits { [weak self] resolved in
            if resolved { self?.close() }
        }
    }

    /// The gap between the prompts (A4): rises when a prompt is presented
    /// and falls when its answer is read, which every road — the test
    /// witness's synchronous one and the real sheet's completion — routes
    /// through `resolveThroughAnswer(_:savingUnder:for:resolved:)`.
    private var isPresentingClosePrompt = false

    /// The ONE resolution seam (T3/S1; the quit road by the owner's "si
    /// sumalo"): resolves this window's unsaved edits WITHOUT closing the
    /// window. With the document against its last save, the standard
    /// Save / Don't Save / Cancel sheet asks — the same ONE `closePrompt`,
    /// frozen under the same A3 rule, guarded by the same
    /// one-ask-at-a-time flag — and the answer is read ONCE (see
    /// `documentResolvedByAnswer`): Save runs the exact route ⌘S runs
    /// (`CaptureEditorContent.saveInPlace()`), and only a really written
    /// file — or an explicit Don't Save — resolves the window. A Cancel, a
    /// Save As panel the user never confirmed, or a refusal leave the work
    /// standing, whatever the caller is: the close road closes on resolved,
    /// the quit road moves on; A4 makes a second ask impossible either way.
    /// A clean window resolves with no ask at all — quitting must never ask
    /// about work that does not exist.
    func resolveUnsavedEdits(_ resolved: @escaping (Bool) -> Void) {
        // The gate settles what the backdrop's one-hop publish left waiting
        // BEFORE it answers (findings R1-deferred-publish-race and R3-unch2):
        // a knob turned and then closed in the same run-loop turn is still an
        // unsaved edit, and reading the stale answer skipped the sheet.
        editorContent?.flushPendingDocumentChange()
        guard let content = editorContent, content.hasUnsavedEdits else {
            resolved(true)
            return
        }
        // A4, for the quit road: this window's sheet is ALREADY up — the
        // quit neither queues a second ask nor overtakes the standing one;
        // the ask on screen is the window's only road, so the resolution
        // comes back unresolved and whatever called (the close route's
        // nothing, the termination walk) leaves the ask standing.
        guard !isPresentingClosePrompt else {
            resolved(false)
            return
        }
        // A3 and R3-unch3: ONE render gives both the question and the name
        // the save writes under, so a minute boundary cannot make the sheet
        // name a file the save does not write.
        let asked = content.closePromptAndName()
        let prompt = asked.prompt
        let promisedName = asked.fileName
        isPresentingClosePrompt = true
        if let presentClosePrompt = content.presentClosePrompt {
            resolveThroughAnswer(
                presentClosePrompt(prompt), savingUnder: promisedName,
                for: content, resolved: resolved)
            return
        }
        presentSheet(prompt) { [weak self] answer in
            guard let self else {
                resolved(false)
                return
            }
            self.resolveThroughAnswer(
                answer, savingUnder: promisedName, for: content, resolved: resolved)
        }
    }

    /// The ONE reading of the sheet's answer (T3/S1): what the three
    /// choices do to the DOCUMENT — resolved (saved and landed, or
    /// explicitly discarded) or the work still standing — is decided here
    /// and nowhere else. It also lowers the A4 gap before the road's own
    /// tail runs, so the ask is closed exactly when its answer is in.
    private func resolveThroughAnswer(
        _ answer: EditorClosePrompt.Choice,
        savingUnder promisedName: String,
        for content: CaptureEditorContent,
        resolved: @escaping (Bool) -> Void
    ) {
        let resolvedValue = Self.documentResolvedByAnswer(
            answer, savingUnder: promisedName, for: content)
        isPresentingClosePrompt = false
        resolved(resolvedValue)
    }

    /// The answer's meaning, written once for both roads (T3/S1 + quit):
    /// Cancel keeps the work; Don't Save discards it — the save that would
    /// have happened never happens; Save is the exact route ⌘S runs, and
    /// only a landed write (`savedOverFile`, `savedHistoryEntry`,
    /// `savedToFolder`) resolves — a Save As panel the user never confirmed
    /// or a refused write does NOT, so an honest failure can never tear the
    /// edits away. The `nil` content case rides the close road's old
    /// contract: a window with nothing in it closes even on Save.
    private static func documentResolvedByAnswer(
        _ choice: EditorClosePrompt.Choice,
        savingUnder promisedName: String,
        for content: CaptureEditorContent?
    ) -> Bool {
        switch choice {
        case .cancel:
            return false
        case .dontSave:
            return true
        case .save:
            guard let content else { return true }
            switch content.saveInPlace(promisedName: promisedName) {
            case .savedOverFile, .savedHistoryEntry, .savedToFolder:
                return true
            case .savePanelRequested, .refused:
                return false
            }
        }
    }

    /// The production sheet (T3/S1): the standard modal document sheet with
    /// the prompt value's exact copy on it, the first button the default.
    /// The road hands in what an answer MEANS — the close route's close on
    /// resolved, the quit walk's move on — so both roads keep exactly one
    /// ask and one reading. Tests never reach this — they point
    /// `presentClosePrompt` at a witness instead.
    private func presentSheet(
        _ prompt: EditorClosePrompt,
        answer: @escaping (EditorClosePrompt.Choice) -> Void
    ) {
        // Three buttons, never an index off the end: the value always carries
        // three, and a shorter list falls back to the standard three instead
        // of crashing on a user's close (finding R1-button-index-assumption).
        let titles = prompt.buttons.count == 3 ? prompt.buttons : EditorClosePrompt.standardButtons
        if titles != prompt.buttons {
            Diag.log("editor close sheet: prompt carried \(prompt.buttons.count) buttons, drawing the standard three")
        }
        // A sheet is a standard dialog, so the pointer is the plain arrow while
        // it is up — the owner's report: the tool's cursor (a crosshair, an
        // arrow-with-marks, whatever the user picked) followed into the sheet
        // because the editor only re-decides its cursor on mouse moves, and no
        // move reaches the canvas under a sheet.
        NSCursor.arrow.set()
        let alert = NSAlert()
        alert.messageText = prompt.title
        alert.informativeText = prompt.detail
        alert.addButton(withTitle: titles[0])
        alert.addButton(withTitle: titles[1])
        alert.addButton(withTitle: titles[2])
        alert.beginSheetModal(for: self) { [weak self] response in
            switch response {
            case .alertSecondButtonReturn: answer(.dontSave)
            case .alertThirdButtonReturn: answer(.cancel)
            default: answer(.save)
            }
            // The sheet is gone and the pointer is over the editor again: the
            // editor's own ONE rule decides the cursor once more.
            if let self, let content = self.editorContent {
                content.applyEditorCursor(atWindowPoint: self.mouseLocationOutsideOfEventStream)
            }
        }
    }

    /// The dot and the title (T3/S1): one reflection, driven by the
    /// content's ONE answer — never two surfaces deciding separately.
    private func reflectDocumentEdit(_ edited: Bool) {
        isDocumentEdited = edited
        title = edited ? Self.editedTitle : Self.openTitle
    }
}

/// Toolbar, canvas and the few actions an edit needs.
final class CaptureEditorContent: NSView {
    /// R5: the editor has ONE background. The canvas paints
    /// `underPageBackgroundColor` behind the image; the strip the chrome sits on
    /// had nothing under it and fell back to the window's own colour, which the
    /// system lightens — measured at 0.975 against the canvas's 0.969, and
    /// white before that. The content view fills itself with the canvas's own
    /// colour, so the same painter produces both halves.
    override func draw(_ dirtyRect: NSRect) {
        NSColor.underPageBackgroundColor.setFill()
        dirtyRect.fill()
    }

    let canvas: CaptureEditorCanvas
    /// The chrome, exposed (not private) as the test seam the layout pins
    /// assert chrome geometry through, the same way `canvas` already is.
    let chrome: NSHostingView<EditorChrome>
    /// The crop footer (crop-redesign S4): "Snap to edges" and "Revert to
    /// Original", laid out under the canvas only while the crop is armed.
    let cropFooter: NSHostingView<EditorCropFooter>
    /// toolbar-style-strip S1: the armed tool's style choices, floating over
    /// the canvas just under the bar, so the picture never moves for it.
    let styleStrip: NSHostingView<ToolStyleStripView>
    /// Where each tool cell sits, in this view's coordinates: the strip
    /// centres on the armed one.
    private var toolCellFrames: [Tool: CGRect] = [:]
    /// Re-lays the content out when the crop arms or disarms: the footer
    /// comes and goes, and the bar's height may change with the crop toolbar.
    private var cropModeCancellable: AnyCancellable?
    /// toolbar-style-strip L8: a click opens the strip, the pointer leaving
    /// closes it; each change asks for a layout pass.
    private var styleStripCancellable: AnyCancellable?
    /// A5 (revised): where a style pick goes beyond this editor — the
    /// overlay's state, which writes the blur mode to Settings. Nil keeps
    /// picks in this editor only.
    var persistToolStyles: ((ToolStyles) -> Void)?
    private var toolStylesCancellable: AnyCancellable?
    /// Whether the strip is shown or on its way in (false while it leaves).
    private var isStyleStripPresented = false
    private var styleStripGeneration = 0
    /// The editor's own state — one instance, seeded here, shared by the
    /// canvas, the chrome and every handler. Created `.detached` from the
    /// app's model (T1/S1's read-only contract stands even though the
    /// orientation snapshot does not, L4): no model is injected, so nothing
    /// the editor picks persists, and nothing stored is read — the chrome is
    /// ALWAYS the horizontal row at the top (S4).
    let state: EditorState
    /// The preference the save panel defaults from (T11/S6). Its stored
    /// backdrop values are only seeds: the editor's own background control
    /// edits per-capture values, never the stored one (T2/S2).
    private let capture: CapturePreference
    /// Where a composed variant goes once the user copies or saves it (L7).
    var onDeliver: ((CGImage) -> Void)?
    /// E8/S8: the pin seam — the composed image the user pins to the screen
    /// lands here, on the route the overlay wired to its capture cards.
    /// Read at call time, exactly like `onDeliver`, so wiring it after the
    /// chrome builds still routes.
    var onPin: ((CGImage) -> Void)?
    /// The overwrite target this editor's `Save` acts on (editor-save-in-place
    /// S1/S2), threaded in by the opening handoff. `.capture` is the default:
    /// the folder save a capture would take, falling back to the Save As
    /// panel when the destination has nothing to overwrite.
    var saveTarget: CaptureEditorSaveTarget
    /// The history-rewrite seam (S2): the ONE `CaptureHistoryStore` call an
    /// in-place history save makes, wired by the overlay to the shared store
    /// so a save can never mint a second entry or a second file. nil means
    /// the editor cannot honour a history target — an honest refusal, never
    /// a crash. Tests inject a witness here instead.
    var rewriteHistoryEntry: ((CGImage, UUID) -> Bool)?
    /// The preset-persistence seam (T1/S4): the closure the editor handoff
    /// wires to the one `PreferencesModel`, so a preset saved on the panel's
    /// `+` reaches the stored preference. nil in tests and detached use,
    /// where saving stays per capture; what the panel lists is still what
    /// the store seeded.
    private let persistBackdropPresets: (([CaptureBackdropPreset]) -> Void)?
    /// The Save As launcher's seam (S3): production leaves nil, which runs
    /// the ONE panel `savePanel(preference:onSave:)` drives with today's
    /// exact delivery; a test points this at a witness so a Save As (and the
    /// no-overwrite fallback) never opens a real panel.
    var presentSaveAsPanel: ((CapturePreference) -> Void)?

    // MARK: - The background panel's pop (T2/S2, R23; T3/S3)

    /// S3: the fixed Reduce Motion truth a test drives the panel's
    /// presentation with. Production leaves this nil — the consult then
    /// reads the live OS flag (`EditorAccessibility.ReduceMotion.system`),
    /// the same direct read the capture card's hover fade makes.
    var fixedReduceMotion: EditorAccessibility.ReduceMotion?

    /// The Reduce Motion consult the panel's pop takes: a test's fixed
    /// value when one was handed in, the live OS setting otherwise.
    var reduceMotion: EditorAccessibility.ReduceMotion {
        fixedReduceMotion ?? .system
    }

    /// The ONE NSPopover the panel rides (R23): presented over the chrome —
    /// the very surface the chrome's `.popover` binding hung from — with the
    /// pace S3 decided for it. Held here, the owner that also drives the
    /// ONE state field, so the pop and the field can never disagree.
    private(set) var backgroundPopover: BackgroundPanelPopover?

    /// The wiring the pop rides (R23): the ONE field opens and closes it,
    /// whichever way in — the pill, the G key, the presenter after a
    /// dismissal. The projection answers with the new value, so the move
    /// never reads a half-set state.
    private var backgroundPopCancellable: AnyCancellable?

    /// E11/S5: the Background button's OWN cell, in the chrome's own
    /// coordinates — what the pop anchors to instead of the whole bar. The
    /// toolbar reports it from its own layout (`ToolbarView`'s
    /// `onBackgroundFrame` hook, the same mechanic the `⁞` reports its
    /// frame with); nil until the chrome's first render answers, and the
    /// presentation then falls back to the chrome the old binding hung
    /// from, so a windowless fixture can never present from a rect nobody
    /// measured.
    private var backgroundAnchorRect: CGRect?

    // MARK: - The unsaved-changes tracking (T3/S1)

    /// The ONE unsaved-changes answer (T3/S1): the canvas's document
    /// fingerprint differing from its `documentBaseline` — value equality,
    /// so undoing back to the opened state IS clean again. The window's
    /// close gate reads this; the content is where it lives because the
    /// save routes run here.
    private(set) var hasUnsavedEdits = false

    /// The observation the window lives on (T3/S1): the dot and the
    /// " — Edited" title follow every change without polling. The window
    /// wires it once at init; the graph shows nothing until the editor's
    /// first real change comes through the routes below.
    var onEditedChange: ((Bool) -> Void)?

    /// The close-sheet seam (T3/S1): production leaves nil, which runs the
    /// ONE real sheet `CaptureEditorWindow.presentCloseSheet` drives; a
    /// test points this at a witness that reads the sheet's exact copy and
    /// answers one of the three buttons synchronously.
    var presentClosePrompt: ((EditorClosePrompt) -> EditorClosePrompt.Choice)?

    /// The close sheet's value (T3/S1), built from the exact copy S1 writes
    /// and the name the save route would write. The ONE builder, so the
    /// real sheet and a test's witness can never disagree about what was
    /// asked.
    func closePrompt() -> EditorClosePrompt {
        closePromptAndName().prompt
    }

    /// S1 (A3, and the provider's R3-unch3): the sheet's copy AND the name its
    /// Save writes under, rendered ONCE. Rendering a time-bearing template
    /// twice — one instant for the question, another for the write — let the
    /// sheet name a file the save did not write. One render, one instant, so
    /// the question and the write cannot drift apart.
    func closePromptAndName() -> (prompt: EditorClosePrompt, fileName: String) {
        let fileName = closePromptFileName()
        return (
            EditorClosePrompt(
                title: "Save the changes to “\(fileName)”?",
                detail: "If you don't save, your marks are lost.",
                buttons: EditorClosePrompt.standardButtons),
            fileName
        )
    }

    /// The file name the sheet names the document by (T3/S1): the exact
    /// file an in-place Save overwrites when one exists; otherwise the ONE
    /// template name the folder save and the Save As panel both render, so
    /// the sheet's question is never detached from where a Save would land.
    /// A `.historyEntry` has no editor-visible file name — the entry's PNG
    /// belongs to the store — so it reads the template name too; the sheet
    /// is still about the entry the Save rewrites.
    ///
    /// Internal (not private) because the ONE close gate freezes the name
    /// it renders (A3): the window reads it when a close ask opens, so the
    /// save the sheet's Save button takes can write under exactly this
    /// name instead of re-rendering it.
    func closePromptFileName() -> String {
        switch saveTarget {
        case let .storedFile(url):
            return url.lastPathComponent
        case .historyEntry, .capture:
            return CaptureEditorCanvas.savePanelFileName(
                preference: capture, at: promptInstant,
                app: canvas.fileNameContext.app,
                displayName: canvas.fileNameContext.displayName)
        }
    }

    /// THE clock the close sheet's name renders through (A3). Production
    /// leaves nil — the wall clock; a test freezes it so the prompt-time
    /// name and a write-time render can be observed apart, the way a real
    /// minute boundary behaves.
    var closePromptClock: (() -> Date)?

    private var promptInstant: Date { closePromptClock?() ?? Date() }

    /// The Save split's tooltip (E8/S8), built from the ONE file name the
    /// editor's save story has: the same `closePromptFileName()` the close
    /// sheet names the document by — the stored file's name, or the template
    /// name the folder save and the Save As panel render. The tooltip's
    /// name and the sheet's name can never disagree.
    var saveTooltip: String {
        "Save (\(saveKeyTitle())) · overwrites \(closePromptFileName())"
    }

    /// The key the tooltip names (toolbar-style-strip S4): the one the File
    /// menu's Save item carries, which follows Settings.
    var saveKeyTitle: () -> String = { AppDelegate.editorSaveTitle(in: NSApp?.mainMenu) }

    /// The fingerprint publish (T3/S1): the canvas announces "the document
    /// moved", and this ONE method decides whether that means anything to
    /// the saved state. A cheap value compare, announced on the routes that
    /// already mutate the journal or the knobs — never polled.
    /// The window's half of the flush above: the content owns the comparison,
    /// the canvas owns the pending publish.
    func flushPendingDocumentChange() {
        canvas.flushPendingDocumentChange()
    }

    private func noteDocumentChange() {
        guard let baseline = canvas.documentBaseline else { return }
        let edited = canvas.documentFingerprint() != baseline
        guard edited != hasUnsavedEdits else { return }
        hasUnsavedEdits = edited
        onEditedChange?(edited)
    }

    /// A save landed (T3/S1): the document as it stands is now THE saved
    /// state, so the baseline moves to it and the dot and the title
    /// follow. Only the routes that really wrote call this.
    private func noteSaved() {
        canvas.stampDocumentBaseline()
        noteDocumentChange()
    }

    /// R23 with the pace S3 sets: the ONE state moves the pop, every way
    /// in. A windowless editor (the render checks, the detached fixtures)
    /// has no surface to present from, so the state keeps its truth and no
    /// pop rides anywhere.
    private func moveBackgroundPop(to shown: Bool) {
        if shown {
            guard backgroundPopover?.isShown != true,
                let anchor = chrome.window as? NSWindow else { return }
            presentBackgroundPop(over: anchor)
        } else {
            // The one close route every dismissal rides (a user close, the
            // G toggle, a state-driven close all leave this field down): the
            // drag flag must not outlive the panel it belongs to — the flag's
            // own writer is the slider gesture, and a pop torn down mid-drag
            // can rob SwiftUI of its `onEditingChanged(false)`.
            if state.isTuningBackdrop {
                state.isTuningBackdrop = false
            }
            guard let popover = backgroundPopover else { return }
            backgroundPopover = nil
            popover.close()
        }
    }

    /// Presents the panel's pop over the chrome: the content is THE ONE
    /// panel control (T2/S2) — the same control the chrome's binding used
    /// to host — sized by its own fitting size, so the panel's width and
    /// its folded height are the panel's from the first point. The pace is
    /// S3's: with Reduce Motion on `animates` goes to `false`, so the
    /// popover comes up in place instead of sliding; with it off the
    /// system's own pop stays exactly the appearance the panel has always
    /// shown (S6).
    private func presentBackgroundPop(over window: NSWindow) {
        let controller = NSHostingController(
            rootView: EditorBackgroundControl(state: state, capture: canvas.image))
        controller.sizingOptions = [.intrinsicContentSize]
        let popover = BackgroundPanelPopover { [weak self] in
            // A programmatic close() is a dismissal REQUEST: AppKit never
            // consults `popoverShouldClose` for it, so the request lands in
            // the ONE field here, before the close animation starts.
            guard let self, self.state.showsBackgroundPanel else { return }
            self.state.showsBackgroundPanel = false
        }
        popover.contentViewController = controller
        popover.contentSize = controller.view.fittingSize
        popover.behavior = .transient
        popover.animates = EditorAccessibility.backgroundPanelAnimates(with: reduceMotion)
        popover.delegate = self
        backgroundPopover = popover
        // background-tool S9: over the panel the pointer is the arrow, not
        // the tool the canvas under it would re-assert on every move.
        canvas.isCovered = { [weak self] point in
            self?.backgroundPopoverCovers(windowPoint: point) ?? false
        }
        // E11/S5: from the Background button's own cell — the arrow points
        // at the button. The .minY edge keeps its meaning of old: the bar
        // is the one row at the top (S4), so the pop still presents under
        // the row with its arrow up; should the row not fit below (a bar
        // pinned to the very top of the screen), AppKit flips that one edge
        // itself.
        popover.show(
            relativeTo: backgroundAnchorRect ?? chrome.bounds,
            of: chrome,
            preferredEdge: .minY)
        // background-tool S7.1: the panel opens with nothing focused — AppKit
        // hands the first control (the Presets menu) the key focus and its
        // ring otherwise. Once now and once after the pop settles, since the
        // popover may pick its first responder on the next turn.
        let releaseFocus = { [weak popover] in
            guard let panelWindow = popover?.contentViewController?.view.window else { return }
            panelWindow.makeFirstResponder(nil)
        }
        releaseFocus()
        DispatchQueue.main.async(execute: releaseFocus)
    }

    /// Whether the open background panel covers a point of this window.
    func backgroundPopoverCovers(windowPoint point: CGPoint) -> Bool {
        guard let popover = backgroundPopover, popover.isShown,
            let panelWindow = popover.contentViewController?.view.window,
            let window else { return false }
        return panelWindow.frame.contains(window.convertPoint(toScreen: point))
    }

    /// E11/S5: the toolbar's frame report for the background cell. The
    /// hook answers in the window's own top-left space (SwiftUI's
    /// `.global`, measured here against the whole frame — the titled
    /// window's title bar sits inside that offset), flipped against the
    /// frame's height into the bottom-left base AppKit converts from, then
    /// into the chrome's own coordinates, the space `show(relativeTo:)`
    /// anchors in.
    private func noteBackgroundAnchor(_ frame: CGRect) {
        guard let window, window.frame.height > 0 else { return }
        let windowBase = CGRect(
            x: frame.minX,
            y: window.frame.height - frame.maxY,
            width: frame.width,
            height: frame.height)
        backgroundAnchorRect = chrome.convert(windowBase, from: nil)
    }
    /// toolbar-style-strip S1: a tool cell's frame report, in the window's
    /// top-left space, kept in this view's coordinates for the strip.
    private func noteToolCellFrame(_ tool: Tool, _ frame: CGRect) {
        guard let window, window.frame.height > 0 else { return }
        let windowBase = CGRect(
            x: frame.minX, y: window.frame.height - frame.maxY,
            width: frame.width, height: frame.height)
        let local = convert(windowBase, from: nil)
        guard toolCellFrames[tool] != local else { return }
        toolCellFrames[tool] = local
        if tool == state.styleStripTool { needsLayout = true }
    }

    /// The edge the chrome docks at inside this window (S4): ALWAYS the top.
    /// The orientation snapshot is withdrawn and the editor reads nothing
    /// stored — the palette is one horizontal row at the top of the editor
    /// in every configuration.
    var chromeBorder: ToolbarBorder { .top }
    var preferredSize: CGSize {
        let image = canvas.image
        let width = min(max(CGFloat(image.width) / 2, 480), 1100)
        let scale = width / CGFloat(image.width)
        let height = CGFloat(image.height) * scale
        // One bar, one case (S4): a horizontal row on top, so the row's
        // height joins the canvas height and the width answers to the wider
        // of the canvas and the bar — the bar's fitting size, never a
        // squeezed bar, wins.
        let chromeSize = chrome.fittingSize
        let canvasHeight = min(max(height, 260), 760)
        return CGSize(width: max(width, chromeSize.width), height: canvasHeight + chromeSize.height)
    }

    /// E11/S5: the floor the editor window holds itself to, read from the
    /// bar's own fitting size: its width, and its height plus 200 pt of
    /// canvas. The window can never get narrower than the bar it draws,
    /// nor hold a canvas shorter than the 200 pt S5 names. The window
    /// answers it through `contentMinSize`; resizing below it stops at the
    /// floor, and `layout()` keeps serving the one row it always drew.
    var minimumContentSize: CGSize {
        let bar = chrome.fittingSize
        return CGSize(width: bar.width, height: bar.height + 200)
    }

    init(
        image: CGImage, capture: CapturePreference, redactionStyle: RedactionStyle,
        app: String? = nil, displayName: String? = nil,
        saveTarget: CaptureEditorSaveTarget = .capture,
        rewriteHistoryEntry: ((CGImage, UUID) -> Bool)? = nil,
        persistBackdropPresets: (([CaptureBackdropPreset]) -> Void)? = nil,
        toolShortcuts: ToolShortcutMap = .standard
    ) {
        self.capture = capture
        self.persistBackdropPresets = persistBackdropPresets
        // The state is created once, detached (T1/S1's read-only contract):
        // never the model, so no editor pick persists. The per-capture
        // background controls (T2/S2) seed from the stored default; the ONE
        // write the editor takes is the preset seam (T1): the handoff's own
        // closure, not the model, so the state's mirror plumbing never
        // persists a tool or an ink pick.
        let seeded = EditorState()
        // S5: the tool keys resolve against the map the user edited in
        // Settings — the overlay hands its own live map over at the
        // handoff. Seeding here, before the chrome builds, means the bar's
        // tooltips read the same map the canvas routes against. The state
        // stays detached: seeding is in-memory only, no pick persists.
        seeded.toolShortcuts = toolShortcuts
        seeded.seedBackdrop(from: capture)
        seeded.backdropPersist = persistBackdropPresets
        state = seeded
        canvas = CaptureEditorCanvas(image: image)
        // The capture's naming identity (S5): the {app}/{display} the
        // overlay resolved for THIS capture, threaded through the handoff.
        // The save panel renders and writes through it — see the canvas's
        // `fileNameContext`, the one place both paths keep agreeing on.
        canvas.fileNameContext = CaptureEditorIdentity(app: app, displayName: displayName)
        self.saveTarget = saveTarget
        self.rewriteHistoryEntry = rewriteHistoryEntry
        chrome = NSHostingView(
            rootView: EditorChrome(
                state: state,
                onUndo: {},
                onRedo: {},
                onClear: {},
                onCrop: {},
                onCopy: {},
                onSave: {},
                onSaveInPlace: {},
                onClose: {}
            )
        )
        cropFooter = NSHostingView(rootView: EditorCropFooter(state: state, onRevert: {}))
        styleStrip = NSHostingView(rootView: ToolStyleStripView(state: state, vertical: false))
        super.init(frame: .zero)
        styleStrip.sizingOptions = [.intrinsicContentSize]
        styleStrip.isHidden = true
        chrome.sizingOptions = [.intrinsicContentSize]
        cropFooter.sizingOptions = [.intrinsicContentSize]
        cropFooter.isHidden = true
        canvas.state = state
        // @Published fires before the value lands; the layout pass this asks
        // for reads the landed value.
        cropModeCancellable = state.$captureSelection
            .sink { [weak self] _ in self?.needsLayout = true }
        styleStripCancellable = state.$revealedStyleTool
            .sink { [weak self] _ in self?.needsLayout = true }
        // Every later change of the three armed styles — a strip pick or a
        // key pressed again — goes out as one value (the publishers hand in
        // the new values, so nothing reads a half-set state).
        toolStylesCancellable = Publishers.CombineLatest4(
            state.$redactionStyle, state.$arrowHeadStyle, state.$shapesFilled, state.$penPressure
        )
        .map { ToolStyles(redaction: $0, head: $1, filled: $2, pressure: $3) }
        .removeDuplicates()
        .dropFirst()
        .sink { [weak self] styles in self?.persistToolStyles?(styles) }
        // T3/S1: the fingerprint machinery rides the state attach inside
        // the canvas (the baseline is stamped there, the sinks publish from
        // there), so this fastens the ONE observer to the content — the
        // currently-opened document is judged clean, exactly.
        canvas.onDocumentChange = { [weak self] in self?.noteDocumentChange() }
        // R23/S3: the ONE field drives the pop. The projection delivers the
        // new value — the subscription itself fires the current one first,
        // which is the closed pop's move, a quiet no-op.
        backgroundPopCancellable = state.$showsBackgroundPanel
            .sink { [weak self] shown in self?.moveBackgroundPop(to: shown) }
        // The editor's own mark creation follows the same preference (T6b/S13):
        // the redaction choice rides in from the overlay, so a mark drawn here
        // redacts with the same style a mark drawn over the live screen does.
        state.redactionStyle = redactionStyle
        rebuildChrome()
        addSubview(canvas)
        addSubview(styleStrip)
        addSubview(chrome)
        addSubview(cropFooter)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("CaptureEditorContent is created in code only")
    }

    private func rebuildChrome() {
        // S3: the Edit menu's ⌘C and the bar's Copy button are one route.
        canvas.onCopyDocument = { [weak self] in self?.copyDocument() }
        chrome.rootView = EditorChrome(
            state: state,
            onUndo: { [weak self] in self?.canvas.undo() },
            onRedo: { [weak self] in self?.canvas.redo() },
            onClear: { [weak self] in self?.canvas.clearMarks() },
            onCrop: { [weak self] in self?.canvas.beginCrop() },
            onCopy: { [weak self] in self?.copyDocument() },
            // Save As keeps its panel + delivery contract untouched (S1): the
            // ONE panel route both it and the no-overwrite fallback of Save
            // hand through is `launchSaveAsPanel`.
            onSave: { [weak self] in self?.launchSaveAsPanel() },
            onPin: { [weak self] in self?.pinToScreen() },
            saveHelp: saveTooltip,
            onSaveInPlace: { [weak self] in
                guard let self else { return }
                _ = self.saveInPlace()
            },
            // The bar's close button runs the ONE close gate (T3/S1) like
            // ⌘W, the red button and Escape: closing it straight through
            // `close()` dropped an edited document without asking. A bare
            // window that is not an editor's still closes plainly.
            onClose: { [weak self] in
                if let editorWindow = self?.window as? CaptureEditorWindow {
                    editorWindow.requestClose()
                } else {
                    self?.window?.close()
                }
            },
            // E11/S5: the bar's one cell report lands on the presenter.
            onBackgroundFrame: { [weak self] frame in self?.noteBackgroundAnchor(frame) },
            onToolCellFrame: { [weak self] tool, frame in self?.noteToolCellFrame(tool, frame) },
            // crop-redesign S3/S4: the crop toolbar runs the canvas commands
            // Return, Escape and the drags share.
            onCropCancel: { [weak self] in self?.canvas.cancelCrop() },
            onCropConfirm: { [weak self] in self?.canvas.confirmCrop() },
            onCropWidth: { [weak self] in self?.canvas.setCropWidth($0) },
            onCropHeight: { [weak self] in self?.canvas.setCropHeight($0) },
            onCropSwap: { [weak self] in self?.canvas.swapCropSize() },
            onCropAspect: { [weak self] in self?.canvas.applyCropAspect($0) },
            onCropRotate: { [weak self] in self?.canvas.rotateLeft() },
            onCropFlip: { [weak self] in self?.canvas.flipHorizontal() }
        )
        cropFooter.rootView = EditorCropFooter(
            state: state,
            onRevert: { [weak self] in self?.canvas.revertCropToOriginal() })
    }

    /// Hands the composed image to `onDeliver`, if any: one call site for both
    /// paths (copy, saved) so the edited variant reaches the history the same
    /// way whichever one produced it.
    func deliverComposed() {
        guard let composed = canvas.composedImage() else { return }
        onDeliver?(composed)
    }

    /// S3/S4: Copy. The bar's button and the Edit menu's ⌘C run THIS one
    /// route, so the clipboard and the delivery can never disagree about what
    /// the user just copied. When the copy landed the same pill `Save` uses
    /// (T4/S4) says exactly what happened; a compose that produced nothing
    /// stays silent — there is nothing the copy did.
    func copyDocument() {
        guard canvas.copyToPasteboard() else { return }
        deliverComposed()
        canvas.showTransientHint("Copied to the clipboard")
    }

    // MARK: - Pin to screen (E8/S8)

    /// The ONE pin route the bar's pin button, the File menu's item and the
    /// ⌘-pass targets all ask for: compose exactly what the copy, the save
    /// and the history hold (the same `canvas.composedImage()`), hand it to
    /// `onPin` — the overlay's card route — and say what happened in the
    /// pill. The editor keeps no second pin implementation; a compose that
    /// produced nothing changes nothing (there is nothing to pin).
    func pinToScreen() {
        guard let composed = canvas.composedImage() else { return }
        onPin?(composed)
        canvas.showTransientHint("Pinned to screen")
    }

    // MARK: - The in-place Save (editor-save-in-place)

    /// Save (S1/S2): overwrites the image the editor was opened from — the
    /// file it was opened from, the history entry's stored PNG, or a
    /// capture's folder save — and never records a second capture: delivery
    /// is Save As's contract, because the history already holds what is
    /// being replaced. One composer and one encoder: the pixels are exactly
    /// `composedImage()`'s (the same ones the copy, the panel and the
    /// history take, backdrop included) and the bytes are the ONE
    /// `CaptureFile.data(for:format:)` write. Nothing to overwrite falls
    /// back to the Save As panel, so the button never lies; a failed write
    /// is said honestly in the canvas's own hint and returned as `.refused`.
    /// A nil `rewriteHistoryEntry` (a detached editor) refuses the same way.
    ///
    /// - Parameter promisedName: the name a close sheet's Save writes under
    ///   (A3) — the name the sheet rendered when it was presented, frozen by
    ///   `requestClose`. nil (⌘S, the bar's Save) renders fresh, exactly as
    ///   before.
    @discardableResult
    func saveInPlace(promisedName: String? = nil) -> CaptureEditorSaveOutcome {
        switch saveTarget {
        case let .storedFile(url):
            let outcome = saveInPlace(into: url)
            // T3/S1: only a really written file re-stamps the saved state.
            if case .savedOverFile = outcome { noteSaved() }
            return outcome
        case let .historyEntry(id):
            guard let composed = canvas.composedImageForSave(format: .png),
                let rewrite = rewriteHistoryEntry,
                rewrite(composed, id)
            else { return refuse() }
            canvas.showTransientHint("Saved to the capture history")
            Diag.log("editor rewrote history entry \(id) \(composed.width)x\(composed.height)")
            noteSaved()
            return .savedHistoryEntry
        case .capture:
            guard capture.saveToFile, capture.isUsableFolder else {
                // Nothing to overwrite (a copy-only preference, or a
                // foreign image with no usable path): the Save As panel
                // takes it, so the button never lies.
                launchSaveAsPanel()
                return .savePanelRequested
            }
            // The folder save a capture would take: the ONE name the panel
            // previews and a capture writes (the identity tokens include),
            // and the ONE `CaptureFile` encoder. The editor's composed
            // variant already carries its own backdrop, so
            // `CaptureFile.write`'s stored-backdrop pass and its downscale
            // stay out — composing the STORED padding around already-padded
            // pixels, or resampling pixels the user arranged live in the
            // editor, would silently lie about what the surface shows.
            let folder = URL(
                fileURLWithPath: capture.folder,
                isDirectory: true)
            let url = folder.appendingPathComponent(
                promisedName ?? CaptureEditorCanvas.savePanelFileName(
                    preference: capture, at: promptInstant,
                    app: canvas.fileNameContext.app,
                    displayName: canvas.fileNameContext.displayName))
            guard let written = writeInPlace(url, in: capture.format) else { return .refused }
            noteSaved()
            return .savedToFolder(written)
        }
    }

    /// The stored-file arm (S2): the file's own extension owns the format,
    /// so the written bytes are the file's, not the preference's — a JPEG
    /// opened from the Finder keeps its JPEG. A stored image whose format
    /// the writer does not name (a TIFF under Open With) has no honest
    /// overwrite: the Save As panel takes it.
    private func saveInPlace(into url: URL) -> CaptureEditorSaveOutcome {
        switch url.pathExtension.lowercased() {
        case "png":
            guard let written = writeInPlace(url, in: .png) else { return .refused }
            return .savedOverFile(written)
        case "jpg", "jpeg":
            guard let written = writeInPlace(url, in: .jpeg) else { return .refused }
            return .savedOverFile(written)
        default:
            launchSaveAsPanel()
            return .savePanelRequested
        }
    }

    /// The honest failure (S4): the button says it could not, and the
    /// outcome tells the caller.
    private func refuse() -> CaptureEditorSaveOutcome {
        canvas.showTransientHint("Couldn't save the image")
        return .refused
    }

    /// Writes the composed pixels at `url` in `format` — the ONE
    /// encoder/write the in-place save has. Returns the written URL, or nil
    /// after the honest refusal hint (S4).
    private func writeInPlace(_ url: URL, in format: CaptureFormat) -> URL? {
        guard let composed = canvas.composedImageForSave(format: format),
            let data = CaptureFile.data(for: composed, format: format)
        else {
            refuse()
            return nil
        }
        do {
            try data.write(to: url)
        } catch {
            Diag.log("editor save-in-place failed: \(url.lastPathComponent) \(error)")
            refuse()
            return nil
        }
        canvas.showTransientHint("Saved to \(url.lastPathComponent)")
        Diag.log("editor saved in place \(url.lastPathComponent) \(composed.width)x\(composed.height)")
        return url
    }

    /// S4's exact copy, built in ONE place from the URL the Save As panel
    /// handed over: success names folder AND file ("Saved to <folder>/<file>"),
    /// failure names the folder and the underlying error's own description
    /// ("Couldn't save to <folder>: <cause>") — never a made-up string.
    static func saveAsHintMessage(_ url: URL, cause: String? = nil) -> String {
        let folder = url.deletingLastPathComponent().lastPathComponent
        return cause.map { "Couldn't save to \(folder): \($0)" }
            ?? "Saved to \(folder)/\(url.lastPathComponent)"
    }

    /// The Save As panel's format (S4): the file the panel names owns it —
    /// PNG stays PNG, a .jpg/.jpeg stays JPEG — falling back to the live
    /// preference's format for an extension the writer does not name.
    private func saveAsFormat(for url: URL) -> CaptureFormat {
        switch url.pathExtension.lowercased() {
        case "png": return .png
        case "jpg", "jpeg": return .jpeg
        default: return capture.format
        }
    }

    /// Save As's ONE write (T4/S4): compose the pixels, encode them, write
    /// them, and say what happened — in the ONE pill, 2.4 s, with the
    /// failure tone when the location refuses. The silent `try?` the panel
    /// used to carry is gone: THIS is the only write Save As has, and a
    /// failed write is reported with the cause, never swallowed.
    @discardableResult
    func saveAs(to url: URL) -> Bool {
        let format = saveAsFormat(for: url)
        guard let composed = canvas.composedImageForSave(format: format),
            let data = CaptureFile.data(for: composed, format: format)
        else {
            canvas.showTransientHint("Couldn't save the image", tone: .failure)
            Diag.log("editor save-as could not compose or encode \(url.lastPathComponent)")
            return false
        }
        do {
            try data.write(to: url)
        } catch {
            // The cause is the underlying error's own description (S4):
            // "the disk is full" lives IN the error, never in this switch.
            Diag.log("editor save-as failed: \(error)")
            canvas.showTransientHint(
                Self.saveAsHintMessage(url, cause: error.localizedDescription), tone: .failure)
            return false
        }
        canvas.showTransientHint(Self.saveAsHintMessage(url))
        Diag.log("editor save-as saved \(url.lastPathComponent) \(composed.width)x\(composed.height)")
        return true
    }

    /// The completion both the real panel and the tests drive (T4/S4): the
    /// write decides everything downstream — a landed Save As delivers its
    /// copy (L7) and re-stamps the saved state (T3/S1); a failed one runs
    /// NEITHER, so a write that did not land can never be dressed as one.
    @discardableResult
    func completeSaveAs(to url: URL) -> Bool {
        guard saveAs(to: url) else { return false }
        deliverComposed()
        noteSaved()
        return true
    }

    /// The ONE Save As route: the save panel the chrome's existing save
    /// already drives, with its exact-unchanged delivery (a copy, a new
    /// capture, L7). Nothing to
    /// overwrite on `Save` lands here, so the fallback behaves exactly as
    /// the user-facing Save As does — the same panel, the same delivery when
    /// the user confirms. Tests point `presentSaveAsPanel` at a witness so a
    /// test never opens the real panel.
    func launchSaveAsPanel() {
        if let presentSaveAsPanel {
            presentSaveAsPanel(capture)
            return
        }
        // Delivery waits for the write: a cancelled save panel produced
        // nothing, so it records nothing, and a failed write delivers
        // nothing either (T4/S4) — the panel's completion is ONE call into
        // `completeSaveAs(to:)`, the same function the tests drive.
        // The same rule as the close sheet: a panel is not the canvas, so the
        // tool cursor must not follow the pointer into it.
        NSCursor.arrow.set()
        canvas.savePanel(preference: capture) { [weak self] url in
            let written = self?.completeSaveAs(to: url) ?? false
            if let self, let window = self.window {
                self.applyEditorCursor(atWindowPoint: window.mouseLocationOutsideOfEventStream)
            }
            return written
        }
    }

    // MARK: - The editor window's cursor (round four S5)

    /// The ONE decision of the editor's window (round four S5): the
    /// canvas-backed answer — the armed tool's own glyph while the pointer is
    /// over the picture, the arrow over the palette row, the title bar and
    /// the window buttons. The content routes every crossing of the whole
    /// content row through it; the canvas's own exit answers through it too,
    /// so no cursor in this window is set anywhere else.
    func cursor(atWindowPoint point: CGPoint) -> NSCursor {
        canvas.cursor(atWindowPoint: point)
    }

    /// Applies the decision at `point` to the live pointer (the crossing
    /// handlers' single call).
    func applyEditorCursor(atWindowPoint point: CGPoint) {
        cursor(atWindowPoint: point).set()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        // Only the areas this class installs: the canvas keeps its own.
        for area in trackingAreas where area.owner === self { removeTrackingArea(area) }
        // Round four S5's delivery half: nothing in the chrome ever answered
        // a cursor update, because no tracking area covered the chrome —
        // AppKit delivers the crossing and cursor-update events through an
        // area or not at all (the same limitation the canvas's own delivery
        // half documents, S7/3b). The content owns exactly the areas every
        // other cursor surface installs, covering the chrome row and the
        // canvas alike, and its handlers route through the one decision.
        addTrackingArea(
            NSTrackingArea(
                rect: bounds,
                options: [.cursorUpdate, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                owner: self,
                userInfo: nil
            )
        )
    }

    override func cursorUpdate(with event: NSEvent) {
        applyEditorCursor(atWindowPoint: event.locationInWindow)
    }

    override func mouseEntered(with event: NSEvent) {
        applyEditorCursor(atWindowPoint: event.locationInWindow)
    }

    override func mouseExited(with event: NSEvent) {
        // Leaving the content row — onto the title bar, the window buttons or
        // another app: the point is off this content's visible rect, so the
        // one decision answers the arrow (the same answer the standard
        // window chrome serves while the app is active).
        applyEditorCursor(atWindowPoint: event.locationInWindow)
    }

    override func layout() {
        super.layout()
        // S4: the chrome is ALWAYS one horizontal row at the top, whatever
        // the user's own bar stores — the snapshot is withdrawn, so this is
        // the single case `preferredSize` and `layout()` both answer to.
        // The chrome keeps its real fitting height and spans the width; the
        // canvas takes the rest.
        let chromeSize = chrome.fittingSize
        let height = chromeSize.height
        chrome.frame = CGRect(x: 0, y: bounds.height - height, width: bounds.width, height: height)
        // crop-redesign S4: while the crop is armed the footer docks at the
        // bottom and the canvas sits on it.
        let armed = state.isCropMarked
        cropFooter.isHidden = !armed
        let footerHeight = armed ? cropFooter.fittingSize.height : 0
        cropFooter.frame = CGRect(x: 0, y: 0, width: bounds.width, height: footerHeight)
        canvas.frame = CGRect(
            x: 0, y: footerHeight, width: bounds.width, height: bounds.height - height - footerHeight)
        layoutStyleStrip()
    }

    /// toolbar-style-strip S1: the strip under the bar, centred on the clicked
    /// tool's cell and kept inside the window; hidden for a tool without a
    /// style and while the crop is armed. L8: it shows only after a click on
    /// the tool, slides down out of the bar as it fades in, and goes back up
    /// as it fades out. Reduce Motion makes both instant.
    private func layoutStyleStrip() {
        let instant = reduceMotion.isOn
        guard let tool = state.visibleStyleStripTool, !state.isCropMarked else {
            dismissStyleStrip(instant: instant)
            return
        }
        let size = styleStrip.fittingSize
        let gap: CGFloat = 6
        let centre = toolCellFrames[tool]?.midX ?? bounds.midX
        let maxX = max(bounds.width - size.width - gap, gap)
        let x = min(max(centre - size.width / 2, gap), maxX)
        let target = CGRect(
            x: x, y: chrome.frame.minY - gap - size.height, width: size.width, height: size.height)
        if isStyleStripPresented, !styleStrip.isHidden {
            styleStrip.frame = target
            return
        }
        isStyleStripPresented = true
        styleStripGeneration += 1
        styleStrip.isHidden = false
        guard !instant else {
            styleStrip.frame = target
            styleStrip.alphaValue = 1
            return
        }
        styleStrip.frame = target.offsetBy(dx: 0, dy: ToolStylePanel.travel)
        styleStrip.alphaValue = 0
        NSAnimationContext.runAnimationGroup { context in
            context.duration = ToolStylePanel.showDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            styleStrip.animator().frame = target
            styleStrip.animator().alphaValue = 1
        }
    }

    /// Takes the strip away: back up into the bar and faded, then hidden.
    private func dismissStyleStrip(instant: Bool) {
        guard isStyleStripPresented || !styleStrip.isHidden else { return }
        isStyleStripPresented = false
        styleStripGeneration += 1
        guard !instant, !styleStrip.isHidden else {
            styleStrip.isHidden = true
            styleStrip.alphaValue = 1
            return
        }
        let mine = styleStripGeneration
        let tucked = styleStrip.frame.offsetBy(dx: 0, dy: ToolStylePanel.travel)
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = ToolStylePanel.hideDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            styleStrip.animator().frame = tucked
            styleStrip.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.styleStripGeneration == mine else { return }
                self.styleStrip.isHidden = true
                self.styleStrip.alphaValue = 1
            }
        })
    }
}

/// One bar: the same pill the outside bar draws — the same materials and
/// geometry rules — always as one horizontal row at the top of the editor
/// (S4: the orientation snapshot is withdrawn), with the capture's own
/// actions added to it (S3: the editor's item list is not the outside bar's
/// list) and without the outside bar's window chrome — no close button, no
/// gripper; the editor window's own traffic light and Escape close it.
struct EditorChrome: View {
    @ObservedObject var state: EditorState
    let onUndo: () -> Void
    let onRedo: () -> Void
    let onClear: () -> Void
    let onCrop: () -> Void
    let onCopy: () -> Void
    let onSave: () -> Void
    /// E8/S8: the one pin route the bar and the File menu share — the
    /// content's `pinToScreen()`, the same closure the overlay wired onto
    /// its card route.
    var onPin: () -> Void = {}
    /// E8/S8: the Save split's tooltip. A string, not a computed answer:
    /// the content builds it from the file name the editor is actually
    /// overwriting (its `saveTooltip`), and callers that build the chrome
    /// for a render check keep the shape the words "Save" named.
    var saveHelp: String = "Save"
    /// Defaults so callers that build the chrome for a render check (the
    /// selftest harness) keep their call shape; the editor always passes
    /// the real route.
    var onSaveInPlace: () -> Void = {}
    let onClose: () -> Void
    /// E11/S5: the background cell's frame hook the bar asks the surface
    /// for. The editor wires the presenter; a render check (nil) leaves the
    /// hook inert and its chrome unchanged.
    var onBackgroundFrame: ((CGRect) -> Void)? = nil
    /// toolbar-style-strip S1: the tool cells' frame hook, so the editor's
    /// strip centres on the armed tool. Nil for render checks.
    var onToolCellFrame: ((Tool, CGRect) -> Void)? = nil
    /// crop-redesign S3/S4: the crop toolbar's routes — Cancel (and the crop
    /// toggle), Crop, the W and H fields, the ⇄ swap and the aspect menu.
    /// Defaults keep the render-check callers' shape; the editor wires the
    /// canvas commands.
    var onCropCancel: () -> Void = {}
    var onCropConfirm: () -> Void = {}
    var onCropWidth: (CGFloat) -> Void = { _ in }
    var onCropHeight: (CGFloat) -> Void = { _ in }
    var onCropSwap: () -> Void = {}
    var onCropAspect: (CropAspect) -> Void = { _ in }
    var onCropRotate: () -> Void = {}
    var onCropFlip: () -> Void = {}

    /// Whether the background control's panel is open (T2/S2, R23). The
    /// truth lives on `EditorState` (`state.showsBackgroundPanel`), so the
    /// toolbar pill and the G key drive the same panel — the ONE field —
    /// and the content presents it from here: the editor's window IS a
    /// normal key window — unlike the overlay's screen bar — so a real
    /// popover is allowed over this pill, and it keeps the bar itself free
    /// of a second panel surface.

    /// The bar the chrome draws (S4). Exposed for the tests, which pin the
    /// editor's own item list — the select tool present, the close button
    /// and the gripper absent — through the same construction the body
    /// renders.
    var chromeToolbar: ToolbarView {
        ToolbarView(
            state: state,
            onUndo: onUndo,
            onRedo: onRedo,
            onClear: onClear,
            onDone: onClose,
            extraActions: [
                // Crop behaves as a tool of the editor's palette (S6): it is
                // marked from the same single armed-selection state the tools
                // mark from — picking it unmarks the active tool and picking
                // any tool unmarks it.
                ToolbarAction(symbolName: "crop", help: "Crop (C)", isSelected: state.isCropMarked, handler: onCrop),
                // The capture's background (T2/S2): the per-capture backdrop
                // control, where the image is. It opens the control beside
                // this pill; Settings keeps only the stored default, so the
                // editor edit is per capture and never persists.
                ToolbarAction(
                    symbolName: "rectangle.on.rectangle",
                    help: "Background",
                    accessibilityLabel: EditorAccessibility.backgroundLabel,
                    accessibilityHint: EditorAccessibility.backgroundHint,
                    isSelected: state.showsBackgroundPanel,
                    handler: { state.showsBackgroundPanel = true },
                    // E11/S5: the ONE cell the panel's pop anchors to — the
                    // arrow points at the Background button, never at the
                    // whole bar.
                    anchorsPop: true
                ),
                // Copy is a plain glyph action. The pin action (E8/S8) rides
                // right after it, on the ONE route the File menu's item runs
                // too. The save control is the ONE labelled split control
                // (the owner's second report — the two glyphs beside each
                // other confused "el icono ... no indica lo que la accion
                // ... hay que buscar otra solucion"): the click arm IS the
                // word "Save" — a click overwrites the image being edited,
                // and its tooltip (E8/S8) says exactly which file — and the
                // chevron menu carries "Save As…" under its own visible
                // label, so nothing reading "save" sits beside another
                // thing reading "save" again.
                ToolbarAction(
                    symbolName: "doc.on.doc",
                    help: "Copy",
                    accessibilityLabel: EditorAccessibility.copyLabel,
                    accessibilityHint: EditorAccessibility.copyHint,
                    handler: onCopy),
                ToolbarAction(
                    symbolName: "pin",
                    help: "Pin to screen",
                    accessibilityLabel: EditorAccessibility.pinToScreenLabel,
                    handler: onPin),
                ToolbarAction(
                    help: saveHelp,
                    accessibilityLabel: EditorAccessibility.saveLabel,
                    handler: onSaveInPlace,
                    label: "Save",
                    menuItems: [ToolbarAction.MenuItem(title: "Save As…", handler: onSave)]
                ),
            ],
            clearHelp: EditorAccessibility.clearLabel,
            showsWindowChrome: false,
            // The editor draws over a static captured image: tools that need a
            // live session are not offered here (advisory B). The select tool
            // belongs (S4) — it mints no mark over a still image.
            toolGroups: Tool.captureEditorGroups,
            onBackgroundFrame: onBackgroundFrame,
            onToolCellFrame: onToolCellFrame
        )
    }

    /// The bar while the crop is armed (crop-redesign S3/S4, S5): the
    /// editor's bar becomes the crop toolbar until Crop, Cancel, Return or
    /// Escape gives the crop up.
    var cropToolbar: EditorCropToolbar {
        EditorCropToolbar(
            state: state,
            onToggle: onCropCancel,
            onCancel: onCropCancel,
            onConfirm: onCropConfirm,
            onWidth: onCropWidth,
            onHeight: onCropHeight,
            onSwap: onCropSwap,
            onAspect: onCropAspect,
            onRotate: onCropRotate,
            onFlip: onCropFlip)
    }

    var body: some View {
        Group {
            if state.isCropMarked {
                cropToolbar
            } else {
                chromeToolbar
            }
        }
        .padding(.vertical, 6)
    }
}

/// The crop toolbar (crop-redesign S3/S4): [crop] [Freeform ▾] [W] ⇄ [H] |
/// [rotate] [flip] | Image size: W × H px … Cancel [Crop]; the reference's
/// unexplained round control is left out (A3).
struct EditorCropToolbar: View {
    @ObservedObject var state: EditorState
    let onToggle: () -> Void
    let onCancel: () -> Void
    let onConfirm: () -> Void
    let onWidth: (CGFloat) -> Void
    let onHeight: (CGFloat) -> Void
    let onSwap: () -> Void
    let onAspect: (CropAspect) -> Void
    var onRotate: () -> Void = {}
    var onFlip: () -> Void = {}

    /// The rotate and flip buttons' tooltips (A2).
    static let rotateHelp = "Rotate Left"
    static let flipHelp = "Flip Horizontal"

    /// The live readout of the staged rectangle, in pixels.
    static func imageSizeText(for rect: CGRect) -> String {
        "Image size: \(Int(rect.width.rounded())) × \(Int(rect.height.rounded())) px"
    }

    var body: some View {
        let draft = state.cropDraft ?? .zero
        HStack(spacing: 10) {
            Button(action: onToggle) {
                Image(systemName: "crop")
                    .frame(width: 28, height: 28)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.accentColor.opacity(0.25)))
            }
            .buttonStyle(.plain)
            .help("Leave crop")
            .accessibilityLabel("Crop")
            Menu {
                ForEach(CropAspect.allCases) { aspect in
                    Button(aspect.title) { onAspect(aspect) }
                }
            } label: {
                Text(state.cropAspect.title)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Aspect ratio")
            CropSideField(label: "W", value: draft.width, commit: onWidth)
            Button(action: onSwap) { Image(systemName: "arrow.left.arrow.right") }
                .buttonStyle(.borderless)
                .help("Swap width and height")
            CropSideField(label: "H", value: draft.height, commit: onHeight)
            Divider().frame(height: 18)
            Button(action: onRotate) { Image(systemName: "rotate.left") }
                .buttonStyle(.borderless)
                .help(Self.rotateHelp)
                .accessibilityLabel(Self.rotateHelp)
            Button(action: onFlip) { Image(systemName: "flip.horizontal") }
                .buttonStyle(.borderless)
                .help(Self.flipHelp)
                .accessibilityLabel(Self.flipHelp)
            Divider().frame(height: 18)
            Text(Self.imageSizeText(for: draft))
                .monospacedDigit()
                .foregroundStyle(.secondary)
            Spacer(minLength: 16)
            Button("Cancel", action: onCancel)
            Button("Crop", action: onConfirm)
                .buttonStyle(.borderedProminent)
                .disabled(state.cropDraft == nil)
        }
        .padding(.horizontal, 12)
        .frame(height: 42)
    }
}

/// One of the crop toolbar's W / H fields: whole pixels, committed on Return
/// or when the field gives up focus.
private struct CropSideField: View {
    let label: String
    let value: CGFloat
    let commit: (CGFloat) -> Void

    var body: some View {
        HStack(spacing: 4) {
            Text(label).foregroundStyle(.secondary)
            TextField(
                label,
                value: Binding(get: { Int(value.rounded()) }, set: { commit(CGFloat($0)) }),
                format: .number)
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .frame(width: 64)
                .accessibilityLabel(label == "W" ? "Width" : "Height")
        }
    }
}

/// The footer under the canvas while the crop is armed (crop-redesign S4):
/// "Snap to edges" with its helper text, and "Revert to Original" once a
/// crop is applied or the picture is turned or flipped (A2).
struct EditorCropFooter: View {
    static let snapLabel = "Snap to edges"
    static let snapHelp = "Hold Command ⌘ to enable snapping."
    static let revertLabel = "Revert to Original"

    @ObservedObject var state: EditorState
    let onRevert: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Toggle(Self.snapLabel, isOn: $state.cropSnapsToEdges)
                .toggleStyle(.checkbox)
            Text(Self.snapHelp)
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer(minLength: 16)
            Button(Self.revertLabel, action: onRevert)
                .disabled(!state.cropCanRevert)
        }
        .padding(.horizontal, 12)
        .frame(height: 36)
    }
}

// MARK: - Re-editable crop (S7/T11)

/// One of the eight grips of an applied crop region: four corners and four
/// edge lines. Dragging one adjusts that side of the region; dragging the
/// interior moves the region without resizing it.
enum CropHandle: Equatable {
    case topLeft, topRight, bottomLeft, bottomRight
    case top, bottom, left, right
}

/// The mapping between the canvas view and the original capture's pixels.
/// `display` is the view rect the canvas shows and `coverage` the rect of the
/// original — in pixel space — that it draws. Both axes are top-left origin:
/// pixel space because `CGImage.cropping(to:)` crops that way, and view space
/// because the canvas is flipped. Marks are never rewritten when the crop or
/// the window changes: each mark records the space it was drawn in and the
/// canvas converts it at draw, hit-test and save time through `coverage`, so
/// a mark stays glued to the pixels it annotates (S7).
struct EditorCropSpace: Equatable {
    var display: CGRect
    var coverage: CGRect
    /// How the picture has been turned or mirrored since this space was
    /// recorded (crop-redesign A2), and the size of the pixel space
    /// `coverage` names. A mark keeps its recorded space for life; when the
    /// picture turns, the space learns the turn instead, so every read of
    /// the mark — draw, hit-test, edit, save — lands on the turned picture
    /// through the same one route. The identity (every space the editor
    /// mints) leaves the mapping exactly as it always was.
    var turn: EditorOrientation = .identity
    var turnSource: CGSize = .zero

    /// Image pixels per view point.
    var pixelsPerPoint: CGFloat {
        guard display.width > 0, display.height > 0 else { return 1 }
        return coverage.width / display.width
    }

    /// Fits `coverage`'s aspect ratio into the canvas' bounds, centred.
    static func fitted(coverage: CGRect, inCanvas canvas: CGRect) -> EditorCropSpace {
        guard coverage.width > 0, coverage.height > 0, canvas.width > 0, canvas.height > 0 else {
            return EditorCropSpace(display: canvas, coverage: coverage)
        }
        let scale = min(canvas.width / coverage.width, canvas.height / coverage.height)
        let size = CGSize(width: coverage.width * scale, height: coverage.height * scale)
        let display = CGRect(
            x: canvas.midX - size.width / 2,
            y: canvas.midY - size.height / 2,
            width: size.width,
            height: size.height
        )
        return EditorCropSpace(display: display, coverage: coverage)
    }

    func pixelPoint(fromView point: CGPoint) -> CGPoint {
        let scale = pixelsPerPoint
        let recorded = CGPoint(
            x: coverage.minX + (point.x - display.minX) * scale,
            y: coverage.minY + (point.y - display.minY) * scale
        )
        guard !turn.isIdentity else { return recorded }
        return turn.map(recorded, in: turnSource)
    }

    func viewPoint(fromPixel point: CGPoint) -> CGPoint {
        let scale = pixelsPerPoint
        guard scale > 0 else { return point }
        let recorded = turn.isIdentity ? point : turn.inverse.map(point, in: turn.orientedSize(turnSource))
        return CGPoint(
            x: display.minX + (recorded.x - coverage.minX) / scale,
            y: display.minY + (recorded.y - coverage.minY) / scale
        )
    }

    /// This space once the picture — `pictureSize` pixels as it stands — is
    /// oriented by `delta` (crop-redesign A2): the view side is untouched,
    /// the pixels it names are the turned picture's. Turns compose exactly,
    /// so turning back hands the very same space back.
    func reoriented(by delta: EditorOrientation, pictureSize: CGSize) -> EditorCropSpace {
        var result = self
        if turn.isIdentity { result.turnSource = pictureSize }
        result.turn = turn.then(delta)
        if result.turn.isIdentity { result.turnSource = .zero }
        return result
    }

    func pixelRect(fromView rect: CGRect) -> CGRect {
        let first = pixelPoint(fromView: rect.origin)
        let second = pixelPoint(fromView: CGPoint(x: rect.maxX, y: rect.maxY))
        return CGRect(
            x: min(first.x, second.x),
            y: min(first.y, second.y),
            width: abs(second.x - first.x),
            height: abs(second.y - first.y)
        )
    }

    func viewRect(fromPixel rect: CGRect) -> CGRect {
        let first = viewPoint(fromPixel: rect.origin)
        let second = viewPoint(fromPixel: CGPoint(x: rect.maxX, y: rect.maxY))
        return CGRect(
            x: min(first.x, second.x),
            y: min(first.y, second.y),
            width: abs(second.x - first.x),
            height: abs(second.y - first.y)
        )
    }

    /// Re-expresses a mark drawn in `other`'s space into this space. The
    /// conversion is exact going through the original pixels; the text box
    /// and the numbered badge scale with the geometry, rotation stays
    /// metadata, and the mark's identity is never touched.
    func convert(_ stroke: Stroke, from other: EditorCropSpace) -> Stroke {
        let factor = other.pixelsPerPoint / pixelsPerPoint
        var result = stroke
        result.points = stroke.points.map { viewPoint(fromPixel: other.pixelPoint(fromView: $0)) }
        if let size = result.textSize {
            result.textSize = CGSize(width: size.width * factor, height: size.height * factor)
        }
        if let badge = result.badgeSize {
            result.badgeSize = badge * factor
        }
        // Between spaces of differently oriented pictures (crop-redesign A2)
        // the points already turned with the picture. A turn keeps a mark's
        // own rotation (turns commute); a mirror reverses it. Text stays
        // readable: its box follows the picture by its centre, upright, never
        // mirrored.
        let relative = other.turn.then(turn.inverse)
        guard !relative.isIdentity else { return result }
        if relative.isMirrored { result.rotation = -stroke.rotation }
        if stroke.tool == .text, let origin = stroke.points.first, let size = stroke.textSize {
            let centre = viewPoint(fromPixel: other.pixelPoint(fromView: CGPoint(
                x: origin.x + size.width / 2, y: origin.y + size.height / 2)))
            let scaled = result.textSize ?? size
            let corner = CGPoint(x: centre.x - scaled.width / 2, y: centre.y - scaled.height / 2)
            let shift = CGPoint(x: corner.x - result.points[0].x, y: corner.y - result.points[0].y)
            result.points = result.points.map { CGPoint(x: $0.x + shift.x, y: $0.y + shift.y) }
        }
        return result
    }

    /// The space the editor shows for a capture at a given viewport (S16/T9):
    /// the fitted mapping with the viewport composed on top — the fitted
    /// display re-placed inside the canvas by the zoom and pan, the coverage
    /// (which pixels it draws) unchanged. Everything that reads pixels
    /// through a space — drawing, hit-testing, crops, the save — keeps its
    /// exactness, because the mapping keeps going through the same pixel
    /// route.
    static func fitted(coverage: CGRect, viewport: EditorViewport, inCanvas canvas: CGRect) -> EditorCropSpace {
        let base = fitted(coverage: coverage, inCanvas: canvas)
        guard viewport != .identity, canvas.width > 0, canvas.height > 0,
            base.display.width > 0, base.display.height > 0
        else { return base }
        return EditorCropSpace(
            display: viewport.displayRect(fit: base.display, canvas: canvas),
            coverage: coverage
        )
    }
}

/// The crop frame's pure geometry (crop-redesign S2): a white thin
/// continuous border, short white brackets at the corners, white capsule
/// handles centred on the four edge midpoints and a rule-of-thirds grid inside
/// the frame — the reference's look, replacing the accent-blue brackets.
/// Everything is in view space, so the sizes stay what the pointer sees at any
/// zoom.
struct CropFrame {
    /// The border's stroke weight, view points.
    static let borderWidth: CGFloat = 1
    /// The corner brackets' arm length and weight, view points.
    static let bracketLength: CGFloat = 16
    static let bracketWidth: CGFloat = 4
    /// The capsule edge handles: length along the edge, thickness across it.
    static let edgeHandleLength: CGFloat = 26
    static let edgeHandleThickness: CGFloat = 6
    /// The thirds grid's stroke weight and opacity.
    static let gridWidth: CGFloat = 1
    static let gridAlpha: CGFloat = 0.6
    /// The frame's colour: white over the dim, read against any picture by
    /// the soft dark halo drawn under it.
    static let colour = CGColor(gray: 1, alpha: 1)
    static let halo = CGColor(gray: 0, alpha: 0.35)

    /// The eight bracket segments: at each corner two arms running inward
    /// along the edges.
    static func brackets(of rect: CGRect) -> [(from: CGPoint, to: CGPoint)] {
        let corners: [(CGPoint, CGVector)] = [
            (CGPoint(x: rect.minX, y: rect.minY), CGVector(dx: 1, dy: 1)),
            (CGPoint(x: rect.maxX, y: rect.minY), CGVector(dx: -1, dy: 1)),
            (CGPoint(x: rect.minX, y: rect.maxY), CGVector(dx: 1, dy: -1)),
            (CGPoint(x: rect.maxX, y: rect.maxY), CGVector(dx: -1, dy: -1)),
        ]
        let arm = min(bracketLength, rect.width / 2, rect.height / 2)
        return corners.flatMap { corner, inward in
            [
                (corner, CGPoint(x: corner.x + inward.dx * arm, y: corner.y)),
                (corner, CGPoint(x: corner.x, y: corner.y + inward.dy * arm)),
            ]
        }
    }

    /// The four capsule handles, top, bottom, left, right: rects centred on
    /// each edge's midpoint, long along the edge.
    static func edgeHandles(of rect: CGRect) -> [CGRect] {
        let long = edgeHandleLength, thick = edgeHandleThickness
        return [
            CGRect(x: rect.midX - long / 2, y: rect.minY - thick / 2, width: long, height: thick),
            CGRect(x: rect.midX - long / 2, y: rect.maxY - thick / 2, width: long, height: thick),
            CGRect(x: rect.minX - thick / 2, y: rect.midY - long / 2, width: thick, height: long),
            CGRect(x: rect.maxX - thick / 2, y: rect.midY - long / 2, width: thick, height: long),
        ]
    }

    /// The rule-of-thirds grid: two vertical lines, then two horizontal ones.
    static func thirds(of rect: CGRect) -> [(from: CGPoint, to: CGPoint)] {
        let x1 = rect.minX + rect.width / 3, x2 = rect.minX + rect.width * 2 / 3
        let y1 = rect.minY + rect.height / 3, y2 = rect.minY + rect.height * 2 / 3
        return [
            (CGPoint(x: x1, y: rect.minY), CGPoint(x: x1, y: rect.maxY)),
            (CGPoint(x: x2, y: rect.minY), CGPoint(x: x2, y: rect.maxY)),
            (CGPoint(x: rect.minX, y: y1), CGPoint(x: rect.maxX, y: y1)),
            (CGPoint(x: rect.minX, y: y2), CGPoint(x: rect.maxX, y: y2)),
        ]
    }
}

/// The crop toolbar's aspect presets (crop-redesign S4, A1): the
/// "Freeform ▾" menu's entries. A preset constrains the staged rectangle and
/// every later resize to its width-to-height ratio; Freeform constrains
/// nothing.
enum CropAspect: String, CaseIterable, Identifiable {
    case freeform, original, square, fourThree, threeTwo, sixteenNine

    var id: String { rawValue }

    /// The menu's label.
    var title: String {
        switch self {
        case .freeform: return "Freeform"
        case .original: return "Original"
        case .square: return "Square (1:1)"
        case .fourThree: return "4:3"
        case .threeTwo: return "3:2"
        case .sixteenNine: return "16:9"
        }
    }

    /// Width over height, or nil for Freeform. Original is the picture's own.
    func ratio(original: CGSize) -> CGFloat? {
        switch self {
        case .freeform: return nil
        case .original: return original.height > 0 ? original.width / original.height : nil
        case .square: return 1
        case .fourThree: return 4.0 / 3.0
        case .threeTwo: return 3.0 / 2.0
        case .sixteenNine: return 16.0 / 9.0
        }
    }
}

/// Pure crop geometry: regions are rects in the original capture's pixel
/// space, so every rule here is testable without AppKit.
struct EditorCropRule {
    /// The largest rect of `ratio` (width over height) inside `rect`,
    /// centred on it, its size and origin rounded to whole pixels — what an
    /// aspect preset makes of the staged rectangle (crop-redesign S4).
    static func fitted(_ rect: CGRect, toRatio ratio: CGFloat) -> CGRect {
        guard ratio > 0, rect.width > 0, rect.height > 0 else { return rect }
        var width = rect.width, height = rect.width / ratio
        if height > rect.height {
            height = rect.height
            width = height * ratio
        }
        width = max(1, width.rounded(.down))
        height = max(1, height.rounded(.down))
        return CGRect(
            x: (rect.midX - width / 2).rounded(),
            y: (rect.midY - height / 2).rounded(),
            width: width, height: height)
    }

    /// The W and H fields' rule (crop-redesign S4): `rect` resized to `size`
    /// about its centre. Each side clamps between the smallest side and the
    /// picture's; with a `ratio` the two sides shrink together so the shape
    /// holds. The result is moved back inside `bounds` and rounded to whole
    /// pixels.
    static func resized(_ rect: CGRect, to size: CGSize, ratio: CGFloat? = nil, in bounds: CGRect) -> CGRect {
        var width = min(max(size.width, minimumSide), bounds.width)
        var height = min(max(size.height, minimumSide), bounds.height)
        if let ratio, ratio > 0 {
            // Keep the shape: shrink whichever side overshoots the ratio.
            if width / height > ratio { width = height * ratio } else { height = width / ratio }
        }
        width = width.rounded()
        height = height.rounded()
        var x = (rect.midX - width / 2).rounded()
        var y = (rect.midY - height / 2).rounded()
        x = min(max(x, bounds.minX), bounds.maxX - width)
        y = min(max(y, bounds.minY), bounds.maxY - height)
        return CGRect(x: x, y: y, width: width, height: height)
    }

    /// A marquee held to `ratio`: the drag's larger extent drives, the other
    /// follows, anchored at `first` in the drag's direction, then clamped and
    /// re-fitted inside `bounds`.
    static func marquee(between first: CGPoint, and second: CGPoint, ratio: CGFloat, in bounds: CGRect) -> CGRect {
        let dx = second.x - first.x, dy = second.y - first.y
        var width = abs(dx), height = abs(dy)
        if width / ratio >= height { height = width / ratio } else { width = height * ratio }
        let rect = CGRect(
            x: dx < 0 ? first.x - width : first.x,
            y: dy < 0 ? first.y - height : first.y,
            width: width, height: height)
        let inside = clamped(rect, in: bounds)
        guard inside != rect, !inside.isEmpty else { return rect }
        return fitted(inside, toRatio: ratio)
    }

    /// Smallest side a region can keep, in original-image pixels.
    static let minimumSide: CGFloat = 8
    /// How close to a grip the pointer grabs it, in view points.
    static let defaultHandleReach: CGFloat = 10

    /// The rect the drag spans, direction-independent.
    static func marquee(between first: CGPoint, and second: CGPoint) -> CGRect {
        CGRect(
            x: min(first.x, second.x),
            y: min(first.y, second.y),
            width: abs(first.x - second.x),
            height: abs(first.y - second.y)
        )
    }

    /// Intersects the region back inside the image.
    static func clamped(_ region: CGRect, in bounds: CGRect) -> CGRect {
        region.intersection(bounds)
    }

    /// Commits the drag onto the pixel grid without letting the snap grow
    /// past the image, and keeps the region takeable even when the clamp
    /// squeezed it below the smallest side: the minimum is re-applied here
    /// so a caller cannot commit an unusable region by passing one (S7).
    static func snapped(_ region: CGRect, in bounds: CGRect) -> CGRect {
        var result = clamped(region.integral, in: bounds)
        if result.width < minimumSide, bounds.width >= minimumSide {
            let x = min(max(result.minX, bounds.minX), bounds.maxX - minimumSide)
            result.origin.x = x
            result.size.width = minimumSide
        }
        if result.height < minimumSide, bounds.height >= minimumSide {
            let y = min(max(result.minY, bounds.minY), bounds.maxY - minimumSide)
            result.origin.y = y
            result.size.height = minimumSide
        }
        return result
    }

    /// Whether the region is big enough to apply.
    static func isTakeable(_ region: CGRect) -> Bool {
        region.width >= minimumSide && region.height >= minimumSide
    }

    /// A drag on `handle` moves only the dragged side or sides; the pointer
    /// may overshoot the image or the opposite edge, so each moved edge
    /// clamps between the image border and the minimum distance from its
    /// opposite edge — the region can grow back to the border and shrink to
    /// the minimum, but never inverts (S7).
    static func region(
        from start: CGRect,
        dragging handle: CropHandle,
        to pointer: CGPoint,
        in bounds: CGRect
    ) -> CGRect {
        var result = start
        switch handle {
        case .left, .topLeft, .bottomLeft:
            let newMinX = min(max(pointer.x, bounds.minX), start.maxX - minimumSide)
            result.origin.x = newMinX
            result.size.width = start.maxX - newMinX
        case .right, .topRight, .bottomRight:
            result.size.width = min(max(pointer.x, start.minX + minimumSide), bounds.maxX) - start.minX
        case .top, .bottom: break
        }
        switch handle {
        case .top, .topLeft, .topRight:
            let newMinY = min(max(pointer.y, bounds.minY), start.maxY - minimumSide)
            result.origin.y = newMinY
            result.size.height = start.maxY - newMinY
        case .bottom, .bottomLeft, .bottomRight:
            result.size.height = min(max(pointer.y, start.minY + minimumSide), bounds.maxY) - start.minY
        case .left, .right: break
        }
        return result
    }

    /// Repositions the region by a pixel delta, clamped so it never leaves
    /// the image: the size never changes.
    /// The same corner resize with the START RECT's aspect ratio held: the
    /// pointer drives one axis, the other follows so the shape never
    /// distorts, and the corner opposite the dragged handle stays put.
    ///
    /// This is the Shift rule the board's V tool asks for, kept beside the
    /// free one so every surface that resizes with these handles gets the same
    /// answer instead of each writing its own aspect maths.
    static func lockedRegion(
        from start: CGRect,
        dragging handle: CropHandle,
        to pointer: CGPoint,
        in bounds: CGRect
    ) -> CGRect {
        guard start.width > 0, start.height > 0 else {
            return region(from: start, dragging: handle, to: pointer, in: bounds)
        }
        let free = region(from: start, dragging: handle, to: pointer, in: bounds)
        let ratio = start.width / start.height
        // The axis the pointer moved more drives the other: a vertical drag
        // feels like it is setting the height, and the width follows.
        let horizontal = abs(free.width - start.width) >= abs(free.height - start.height)
        let width = horizontal ? free.width : free.height * ratio
        let height = horizontal ? free.width / ratio : free.height
        // Anchor the corner opposite the handle: right/bottom handles keep the
        // origin, left/top ones keep the far edge.
        // A handle on the leading or top edge moves THAT edge, so the opposite
        // one is what stays put — the same anchor the free rule uses.
        let movesLeading = handle == .left || handle == .topLeft || handle == .bottomLeft
        let movesTop = handle == .top || handle == .topLeft || handle == .topRight
        var locked = CGRect(
            x: movesLeading ? free.maxX - width : free.minX,
            y: movesTop ? free.maxY - height : free.minY,
            width: width,
            height: height
        )
        // Never let the lock push the shape off the canvas the drag began on.
        if locked.maxX > bounds.maxX { locked.origin.x = max(bounds.minX, bounds.maxX - width) }
        if locked.maxY > bounds.maxY { locked.origin.y = max(bounds.minY, bounds.maxY - height) }
        if locked.minX < bounds.minX { locked.origin.x = bounds.minX }
        if locked.minY < bounds.minY { locked.origin.y = bounds.minY }
        return locked
    }

    static func region(from start: CGRect, movedBy delta: CGPoint, in bounds: CGRect) -> CGRect {
        let x = min(max(start.minX + delta.x, bounds.minX), bounds.maxX - start.width)
        let y = min(max(start.minY + delta.y, bounds.minY), bounds.maxY - start.height)
        return CGRect(origin: CGPoint(x: x, y: y), size: start.size)
    }

    /// Which grip the pointer grabs on the region's view rect, if any.
    /// Corners win over edges.
    static func handle(at point: CGPoint, on region: CGRect, reach: CGFloat = defaultHandleReach) -> CropHandle? {
        let grips: [(CGPoint, CropHandle)] = [
            (CGPoint(x: region.minX, y: region.minY), .topLeft),
            (CGPoint(x: region.maxX, y: region.minY), .topRight),
            (CGPoint(x: region.minX, y: region.maxY), .bottomLeft),
            (CGPoint(x: region.maxX, y: region.maxY), .bottomRight),
        ]
        for (anchor, grip) in grips
        where abs(point.x - anchor.x) <= reach && abs(point.y - anchor.y) <= reach {
            return grip
        }
        let alongWidth = point.x >= region.minX - reach && point.x <= region.maxX + reach
        let alongHeight = point.y >= region.minY - reach && point.y <= region.maxY + reach
        if alongWidth {
            if abs(point.y - region.minY) <= reach { return .top }
            if abs(point.y - region.maxY) <= reach { return .bottom }
        }
        if alongHeight {
            if abs(point.x - region.minX) <= reach { return .left }
            if abs(point.x - region.maxX) <= reach { return .right }
        }
        return nil
    }
}

/// What the editor holds right now, as ONE comparable value (T3/S1):
/// whether it equals the state saved last — the opening, a completed Save
/// or a completed Save As — is the ENTIRE "unsaved changes" question. The
/// applied journal steps ride beside their subjects (the marks, the applied
/// crop region, the canvas layers), so undoing back to the state the editor
/// opened with compares equal and IS clean again: a counter would have
/// called that dirt.
struct EditorDocumentFingerprint: Equatable {
    /// The applied journal steps, in order — newest last, exactly the index
    /// `EditorCropRecord` applies to.
    var appliedSteps: [EditorCropRecord.Step]
    /// The committed marks, in draw order (a mark step carries no payload:
    /// the marks themselves ride here).
    var strokes: [Stroke]
    /// The applied crop's region, or none.
    var cropRegion: CGRect?
    /// The canvas layers, in z-order.
    var canvasLayers: [CanvasLayer]
    /// The picture's orientation (crop-redesign A2): a turn or a flip is an
    /// edit, and turning back is the document the editor opened with.
    var orientation: EditorOrientation = .identity
    /// The per-capture backdrop as the composed pixels draw it. nil only on
    /// a canvas no state was ever attached to: there is no backdrop question
    /// to answer.
    var backdrop: CaptureBackdropStyle?
}

/// The applied crop's own history (S7): which region is live and the steps
/// undo/redo reverse. Crops share ONE journal with the marks (and, T12/S19
/// slice 2, with the canvas layers) so ⌘Z always pops the change that
/// happened last, whatever kind it was.
struct EditorCropRecord: Equatable {
    enum Step: Equatable {
        case marks
        case crop(previous: CGRect?)
        /// One canvas step: `previous` is the layer list before the change —
        /// an append, a remove, a restack or one whole drag. Layers are
        /// values, so the snapshot is the restore.
        case canvas(previous: [CanvasLayer])
        /// One orientation step (crop-redesign A2) — a turn, a flip, or
        /// "Revert to Original": the picture's orientation, the applied
        /// region and the layers move together, so the step keeps all three
        /// as they were.
        case frame(previous: EditorCropFrame)
        /// One background step (editor-canvas-tools S5): a dial, a pick, a
        /// whole slider drag or a preset — every dial as it was before.
        case backdrop(previous: EditorBackdropSnapshot)
    }

    /// The newest journal state of the background dials, exactly as
    /// `canvasLayers` is the newest layer list. nil until the canvas hands
    /// the journal the look the editor opened with.
    private(set) var backdrop: EditorBackdropSnapshot?

    private(set) var region: CGRect?
    /// The newest journal state of the picture's orientation (A2), kept
    /// exactly like `region`.
    private(set) var orientation: EditorOrientation = .identity
    /// The newest journal state of the canvas layers, exactly as `region` is
    /// the newest region: every journalled change refreshes it, undo and redo
    /// read the restore from it. ONE journal owns both directions; the canvas
    /// keeps no second undo system.
    private(set) var canvasLayers: [CanvasLayer] = []
    /// Applied steps, newest last. `marks` mirror the drawing session's own
    /// journal one to one, so a popped `.marks` delegates to it.
    private(set) var applied: [Step] = []
    /// Undone steps, newest last; `redo` reapplies these.
    private(set) var undone: [Step] = []
    /// The name each applied step answers to (S3), newest last and aligned
    /// with `applied` entry for entry: the bar's tooltip and the Edit menu
    /// say "Undo Arrow" instead of a nameless undo. The journal never invents
    /// a name — the canvas hands it the name of the change it journals — and
    /// the accessors below are the only way a surface reads it.
    private(set) var appliedTitles: [String] = []
    /// The name each undone step answers to (S3), newest last, aligned with
    /// `undone` the same way.
    private(set) var undoneTitles: [String] = []

    /// The journal's own step names (S3): a payload step is the change it is,
    /// and a mark step is named by whoever journals it — the tool that minted
    /// the mark, or "Clear All" for the clear that removes all of them (S2).
    private enum StepTitle {
        static let crop = "Crop"
        static let canvas = "Layer"
        static let mark = "Mark"
        static let clearAll = "Clear All"
        static let orientation = "Orientation"
        static let backdrop = "Background"
    }

    /// The name of the step the next undo reverses (S3), or nil when there is
    /// none — "Arrow" makes the bar and the menu say "Undo Arrow".
    var undoTitle: String? { appliedTitles.last }
    /// The name of the step the next redo reapplies (S3), or nil.
    var redoTitle: String? { undoneTitles.last }

    /// What an undone payload step restores, appended at undo time, aligned
    /// with the payload entries (crops and canvas steps) of `undone` in
    /// order.
    private enum RedoTarget: Equatable {
        case crop(CGRect?)
        case canvas([CanvasLayer])
        case frame(EditorCropFrame)
        case backdrop(EditorBackdropSnapshot)
    }

    /// The three things an orientation step moves, as they stand now.
    var frame: EditorCropFrame {
        EditorCropFrame(orientation: orientation, region: region, canvasLayers: canvasLayers)
    }
    private var redoTargets: [RedoTarget] = []

    var canUndo: Bool { !applied.isEmpty }
    var canRedo: Bool { !undone.isEmpty }
    /// How many steps are applied: the point an armed crop's Cancel rolls
    /// back to.
    var depth: Int { applied.count }

    /// Forgets every undone step: what a cancelled crop mode rolled back
    /// must not come back with Redo.
    mutating func discardRedo() {
        undone.removeAll()
        undoneTitles.removeAll()
        redoTargets.removeAll()
    }

    /// Applies a new region as one undoable step.
    mutating func crop(to newRegion: CGRect?) {
        applied.append(.crop(previous: region))
        appliedTitles.append(StepTitle.crop)
        undone.removeAll()
        undoneTitles.removeAll()
        redoTargets.removeAll()
        region = newRegion
    }

    /// Journals one canvas change as one undoable step: `previous` is what it
    /// changed from, `current` what it changed to — the journal keeps both
    /// directions' values so ⌘Z and ⇧⌘Z need nothing else.
    mutating func canvas(from previous: [CanvasLayer], to current: [CanvasLayer]) {
        applied.append(.canvas(previous: previous))
        appliedTitles.append(StepTitle.canvas)
        undone.removeAll()
        undoneTitles.removeAll()
        redoTargets.removeAll()
        canvasLayers = current
    }

    /// Journals one orientation step (A2) named `title` — "Rotate Left",
    /// "Flip Horizontal", "Revert to Original": the orientation, the region
    /// and the layers become `next` together, and undo restores them together.
    mutating func reframe(to next: EditorCropFrame, named title: String) {
        applied.append(.frame(previous: frame))
        appliedTitles.append(title)
        undone.removeAll()
        undoneTitles.removeAll()
        redoTargets.removeAll()
        adopt(next)
    }

    /// The look the editor opened with: the first background state, no step.
    mutating func adoptBackdropBaseline(_ baseline: EditorBackdropSnapshot) {
        backdrop = baseline
    }

    /// Journals one background change (S5): `current` replaces the newest
    /// background state, and undo restores the one before it.
    mutating func changeBackdrop(to current: EditorBackdropSnapshot) {
        guard let previous = backdrop, previous != current else {
            backdrop = current
            return
        }
        applied.append(.backdrop(previous: previous))
        appliedTitles.append(StepTitle.backdrop)
        undone.removeAll()
        undoneTitles.removeAll()
        redoTargets.removeAll()
        backdrop = current
    }

    private mutating func adopt(_ next: EditorCropFrame) {
        orientation = next.orientation
        region = next.region
        canvasLayers = next.canvasLayers
    }

    /// Journals a committed mark so the shared journal keeps the true order.
    /// Like the drawing session's own commit, it forks the redo history.
    mutating func noteMark(named title: String = StepTitle.mark) {
        applied.append(.marks)
        appliedTitles.append(title)
        undone.removeAll()
        undoneTitles.removeAll()
        redoTargets.removeAll()
    }

    /// Reverses the newest step: a crop restores its previous region, a
    /// canvas step restores its previous layers, and a mark is routed to the
    /// drawing session by the caller.
    @discardableResult
    mutating func undo() -> Step? {
        guard let step = applied.popLast() else { return nil }
        undone.append(step)
        // The name travels with the step (S3), so redo can say what it will
        // reapply without the journal having to re-derive it.
        undoneTitles.append(appliedTitles.popLast() ?? title(of: step))
        switch step {
        case .marks: break
        case let .crop(previous):
            redoTargets.append(.crop(region))
            region = previous
        case let .canvas(previous):
            redoTargets.append(.canvas(canvasLayers))
            canvasLayers = previous
        case let .frame(previous):
            redoTargets.append(.frame(frame))
            adopt(previous)
        case let .backdrop(previous):
            if let backdrop { redoTargets.append(.backdrop(backdrop)) }
            backdrop = previous
        }
        return step
    }

    /// Reapplies the newest undone step.
    @discardableResult
    mutating func redo() -> Step? {
        guard let step = undone.popLast() else { return nil }
        applied.append(step)
        appliedTitles.append(undoneTitles.popLast() ?? title(of: step))
        switch step {
        case .marks: break
        case .crop:
            if case let .crop(target) = redoTargets.last {
                redoTargets.removeLast()
                region = target
            }
        case .canvas:
            if case let .canvas(target) = redoTargets.last {
                redoTargets.removeLast()
                canvasLayers = target
            }
        case .frame:
            if case let .frame(target) = redoTargets.last {
                redoTargets.removeLast()
                adopt(target)
            }
        case .backdrop:
            if case let .backdrop(target) = redoTargets.last {
                redoTargets.removeLast()
                backdrop = target
            }
        }
        return step
    }

    /// The drawing session was hard-cleared: its history is gone, so the
    /// mark steps leave the journal. The payload steps (crops and canvas
    /// steps) keep their place, and the redo targets stay aligned with them —
    /// by payload-entry position, never by position in `undone`, which mark
    /// entries shift (S7).
    mutating func clearMarkHistory() {
        var survivingTargets: [RedoTarget] = []
        var targetIndex = 0
        for step in undone {
            guard case .marks = step else {
                // A payload entry holds the alignment slot for its target.
                if targetIndex < redoTargets.count {
                    survivingTargets.append(redoTargets[targetIndex])
                }
                targetIndex += 1
                continue
            }
        }
        redoTargets = survivingTargets
        // `removeAll(where:)` drops what the predicate accepts, so it is the
        // marks that leave, not the crops. The names leave with their steps
        // (S3): `appliedTitles` stays aligned entry for entry.
        var keptApplied: [Step] = []
        var keptAppliedTitles: [String] = []
        var keptUndone: [Step] = []
        var keptUndoneTitles: [String] = []
        for (index, step) in applied.enumerated() {
            guard case .marks = step else {
                keptApplied.append(step)
                keptAppliedTitles.append(appliedTitles.indices.contains(index)
                    ? appliedTitles[index] : title(of: step))
                continue
            }
        }
        for (index, step) in undone.enumerated() {
            guard case .marks = step else {
                keptUndone.append(step)
                keptUndoneTitles.append(undoneTitles.indices.contains(index)
                    ? undoneTitles[index] : title(of: step))
                continue
            }
        }
        applied = keptApplied
        appliedTitles = keptAppliedTitles
        undone = keptUndone
        undoneTitles = keptUndoneTitles
    }

    /// The name a step answers to when no caller handed one (S3) — used only
    /// to repair an alignment that was never broken, never to invent a name a
    /// surface reads.
    private func title(of step: Step) -> String {
        switch step {
        case .marks: return StepTitle.mark
        case .crop: return StepTitle.crop
        case .canvas: return StepTitle.canvas
        case .frame: return StepTitle.orientation
        case .backdrop: return StepTitle.backdrop
        }
    }
}

/// What one orientation step moves together (crop-redesign A2): the picture's
/// orientation, the applied region in the oriented picture's pixels, and the
/// canvas layers placed over it.
struct EditorCropFrame: Equatable {
    var orientation: EditorOrientation
    var region: CGRect?
    var canvasLayers: [CanvasLayer]
}

/// The staged crop (T4/S6): dropping the marquee — or finishing a grip drag
/// over an applied region — does NOT cut the pixels. The rectangle waits on
/// screen, grips live, until Return confirms or Escape / picking a tool
/// gives it up. `EditorCropStage` is the pure value of that wait, so the
/// transition rules (staging a drag's preview, keeping or dropping the
/// rectangle at mouseUp, confirming into exactly one journal step,/// cancelling cleanly) are a tested rule instead of flags scattered in the
/// gesture code: the canvas only wires the pointer and the keys into these
/// mutations, and the owner's "hit enter to crop" ask stays a rule, not a
/// sprinkling of booleans.
struct EditorCropStage: Equatable {
    /// The rectangle waiting for Return, in ORIGINAL-pixel space — the same
    /// rect an applied region would be, so all the crop rules read it.
    private(set) var pending: CGRect?
    /// True while a drag is reshaping the rectangle; the hint stays off
    /// during the drag and comes back when it ends.
    private(set) var isDragging = false

    /// Whether a rectangle is staged and waiting for Return.
    var isWaiting: Bool { pending != nil }

    /// Whether the canvas must draw the confirm hint right now.
    var showsHint: Bool { pending != nil && !isDragging }

    /// Stages a resting rectangle with no drag in flight (crop-redesign S1):
    /// arming the crop stages the whole picture — or the applied region when
    /// the crop is re-entered — so the frame is on screen before any drag.
    mutating func stage(_ rect: CGRect) {
        pending = rect
        isDragging = false
    }

    /// Adopts the drag's live rectangle as the staged preview.
    mutating func updatePreview(_ rect: CGRect) {
        pending = rect
        isDragging = true
    }

    /// The drag ended: the rectangle keeps waiting — still adjustable
    /// through its grips — unless it is below the minimum side, the old
    /// scratch-drag rule that refused unusable crops (S6).
    mutating func endPreview() {
        isDragging = false
        if let pending, !EditorCropRule.isTakeable(pending) {
            self.pending = nil
        }
    }

    /// Return: hands back the confirmed region — snapped to the pixel grid
    /// inside `bounds` exactly as the old mouseUp apply snapped — or nil
    /// when there is nothing takeable staged (the tool then just disarms).
    @discardableResult
    mutating func confirm(in bounds: CGRect) -> CGRect? {
        isDragging = false
        guard let pending else { return nil }
        self.pending = nil
        return EditorCropRule.isTakeable(pending) ? EditorCropRule.snapped(pending, in: bounds) : nil
    }

    /// Escape — or a tool pick: the rectangle disappears and the staged
    /// state is empty again. Nothing was ever applied, so no caller has to
    /// journal or remember anything.
    mutating func cancel() {
        pending = nil
        isDragging = false
    }
}

/// The picture plus a drawing layer, both in view space. The crop is a live
/// region of the ORIGINAL capture (S7): applying it never rebuilds the
/// bitmap from an already-cropped one, re-entering the crop shows the
/// region's edges again over the whole picture, any grip can be dragged to
/// adjust it, and undo returns to the previous region. The staged flow
/// (T4/S6) sits on top: no drag ever applies the crop, Return does.
final class CaptureEditorCanvas: NSView {
    /// The original capture, never cropped: regions are rects over these
    /// pixels (S7). "Original" here means the capture as arrived, marks
    /// included — new marks compose over it at save and copy time instead of
    /// ever being baked into the region cut.
    ///
    /// Turned or flipped (crop-redesign A2), this is the capture as oriented
    /// — derived from `originalImage`, never from a previous turn — so every
    /// rule that reads the picture (the fit, the crop, the ground, the save)
    /// works in the oriented picture's pixels without knowing about turns.
    private(set) var image: CGImage
    /// The capture exactly as it arrived; `image` is it seen through the
    /// journal's orientation, and the identity is this very image.
    private let originalImage: CGImage
    /// Observes the single selection state: picking any tool drops the
    /// staged rectangle together with the crop's marking (T4/S6).
    private var selectionObservation: AnyCancellable?
    /// Observes the per-capture background knobs (T5/S5): a change to any
    /// of the three must invalidate the canvas, or the control is dead —
    /// the defect the owner reported ("cambio las propiedades del bg en el
    /// editor pero no hace nada", L4).
    private var backdropObservations: [AnyCancellable] = []
    private var tuningObservation: AnyCancellable?
    /// The scale captured when the drag began; nil = full resolution, the
    /// value before the first slider touch and after its release alike.
    private var tuningScale: CGFloat?
    var state: EditorState? {
        didSet {
            observeSelection()
            observeBackdrop()
            // S5: the look the editor opened with is the background's first
            // journal state — the seed is not a step.
            if let state { record.adoptBackdropBaseline(state.backdropSnapshot) }
            // S3: the bar reflects THIS journal from the first frame, so a
            // fresh editor opens with Undo and Redo visibly disabled instead
            // of offering two commands that would do nothing.
            publishHistoryAvailability()
            // T3/S1: with the state attached, the document as it stands IS
            // the state the editor opened with — the first saved state every
            // later fingerprint compares against.
            stampDocumentBaseline()
        }
    }
    private var session = DrawingSession()
    /// The space each mark was recorded in — the display mapping of the
    /// moment it started. Marks are never rewritten; the renderer converts
    /// them below through their own space.
    private var spaces: [UUID: EditorCropSpace] = [:]
    /// The applied crop and its journal (S7): ⌘Z pops crops, marks and
    /// canvas steps in the order they happened.
    private var record = EditorCropRecord()

    // MARK: - The document fingerprint (T3/S1)

    /// The fingerprint of the last saved state — what the editor opened
    /// with, or what a completed Save / Save As left (T3/S1). nil only
    /// before the state attaches: there is no opened state to compare with
    /// yet, and no publishing routes reach this before that point.
    private(set) var documentBaseline: EditorDocumentFingerprint?

    /// Announced at every document mutation (T3/S1): the journal mutations
    /// publish through `publishHistoryAvailability`, the backdrop knobs
    /// from `observeBackdrop`. The content compares the fingerprint with
    /// the baseline and owns the dot, the title and the close sheet seam.
    var onDocumentChange: (() -> Void)?

    /// A document change announced but not yet published (the backdrop knob's
    /// one-hop deferral): the value has already landed, only the publish is
    /// waiting. A close that arrives in that gap flushes it first, so the gate
    /// always answers about the document as it stands.
    private var documentChangePending = false

    /// Publishes a change the deferral left waiting. Safe to call at any time:
    /// it does nothing when nothing is pending, and calling it from the hop's
    /// own closure clears the flag so the publish never runs twice.
    func flushPendingDocumentChange() {
        guard documentChangePending else { return }
        documentChangePending = false
        onDocumentChange?()
    }

    /// The value the "unsaved changes" question compares (T3/S1): the
    /// canvas alone owns the journal, the marks and the composition, so it
    /// alone can fingerprint the document. One method, never a second copy
    /// of a field list.
    func documentFingerprint() -> EditorDocumentFingerprint {
        EditorDocumentFingerprint(
            appliedSteps: record.applied,
            strokes: session.strokes,
            cropRegion: record.region,
            canvasLayers: composition.layers,
            orientation: record.orientation,
            backdrop: state?.backdropStyle)
    }

    /// Re-stamps the saved-state fingerprint (T3/S1): the state attach
    /// (the opening) and every successful save route call this — the
    /// document as it stands IS the saved state from that moment.
    func stampDocumentBaseline() {
        documentBaseline = documentFingerprint()
    }
    /// S3/S4: the editor's own copy route, so the Edit menu's ⌘C runs exactly
    /// what the bar's Copy button runs — one behaviour, one closure, set by
    /// the content that owns the delivery.
    var onCopyDocument: (() -> Void)?
    /// The composable canvas (S19 slice 2): the original capture as the base
    /// and the layers the editor received. Its placements live in the same
    /// pixel space `EditorCropSpace.coverage` names, so the view maps them
    /// through the ONE crop-space/viewport route — no view coordinates inside
    /// the model, and no second mapping that can drift from the viewport's.
    private(set) var composition: CanvasComposition
    /// The staged rectangle waiting for the user's Return (T4/S6). No drag
    /// applies the crop any more — the pointer only reshapes this through the
    /// stage's rules, and Return is the only route into the journal.
    private var stage = EditorCropStage() {
        // crop-redesign S3/S4: the toolbar's W and H fields and its "Image
        // size" readout read the staged rectangle through the state.
        didSet {
            if stage.pending != oldValue.pending { state?.cropDraft = stage.pending }
        }
    }
    /// The aspect preset's ratio (width over height) the staged rectangle is
    /// held to, or nil for Freeform (crop-redesign S4, A1). The swap inverts
    /// it, so a 4:3 frame swapped is held to 3:4.
    private var cropRatio: CGFloat?
    /// The crop gesture is armed exactly when crop is the editor's selected
    /// item (S6): one state drives the palette's marking and the mouse, never
    /// two flags.
    private var isCropping: Bool {
        state?.isCropMarked ?? false
    }

    // MARK: - Zoom and pan (S16/T9)

    /// The viewport over the current fit: how the capture is zoomed and panned
    /// for precise annotation. The pure rules live in `EditorViewport`
    /// (StareCore); the canvas only feeds it gestures.
    private var viewport = EditorViewport()

    /// Adapts to a new state: sink onto the one selection (S6) so a tool
    /// pick — routed through `EditorState` — also ungates the staged
    /// rectangle, and sink onto the background knobs (S5) so a slider move
    /// repaints the picture the next display pass brings. One selection
    /// state owns the marking; the three knobs own the composed ground.
    private func observeSelection() {
        selectionObservation = state?.$captureSelection.sink { [weak self] selection in
            guard let self else { return }
            switch selection {
            case .tool:
                self.cropArmedDepth = nil
                self.dropStagedRectangle()
            case .crop:
                if self.cropArmedDepth == nil { self.cropArmedDepth = self.record.depth }
                self.stageArmedFrame()
            }
        }
    }

    private func observeBackdrop() {
        guard let state else { return }
        func observe<T>(_ publisher: Published<T>.Publisher) -> AnyCancellable {
            // T3/S1: a backdrop knob is a document change — the fingerprint
            // follows the same values the pixels compose. @Published emits
            // on willSet, so the exact read needs one deferral: the hop
            // lets the assignment land first, then the one publish runs —
            // the same repaint the sink already asked for, without a second
            // observer grid.
            publisher.sink { [weak self] _ in
                guard let self else { return }
                // A knob change changes the style — the DRAG signal comes
                // from the panel's Sliders themselves (`isTuningBackdrop`).
                // A deliberate change with no drag composes full resolution
                // straight away; a drag's step composes the preview, S4.
                self.needsDisplay = true
                // The hop lets the assignment land (willSet fires first), and
                // it is also a gap: a close processed inside it read a stale
                // answer and skipped the sheet, discarding the knob change
                // (findings R1-deferred-publish-race and R3-unch2). The flag
                // is what `flushPendingDocumentChange()` uses to publish NOW
                // when a close arrives first.
                self.documentChangePending = true
                DispatchQueue.main.async {
                    self.journalBackdropIfChanged()
                    self.flushPendingDocumentChange()
                }
            }
        }
        backdropObservations = [
            observe(state.$backdropPadding),
            observe(state.$backdropCornerRadius),
            observe(state.$backdropShadow),
            observe(state.$backdropBackground),
            observe(state.$backdropInset),
            observe(state.$backdropAutoBalance),
            observe(state.$backdropShadowStrength),
            // B4/R1: the shadow's three geometry dials ride the same one
            // observer grid — a dial move invalidates the canvas exactly
            // like every other backdrop knob does.
            observe(state.$backdropShadowAngle),
            observe(state.$backdropShadowDistance),
            observe(state.$backdropShadowDiffusion),
            // B5/R4: the background-blur switch rides the same one observer
            // grid — a toggle invalidates the canvas exactly like every
            // other backdrop knob does.
            observe(state.$backdropBlur),
            // backdrop-ratio S8: the frame's ratio and where the capture sits
            // in its slack are knobs like every other — a pick redraws and
            // is an edit the unsaved-changes question hears of.
            observe(state.$backdropRatio),
            observe(state.$backdropAlignment),
        ]
        // S4: the drag's own signal. The flag is the ONLY writer-owner — the
        // panel's Buttons never touch it — and both of its edges matter to
        // the canvas: begin captures the compose scale ONCE (the canvas's
        // pixel size, so a zoom mid-drag does not churn the cache shape);
        // release drops it, and this edge's `needsDisplay` is the S4 settle —
        // the next live compose runs at full resolution ONCE.
        tuningObservation = state.$isTuningBackdrop.sink { [weak self] tuning in
            guard let self else { return }
            self.tuningScale = tuning
                ? (self.groundPreviewScaleMeasurement?() ?? self.measuredGroundPreviewScale())
                : nil
            self.needsDisplay = true
            // S5: the release journals the whole drag as one step, once the
            // flag itself has landed (willSet fires first).
            if !tuning {
                DispatchQueue.main.async { self.journalBackdropIfChanged() }
            }
        }
    }

    // MARK: - The composed ground (T5/S5)

    /// The capture composed into its backdrop — the LIVE surface `draw`
    /// paints the canvas with — or nil when the per-capture background
    /// composes nothing. Memoized on the image, the whole style and the
    /// compose scale, so the compose rebuilds only when a dial moves, the
    /// picture changes or the drag's resolution shifts. (S4: Copy, Save and
    /// Save As NEVER take this surface — they compose fresh at full
    /// resolution inside `composedImage()`, tested in pixels.)
    var composedGround: (surface: CGImage, scale: CGFloat, layout: CaptureBackdropLayout)? {
        guard let state, state.backdropIsActive else { return nil }
        let style = state.backdropStyle.clamped
        let wallpaperPath = style.background.kind == .wallpaper ? style.background.path : ""
        let scale = liveGroundScale
        let region = groundRegion
        if let cached = groundCache,
            cached.source === image, cached.region == region,
            cached.style == style, cached.wallpaperPath == wallpaperPath,
            cached.scale == scale {
            return cached.ground
        }
        let wallpaper = wallpaperVaulted(wallpaperPath)
        // An applied crop is what the save wraps, so it is what the ground
        // wraps too: the cropped picture with ITS layout, never the whole
        // capture with the whole capture's margins.
        let picture = region.flatMap { image.cropping(to: $0) } ?? image
        guard let surface = CaptureBackdrop.composed(picture, style: style, wallpaper: wallpaper, scale: scale) else { return nil }
        // The layout, not a division: the Inset dial makes the vertical
        // margins differ, so the picture inside the surface is NOT at the
        // uniform margin this used to assume. It stays the FULL-resolution
        // layout under a preview, too: the preview is the same composition
        // scaled, and draw anchors whatever surface with the same frame.
        let layout = CaptureBackdrop.layout(
            for: CGSize(width: picture.width, height: picture.height),
            style: style
        )
        let ground = (surface: surface, scale: scale, layout: layout)
        groundCache = (
            source: image, region: region, style: style, wallpaperPath: wallpaperPath, scale: scale,
            ground: ground)
        return ground
    }

    /// The part of the capture the ground wraps: the applied crop, except
    /// while the crop is armed, when the whole picture shows to be re-marked.
    private var groundRegion: CGRect? {
        isCropping ? nil : record.region
    }

    /// Where the drawn bitmap's top-left sits in the capture's pixels: the
    /// capture's own corner with no ground; with one, one margin before the
    /// corner of the picture it wraps (the applied crop's corner when there
    /// is one).
    private func groundBitmapOrigin(_ layout: CaptureBackdropLayout?) -> CGPoint {
        guard let layout else { return .zero }
        let corner = groundRegion?.origin ?? .zero
        return CGPoint(
            x: corner.x - CGFloat(layout.leftMargin),
            y: corner.y - CGFloat(layout.topMargin))
    }

    /// The picture's own pixels as the canvas shows them: the applied crop,
    /// or the whole capture while the crop is armed or nothing is cropped.
    /// Layers and marks are clipped to it, as the save crops them.
    private var shownPictureBounds: CGRect {
        groundRegion ?? fullBounds
    }

    private var groundCache: (
        source: CGImage, region: CGRect?, style: CaptureBackdropStyle, wallpaperPath: String, scale: CGFloat,
        ground: (surface: CGImage, scale: CGFloat, layout: CaptureBackdropLayout)
    )?

    // MARK: The ground's speed (S4: the measured cost)

    /// The scale the next live compose runs at. The preview decision reads
    /// the state's `isTuningBackdrop` FIRST — the one field the panel's
    /// Sliders write through `onEditingChanged:` (S4): while a slider drag
    /// runs the live ground composes at the scale captured at its begin; any
    /// knob change WITHOUT the drag — a first step armed by nothing implied,
    /// a preset apply, a wallpaper pick — composes full resolution exactly
    /// as the shipped code always did, and the release composes ONCE at full
    /// resolution (the settle). Copy, Save and Save As never read this and
    /// always compose full resolution (tested in bytes).
    ///
    /// The measurement behind the preview decision: every slider step
    /// invalidates the cache the exact style keys and composes at full
    /// resolution inside `draw` — 168–218 ms a step on a 5K capture
    /// (5120×2880), against the 16 ms a frame owns at 60 Hz. A preview scale
    /// none (say no window or fit yet,
    /// `measuredGroundPreviewScale` answers nil) is full resolution: a
    /// canvas without a window paints nothing to guess on behalf of.
    /// The seam first: a test sets `groundPreviewScaleMeasurement` to answer
    /// without a live window (the production measurement needs a backing
    /// scale, which lives on the window).
    var groundPreviewScaleMeasurement: (() -> CGFloat?)? = nil
    private var liveGroundScale: CGFloat {
        guard let state, state.isTuningBackdrop else { return 1 }
        return tuningScale ?? 1
    }

    /// The canvas's pixel size as a compose scale: one compose pixel per
    /// device pixel the live ground covers. The ground's captured px
    /// display `pointsPerPixel` view points, and every view point is
    /// `backing` device pixels — dividing names exactly the compose
    /// pixel per device pixel, capped at full resolution because a preview
    /// never upsamples.
    static func previewScale(backing: CGFloat, capturePixelsPerPoint: CGFloat) -> CGFloat {
        guard backing > 0, capturePixelsPerPoint > 0 else { return 1 }
        return min(1, backing / capturePixelsPerPoint)
    }

    /// The production measurement. Answers nil when the window side of it
    /// does not exist (no window yet, no fit named, no backing scale) — the
    /// caller then composes full resolution, because a canvas without a
    /// window paints nothing to guess on behalf of.
    private func measuredGroundPreviewScale() -> CGFloat? {
        guard let window else { return nil }
        return Self.previewScale(
            backing: window.backingScaleFactor,
            capturePixelsPerPoint: displaySpace(armed: false).pixelsPerPoint
        )
    }

    /// S4 seam: the disk behind the wallpaper. Production is
    /// `CaptureBackdropImage.load`; the tests swap a counter in to pin the
    /// once-per-path bank.
    var wallpaperLoader: (String) -> CGImage? = CaptureBackdropImage.load

    /// S4: the wallpaper bank — every path lands here the first time draw,
    /// Copy or Save needs the image, and everything after reads the bank.
    /// The ground cache invalidates on EVERY dial move (the exact style is
    /// its key), so per-step composition re-asked the disk every step
    /// without this; and Copy and Save re-read their wallpaper per call.
    /// A path that failed once is banked as absent: one bad path costs one
    /// disk visit, never a per-draw retry of a file that is not there.
    private var wallpaperVault: [String: CGImage?] = [:]

    private func wallpaperVaulted(_ path: String) -> CGImage? {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let banked = wallpaperVault[trimmed] { return banked ?? nil }
        let read = wallpaperLoader(trimmed)
        wallpaperVault[trimmed] = read
        return read ?? nil
    }

    /// Grows a pixel coverage to the composed ground's surface: the frame
    /// the editor fits into the canvas when the background composes anything
    /// (S5), so the padded, rounded, shadowed ground is what fits — the
    /// control applies live and the arranged pixels are the delivered ones.
    private func surfaceCoverage(_ coverage: CGRect) -> CGRect {
        guard let ground = composedGround else { return coverage }
        let layout = ground.layout
        // `coverage` is top-down, so its minY is the picture's top edge: the
        // top margin grows it upward and the bottom margin downward. Growing
        // it by the ONE layout is what keeps the live surface on the exact
        // pixels the save path produces, inset and auto-balance included.
        return CGRect(
            x: coverage.minX - CGFloat(layout.leftMargin),
            y: coverage.minY - CGFloat(layout.topMargin),
            width: coverage.width + CGFloat(layout.leftMargin + layout.rightMargin),
            height: coverage.height + CGFloat(layout.topMargin + layout.bottomMargin)
        )
    }

    /// The drag on the crop. The gesture remembers nothing else: the display
    /// mapping it started with is kept beside it so the geometry stays
    /// stable under the pointer for the whole drag.
    private enum Gesture: Equatable {
        /// A fresh rubber-band selection over the armed view.
        case marquee(start: CGPoint)
        /// A grip of the staged rectangle — or of the applied region while
    /// nothing is staged — is being dragged.
        case adjusting(handle: CropHandle, start: CGRect)
        /// The staged rectangle is being moved by its interior.
        case moving(start: CGRect, grab: CGPoint)
        /// A press on an edge grip of the untouched whole-picture frame
        /// (crop-redesign S1): the first drag decides — straight across the
        /// edge moves it, anything else draws a new frame from the press.
        case edgeOrMarquee(handle: CropHandle, start: CGRect, press: CGPoint)
        /// A canvas layer is being moved by its interior: the placement where
        /// the drag began and the pixel the grab took (S19 slice 2).
        case layerMove(id: UUID, start: CGRect, grab: CGPoint)
        /// A canvas layer is being resized across a grip: the placement where
        /// the drag began and the grip itself.
        case layerResize(id: UUID, handle: CropHandle, start: CGRect)
    }
    private var gesture: Gesture?
    private var gestureSpace: EditorCropSpace?
    /// The drawing gesture in flight: the point it started at, whether the
    /// pointer ever moved away, and the committed marks it started with, so
    /// `mouseUp` can tell a genuine edit from a stray click.
    private var drawingStart: CGPoint?
    private var drawingMoved = false
    private var drawingStrokes: [Stroke]?
    /// The live gesture is an eraser drag: it removes marks instead of
    /// starting one, so it commits nothing and journals nothing.
    private var isErasing = false

    init(image: CGImage) {
        self.image = image
        originalImage = image
        composition = CanvasComposition(base: image)
        super.init(frame: .zero)
        // Drop input (S19 slice 2) and paste input (slice 3): a second capture
        // reaches the editor as a drag session — no capture-history store.
        // The adapter below only converts the drop; the rule is
        // `receiveCapture(atView:)`, which paste shares.
        registerForDraggedTypes([.fileURL, .png, .tiff])
    }

    /// The capture's {app}/{display} naming identity (S5), threaded through
    /// the editor handoff from the ONE resolution the capture tail keeps.
    /// The save panel's default name renders through it and the file the
    /// panel writes carries it, because both come from the one
    /// `savePanelFileName` call with these same values — a preview the save
    /// cannot contradict. `.unknown` is the unknown-identity case: the
    /// tokens refuse and the name falls back to the prefix, exactly as the
    /// Settings preview documents for a pane that cannot know a future
    /// capture. Internal so the tests read what a save panel will show
    /// without running one.
    var fileNameContext = CaptureEditorIdentity.unknown

    /// The canvas's own marks — the read seam the selection tests judge
    /// through (the public surface the composed image already is).
    var marks: [Stroke] { session.strokes }

    /// The set the selection is (S1/S2): a `MarkMultiSelection` in draw order,
    /// the same structure the board and the overlay already drive. A marquee
    /// fills it, ⇧ adds to and drops out of it, and a drag on a member moves
    /// it as one group.
    private var markSelection = MarkMultiSelection()

    /// The selection's primary (S5): the first mark in draw order — the ONE
    /// mark the handles, the ⌫ route and every untouched call site still
    /// name. Kept as the primary accessor over the set so a single-selection
    /// reader keeps working unchanged.
    var selectedMarkID: UUID? { markSelection.first }

    /// The whole set (S8 read seam), draw order, primary first.
    var selectedMarkIDs: [UUID] { markSelection.ids }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("CaptureEditorCanvas is created in code only")
    }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    // MARK: - Crop geometry

    /// The mapping of the current mode: while the crop is armed the canvas
    /// shows the WHOLE original — the context around the region is what makes
    /// its edges grabbable and growable (S7); otherwise it fits the applied
    /// region, or the whole image while nothing is cropped. The viewport
    /// (S16/T9) composes on top of the fit, so whatever it shows is still the
    /// same one mapping between view and pixels the rest of the editor reads.
    private func displaySpace(armed: Bool) -> EditorCropSpace {
        let full = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        var coverage = full
        if !armed, let region = record.region { coverage = region }
        // S5: the surface the editor fits is the composed ground when the
        // background composes anything — the picture's pixel frame grown by
        // the backdrop's uniform margin — so the control applies live and
        // the view shows the pixels the copy, save and history take.
        coverage = surfaceCoverage(coverage)
        let base = EditorCropSpace.fitted(coverage: coverage, viewport: .identity, inCanvas: bounds)
        reconcileViewport(against: base)
        guard viewport != .identity else { return base }
        return EditorCropSpace(
            display: viewport.displayRect(fit: base.display, canvas: bounds),
            coverage: base.coverage
        )
    }

    /// A fit the viewport was not built for resets it to ⌘0's state: a crop
    /// applied or undone, the window resized, the armed crop's whole-picture
    /// view. The fit is identified by rect AND coverage — two coverages can
    /// share a display rect (a square region fits into the same 200×200 slot
    /// as the whole capture), and only the same rect over the same pixels is
    /// the same ground. A first read adopts the fit without resetting — the
    /// viewport is the identity until a gesture moves it anyway.
    private var lastFit: (display: CGRect, coverage: CGRect)?

    private func reconcileViewport(against base: EditorCropSpace) {
        if let last = lastFit, last != (base.display, base.coverage) {
            viewport = .identity
        }
        lastFit = (base.display, base.coverage)
    }

    /// The viewport's current value, reconciled against the fit — the
    /// reconciled observable state the tests pin and ⌘0 reports.
    var viewportState: EditorViewport {
        _ = displaySpace(armed: isCropping)
        return viewport
    }

    /// The coverage whose fit the current mode's gestures stand on.
    private var currentFitCoverage: CGRect {
        var coverage = fullBounds
        if !isCropping, let region = record.region { coverage = region }
        // The same ground the display fits (S5): zoom and pan clamp against
        // the composed surface's frame, never against a frame the view does
        // not show.
        return surfaceCoverage(coverage)
    }

    /// The fitted display for a coverage, with the viewport reconciled
    /// against it.
    private func fittedBase(for coverage: CGRect) -> CGRect {
        let base = EditorCropSpace.fitted(coverage: coverage, inCanvas: bounds)
        reconcileViewport(against: base)
        return base.display
    }

    /// One multiplicative zoom step (⌘+, ⌘−, ⌘ + scroll, pinch), anchored at
    /// a view point like the board's every zoom: the pixels under the anchor
    /// stay under it (S16).
    func applyZoom(_ factor: CGFloat, anchoredAt anchor: CGPoint? = nil) {
        let fit = fittedBase(for: currentFitCoverage)
        let updated = viewport.zoomed(
            byStep: factor, anchoredAt: anchor ?? pointerAnchor(), fit: fit, canvas: bounds)
        guard updated != viewport else { return }
        viewport = updated
        needsDisplay = true
        Diag.log("editor zoom zoom=\(viewport.zoom) pan=\(viewport.pan)")
    }

    /// Pans by a view-point delta (content follows the pointer), clamped so
    /// the capture stays in sight (S16).
    func pan(byPointerDelta delta: CGSize) {
        let fit = fittedBase(for: currentFitCoverage)
        let updated = viewport.panned(by: delta, fit: fit, canvas: bounds)
        guard updated != viewport else { return }
        viewport = updated
        needsDisplay = true
        Diag.log("editor pan pan=\(viewport.pan)")
    }

    /// ⌘0 — back to the fit: pan and zoom reset together. Marks never move
    /// (they are recorded in the space of the moment they were drawn), so
    /// nothing else changes.
    func resetViewport() {
        guard viewport != .identity else { return }
        viewport = .identity
        needsDisplay = true
        Diag.log("editor viewport reset")
    }

    /// Where the pointer is, in screen coordinates: the real pointer in the
    /// app; a test that must not depend on where the person's mouse happens
    /// to be sets its own.
    var pointerScreenLocation: () -> CGPoint = { NSEvent.mouseLocation }

    /// The anchor a keyboard zoom uses: the pointer's view point — keys zoom
    /// where the user is looking — falling back to the canvas centre when the
    /// pointer does not sit on this window. The board's rule, verbatim.
    private func pointerAnchor() -> CGPoint {
        guard let window else { return CGPoint(x: bounds.midX, y: bounds.midY) }
        let location = window.convertPoint(fromScreen: pointerScreenLocation())
        let anchor = convert(location, from: nil)
        return bounds.contains(anchor) ? anchor : CGPoint(x: bounds.midX, y: bounds.midY)
    }

    /// Space is held: drags pan the capture instead of drawing, and a
    /// middle-button drag pans too — the board's gesture, on the editor.
    private var isSpacePanning = false
    private var isMiddlePanning = false
    private var lastPanPoint: CGPoint?
    private var isPanning: Bool { (isSpacePanning || isMiddlePanning) && lastPanPoint != nil }
    /// ⌘ + scroll is zooming: a magnifier cursor shows while the gesture
    /// runs, through the same `ScrollZoom.Gesture` state machine the board
    /// uses, so the direction lock and the momentum rejection come for free.
    private var isZoomScrolling = false
    private var lastZoomScrollDelta: CGFloat = 0
    private var scrollZoomGesture = ScrollZoom.Gesture()
    /// The scroll gesture under way started as a zoom, so its momentum tail
    /// is the zoom's and never pans (`BoardScrollPan`).
    private var scrollGestureWasZoom = false

    /// The space strokes are placed in: a live gesture keeps the mapping it
    /// started with, everything else uses the current one.
    private var activeSpace: EditorCropSpace {
        gestureSpace ?? displaySpace(armed: isCropping)
    }

    /// The bounds of the original capture, in its own pixel space.
    private var fullBounds: CGRect {
        CGRect(x: 0, y: 0, width: image.width, height: image.height)
    }

    // MARK: - Drawing

    /// Draws a bitmap upright into a rect of this flipped view: CoreGraphics
    /// draws images bottom-up, so the flip is about the rect's own centre.
    static func drawUpright(_ image: CGImage, in rect: CGRect, context: CGContext) {
        context.saveGState()
        context.translateBy(x: 0, y: rect.midY)
        context.scaleBy(x: 1, y: -1)
        context.translateBy(x: 0, y: -rect.midY)
        context.draw(image, in: rect)
        context.restoreGState()
    }

    /// The side of one checkerboard square, in points.
    static let checkerboardSquare: CGFloat = 8

    /// The checkerboard drawn under the picture: white and light grey
    /// squares, the convention every image editor uses for transparency.
    static let checkerboardColour: NSColor = {
        let side = checkerboardSquare
        let tile = NSImage(size: CGSize(width: 2 * side, height: 2 * side), flipped: false) { rect in
            NSColor.white.setFill()
            rect.fill()
            NSColor(white: 0.84, alpha: 1).setFill()
            CGRect(x: 0, y: 0, width: side, height: side).fill()
            CGRect(x: side, y: side, width: side, height: side).fill()
            return true
        }
        return NSColor(patternImage: tile)
    }()

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        // Adaptive backdrop: the editor has to read in both system appearances.
        context.setFillColor(NSColor.underPageBackgroundColor.cgColor)
        context.fill(bounds)

        let space = activeSpace
        // The pixels the view covers, drawn upright in the flipped view: the
        // full bitmap is placed so `coverage` lands in `display`, and the
        // parts outside the crop are clipped away. When the per-capture
        // background composes anything, the bitmap is the composed GROUND
        // (S5): the exact surface the copy, save and history paths take —
        // the capture inside its padded, rounded, shadowed frame — so the
        // control applies live and the arranged pixels are the delivered
        // ones. The frame math is unchanged: `coverage` already grows to the
        // surface, and the composition pads the capture symmetrically, so
        // the surface is placed at the same margin inside the display.
        let pointsPerPixel = space.pixelsPerPoint > 0 ? 1 / space.pixelsPerPoint : 0
        let ground = composedGround
        let base = ground?.surface ?? image
        // The frame anchors the drawn BITMAP, and the bitmap's (0,0) is the
        // picture's top-left only when the compose is nothing: the composed
        // ground starts one layout margin BEFORE the picture on both axes in
        // the coverage's own coordinates (R21), the same margins the
        // coverage grows by. Anchoring at the picture's (0,0) anyway slid
        // the ground sideways by one margin — the inset reached the left and
        // bottom edges twice and no top or right edge at all.
        let bitmapOrigin = groundBitmapOrigin(ground?.layout)
        let frame = CGRect(
            x: space.display.minX - (space.coverage.minX - bitmapOrigin.x) * pointsPerPixel,
            y: space.display.minY - (space.coverage.minY - bitmapOrigin.y) * pointsPerPixel,
            // The frame is sized by the FULL ground canvas, not the surface
            // on hand: a preview ground (S4) is the same composition at a
            // smaller scale, and draw scales it into the SAME frame — the
            // drag shows fewer pixels in the same place, and at scale 1 the
            // canvas width is the surface's width, so the bytes here are
            // exactly what they always were (S6).
            width: CGFloat(ground.map { Int($0.layout.canvas.width) } ?? image.width) * pointsPerPixel,
            height: CGFloat(ground.map { Int($0.layout.canvas.height) } ?? image.height) * pointsPerPixel
        )
        context.saveGState()
        context.clip(to: space.display)
        // What the picture leaves transparent shows as the usual checkerboard
        // (the owner on build 37): a shadow cast into a None background's
        // transparent padding is visible while it is edited. Only under the
        // picture's own frame; the window around it keeps its backdrop.
        context.saveGState()
        context.setFillColor(Self.checkerboardColour.cgColor)
        context.fill(frame)
        context.restoreGState()
        // Each bitmap is drawn upright about its OWN rect: flipping the whole
        // context about the display's centre placed a bitmap right only when
        // it was centred on the display, so an applied crop showed the
        // mirrored band of the picture ("recorta otra cosa").
        Self.drawUpright(base, in: frame, context: context)
        // The layers ride the same flip and the same mapping (S19 slice 2):
        // z-order bottom to top, each drawn into the view rect its placement
        // maps to through the space — what the save flattens is what shows.
        // They never reach the backdrop's padding: the compositor composes
        // them over the CAPTURE before the backdrop wraps it, so the clip
        // is the picture's own rect (the display's when the background is
        // off — today's exact behaviour).
        let pictureRect = space.display.intersection(space.viewRect(fromPixel: shownPictureBounds))
        context.clip(to: pictureRect)
        for layer in composition.layers {
            Self.drawUpright(layer.image, in: space.viewRect(fromPixel: layer.placement), context: context)
        }
        context.restoreGState()

        // Every mark is placed through the space it was recorded in, so the
        // crop refitting or the window moving never dislocates it (S7). The
        // marks reach the whole composed canvas, the backdrop's padding
        // included (editor-canvas-tools S1/S2): the save composites them over
        // the composed canvas, so the clip is the ground's surface, not the
        // capture. With no backdrop the surface IS the picture.
        // Round four S2: a selection drag replaces its committed mark with
        // the ONE preview on the drawn set, so the dashed chrome (which
        // already tracked the preview) and the ink land together — the frame
        // used to travel alone and the ink dropped in only at mouseUp.
        // Round four S3: blur marks never go through `MarkRenderer.draw`'s
        // geometry stroke here (that path drew only the 0-width outline, while
        // the committed capture was the patch): they paint their redaction
        // live through the ONE dispatch (`drawLiveMark` below, whose blur
        // branch is `drawLiveBlur` — the compositor's own crop rule).
        context.saveGState()
        context.clip(to: space.display.intersection(space.viewRect(fromPixel: surfaceCoverage(shownPictureBounds))))
        let livePreview = selectionPreview
        let liveGroup = groupPreviews
        var marks = session.visibleStrokes
        if let livePreview { marks.removeAll { $0.id == livePreview.id } }
        if !liveGroup.isEmpty { marks.removeAll { mark in liveGroup.contains { $0.id == mark.id } } }
        for mark in marks {
            drawLiveMark(space.convert(mark, from: spaces[mark.id] ?? space), space: space, in: context)
        }
        // S3: a group move draws every member's preview live, each through
        // its own recorded space, so the whole group travels with the drag —
        // same vocabulary as the one-mark round-four fix. The primary draws
        // last, as the top mark under the pointer.
        for preview in liveGroup where preview.id != livePreview?.id {
            drawLiveMark(
                space.convert(preview, from: spaces[preview.id] ?? space),
                space: space, in: context)
        }
        if let livePreview {
            drawLiveMark(
                space.convert(livePreview, from: spaces[livePreview.id] ?? space),
                space: space, in: context)
        }
        context.restoreGState()

        if isCropping {
            drawCropOverlay(space: space, region: stage.pending ?? record.region, in: context)
        } else {
            // The selected layer's outline, the ⌥-selection made visible —
            // the same white-square vocabulary the crop's grips draw.
            if let id = selectedLayerID, let layer = composition.layer(withID: id) {
                let rect = space.viewRect(fromPixel: layer.placement)
                context.setStrokeColor(CGColor(gray: 1, alpha: 0.9))
                context.setLineWidth(1.5)
                context.addRect(rect)
                context.strokePath()
                let side: CGFloat = 8
                context.setFillColor(CGColor(gray: 1, alpha: 1))
                context.setStrokeColor(CGColor(gray: 0, alpha: 0.5))
                context.setLineWidth(1)
                for grip in [CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
                             CGPoint(x: rect.minX, y: rect.maxY), CGPoint(x: rect.maxX, y: rect.maxY)] {
                    let square = CGRect(x: grip.x - side / 2, y: grip.y - side / 2, width: side, height: side)
                    context.addRect(square)
                    context.drawPath(using: .fillStroke)
                }
            }
            // S3: the mark selection's chrome — a dashed box for EVERY
            // selected member (S5), with the handles and the knob on the
            // primary alone — drawn in view points so the handles keep their
            // on-screen size at any zoom, over each mark converted through
            // its own recorded space.
            drawMarkSelectionChrome(space: space, in: context)
            // S1: the marquee band while a select-tool drag runs — a thin
            // accent rectangle over the drag, no fill, exactly the overlay's
            // own drawn vocabulary.
            drawMarquee(in: context)
        }

        // T7/S7: the zoom control — chrome in the bottom-right corner, a second
        // door to the viewport the canvas already owns, never a second state
        // (and nothing of the pill's expiry). It steps aside while the crop is
        // armed: the crop's own frame reaches that corner with its bracket and
        // its grip, and the gesture owns the whole canvas until it is confirmed
        // or given up, so the pixel the user is aiming at must be the picture,
        // not a control.
        if !isCropping {
            drawZoomControl(in: context)
        }
        drawHint(in: context)

        // The transient hint (editor-save-in-place S4): what a chrome action
        // just did — a save — in the pill the crop hint and the overlay's
        // hints draw, gone after its seconds.
        drawTransientHint(in: context)
    }

    // MARK: - The transient hint (editor-save-in-place S4)

    /// One transient status message drawn as the app's own pill (the crop
    /// hint's vocabulary: dark rounded pill, white text) — how a save says
    /// “it happened”, and honestly says when it didn't. One message at a
    /// time; a show replaces the last, and the expiry is scheduled so the
    /// pill leaves by itself. A hint may carry an "Undo" link (S2) whose
    /// rect is decided by the ONE layout used for drawing and hit testing.
    private var transientHint: (message: String, until: Date, showsUndoLink: Bool, tone: HintTone, linkRect: CGRect?)?
    private var transientHintExpiry: DispatchWorkItem?

    /// The pill's tone (T4/S4): the ONE feedback pill gets a voice — a
    /// landed save, capture-history rewrite, clear or copy reads neutral
    /// (the pill's own dark material); a save that FAILED reads red, so
    /// “Couldn't save…” is seen as the bad news it is. One surface, two
    /// tones — never a second feedback mechanism.
    enum HintTone { case neutral, failure }

    /// The pill's link word (S2).
    private static let transientHintActionTitle = "Undo"

    /// The pill's geometry: the dark rounded pill and, when the hint carries
    /// one, the "Undo" link's rect beside the message — one place, so the
    /// drawing and the mouse hit test can never disagree about where the
    /// link lives.
    private func transientHintLayout(message: String, showsUndoLink: Bool) -> (pill: CGRect, link: CGRect?) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium)
        ]
        let textSize = (message as NSString).size(withAttributes: attributes)
        let padding = CGSize(width: 14, height: 8)
        let pillHeight = textSize.height + padding.height * 2
        var contentWidth = textSize.width
        var linkRect: CGRect? = nil
        if showsUndoLink {
            let gap: CGFloat = 12
            let linkSize = (Self.transientHintActionTitle as NSString).size(withAttributes: attributes)
            contentWidth += gap + linkSize.width
            // The link's clickable rect: the label with a small margin so a
            // human click does not need pixel aim.
            linkRect = CGRect(
                x: padding.width + textSize.width + gap - 3,
                y: padding.height - 3,
                width: linkSize.width + 6,
                height: linkSize.height + 6)
        }
        let pillWidth = contentWidth + padding.width * 2
        let pill = CGRect(
            x: bounds.midX - pillWidth / 2,
            y: bounds.maxY - pillHeight - 12,
            width: pillWidth,
            height: pillHeight
        )
        linkRect?.origin.x += pill.minX
        linkRect?.origin.y += pill.minY
        return (pill, linkRect)
    }

    /// Puts `message` up for `seconds`, replacing whatever was shown. With
    /// `undoLink` the pill carries an "Undo" link that runs the canvas's own
    /// undo until the pill expires (S2); the tone (T4/S4) decides the
    /// material — neutral by default, `.failure` for a save that failed.
    func showTransientHint(
        _ message: String, seconds: TimeInterval = 2.4, undoLink: Bool = false,
        tone: HintTone = .neutral
    ) {
        transientHintExpiry?.cancel()
        lastTransientHintSeconds = seconds
        let layout = transientHintLayout(message: message, showsUndoLink: undoLink)
        transientHint = (message, Date().addingTimeInterval(seconds), undoLink, tone, layout.link)
        let expiry = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.transientHint = nil
            self.transientHintExpiry = nil
            self.needsDisplay = true
        }
        transientHintExpiry = expiry
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: expiry)
        needsDisplay = true
    }

    /// How long the most recent hint was given (S2): the seam the tests pin
    /// the clear pill's 4 s through, without waiting on a clock.
    private(set) var lastTransientHintSeconds: TimeInterval?

    /// The live hint's message while it is up, or nil — the seam the
    /// tests pin the button's honesty through.
    var transientHintMessage: String? {
        guard let hint = transientHint, Date() < hint.until else { return nil }
        return hint.message
    }

    /// The live hint's Undo link rect in view coordinates, or nil (S2): no
    /// live hint carrying a link means there is no link — the region dies
    /// with the hint.
    var transientHintLinkRect: CGRect? {
        guard let hint = transientHint, hint.showsUndoLink, Date() < hint.until else { return nil }
        return hint.linkRect
    }

    /// The live hint's tone, or nil when nothing is up (T4/S4) — the seam
    /// the tests pin the failure pill's red through, without reading pixels.
    var transientHintTone: HintTone? {
        guard let hint = transientHint, Date() < hint.until else { return nil }
        return hint.tone
    }

    /// The pill: centred at the bottom edge of the canvas, the dark rounded
    /// pill the crop hint draws — same material, same text style, no
    /// placement rule beside it.
    private func drawTransientHint(in context: CGContext) {
        guard let hint = transientHint, Date() < hint.until else {
            transientHint = nil
            return
        }
        let font = NSFont.systemFont(ofSize: 13, weight: .medium)
        let text = hint.message as NSString
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.white,
        ]
        let layout = transientHintLayout(message: hint.message, showsUndoLink: hint.showsUndoLink)
        let padding = CGSize(width: 14, height: 8)
        let pill = layout.pill
        // T4/S4: the tone is the material. Neutral keeps the crop hint's
        // own dark pill; failure reads red — the same pill, one surface.
        switch hint.tone {
        case .neutral:
            context.setFillColor(CGColor(gray: 0, alpha: 0.74))
        case .failure:
            context.setFillColor(CGColor(srgbRed: 0.82, green: 0.15, blue: 0.12, alpha: 0.88))
        }
        context.addPath(
            CGPath(
                roundedRect: pill,
                cornerWidth: pill.height / 2,
                cornerHeight: pill.height / 2,
                transform: nil
            )
        )
        context.fillPath()
        text.draw(
            at: CGPoint(x: pill.minX + padding.width, y: pill.minY + padding.height),
            withAttributes: attributes
        )
        // S2: the clear pill's Undo link — underlined, and dead once the
        // hint expires because the hit test only answers a live hint.
        if let link = layout.link, hint.showsUndoLink {
            transientHint?.linkRect = link
            let linkAttributes: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: NSColor.linkColor,
                .underlineStyle: NSUnderlineStyle.single.rawValue,
            ]
            (Self.transientHintActionTitle as NSString).draw(
                at: CGPoint(x: link.minX + 3, y: link.minY + 3),
                withAttributes: linkAttributes
            )
        }
    }

    // MARK: - The zoom control (T7/S7)

    /// The control's symbols (S7, the owner's own glyphs).
    private static let zoomOutTitle = "−"
    private static let zoomInTitle = "+"

    /// The readout (S7): "Fit" at the fit and the percentage relative to the
    /// FITTED size otherwise ("250%"), never above the range's 8×. ONE place
    /// for the rule — the drawing reads this same value, never a string built
    /// twice.
    static func zoomReadout(for viewport: EditorViewport) -> String {
        guard viewport.zoom > EditorViewport.minZoom else { return "Fit" }
        return "\(Int((viewport.zoom * 100).rounded()))%"
    }

    /// The live readout, the seam the tests judge the S7 rule through.
    var zoomControlReadout: String { Self.zoomReadout(for: viewportState) }

    /// Whether one step in / out changes the viewport: the + and − symbols
    /// draw dimmed at the clamps (1×, 8×), so the control never invites a
    /// dead click. The same clamp `EditorViewport.zoomed(to:)` applies —
    /// the target's zoom is anchor-independent, so the check needs no
    /// gesture anchor.
    private func clampedStepTarget(_ step: CGFloat) -> CGFloat {
        min(max(viewport.zoom * step, EditorViewport.minZoom), EditorViewport.maxZoom)
    }
    private var canZoomIn: Bool { clampedStepTarget(EditorViewport.zoomStep) != viewport.zoom }
    private var canZoomOut: Bool { clampedStepTarget(1 / EditorViewport.zoomStep) != viewport.zoom }

    /// The control's three regions in view coordinates (the flipped view's:
    /// `maxY` is the visual bottom) — the ONE geometry the drawing and the
    /// mouse hit test share, so they can never disagree about where a click
    /// lands. The vocabulary is the pill's: the crop hint's dark capsule,
    /// the same 13 pt medium text, in the bottom-right corner with the
    /// pill's own 12 pt margin. The readout's slot is the widest the range
    /// ("800%" against "Fit") can name, so the bar never pulses as the
    /// percentage changes.
    // MARK: - The zoom control's accessibility (T1/S1)

    /// S1: the control is DRAWN into the canvas, so VoiceOver sees nothing
    /// unless the view publishes it. One element per region, rebuilt from the
    /// same `zoomControlRects` the drawing and the press read, so an element
    /// can never point where a click would not land — and each presses through
    /// the canvas's own zoom functions (the ⌘+/⌘−/⌘0 route), never a second
    /// state.
    override func accessibilityChildren() -> [Any]? {
        var elements: [CanvasAccessibilityButton] = []

        // S2: the marks and pasted layers come first — the order they were
        // made — each with its on-screen frame and its Select/Delete actions.
        // They are published whenever the canvas draws them, crop armed
        // included: only the zoom control is what the crop puts away.
        for item in contentAccessibilityItems {
            let element = CanvasAccessibilityButton()
            element.setAccessibilityElement(true)
            element.setAccessibilityRole(.button)
            element.setAccessibilityParent(self)
            element.setAccessibilityLabel(item.label)
            element.setAccessibilityFrame(screenRect(for: item.frame))
            element.setAccessibilityCustomActions([
                NSAccessibilityCustomAction(
                    name: EditorAccessibility.selectActionName
                ) { [weak self] in
                    item.select()
                },
                NSAccessibilityCustomAction(
                    name: EditorAccessibility.deleteActionName
                ) { [weak self] in
                    item.delete()
                },
            ])
            elements.append(element)
        }

        // The crop puts the control away with its drawing, so with the crop
        // armed there is nothing to answer for — the same gate the press has.
        guard !isCropping else { return elements }
        let rects = zoomControlRects
        let regions: [(label: String, hint: String, rect: CGRect, press: () -> Void)] = [
            (EditorAccessibility.zoomOutLabel, EditorAccessibility.zoomOutHint, rects.minus, zoomOut),
            (
                EditorAccessibility.zoomReadoutLabel(for: zoomControlReadout),
                EditorAccessibility.zoomReadoutHint,
                rects.label,
                resetViewport
            ),
            (EditorAccessibility.zoomInLabel, EditorAccessibility.zoomInHint, rects.plus, zoomIn),
        ]
        elements += regions.map { region in
            let element = CanvasAccessibilityButton()
            element.setAccessibilityElement(true)
            element.setAccessibilityRole(.button)
            element.setAccessibilityParent(self)
            element.setAccessibilityLabel(region.label)
            element.setAccessibilityHelp(region.hint)
            element.setAccessibilityFrame(screenRect(for: region.rect))
            element.onPress = region.press
            return element
        }
        return elements
    }

    // MARK: - The content's accessibility (T2/S2)

    /// One published entry of the canvas's content: what it reads, where it
    /// sits, and the Select/Delete routes of the thing it stands for — a
    /// mark's and a layer's own routes, never one shared translation.
    private struct ContentAccessibilityItem {
        let label: String
        let frame: CGRect
        let select: () -> Bool
        let delete: () -> Bool
    }

    /// S2: every mark and pasted layer the canvas shows, published as content
    /// elements — marks in draw order (the order the session committed them),
    /// then the pasted layers in z-order, the order they arrived. The list is
    /// computed from live state on every traversal, so drawn, deleted, undone
    /// and redone marks are answers to the next question, never a cached one.
    private var contentAccessibilityItems: [ContentAccessibilityItem] {
        let space = displaySpace(armed: isCropping)
        var items: [ContentAccessibilityItem] = []
        let marks = session.visibleStrokes
        for (index, stroke) in marks.enumerated() {
            items.append(
                ContentAccessibilityItem(
                    label: EditorAccessibility.markLabel(
                        stroke.tool,
                        ink: stroke.ink,
                        filled: stroke.isFilled,
                        stepNumber: stroke.stepNumber,
                        index: index,
                        total: marks.count),
                    frame: markViewRect(stroke, in: space),
                    select: { [weak self] in self?.selectAccessibilityMark(stroke.id) ?? false },
                    delete: { [weak self] in self?.deleteAccessibilityMark(stroke.id) ?? false }))
        }
        let layers = composition.layers
        for (index, layer) in layers.enumerated() {
            items.append(
                ContentAccessibilityItem(
                    label: EditorAccessibility.pastedImageLabel(index: index, total: layers.count),
                    frame: space.viewRect(fromPixel: layer.placement),
                    select: { [weak self] in self?.selectAccessibilityLayer(layer.id) ?? false },
                    delete: { [weak self] in self?.deleteAccessibilityLayer(layer.id) ?? false }))
        }
        return items
    }

    /// S2: the frames the content elements publish, in the canvas's own view
    /// coordinates, in exactly the order `accessibilityChildren()` publishes
    /// the elements — the ONE geometry the elements are built from, mapped
    /// through the same `displaySpace` the draw pass reads (zoom and pan ride
    /// inside it). Internal: the read seam the tests judge, the zoom control's
    /// `zoomControlRects` precedent.
    var contentAccessibilityFrames: [(label: String, rect: CGRect)] {
        contentAccessibilityItems.map { ($0.label, $0.frame) }
    }

    /// The frame a mark's element carries: the mark's rotated bounds as its own
    /// recorded space maps them, re-mapped through the space the canvas draws
    /// with now. The same conversion every draw pass performs — the element can
    /// never point where its mark does not render.
    private func markViewRect(_ stroke: Stroke, in current: EditorCropSpace) -> CGRect {
        let markSpace = spaces[stroke.id] ?? current
        return current.viewRect(
            fromPixel: markSpace.pixelRect(fromView: stroke.displayBounds))
    }

    /// The selection marquee (S1): a thin accent rectangle over the drag it
    /// belongs to, with no fill — the marks under it stay visible. It draws
    /// only while a marquee drag is actually running, never otherwise, in the
    /// overlay's own `drawMarquee` vocabulary.
    private func drawMarquee(in context: CGContext) {
        guard marqueeOrigin != nil, let rect = marqueeRect,
              rect.width > 0, rect.height > 0 else { return }
        context.setStrokeColor(CGColor(srgbRed: 0.25, green: 0.55, blue: 1, alpha: 0.9))
        context.setLineWidth(1)
        context.addRect(rect)
        context.strokePath()
    }

    /// S2: Select on a mark — the cursor pick's effect without the gesture: the
    /// mark takes the ONE selection (its chrome draws), no move drag is minted,
    /// and a previous selection is given up first the same way hands give it up.
    @discardableResult
    func selectAccessibilityMark(_ id: UUID) -> Bool {
        guard session.strokes.contains(where: { $0.id == id }) else { return false }
        clearMarkSelection()
        markSelection.replace(with: [id])
        needsDisplay = true
        Diag.log("editor mark selected by accessibility \(id)")
        return true
    }

    /// S2: Delete on a mark — deleting it by hand: the mark becomes the
    /// selection first (that is how hands delete), then the ⌴ route
    /// (`deleteSelectedMark`) owns the removal. No second removal path.
    @discardableResult
    func deleteAccessibilityMark(_ id: UUID) -> Bool {
        guard selectAccessibilityMark(id) else { return false }
        return deleteSelectedMark()
    }

    /// S2: Select on a pasted layer — the ⌥-click's claim without the pointer:
    /// the layer takes the selection so the keys can act on it.
    @discardableResult
    func selectAccessibilityLayer(_ id: UUID) -> Bool {
        guard let layer = composition.layer(withID: id) else { return false }
        selectedLayerID = id
        needsDisplay = true
        Diag.log("editor canvas layer selected by accessibility; layer is \(layer.image.width)×\(layer.image.height)")
        return true
    }

    /// S2: Delete on a pasted layer — deleting it by hand: the layer becomes
    /// the selection first, then the ⌫ route (`removeSelectedCanvasLayer`)
    /// owns the removal — one step of the ONE journal.
    @discardableResult
    func deleteAccessibilityLayer(_ id: UUID) -> Bool {
        guard selectAccessibilityLayer(id) else { return false }
        return removeSelectedCanvasLayer()
    }

    /// S2: the EMPTY canvas announces itself — the capture's own size,
    /// "Capture, 100×100". With content the marks are the list and the canvas
    /// steps down to a container, so VoiceOver never double-speaks.
    override func isAccessibilityElement() -> Bool {
        contentAccessibilityItems.isEmpty
    }

    override func accessibilityLabel() -> String? {
        guard contentAccessibilityItems.isEmpty else { return nil }
        return EditorAccessibility.captureLabel(width: image.width, height: image.height)
    }

    /// The element's frame speaks screen coordinates, as VoiceOver expects. A
    /// canvas with no window yet has none, and the drawing would not be on
    /// screen either.
    private func screenRect(for rect: CGRect) -> NSRect {
        guard let window else { return .zero }
        return window.convertToScreen(convert(rect, to: nil))
    }

    /// The press surface of one drawn region: it answers
    /// `accessibilityPerformPress` with the very route the click takes.
    private final class CanvasAccessibilityButton: NSAccessibilityElement {
        var onPress: (() -> Void)?

        override func accessibilityPerformPress() -> Bool {
            guard let onPress else { return false }
            onPress()
            return true
        }
    }

    var zoomControlRects: (bar: CGRect, minus: CGRect, label: CGRect, plus: CGRect) {
        let font: NSFont = .systemFont(ofSize: 13, weight: .medium)
        let attributes: [NSAttributedString.Key: Any] = [.font: font]
        let labelWidth = ceil(max(
            ("Fit" as NSString).size(withAttributes: attributes).width,
            ("800%" as NSString).size(withAttributes: attributes).width))
        let segment: CGFloat = 28
        let height: CGFloat = 28
        let margin: CGFloat = 12
        let bar = CGRect(
            x: bounds.maxX - margin - (segment + labelWidth + segment),
            y: bounds.maxY - margin - height,
            width: segment + labelWidth + segment,
            height: height)
        return (
            bar,
            CGRect(x: bar.minX, y: bar.minY, width: segment, height: height),
            CGRect(x: bar.minX + segment, y: bar.minY, width: labelWidth, height: height),
            CGRect(x: bar.maxX - segment, y: bar.minY, width: segment, height: height)
        )
    }

    /// The control drawn into the canvas's own pass (T7/S7): one dark
    /// capsule, "−" dimmed at the floor, the readout, "+" dimmed at the
    /// ceiling. Always visible — it borrows nothing from the pill's expiry.
    private func drawZoomControl(in context: CGContext) {
        let rects = zoomControlRects
        context.addPath(
            CGPath(
                roundedRect: rects.bar,
                cornerWidth: rects.bar.height / 2,
                cornerHeight: rects.bar.height / 2,
                transform: nil
            )
        )
        context.setFillColor(CGColor(gray: 0, alpha: 0.74))
        context.fillPath()

        func drawSymbol(_ symbol: String, in rect: CGRect, dimmed: Bool) {
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 13, weight: .medium),
                .foregroundColor: NSColor.white.withAlphaComponent(dimmed ? 0.35 : 1),
            ]
            let size = (symbol as NSString).size(withAttributes: attributes)
            (symbol as NSString).draw(
                at: CGPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2),
                withAttributes: attributes
            )
        }
        drawSymbol(Self.zoomOutTitle, in: rects.minus, dimmed: !canZoomOut)
        drawSymbol(zoomControlReadout, in: rects.label, dimmed: false)
        drawSymbol(Self.zoomInTitle, in: rects.plus, dimmed: !canZoomIn)
    }

    /// The mark selection's chrome (S5): the overlay's
    /// `drawSelectedMarkChrome` vocabulary, drawn per member — EVERY selected
    /// mark wears its dashed selection box; the resize handles and the
    /// rotation knob belong to the primary (first) selection alone. Each box
    /// is drawn in the current space over the mark converted from its own
    /// recorded space, so the boxes and handles sit where the marks really
    /// are; during a drag each member reads its own live preview (the
    /// primary through `selectionPreview`, the others through the group's).
    private func drawMarkSelectionChrome(space: EditorCropSpace, in context: CGContext) {
        guard let primary = selectedMarkID else { return }
        let accent = CGColor(srgbRed: 0.25, green: 0.55, blue: 1, alpha: 1)

        func memberStroke(_ id: UUID) -> Stroke? {
            if !groupPreviews.isEmpty {
                if let preview = groupPreviews.first(where: { $0.id == id }) { return preview }
            }
            if id == primary, let preview = selectionPreview { return preview }
            return session.strokes.first(where: { $0.id == id })
        }

        func selection(_ stroke: Stroke) -> MarkSelection {
            MarkSelection(stroke: space.convert(stroke, from: spaces[stroke.id] ?? space))
        }

        func box(of selection: MarkSelection) {
            context.saveGState()
            context.concatenate(
                Stroke.rotationTransform(around: selection.anchor, by: selection.rotation)
            )
            context.setStrokeColor(accent)
            context.setLineWidth(1.5)
            context.setLineDash(phase: 0, lengths: [5, 4])
            context.addRect(selection.unrotatedBounds)
            context.strokePath()
            context.restoreGState()
        }

        func handles(of selection: MarkSelection) {
            for (handle, point) in selection.handlePoints(
                rotationHandleOffset: MarkSelection.defaultRotationHandleOffset
            ) {
                if handle == .rotation {
                    let radius: CGFloat = 5
                    context.setFillColor(CGColor(gray: 1, alpha: 1))
                    context.fillEllipse(in: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2))
                    context.setStrokeColor(accent)
                    context.setLineWidth(1.5)
                    context.addEllipse(in: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2))
                    context.strokePath()
                } else {
                    let half: CGFloat = 4
                    let square = CGRect(x: point.x - half, y: point.y - half, width: half * 2, height: half * 2)
                    context.setFillColor(CGColor(gray: 1, alpha: 1))
                    context.fill(square)
                    context.setStrokeColor(accent)
                    context.setLineWidth(1.5)
                    context.stroke(square)
                }
            }
        }

        for id in markSelection.ids {
            guard let stroke = memberStroke(id) else { continue }
            box(of: selection(stroke))
        }
        if let primaryStroke = memberStroke(primary) {
            handles(of: selection(primaryStroke))
        }
    }

    /// ⌫ with a selection: EVERY selected mark leaves (S6) through the
    /// session's own removal — the overlay's own delete route
    /// (`session.remove(id:)`), so a numbered sequence stays gapless; the
    /// journal stays silent like the eraser's (removal is not undoable here,
    /// the session's redo keeps it settable when one exists). The set is
    /// dropped as one user step — one key, one gesture victim.
    @discardableResult
    func deleteSelectedMark() -> Bool {
        let ids = markSelection.ids.filter { id in
            session.strokes.contains(where: { $0.id == id })
        }
        guard !ids.isEmpty else { return false }
        // S6: the whole selection goes in ONE step — one session entry and one
        // journal step, so a single ⌘Z brings every deleted mark back. Removing
        // them one by one left one redo entry per mark and no journal step, and
        // the next ⌘Z then undid an unrelated step.
        let removedAny = session.remove(ids: ids)
        if removedAny { record.noteMark() }
        markSelection.clear()
        needsDisplay = true
        if removedAny { Diag.log("editor delete marks count=\(ids.count)") }
        return removedAny
    }

    /// The armed view (crop-redesign S2): the dimmed rest of the picture,
    /// then the frame — the thirds grid, the thin white border, the corner
    /// brackets and the capsule edge handles — over a soft dark halo so the
    /// white reads on a white picture too. The picture keeps its own
    /// brightness inside the region.
    private func drawCropOverlay(space: EditorCropSpace, region: CGRect?, in context: CGContext) {
        guard let region else { return }
        let viewRegion = space.viewRect(fromPixel: region)
        let shroud = CGMutablePath()
        shroud.addRect(bounds)
        shroud.addRect(viewRegion)
        context.setFillColor(CGColor(gray: 0, alpha: 0.35))
        context.addPath(shroud)
        context.fillPath(using: .evenOdd)

        context.saveGState()
        context.setShadow(offset: .zero, blur: 2, color: CropFrame.halo)
        // The thirds grid.
        context.setStrokeColor(CGColor(gray: 1, alpha: CropFrame.gridAlpha))
        context.setLineWidth(CropFrame.gridWidth)
        for (from, to) in CropFrame.thirds(of: viewRegion) {
            context.move(to: from)
            context.addLine(to: to)
        }
        context.strokePath()
        // The continuous border.
        context.setStrokeColor(CropFrame.colour)
        context.setLineWidth(CropFrame.borderWidth)
        context.stroke(viewRegion)
        // The corner brackets.
        context.setLineWidth(CropFrame.bracketWidth)
        context.setLineCap(.round)
        for (from, to) in CropFrame.brackets(of: viewRegion) {
            context.move(to: from)
            context.addLine(to: to)
        }
        context.strokePath()
        // The capsule edge handles.
        context.setFillColor(CropFrame.colour)
        for capsule in CropFrame.edgeHandles(of: viewRegion) {
            let radius = min(capsule.width, capsule.height) / 2
            context.addPath(CGPath(roundedRect: capsule, cornerWidth: radius, cornerHeight: radius, transform: nil))
        }
        context.fillPath()
        context.restoreGState()
    }

    /// One mark's live rendering (round four S3): blur paints the content
    /// underneath as the redaction patch (the compositor's `drawBlur` rule —
    /// the same source, the same pixel route, the same
    /// `MarkRenderer.redactionPatch` dispatch), every other tool through
    /// `MarkRenderer.draw` exactly as ever.
    private func drawLiveMark(_ stroke: Stroke, space: EditorCropSpace, in context: CGContext) {
        if stroke.tool == .blur {
            withMarkRotation(stroke, in: context) { _ in
                drawLiveBlur(stroke, in: context, space: space)
            }
            return
        }
        MarkRenderer.draw(stroke: stroke, in: context)
    }

    /// The rotation dance the compositor's own blur branch wraps its body in
    /// (the `_ = mark` indirection keeps the two-argument helper shape below
    /// close to the overlay's `withMarkRotation`).
    private func withMarkRotation(
        _ stroke: Stroke, in context: CGContext,
        _ body: (CGContext) -> Void
    ) {
        guard stroke.rotation != 0 else {
            body(context)
            return
        }
        context.saveGState()
        context.concatenate(Stroke.rotationTransform(around: stroke.anchor, by: stroke.rotation))
        body(context)
        context.restoreGState()
    }

    /// The live canvas's blur (round four S3): the content underneath the
    /// mark, redacted through `MarkRenderer.redactionPatch` — exactly the
    /// compositor's `drawBlur`: the crop over the SAME surface the canvas
    /// draws (`composedGround` when the per-capture background composes, the
    /// capture itself otherwise), the crop clipped to the surface (a mark
    /// reaching past the picture never stretches), and the patch drawn at the
    /// intersection with the flip the compositor's own placement uses. The
    /// mark still mints through `DrawingSession.begin`, so preview, live view
    /// and committed capture are one mark's three views.
    ///
    /// Round four S9: `BlurEffect.crop` (which is what `redactionPatch` runs
    /// for the blur twin) reads `pixelRect` in the crop's own BOTTOM-LEFT
    /// bitmap space — the contract both the compositor and the drawing
    /// overlay's blur honour by converting their top-down view rects with
    /// `y = source.height − maxY × scale`. The space's mapping here is
    /// top-down (the canvas is flipped, `coverage` is CGImage top-down), so
    /// BEFORE the one dispatch the rect gets the same conversion — the live
    /// patch then samples exactly the pixels under the mark, what the saved
    /// file's compositor samples. Without it the preview sampled the
    /// VERTICALLY MIRRORED strip, often a flat unrelated colour (S9's
    /// screenshots), while the saved file was correct.
    private func drawLiveBlur(_ stroke: Stroke, in context: CGContext, space: EditorCropSpace) {
        guard let first = stroke.points.first, let last = stroke.points.last else { return }
        let rect = PathBuilder.normalizedRect(from: first, to: last)
        guard rect.width > 0, rect.height > 0 else { return }
        let ground = composedGround
        let source = ground?.surface ?? image
        // The surface px per capture px: 1 on the full-resolution surface,
        // the preview's scale while the dials are tuned (S4). The patch
        // samples the surface the canvas draws — always the one scale the
        // ground ran at — and multiplies by one at full resolution, so the
        // rect below is exactly today's there.
        let groundScale = ground?.scale ?? 1
        // The patch only exists where the surface is: the crop is the mark's
        // rect clipped to the surface's own frame, in view space, exactly the
        // compositor's intersection rule. The surface's OWN rect names the
        // limit in capture px first (`groundScale` over) so a preview clips
        // the same view frame its draw runs in.
        // The surface sits where the canvas draws it: one margin before the
        // picture it wraps (`groundBitmapOrigin`), not at the capture's own
        // corner.
        let origin = groundBitmapOrigin(ground?.layout)
        let surfaceRect = space.viewRect(
            fromPixel: CGRect(
                x: origin.x, y: origin.y,
                width: CGFloat(source.width) / groundScale,
                height: CGFloat(source.height) / groundScale))
        let visible = rect.intersection(surfaceRect)
        guard !visible.isNull, !visible.isEmpty else { return }
        // The compositor's own conversion (drawBlur): the top-down view rect
        // becomes the crop's bottom-left bitmap rect (`y = height − maxY ×
        // scale`), so the patch diffs the pixels UNDER the mark, never the
        // mirrored strip below (round four S9) — sampled at the ground's own
        // scale, which is one on the full-resolution surface.
        let viewPixelRect = space.pixelRect(fromView: visible)
        let pixelRect = CGRect(
            x: (viewPixelRect.minX - origin.x) * groundScale,
            y: CGFloat(source.height) - (viewPixelRect.maxY - origin.y) * groundScale,
            width: viewPixelRect.width * groundScale,
            height: viewPixelRect.height * groundScale
        )
        guard let patch = MarkRenderer.redactionPatch(
            source,
            pixelRect: pixelRect,
            style: stroke.redactionStyle,
            scale: space.pixelsPerPoint * groundScale,
            blockScale: pictureBlockScale * groundScale
        ) else { return }
        context.saveGState()
        context.clip(to: rect)
        context.translateBy(x: visible.minX, y: visible.maxY)
        context.scaleBy(x: 1, y: -1)
        context.draw(patch, in: CGRect(origin: .zero, size: visible.size))
        context.restoreGState()
    }

    // MARK: - Eraser

    /// The eraser's screen radius, in screen points — the drawing overlay's
    /// circle size, carried over: at any zoom the pointer erases what it
    /// touches, a screen-sized circle.
    private static let eraserRadius: CGFloat = 8

    /// Erases the marks under the pointer. A mark never moves — it keeps the
    /// space of the moment it was drawn (S7) — so the pointer's view point
    /// converts through every evaluated mark's own mapping, and the circle's
    /// radius scales with the same pixels-per-point ratio the mapping uses;
    /// the erase lands where the marks render, hit-test and save, whatever
    /// the zoom or pan was when they went down or stands now. All the actual
    /// removal stays in `DrawingSession.erase` — the one erase path the
    /// drawing overlay already drives — called once per distinct recorded
    /// space so each of its hit tests runs inside the mapping the evaluated
    /// marks live in, never a second erase path beside it.
    private func erase(atView point: CGPoint) {
        let current = activeSpace
        let pixel = current.pixelPoint(fromView: point)
        var removed: [UUID] = []
        var evaluated: [EditorCropSpace] = []
        for id in session.strokes.map(\.id) {
            let markSpace = spaces[id] ?? current
            guard !evaluated.contains(markSpace) else { continue }
            evaluated.append(markSpace)
            removed.append(contentsOf: session.erase(
                at: markSpace.viewPoint(fromPixel: pixel),
                radius: Self.eraserRadius * current.pixelsPerPoint / markSpace.pixelsPerPoint))
        }
        for id in removed { spaces.removeValue(forKey: id) }
        if !removed.isEmpty {
            Diag.log("editor erase count=\(removed.count)")
            // T3/S1 (blocker F1): erasing is a real document mutation with NO
            // journal step — the fingerprint reads `session.strokes` and is
            // only recomputed at the mutation sites, so the eraser must
            // republish exactly the way every other mutation site does, or
            // the window keeps answering "clean" after the pixels changed
            // and every close route throws an erasure away without a word.
            publishHistoryAvailability()
        }
        pruneSelection()
        needsDisplay = true
    }

    // MARK: - Mark selection (S3)

    /// The drawing overlay's edit cursor, working over the marks the editor
    /// owns. The same flow, the same StareCore rules, the same shape of
    /// state: a primary selection, an in-flight preview transformed from the
    /// untouched snapshot, ONE journal step per committed drag. The extra
    /// input the overlay's version carries — one more layer of mapping —
    /// is the mark's own recorded space: every reach, handle and delta below
    /// converts through `spaces[id]`, so a mark selected, moved and adjusted
    /// at any zoom lands where its pixels live (the eraser's rule above,
    /// reused verbatim).

    /// The screen-sized reach grabbing a mark takes, the overlay's own
    /// constant (`selectionHitRadius`): one value, both surfaces.
    private var selectionReach: CGFloat { OverlayView.selectionHitRadius }

    /// The drag on the selected mark. The handle decides, exactly as the
    /// overlay's does: the body moves, a corner resizes — deforming the mark,
    /// unless ⇧ asks for the shape it had — and the knob rotates.
    private enum MarkSelectionDrag {
        case move(start: CGPoint)
        case scale(handle: MarkHandle)
        case rotate(startAngle: CGFloat)
    }

    /// The untouched snapshot the preview transforms from.
    private var selectionOriginal: Stroke?
    private var selectionPreview: Stroke?
    private var selectionDrag: MarkSelectionDrag?
    /// The mark's own space, captured at drag start.
    private var selectionSpace: EditorCropSpace?

    /// A move on a multi-selection drags every member (S3), mirroring the
    /// overlay's group move verbatim: the untouched snapshots of every
    /// selected mark, non-empty only while a body move drag runs on a
    /// 2+ selection. Each frame translates them all by the one delta; the
    /// commit is ONE `replaceBatch` (S4), never one replace per mark.
    /// A member carries its own recorded space — the group's one delta is
    /// the drag's own pixel travel, converted per mark the way every mark
    /// here reads its geometry (`spaces[id]`, never a shared transform).
    private struct GroupMember {
        let original: Stroke
        let space: EditorCropSpace
    }
    private var groupOriginals: [GroupMember] = []
    private var groupPreviews: [Stroke] = []

    /// The marquee gesture (S1): a select-tool drag that began on empty
    /// canvas selects every mark it intersects when it ends — the board's and
    /// the overlay's own rule, same struct, same 4 px click threshold. The
    /// origin and the live rect are view space; `marqueeAdditive` remembers
    /// ⇧ at drag start. Nil origin means no marquee runs and the rect never
    /// draws. The selection only changes at release, so a marquee that
    /// intersects nothing leaves it exactly as it was.
    private var marqueeOrigin: CGPoint?
    private var marqueeRect: CGRect?
    private var marqueeAdditive = false

    /// Drops any dead id out of the selection — a mark the eraser took away
    /// must not keep handles pointing at nothing.
    private func pruneSelection() {
        guard !markSelection.isEmpty else { return }
        let live = Set(session.strokes.map(\.id))
        markSelection = MarkMultiSelection(ids: markSelection.ids.filter { live.contains($0) })
    }

    /// Gives the selection up: no handles, no drag state left behind.
    func clearMarkSelection() {
        guard !markSelection.isEmpty || selectionDrag != nil || selectionOriginal != nil else { return }
        markSelection.clear()
        selectionDrag = nil
        selectionOriginal = nil
        selectionPreview = nil
        selectionSpace = nil
        groupOriginals = []
        groupPreviews = []
        needsDisplay = true
    }

    // MARK: - Marquee selection (S1)

    /// Arms the marquee (the overlay's `beginMarquee`, reused verbatim): the
    /// selection itself only changes when the drag ends.
    private func beginMarquee(at viewPoint: CGPoint, additive: Bool) {
        marqueeOrigin = viewPoint
        marqueeAdditive = additive
        marqueeRect = CGRect(origin: viewPoint, size: .zero)
        needsDisplay = true
        Diag.log("editor marquee \(additive ? "additive" : "replace") started")
    }

    /// Grows the live marquee rectangle.
    private func updateMarquee(at viewPoint: CGPoint) {
        guard marqueeOrigin != nil else { return }
        marqueeRect = PathBuilder.normalizedRect(from: marqueeOrigin!, to: viewPoint)
        needsDisplay = true
    }

    /// Ends the marquee (the overlay's `finishMarqueeSelection`, in the
    /// editor's own coordinate rule): the drag's view-space rectangle converts
    /// into the CURRENT space, each mark answers from ITS OWN recorded space
    /// (`spaces[id]` — the conversion every mark read and draw already goes
    /// through, never a shared view transform), and the intersection is the
    /// shared `MarkMultiSelection.ids(intersectingMarquee:)` on the marks as
    /// they are drawn now. A drag under the 4 px threshold is still a click:
    /// it gives the selection up. A grown marquee that intersects nothing
    /// leaves the selection exactly as it was.
    ///
    /// S7 (first limit, decided here): the marquee never takes a canvas
    /// layer. Layers keep their single ⌥-selection — covering them needs the
    /// cross-kind selection state this editor does not have (all layers draw
    /// under all marks, no interleaved order), a second unit deliberately not
    /// started here.
    private func finishMarqueeSelection(at end: CGPoint) {
        guard let origin = marqueeOrigin else { return }
        let additive = marqueeAdditive
        let rect = PathBuilder.normalizedRect(from: origin, to: end)
        marqueeOrigin = nil
        marqueeRect = nil
        marqueeAdditive = false
        needsDisplay = true

        guard rect.width >= 4, rect.height >= 4 else {
            // A click, not a marquee (S1): it gives the selection up, the way
            // an empty click always did.
            clearMarkSelection()
            return
        }
        let current = displaySpace(armed: false)
        let intersected = MarkMultiSelection.ids(
            intersectingMarquee: rect,
            in: session.strokes.map { current.convert($0, from: spaces[$0.id] ?? current) })
        guard !intersected.isEmpty else {
            // A marquee over nothing moves nothing and leaves the selection
            // exactly as it was — no journal step, no drag.
            Diag.log("editor marquee empty, selection kept")
            return
        }
        if additive { markSelection.add(intersected) } else { markSelection.replace(with: intersected) }
        Diag.log("editor marquee selected=\(markSelection.ids.count) additive=\(additive)")
    }

    /// Converts the current view point into the mark's own view space.
    private func localPoint(in markSpace: EditorCropSpace, view point: CGPoint, current: EditorCropSpace) -> CGPoint {
        markSpace.viewPoint(fromPixel: current.pixelPoint(fromView: point))
    }

    /// The screen-constant chrome sizes — handle and knob reach — in a
    /// mark's own space, the eraser radius's own conversion.
    private func chromeScale(for markSpace: EditorCropSpace, current: EditorCropSpace) -> CGFloat {
        guard markSpace.pixelsPerPoint > 0 else { return 1 }
        return current.pixelsPerPoint / markSpace.pixelsPerPoint
    }

    private func beginMarkSelection(at point: CGPoint, in current: EditorCropSpace, additive: Bool) {
        // A handle of the already-selected primary wins first, ⇧ or not,
        // exactly as the overlay's beginSelection does: resize and rotation
        // stay grabbable without re-picking the mark first (S5 — the handles
        // belong to the primary, and a drag on one still edits that mark
        // alone, multi-selection or not).
        if let id = selectedMarkID,
            let selected = session.strokes.first(where: { $0.id == id }) {
            let markSpace = spaces[id] ?? current
            let local = localPoint(in: markSpace, view: point, current: current)
            let scale = chromeScale(for: markSpace, current: current)
            if let handle = MarkSelection(stroke: selected).handle(
                at: local,
                handleSize: MarkSelection.defaultHandleSize * scale,
                rotationHandleOffset: MarkSelection.defaultRotationHandleOffset * scale),
                handle != .body || !additive {
                startSelectionDrag(handle, on: selected, at: local, in: markSpace)
                return
            }
        }

        // ⇧ (S2): on a mark it toggles the mark in or out of the selection and
        // arms nothing; on empty canvas it arms an additive marquee.
        if additive {
            if let hit = session.strokes.last(where: { stroke in
                let markSpace = spaces[stroke.id] ?? current
                let local = localPoint(in: markSpace, view: point, current: current)
                let scale = chromeScale(for: markSpace, current: current)
                return stroke.isSelectedByCursor(at: local, radius: selectionReach * scale)
            }) {
                markSelection.toggle(hit.id)
                needsDisplay = true
            } else {
                beginMarquee(at: point, additive: true)
            }
            return
        }

        // The topmost mark under the pointer arms its drag right away —
        // select-and-move is one gesture, the overlay's own rule (S3). A mark
        // OUTSIDE the selection collapses the selection to it and moves it
        // alone (S2); a press on a member moves the whole group.
        if let hit = session.strokes.last(where: { stroke in
            let markSpace = spaces[stroke.id] ?? current
            let local = localPoint(in: markSpace, view: point, current: current)
            let scale = chromeScale(for: markSpace, current: current)
            return stroke.isSelectedByCursor(at: local, radius: selectionReach * scale)
        }) {
            if !markSelection.contains(hit.id) {
                markSelection.replace(with: [hit.id])
            }
            let markSpace = spaces[hit.id] ?? current
            let local = localPoint(in: markSpace, view: point, current: current)
            let scale = chromeScale(for: markSpace, current: current)
            // A multi-selection has only its one-mark chrome left (S5): the
            // group grab is the body — a resize or rotation is a one-mark edit.
            let handle: MarkHandle = markSelection.count > 1
                ? .body
                : MarkSelection(stroke: hit).handle(
                    at: local,
                    handleSize: MarkSelection.defaultHandleSize * scale,
                    rotationHandleOffset: MarkSelection.defaultRotationHandleOffset * scale) ?? .body
            startSelectionDrag(handle, on: hit, at: local, in: markSpace)
            needsDisplay = true
            return
        }

        // Empty canvas: the drag decides (S1) — it arms the marquee, and the
        // selection only changes when the drag ends.
        beginMarquee(at: point, additive: false)
    }

    /// Arms the drag the grabbed handle asks for, untouched snapshots first:
    /// every preview frame transforms from the drag-start snapshot, never
    /// from the previous frame — what makes the drag idempotent (S3).
    private func startSelectionDrag(_ handle: MarkHandle, on stroke: Stroke, at point: CGPoint, in markSpace: EditorCropSpace) {
        selectionOriginal = stroke
        selectionPreview = nil
        selectionSpace = markSpace
        groupOriginals = []
        groupPreviews = []
        switch handle {
        case .body:
            selectionDrag = .move(start: point)
            // S3: a move on a multi-selection drags every member. A single
            // selected mark keeps today's one-mark path untouched — the group
            // arrays stay empty and the drag commits through the same
            // `replace` it always did.
            if markSelection.count > 1 {
                groupOriginals = markSelection.ids.compactMap { id in
                    guard let member = session.strokes.first(where: { $0.id == id })
                    else { return nil }
                    return GroupMember(original: member, space: spaces[id] ?? markSpace)
                }
            }
        case .topLeft, .topRight, .bottomLeft, .bottomRight:
            selectionDrag = .scale(handle: handle)
        case .rotation:
            let anchor = stroke.anchor
            selectionDrag = .rotate(startAngle: atan2(point.y - anchor.y, point.x - anchor.x))
        }
    }

    /// One preview frame from the untouched snapshot, evaluated in the
    /// mark's own space. ⇧ is the shape-preserving gesture, the same one every
    /// other resize in the editor uses.
    private func updateSelectionPreview(at viewPoint: CGPoint, keepingShape: Bool) {
        guard let drag = selectionDrag, let original = selectionOriginal,
            let markSpace = selectionSpace else { return }
        let current = displaySpace(armed: false)
        let point = localPoint(in: markSpace, view: viewPoint, current: current)
        switch drag {
        case let .move(start):
            let delta = CGPoint(x: point.x - start.x, y: point.y - start.y)
            selectionPreview = MarkTransform.translated(original, by: delta)
            // S3: every member of the group follows the same delta, translated
            // from its own untouched snapshot. The delta is the grabbed
            // member's own-space travel — one drag, one pixel distance — and
            // each member converts it into its own recorded space, the one
            // conversion every mark here reads its geometry through
            // (`spaces[id]`, never a shared view transform).
            if !groupOriginals.isEmpty {
                groupPreviews = groupOriginals.map { member in
                    // A member recorded before a turn or flip (crop-redesign
                    // A2) sees the travel turned: map both ends through the
                    // pixels instead of scaling.
                    guard member.space.turn == markSpace.turn else {
                        let from = member.space.viewPoint(fromPixel: markSpace.pixelPoint(fromView: start))
                        let to = member.space.viewPoint(fromPixel: markSpace.pixelPoint(fromView: point))
                        return MarkTransform.translated(
                            member.original, by: CGPoint(x: to.x - from.x, y: to.y - from.y))
                    }
                    let ratio = member.space.pixelsPerPoint > 0
                        ? markSpace.pixelsPerPoint / member.space.pixelsPerPoint
                        : 1
                    let memberDelta = CGPoint(x: delta.x * ratio, y: delta.y * ratio)
                    return MarkTransform.translated(member.original, by: memberDelta)
                }
            }
        case let .scale(handle):
            selectionPreview = MarkTransform.scaled(
                original,
                dragging: handle,
                to: point,
                keepingShape: keepingShape
            )
        case let .rotate(startAngle):
            let anchor = original.anchor
            let angle = atan2(point.y - anchor.y, point.x - anchor.x) - startAngle
            selectionPreview = MarkTransform.rotated(original, by: angle)
        }
        needsDisplay = true
    }

    /// Ends the drag: the preview replaces the committed mark exactly once,
    /// journalled as ONE mark step (⌘Z hands the restore to the session,
    /// which holds the previous geometry itself).
    private func commitSelectionDrag() {
        let group = groupOriginals
        let previews = groupPreviews
        defer {
            selectionDrag = nil
            selectionOriginal = nil
            selectionPreview = nil
            selectionSpace = nil
            groupOriginals = []
            groupPreviews = []
            needsDisplay = true
        }
        // S3/S4: the whole multi-selection is replaced through the session's
        // batch op — ONE `.movedBatch` — and `noteMark` journals the matching
        // editor step, so the journal stays one-for-one with the session and
        // ⌘Z returns every member in one step, ⇧⌘Z redoes them in one. The
        // selection stays exactly as it was.
        if group.count > 1 {
            guard previews.count == group.count,
                previews != group.map(\.original),
                session.replaceBatch(previews) else { return }
            record.noteMark(named: previews.first?.tool.displayName ?? "Mark")
            publishHistoryAvailability()
            Diag.log("editor transform batch count=\(previews.count)")
            return
        }
        guard let preview = selectionPreview, let original = selectionOriginal,
            preview != original, session.replace(preview) else { return }
        record.noteMark(named: preview.tool.displayName)
        publishHistoryAvailability()
        Diag.log("editor transform \(preview.tool.rawValue) rotation=\(preview.rotation)")
    }

    // MARK: - Mouse

    override func mouseDown(with event: NSEvent) {
        // Space-pan (and middle-button pan) wins over every other gesture,
        // as on the board: the drag moves the capture, not a tool.
        if isSpacePanning || event.buttonNumber == 2 {
            isMiddlePanning = event.buttonNumber == 2
            lastPanPoint = convert(event.locationInWindow, from: nil)
            reassertCursor() // pan drag starts → closed hand (S3's vocabulary)
            return
        }
        let point = convert(event.locationInWindow, from: nil)

        // S2: the clear pill's Undo link — while the hint is live the link
        // takes the click before any drawing gesture; once the hint has
        // expired the region is dead and the canvas draws where it stands.
        if let hint = transientHint, hint.showsUndoLink, Date() < hint.until,
            let link = hint.linkRect, link.contains(point) {
            undo()
            return
        }

        // T7/S7: the zoom control's three regions take a click BEFORE any
        // drawing or crop gesture — a click on the control never leaves a
        // mark. Each region routes to the canvas's own zoom function (the
        // ⌘+/⌘−/⌘0 path), so the control is a second door to the same
        // state, never a second state.
        // The crop puts the control away with its drawing (see `draw`), so a
        // click in that corner while the crop is armed is the crop's.
        if !isCropping {
            // The control's buttons zoom about the canvas centre, never the
            // pointer: the pointer sits on the button in the corner, and
            // anchoring there made + then − land back at "Fit" with the
            // image shifted. Keys and scroll keep the pointer anchor.
            let zoomControl = zoomControlRects
            let centre = CGPoint(x: bounds.midX, y: bounds.midY)
            if zoomControl.minus.contains(point) {
                applyZoom(1 / EditorViewport.zoomStep, anchoredAt: centre)
                return
            }
            if zoomControl.plus.contains(point) {
                applyZoom(EditorViewport.zoomStep, anchoredAt: centre)
                return
            }
            if zoomControl.label.contains(point) {
                resetViewport()
                return
            }
        }

        if isCropping {
            let space = displaySpace(armed: true)
            let pixel = space.pixelPoint(fromView: point)
            gestureSpace = space
            // The staged rectangle has first claim (T4/S6): while one waits,
            // its grips and interior are what the pointer grabs, so the user
            // can go on adjusting it. Without one, a live applied region's
            // grips and interior do; a fresh marquee replaces whatever was
            // staged.
            if let pending = stage.pending {
                let viewPending = space.viewRect(fromPixel: pending)
                let isWholePicture = pending == fullBounds
                if let grip = EditorCropRule.handle(at: point, on: viewPending) {
                    // The whole-picture frame's edges lie on the picture's
                    // border: a press there may also mean "draw a new frame",
                    // so the first drag decides. Corners are always grips.
                    let isEdge = [.top, .bottom, .left, .right].contains(grip)
                    gesture = isWholePicture && isEdge
                        ? .edgeOrMarquee(handle: grip, start: pending, press: pixel)
                        : .adjusting(handle: grip, start: pending)
                } else if isWholePicture {
                    // Nothing to move inside the whole picture: draw anew.
                    gesture = .marquee(start: pixel)
                } else if viewPending.contains(point) {
                    gesture = .moving(start: pending, grab: pixel)
                } else {
                    gesture = .marquee(start: pixel)
                }
            } else if let region = record.region {
                let viewRegion = space.viewRect(fromPixel: region)
                if let grip = EditorCropRule.handle(at: point, on: viewRegion) {
                    gesture = .adjusting(handle: grip, start: region)
                } else if viewRegion.contains(point) {
                    gesture = .moving(start: region, grab: pixel)
                } else {
                    gesture = .marquee(start: pixel)
                }
            } else {
                gesture = .marquee(start: pixel)
            }
            needsDisplay = true
            return
        }

        // ⌥ claims a canvas layer (S19 slice 2): the crop owns the pointer
        // when armed, otherwise a drop-in capture is where the gesture goes.
        // S7 (first limit, decided here): canvas layers keep their SINGLE
        // ⌥-selection and the marks' marquee never takes one — covering
        // them would need the cross-kind selection state this editor does
        // not have (it draws all layers under all marks and has no interleaved
        // order, unlike the board) and a mixed history entry; that is a
        // second unit, deliberately not started here.
        if event.modifierFlags.contains(.option), !isCropping {
            grabCanvasLayer(at: point)
            return
        }

        guard let state else { return }
        let drawingSpace = displaySpace(armed: false)
        guard drawingSpace.display.contains(point) else { return }

        // S3: the select tool edits the marks the canvas owns — select, then
        // move, resize (corner) or rotate (knob) — the drawing overlay's
        // flow, here over the editor's recorded spaces. It picks no mark of
        // any tool invisible to the pointer and mints nothing. ⇧ rides the
        // press (S2): a mark toggles in or out, an empty canvas arms an
        // additive marquee.
        if state.tool.isSelection {
            beginMarkSelection(
                at: point, in: drawingSpace,
                additive: event.modifierFlags.contains(.shift))
            return
        }

        // The eraser removes marks instead of starting one: the gesture
        // routes straight to `session.erase` — the no-op invisible stroke
        // `begin` used to mint for it was the eraser's editor defect.
        isErasing = state.tool.isEraser
        if isErasing {
            erase(atView: point)
            return
        }
        drawingStart = point
        drawingMoved = false
        drawingStrokes = session.strokes
        // T6b/S13: the editor's marks redact the way the drawing overlay's do
        // — the state mirrors the one preference, so the minted mark stamps it.
        // S2/S3: the spotlight's armed shape rides the state the way
        // `arrowHeadStyle` does, so an editor-drawn spotlight is the shape the
        // user cycled to.
        // S6: the shape and arrow styles are armed state like the spotlight's
        // shape — the same `shapesFilled` the key `9` toggles and the same
        // `arrowHeadStyle` `0` cycles pass into the minted mark, exactly as
        // the overlay's own minting site stamps them.
        let stroke = session.begin(
            at: point, tool: state.tool, ink: state.ink,
            fill: state.shapesFilled,
            arrowHead: state.arrowHeadStyle,
            redactionStyle: state.redactionStyle,
            spotlightShape: state.spotlightShape,
            pressureInk: state.penPressure,
            pressure: event.stylusPressure,
            weight: state.sizeWeight(for: state.tool))
        spaces[stroke.id] = drawingSpace
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        if isPanning {
            let point = convert(event.locationInWindow, from: nil)
            if let last = lastPanPoint {
                pan(byPointerDelta: CGSize(width: point.x - last.x, height: point.y - last.y))
            }
            lastPanPoint = point
            return
        }
        let point = convert(event.locationInWindow, from: nil)

        if isLayerGesture, let gesture, let space = gestureSpace {
            let pixel = space.pixelPoint(fromView: point)
            switch gesture {
            case let .layerMove(id, _, grab):
                // S7 (second limit, decided here): this editor's layer drag
                // keeps its current shape — the delta is measured per event
                // from the GRAB POINT, not from a snapshot. It is the shape
                // the board's own comment warns about
                // (`WhiteboardView.swift:725-731`); a separate repair,
                // deliberately not part of the marks' multi-selection unit.
                _ = composition.move(id: id, by: CGSize(width: pixel.x - grab.x, height: pixel.y - grab.y))
            case let .layerResize(id, handle, start):
                // Shift holds the layer's shape, the one rule every element
                // resize follows (B4): nothing else in the editor binds it.
                let region = event.modifierFlags.contains(.shift)
                    ? EditorCropRule.lockedRegion(from: start, dragging: handle, to: pixel, in: fullBounds)
                    : EditorCropRule.region(from: start, dragging: handle, to: pixel, in: fullBounds)
                _ = composition.place(id: id, at: region)
            default: break
            }
            needsDisplay = true
            // T3/S1: the layer drag's moves place pixels LIVE, one step of
            // the journal coming only at the drag's end — the same blindness
            // the eraser had, only shorter: publish after every drag event
            // the way the mutation sites do, so the close gate never reads
            // a stale "clean" while the pixels stand elsewhere.
            publishHistoryAvailability()
            return
        }

        if isCropping, let gesture, let space = gestureSpace {
            let pixel = space.pixelPoint(fromView: point)
            // Every drag only reshapes the STAGED preview (T4/S6): the
            // pixels on screen are still the whole original until Return.
            var gesture = gesture
            if case let .edgeOrMarquee(handle, start, press) = gesture {
                let dx = abs(pixel.x - press.x), dy = abs(pixel.y - press.y)
                let across = (handle == .left || handle == .right) ? dx : dy
                let along = (handle == .left || handle == .right) ? dy : dx
                gesture = across >= along * 2
                    ? .adjusting(handle: handle, start: start)
                    : .marquee(start: press)
                self.gesture = gesture
            }
            // crop-redesign S4/A4: "Snap to edges" — the footer's checkbox
            // or ⌘ held — snaps the dragged edges to the picture's edges and
            // thirds. A held shape (Shift or an aspect preset) is never
            // bent by a snap, so snapping stands aside while one holds.
            let locksShape = event.modifierFlags.contains(.shift) || cropRatio != nil
            let snaps = !locksShape
                && (state?.cropSnapsToEdges == true || event.modifierFlags.contains(.command))
            let reach = Self.cropSnapReach * space.pixelsPerPoint
            switch gesture {
            case let .marquee(start):
                if let ratio = cropRatio {
                    stage.updatePreview(EditorCropRule.marquee(
                        between: start, and: pixel, ratio: ratio, in: fullBounds))
                } else {
                    var rect = EditorCropRule.clamped(
                        EditorCropRule.marquee(between: start, and: pixel), in: fullBounds)
                    if snaps {
                        // The free corner is the pointer's: its two edges snap.
                        let edges: EditorCropSnap.Edges = [
                            pixel.x >= start.x ? .maxX : .minX,
                            pixel.y >= start.y ? .maxY : .minY,
                        ]
                        rect = EditorCropSnap.snapped(
                            rect, edges: edges, in: fullBounds, threshold: reach,
                            minimumSide: EditorCropRule.minimumSide)
                    }
                    stage.updatePreview(rect)
                }
            case let .adjusting(handle, start):
                // Shift holds the start rectangle's aspect ratio (S1): the
                // same locked rule the canvas layers resize with — free drag
                // otherwise. An aspect preset (crop-redesign S4) holds it
                // the same way: the staged rectangle already has its ratio.
                var rect = locksShape
                    ? EditorCropRule.lockedRegion(from: start, dragging: handle, to: pixel, in: fullBounds)
                    : EditorCropRule.region(from: start, dragging: handle, to: pixel, in: fullBounds)
                if snaps {
                    rect = EditorCropSnap.snapped(
                        rect, edges: Self.snapEdges(of: handle), in: fullBounds, threshold: reach,
                        minimumSide: EditorCropRule.minimumSide)
                }
                stage.updatePreview(rect)
            case let .moving(start, grab):
                var rect = EditorCropRule.region(
                    from: start,
                    movedBy: CGPoint(x: pixel.x - grab.x, y: pixel.y - grab.y),
                    in: fullBounds
                )
                if snaps {
                    rect = EditorCropSnap.snappedMove(rect, in: fullBounds, threshold: reach)
                }
                stage.updatePreview(rect)
            default: break
            }
            needsDisplay = true
            return
        }

        if isErasing {
            erase(atView: point)
            return
        }

        // S1: an armed marquee grows with the drag. It runs before the
        // drawing tail, so a select-tool drag minted nothing — the drawing
        // path is only for the inking tools.
        if marqueeOrigin != nil {
            updateMarquee(at: point)
            return
        }

        // S3: a selection drag previews the transform through the same
        // MarkTransform rules the overlay previews with.
        if selectionDrag != nil, selectionOriginal != nil {
            updateSelectionPreview(at: point, keepingShape: event.modifierFlags.contains(.shift))
            return
        }

        session.extend(to: point, pressure: event.stylusPressure)
        if point != drawingStart {
            drawingMoved = true
        }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        if isPanning {
            if event.buttonNumber == 2 { isMiddlePanning = false }
            lastPanPoint = nil
            reassertCursor() // drag end → open hand (space held) or the arrow
            return
        }
        // One canvas step per drag (S19 slice 2) — never one per mouse event.
        if isLayerGesture {
            endCanvasLayerDrag()
            return
        }
        if isCropping {
            endCropDrag()
            return
        }
        // The eraser's drag ends where it began in the journal: erasing
        // gained the document nothing undoable — `DrawingSession.undo` never
        // restores erased marks (the eraser's rule) — so it takes no mark
        // step, and the next ⌘Z reaches the previous real change directly.
        if isErasing {
            isErasing = false
            needsDisplay = true
            return
        }
        // S1: the marquee's drag ends where the selection changes — the
        // selection only changes at release, exactly as the overlay's does.
        if marqueeOrigin != nil {
            finishMarqueeSelection(at: convert(event.locationInWindow, from: nil))
            return
        }
        // S3: the selection drag's end commits the preview as ONE step —
        // one drag, one undoable transform, never one per mouse event.
        if selectionDrag != nil {
            commitSelectionDrag()
            return
        }
        let point = convert(event.locationInWindow, from: nil)
        // A click that never left its mouseDown point has no direction: feeding
        // it to `extend` would append a duplicate sample and `commit` would
        // keep the zero-length mark, a mark that paints nothing. Skipping the
        // extend lets `commit` judge it and throw it away instead (S7).
        if drawingMoved || point != drawingStart {
            // A release reports no pressure; the last point keeps the drag's.
            session.extend(to: point, pressure: session.active?.pressures?.last ?? 1)
        }
        session.commit()
        // The journal keys off the session's COMMITTED MARKS — what the
        // document actually gained — never off the whole session object and
        // never off the tool (S7). That is why it cannot miss a future tool:
        // whatever gesture a tool uses, its edit has to land in
        // `session.strokes` (a click tool already commits inside `begin`, a
        // drag at `commit`), and any session-only difference — `active`
        // appearing or vanishing, a no-op commit — journals nothing, so a
        // gesture that changed nothing can never eat a ⌘Z.
        if let before = drawingStrokes, session.strokes != before {
            // S3: the step carries the name of the tool that minted it, so
            // the bar's tooltip and the Edit menu can say "Undo Arrow".
            record.noteMark(named: newestMarkTitle)
            publishHistoryAvailability()
        }
        drawingStart = nil
        drawingMoved = false
        drawingStrokes = nil
        needsDisplay = true
    }

    /// The drag ends but the crop does NOT (T4/S6): the rectangle stays on
    /// screen with its grips and the picture is still whole — nothing is
    /// applied at mouseUp any more, whatever kind of drag it was. A preview
    /// below the minimum side stages nothing (the old scratch-drag rule),
    /// and the palette stays marked on the crop while it waits, so the user
    /// can keep adjusting. Return is the only way the pixels are cut —
    /// `confirmStagedCrop`, one journal step, exactly as the old apply ran.
    private func endCropDrag() {
        stage.endPreview()
        // A drag too small to take falls back to the armed frame: while the
        // crop is armed a frame is always on screen (crop-redesign S1).
        if !stage.isWaiting { stage.stage(record.region ?? fullBounds) }
        gesture = nil
        gestureSpace = nil
        needsDisplay = true
    }

    /// Return (T4/S6): the staged rectangle becomes the applied crop —
    /// snapped to the pixel grid, journalled as one step, and handing the
    /// palette mark back to the remembered tool — the same epilogue the old
    /// mouseUp apply ran. Confirming the region that is already live
    /// journals nothing: a no-op must not be an undoable step (S7).
    private func confirmStagedCrop() {
        guard isCropping else { return }
        defer { needsDisplay = true }
        gesture = nil
        gestureSpace = nil
        // The whole picture is no crop (crop-redesign S1): confirming the
        // untouched frame journals nothing, and widening an applied region
        // back to the whole picture is the step that removes the crop.
        if let confirmed = stage.confirm(in: fullBounds) {
            let applied: CGRect? = confirmed == fullBounds ? nil : confirmed
            if applied != record.region {
                record.crop(to: applied)
                session.forkRedoHistory()
                publishHistoryAvailability()
                Diag.log("editor cropped to region \(applied.map { "\($0)" } ?? "none")")
            }
        }
        state?.endCropSelection()
    }

    /// Picking any tool gives the staged rectangle up (T4/S6): it drops with
    /// the crop's marking — one selection state owns both. Nothing was ever
    /// applied, so the journal keeps quiet.
    private func dropStagedRectangle() {
        guard stage.isWaiting else { return }
        stage.cancel()
        needsDisplay = true
    }

    /// Arming the crop stages its frame at once (crop-redesign S1): the
    /// applied region when one is live, the whole picture otherwise. A
    /// re-arm while a rectangle already waits keeps the user's rectangle.
    private func stageArmedFrame() {
        guard !stage.isWaiting else { return }
        // Each arming starts Freeform: the staged frame is the applied region
        // as it stands, which no stale preset may reshape.
        cropRatio = nil
        state?.cropAspect = .freeform
        stage.stage(record.region ?? fullBounds)
        needsDisplay = true
    }

    // MARK: - The crop toolbar's commands (crop-redesign S3/S4)

    /// Cancel — the toolbar's button and the crop toggle, exactly Escape:
    /// the staged rectangle drops, what the crop mode journalled is rolled
    /// back, and the mark goes back to the remembered tool. A region applied
    /// before arming stays live.
    func cancelCrop() {
        guard isCropping else { return }
        rollBackCropMode()
        stage.cancel()
        gesture = nil
        gestureSpace = nil
        state?.endCropSelection()
        needsDisplay = true
    }

    /// The journal depth when the crop was armed, lowered by any undo made
    /// while armed: Cancel rolls the journal back to it, nil while unarmed.
    private var cropArmedDepth: Int?

    /// Cancel gives up what the crop mode did (owner, build 41): every turn,
    /// flip and Revert to Original made while armed is undone, and none of
    /// them waits for Redo. What was done before arming stays.
    private func rollBackCropMode() {
        guard let floor = cropArmedDepth, record.depth > floor else { return }
        // editor-canvas-tools S5: a background change made while armed is not
        // the crop mode's to give up — it survives the rollback and comes
        // back as one fresh step, still one undo away.
        let keptBackdrop = state?.backdropSnapshot
        while record.depth > floor { undo() }
        record.discardRedo()
        if let keptBackdrop, keptBackdrop != record.backdrop {
            record.changeBackdrop(to: keptBackdrop)
            state?.backdropSnapshot = keptBackdrop
        }
        session.forkRedoHistory()
        publishHistoryAvailability()
        Diag.log("editor crop cancelled, journal rolled back to \(floor)")
    }

    /// Crop — the toolbar's prominent button, exactly Return.
    func confirmCrop() {
        guard isCropping, stage.isWaiting else { return }
        confirmStagedCrop()
    }

    /// The "Freeform ▾" menu: holds the staged rectangle, and every later
    /// resize, to the preset's ratio — the largest such rectangle inside the
    /// staged one, centred.
    func applyCropAspect(_ aspect: CropAspect) {
        state?.cropAspect = aspect
        cropRatio = aspect.ratio(original: fullBounds.size)
        if let ratio = cropRatio, let pending = stage.pending {
            stage.stage(EditorCropRule.fitted(pending, toRatio: ratio))
        }
        needsDisplay = true
    }

    /// The W field: the staged rectangle's width in pixels, about its centre,
    /// clamped to the picture; a preset's ratio carries the height along.
    func setCropWidth(_ width: CGFloat) {
        guard let pending = stage.pending, width > 0 else { return }
        let height = cropRatio.map { width / $0 } ?? pending.height
        stageResized(CGSize(width: width, height: height))
    }

    /// The H field, the same way.
    func setCropHeight(_ height: CGFloat) {
        guard let pending = stage.pending, height > 0 else { return }
        let width = cropRatio.map { height * $0 } ?? pending.width
        stageResized(CGSize(width: width, height: height))
    }

    /// The ⇄ button: W × H becomes H × W (A1), and a preset's ratio turns
    /// with it.
    func swapCropSize() {
        guard let pending = stage.pending else { return }
        if let ratio = cropRatio { cropRatio = 1 / ratio }
        stageResized(CGSize(width: pending.height, height: pending.width))
    }

    private func stageResized(_ size: CGSize) {
        guard let pending = stage.pending else { return }
        stage.stage(EditorCropRule.resized(pending, to: size, ratio: cropRatio, in: fullBounds))
        needsDisplay = true
    }

    // MARK: Rotate and flip (crop-redesign S4, A2)

    /// "Rotate Left": the picture turns 90° counter-clockwise, ONE journal
    /// step, and everything on it turns with it — the applied region, the
    /// staged frame, the layers and the marks.
    func rotateLeft() {
        reorient(to: record.orientation.rotatedLeft(), named: EditorCropToolbar.rotateHelp)
    }

    /// "Flip Horizontal": the picture mirrors left to right, ONE journal
    /// step, carrying the same things along.
    func flipHorizontal() {
        reorient(to: record.orientation.flippedHorizontally(), named: EditorCropToolbar.flipHelp)
    }

    private func reorient(to next: EditorOrientation, named title: String) {
        guard gesture == nil else { return }
        let old = record.orientation
        let delta = old.inverse.then(next)
        let size = fullBounds.size
        let layers = composition.layers.map { $0.reoriented(by: delta, inCanvasOf: size) }
        let pending = stage.pending.map { delta.map($0, in: size) }
        session.forkRedoHistory()
        record.reframe(
            to: EditorCropFrame(
                orientation: next, region: record.region.map { delta.map($0, in: size) }, canvasLayers: layers),
            named: title)
        adoptFrame(from: old)
        if isCropping, let pending {
            // The frame turned with the picture, so a preset's ratio turns too.
            if delta.swapsSides, let ratio = cropRatio { cropRatio = 1 / ratio }
            stage.stage(pending)
        }
        publishHistoryAvailability()
        needsDisplay = true
        Diag.log("editor picture reoriented \(title) turns=\(next.quarterTurns) mirrored=\(next.isMirrored)")
    }

    /// Brings the canvas to the journal's frame after the orientation was
    /// `old`: the oriented picture is derived afresh from the original, the
    /// layers come back from the journal over it, and every mark's recorded
    /// space learns the turn — the marks themselves are never rewritten, the
    /// rule every crop already follows (S7). Turns compose exactly, so an
    /// undo hands every space back as it was.
    private func adoptFrame(from old: EditorOrientation) {
        let next = record.orientation
        if next != old {
            let delta = old.inverse.then(next)
            let size = fullBounds.size
            spaces = spaces.mapValues { $0.reoriented(by: delta, pictureSize: size) }
            image = next.applied(to: originalImage) ?? originalImage
        }
        composition.restore(record.canvasLayers, base: image)
        if let id = selectedLayerID, composition.layer(withID: id) == nil {
            selectedLayerID = nil
        }
    }

    /// An undo or redo moved the frame under an armed crop: the staged frame
    /// becomes what arming would stage now, Freeform.
    private func restageAfterFrameChange() {
        guard isCropping else { return }
        cropRatio = nil
        state?.cropAspect = .freeform
        stage.stage(record.region ?? fullBounds)
    }

    /// "Revert to Original": the applied crop, and any turn or flip, go in
    /// ONE journal step (⌘Z brings them all back), and crop mode stays with
    /// the whole picture staged. With the picture unturned it is the plain
    /// "Crop" step it always was.
    func revertCropToOriginal() {
        let old = record.orientation
        guard record.region != nil || !old.isIdentity else { return }
        if old.isIdentity {
            record.crop(to: nil)
            session.forkRedoHistory()
        } else {
            let size = fullBounds.size
            session.forkRedoHistory()
            record.reframe(
                to: EditorCropFrame(
                    orientation: .identity, region: nil,
                    canvasLayers: composition.layers.map { $0.reoriented(by: old.inverse, inCanvasOf: size) }),
                named: EditorCropFooter.revertLabel)
            adoptFrame(from: old)
        }
        publishHistoryAvailability()
        if isCropping {
            cropRatio = nil
            state?.cropAspect = .freeform
            stage.stage(fullBounds)
        }
        needsDisplay = true
        Diag.log("editor crop reverted to original")
    }

    /// How close, in view points, a dragged crop edge comes to a snap line
    /// before "Snap to edges" pulls it on (crop-redesign A4).
    static let cropSnapReach: CGFloat = 8

    /// The edges a grip drag moves — the ones "Snap to edges" may snap.
    private static func snapEdges(of handle: CropHandle) -> EditorCropSnap.Edges {
        switch handle {
        case .topLeft: return [.minX, .minY]
        case .topRight: return [.maxX, .minY]
        case .bottomLeft: return [.minX, .maxY]
        case .bottomRight: return [.maxX, .maxY]
        case .top: return .minY
        case .bottom: return .maxY
        case .left: return .minX
        case .right: return .maxX
        }
    }

    /// Whether a staged rectangle waits for Crop / Return right now — the
    /// staged crop's observable state, which the tests pin. The "Hit ↵ to
    /// crop" pill it once drew is gone (crop-redesign S3): the crop
    /// toolbar's Cancel and Crop buttons say how to finish instead.
    var showsCropHint: Bool {
        isCropping && stage.showsHint
    }

    /// The rectangle staged right now, in original-pixel space, or nil —
    /// the read seam the crop tests and the crop toolbar judge through.
    var stagedCropRegion: CGRect? { stage.pending }

    // MARK: - Zoom and pan input (S16/T9)

    /// ⌘ + scroll zooms through the same gesture state machine the board
    /// uses (`ScrollZoom.Gesture`: direction lock, momentum rejection, the
    /// raw content-directed delta) and the same anchored zoom; plain scroll
    /// pans inside the clamp. What an event does — pan, zoom or nothing — is
    /// the board's own pure gate (`BoardScrollPan` in StareCore), so the
    /// editor scrolls exactly as the board does: the raw delta, and a plain
    /// flick coasts while a zoom's tail moves nothing.
    override func scrollWheel(with event: NSEvent) {
        let decision = BoardScrollPan.decide(for: BoardScrollPan.Event(
            deltaX: event.scrollingDeltaX,
            deltaY: event.scrollingDeltaY,
            momentumPhase: ScrollZoom.MomentumPhase(rawValue: Int(event.momentumPhase.rawValue)) ?? .none,
            commandHeld: event.modifierFlags.contains(.command),
            zoomGestureLive: isZoomScrolling,
            coastedFromZoom: scrollGestureWasZoom
        ))
        switch decision {
        case let .pan(delta):
            scrollGestureWasZoom = false
            pan(byPointerDelta: delta)
        case .zoom:
            scrollGestureWasZoom = true
            defer {
                // The gesture's closing phases release the lock (see the
                // board's handler for the probed phase values).
                if event.phase == .ended || event.phase == .cancelled { endZoomScroll() }
            }
            let gestureDecision = scrollZoomGesture.decide(for: ScrollZoom.Event(
                deltaY: event.scrollingDeltaY,
                phase: ScrollZoom.Phase(rawValue: Int(event.phase.rawValue)) ?? .none,
                momentumPhase: ScrollZoom.MomentumPhase(rawValue: Int(event.momentumPhase.rawValue)) ?? .none
            ))
            guard case let .zoom(factor) = gestureDecision else { return }
            applyZoom(factor, anchoredAt: convert(event.locationInWindow, from: nil))
            isZoomScrolling = true
            lastZoomScrollDelta = factor > 1 ? 1 : -1
            reassertCursor()
        case .ignore:
            // ⌘ let go mid-gesture: the gesture ends instead of panning, and
            // a zoom flick's tail moves nothing.
            if isZoomScrolling, !event.modifierFlags.contains(.command) { endZoomScroll() }
        }
    }

    /// Trackpad pinch: magnification events carry a multiplicative factor
    /// around the pointer — the app's anchoring rule, on the same viewport.
    override func magnify(with event: NSEvent) {
        guard event.magnification != 0 else { return }
        applyZoom(1 + event.magnification, anchoredAt: convert(event.locationInWindow, from: nil))
    }

    // MARK: - Drop input (S19 slice 2)

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        sender.draggingPasteboard.canReadObject(forClasses: [NSImage.self]) ? [.copy] : []
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let point = convert(sender.draggingLocation, from: nil)
        guard let image = NSImage(pasteboard: sender.draggingPasteboard)?
            .cgImage(forProposedRect: nil, context: nil, hints: nil) else { return false }
        return receiveCapture(image, atView: point) != nil
    }

    private func endZoomScroll() {
        isZoomScrolling = false
        scrollZoomGesture = ScrollZoom.Gesture()
        reassertCursor()
    }


    // MARK: - Clipboard paste (S19 slice 3)

    /// ⌘V: reads an image from the general pasteboard — through its explicit
    /// TIFF or PNG data only, never `NSImage(pasteboard:)`, which would also
    /// resolve a file URL to an image — and hands it to `receiveCapture`, the
    /// same route a drop takes, so the placement, the clamps, the crop-armed
    /// refusal and the ONE journal are not written twice. A pasteboard
    /// carrying no image pastes nothing and journals no step: `receiveCapture`
    /// is never reached, so the value comparison in `mutateCanvas` is never
    /// even entered.
    func pasteFromClipboard() {
        let pasteboard = NSPasteboard.general
        let data = pasteboard.data(forType: .tiff) ?? pasteboard.data(forType: .png)
        guard let data, let image = NSImage(data: data)?
            .cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            Diag.log("editor paste ignored: pasteboard carries no image")
            return
        }
        _ = receiveCapture(image)
        Diag.log("editor pasted \(image.width)x\(image.height)")
    }

    // MARK: - Canvas layers (S19 slice 2)

    /// The layer list of the canvas, in z-order — the model's own value, read
    /// by the tests through the public surface.
    var canvasLayers: [CanvasLayer] { composition.layers }

    /// The layer the keys act on: minted by a ⌥-click, kept until the layer
    /// goes away.
    private var selectedLayerID: UUID?

    var selectedCanvasLayer: CanvasLayer? {
        selectedLayerID.flatMap { composition.layer(withID: $0) }
    }

    /// The applied crop's region as the tests' mapping reads it (read-only
    /// seam; the gesture rules live in `EditorCropRule`).
    var croppedRegion: CGRect? { record.region }

    /// The route a dropped capture takes (S19 slice 2): AppKit's drag session
    /// — the surface route that exists today — hands the editor an image and a
    /// view point, and this rule turns them into one layer centred on the
    /// drop point at the image's own pixel size, clamped by the model.
    /// While the crop is armed the drop is refused: the crop owns the pointer.
    ///
    /// Clipboard paste (S19 slice 3) rides this same machinery rather than a
    /// second placement path: `point == nil` names a paste, which lands
    /// centred on the VISIBLE canvas area — the display rect the current
    /// space maps, the viewport's zoom and pan included — at the image's own
    /// pixel size, and the model clamps it exactly like a drop. The paste
    /// point deliberately does NOT depend on the pointer: a ⌘V while the
    /// pointer sits over another window or off the canvas would otherwise
    /// place the layer out of sight or be refused outright, and neither is a
    /// sane answer for a keyboard gesture with a defined centre.
    @discardableResult
    func receiveCapture(_ image: CGImage, atView point: CGPoint? = nil) -> CanvasLayer? {
        guard !isCropping, image.width > 0, image.height > 0 else { return nil }
        let space = displaySpace(armed: false)
        let pixel: CGPoint
        if let point {
            guard space.display.contains(point) else { return nil }
            pixel = space.pixelPoint(fromView: point)
        } else {
            let centre = CGPoint(x: space.display.midX, y: space.display.midY)
            pixel = space.pixelPoint(fromView: centre)
        }
        let placement = CGRect(
            x: pixel.x - CGFloat(image.width) / 2,
            y: pixel.y - CGFloat(image.height) / 2,
            width: CGFloat(image.width),
            height: CGFloat(image.height))
        var newID: UUID?
        mutateCanvas { newID = $0.append(image, at: placement).id }
        selectedLayerID = newID
        Diag.log("editor canvas layer added \(image.width)x\(image.height)")
        return newID.flatMap { composition.layer(withID: $0) }
    }

    /// Every canvas mutation funnels through here: the change runs on a copy
    /// and only a value change journals one `.canvas` step into the ONE
    /// journal — a no-op (a clamped-away reorder, a click that moved a layer
    /// nowhere) eats no ⌘Z, exactly like the marks' rule.
    private func mutateCanvas(_ change: (inout CanvasComposition) -> Void) {
        var updated = composition
        change(&updated)
        guard updated.layers != composition.layers else { return }
        record.canvas(from: composition.layers, to: updated.layers)
        session.forkRedoHistory()
        composition = updated
        publishHistoryAvailability()
        needsDisplay = true
    }

    /// The topmost layer whose view rect is under the point, grips included:
    /// the hit is answered in the same space the layer renders in.
    private func layerHit(at point: CGPoint, in space: EditorCropSpace) -> CanvasLayer? {
        let reach = EditorCropRule.defaultHandleReach
        for layer in composition.layers.reversed() {
            let rect = space.viewRect(fromPixel: layer.placement)
                .insetBy(dx: -reach, dy: -reach)
            if rect.contains(point) { return layer }
        }
        return nil
    }

    /// A ⌥ press over a layer claims it: the grip resize-s, the interior
    /// move-s, and the layer takes the selection so the keys can act on it.
    private func grabCanvasLayer(at point: CGPoint) {
        let space = displaySpace(armed: false)
        guard space.display.contains(point), let hit = layerHit(at: point, in: space) else { return }
        selectedLayerID = hit.id
        gestureSpace = space
        canvasDragStart = composition.layers
        let viewRect = space.viewRect(fromPixel: hit.placement)
        if let handle = EditorCropRule.handle(at: point, on: viewRect) {
            gesture = .layerResize(id: hit.id, handle: handle, start: hit.placement)
        } else {
            gesture = .layerMove(id: hit.id, start: hit.placement, grab: space.pixelPoint(fromView: point))
        }
        needsDisplay = true
    }

    private var isLayerGesture: Bool {
        switch gesture {
        case .layerMove, .layerResize: true
        default: false
        }
    }

    /// The layer list where the current drag began, so the whole drag
    /// journals exactly one canvas step — never one per mouse event.
    private var canvasDragStart: [CanvasLayer]?

    /// The drag ends: the placement changes already sit on the composition
    /// (applied live through `move`/`place` and their clamps), and the whole
    /// drag is journalled as one step when the value truly changed.
    private func endCanvasLayerDrag() {
        defer {
            gesture = nil
            gestureSpace = nil
            canvasDragStart = nil
            needsDisplay = true
        }
        guard let start = canvasDragStart, composition.layers != start else { return }
        record.canvas(from: start, to: composition.layers)
        session.forkRedoHistory()
        publishHistoryAvailability()
        Diag.log("editor canvas layer step layers=\(composition.layers.count)")
    }

    /// ⌫ — the selected layer leaves, one canvas step.
    private func removeSelectedCanvasLayer() -> Bool {
        guard let id = selectedLayerID, composition.layer(withID: id) != nil else { return false }
        mutateCanvas { _ = $0.remove(id: id) }
        selectedLayerID = nil
        return true
    }

    /// `[` sends the selection one step back, `]` one step forward; a
    /// clamped-away restack is a no-op that journals nothing.
    private func restackSelectedCanvasLayer(by delta: Int) -> Bool {
        guard let id = selectedLayerID,
            let current = composition.layers.firstIndex(where: { $0.id == id }) else { return false }
        mutateCanvas { $0.reorder(id: id, to: current + delta) }
        return true
    }

    // MARK: - Gesture cursors (S16/T9)

    /// The running gesture's cursor, derived from the state so every exit
    /// path reverts it simply by clearing that state: closed hand while a
    /// pan drag runs, open hand while space is held, a magnifier while
    /// ⌘ + scroll runs — the board's vocabulary, on the editor.
    private var gestureCursor: NSCursor? {
        if isPanning { return .closedHand }
        if isSpacePanning { return .openHand }
        if isZoomScrolling { return lastZoomScrollDelta >= 0 ? NSCursor.zoomIn : NSCursor.zoomOut }
        return nil
    }

    /// The armed item's cursor (S3, batch A): the editor is where the drawing
    /// happens, so it answers with the active tool's own cursor the way the
    /// overlay does. The armed crop keeps the plain arrow (its staged
    /// rectangle has its own pointer vocabulary), a tool that cannot work over
    /// a still image never shows its cursor here even if the detached state
    /// still carries it, and a missing state leaves the arrow.
    private var toolCursor: NSCursor {
        guard let state, case .tool(let tool) = state.captureSelection,
            tool.worksInCaptureEditor else { return NSCursor.arrow }
        return OverlayView.cursor(for: tool.cursor, ink: state.ink)
    }

    /// The cursor this layer shows right now: the gesture cursor while a
    /// gesture runs, the tool's cursor otherwise. Every cursor the editor
    /// shows is set here and nowhere else.
    func reassertCursor() {
        (gestureCursor ?? toolCursor).set()
    }

    /// Round four S5: the ONE cursor decision of the editor's window — the
    /// tool (or gesture) glyph while the pointer is over the image, and the
    /// plain arrow over every surface the image is not (the palette row, the
    /// title bar, the window buttons). Nothing in the editor ever answered
    /// for those surfaces before, so the last tool glyph followed the pointer
    /// wherever it went once inside the window. The canvas's own handlers
    /// (cursorUpdate, the crossings below) and the content's routing all
    /// read this one function — no second ambient set().
    func cursor(atWindowPoint point: CGPoint) -> NSCursor {
        let local = convert(point, from: nil)
        guard bounds.contains(local) else { return NSCursor.arrow }
        // background-tool S9: a surface floating over the picture (the
        // background panel's popover) is not the picture — the arrow there.
        if gestureCursor == nil, isCovered?(point) == true { return NSCursor.arrow }
        return gestureCursor ?? toolCursor
    }

    /// Whether a floating surface covers this window point — the content
    /// answers it for its background panel's popover (S9).
    var isCovered: ((CGPoint) -> Bool)?

    override func cursorUpdate(with event: NSEvent) {
        cursor(atWindowPoint: event.locationInWindow).set()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner === self { removeTrackingArea(area) }
        // The delivery half of the editor's cursor (S7/3b): AppKit only
        // delivers `cursorUpdate` (and the entry/exit crossings) through a
        // tracking area — cursor rectangles alone cannot answer them, and
        // this canvas declared none, so the cursorUpdate above never ran in
        // the real window no matter what the direct-call test saw. This is
        // the one mechanism every other cursor surface of the app already
        // uses: the overlay canvas, the toolbar bar and panel, and the cards
        // all install exactly this area, and `.activeAlways` is what keeps
        // the cursor honest for a surface that does not depend on the app
        // being active or the window being key.
        addTrackingArea(
            NSTrackingArea(
                rect: bounds,
                options: [.cursorUpdate, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                owner: self,
                userInfo: nil
            )
        )
    }

    override func mouseEntered(with event: NSEvent) {
        cursor(atWindowPoint: event.locationInWindow).set()
    }

    override func mouseMoved(with event: NSEvent) {
        // Re-assert on every move, the way the overlay canvas does: the
        // window opts in to moves (below), and re-answering on the move —
        // not only on rect crossings — is what kept a stale cursor from
        // coming back there. Round four S5: the moved event is routed to a
        // responder (this canvas was often it), never necessarily to the
        // view under the pointer — so the route asks the ONE decision at
        // the event's OWN location: over the picture that is exactly today's
        // reassertion; over the chrome it is the arrow, and the tool glyph
        // can no longer follow the pointer onto the bar.
        if let content = superview as? CaptureEditorContent {
            content.applyEditorCursor(atWindowPoint: event.locationInWindow)
            return
        }
        cursor(atWindowPoint: event.locationInWindow).set()
    }

    override func mouseExited(with event: NSEvent) {
        // The pointer leaving the canvas hands the cursor to the editor's
        // window's next servant — the palette row, the title bar, the window
        // buttons — through the ONE decision this editor answers with
        // (round four S5): the point is off this canvas, so the decision
        // answers the arrow. No content around this canvas (a bare harness
        // window) keeps today's own exit answer; a bare canvas has no chrome
        // of its own to serve.
        if let content = superview as? CaptureEditorContent {
            content.applyEditorCursor(atWindowPoint: event.locationInWindow)
            return
        }
        NSCursor.arrow.set()
    }

    /// The view going away ends any gesture, so nothing stale survives the
    /// editor closing and the next window shows its own cursor.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window == nil else { return }
        isSpacePanning = false
        isMiddlePanning = false
        isErasing = false
        lastPanPoint = nil
        isZoomScrolling = false
        scrollZoomGesture = ScrollZoom.Gesture()
        // The layer surface's in-flight state dies with the window too.
        selectedLayerID = nil
        canvasDragStart = nil
    }

    // MARK: - Keyboard

    override func keyDown(with event: NSEvent) {
        // Space pans (the app-wide convention); holding it never draws and
        // never arms anything (S16: the tool keys are untouched).
        if event.keyCode == 49 {
            if !event.isARepeat {
                isSpacePanning = true
                reassertCursor() // space held → open hand
            }
            return
        }
        if event.keyCode == 53 { // Escape
            if isCropping {
                // Cancel the staged rectangle and hand the mark back to the
                // remembered tool (T4/S6). The picture stays exactly as it
                // was — no journal step — and an applied region stays live;
                // undo can still take the applied one back afterwards (S7).
                // The toolbar's Cancel runs the same route.
                cancelCrop()
            } else if selectedMarkID != nil || selectionDrag != nil {
                // S3: with a mark selected, Escape first gives the selection
                // up instead of costing the user their editor window.
                clearMarkSelection()
            } else {
                // T3/S1: Escape without a selection is a close request —
                // through the ONE gate (`requestClose`), so an edited
                // document is asked about before its work is torn away. A
                // bare canvas's window (not an editor's) closes plainly,
                // exactly as it always did (S9).
                if let editorWindow = window as? CaptureEditorWindow {
                    editorWindow.requestClose()
                } else {
                    window?.close()
                }
            }
            return
        }

        let characters = event.charactersIgnoringModifiers ?? ""

        // T4/S6: Return is the staged rectangle's confirm key — the only way
        // the pixels are cut — and the drawn hint names it exactly. The
        // keypad's Enter (keyCode 76, the second ↵ key) confirms exactly the
        // same way (v0.5 verifier: it used to do nothing). With nothing
        // staged the key is not the editor's: it falls through to super
        // below instead of being swallowed.
        if event.keyCode == 36 || event.keyCode == 76 { // Return or keypad Enter
            if isCropping && stage.isWaiting {
                confirmStagedCrop()
                return
            }
            // Nothing staged: fall through — the responder chain keeps the key.
        }

        if event.modifierFlags.contains(.command) {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "v": // ⌘V — paste an image from the clipboard onto the canvas (S19 slice 3)
                // A field editor owning the responder chain keeps its own ⌘V:
                // the canvas never steals a text field's paste.
                guard !(window?.firstResponder is NSTextView) else {
                    super.keyDown(with: event)
                    return
                }
                pasteFromClipboard()
                return
            case "z":
                // S3 (E3): Shift decides the direction — ⇧⌘Z redoes, ⌘Z
                // undoes, the same rule the overlay's keys have always had.
                // Before this the editor read the letter alone and redoing
                // from the keyboard was impossible.
                if event.modifierFlags.contains(.shift) {
                    redo()
                } else {
                    undo()
                }
                return
            case "0": // ⌘0 — pan and zoom back to the fit (S16/T9)
                resetViewport()
                return
            case "+", "=": // ⌘+ / ⌘=
                zoomIn()
                return
            case "-", "_": // ⌘−
                zoomOut()
                return
            default:
                break
            }
            super.keyDown(with: event)
            return
        }

        // Canvas layers (S19 slice 2): ⌫ deletes and `[`/`]` restack the
        // selection none of them is a tool key. Nothing selected — the key is
        // not the editor's: it falls through like Return with nothing staged.
        if !isCropping {
            // S3: a mark selection eats ⌫ first — the mark goes; the canvas
            // layer's own ⌫ only runs with no mark under the selection.
            if event.keyCode == 51, selectedMarkID != nil,
                deleteSelectedMark() { return }
            if event.keyCode == 51, removeSelectedCanvasLayer() { return } // ⌫
            if event.keyCode == 33, restackSelectedCanvasLayer(by: -1) { return } // [
            if event.keyCode == 30, restackSelectedCanvasLayer(by: 1) { return } // ]
        }

        // S4: the one route the canvas already resolves at — the same one
        // the overlay's canvas performs — with the cursor re-assertion the
        // overlay's own tool-key route does (a chosen tool's cursor shows
        // without waiting for the next pointer move).
        if let character = characters.first,
            resolvesArmedKey(character) {
            return
        }

        super.keyDown(with: event)
    }

    override func keyUp(with event: NSEvent) {
        if event.keyCode == 49 {
            isSpacePanning = false
            // Space release → the tool cursor, or the closed hand if a pan
            // drag is still running.
            reassertCursor()
            return
        }
        super.keyUp(with: event)
    }

    /// The key resolver for the armed item and the ink (S4): the ONE route
    /// the canvas's own keyDown performs, exposed so the editor WINDOW can
    /// run it too when a chrome control holds the focus and the responder
    /// chain declined — so `b` arms the blur wherever the focus sits, as it
    /// always did on the drawing overlay, where the floating bar can never
    /// take the keyboard. Only tools the editor offers resolve here: V and T
    /// must not arm a cursor or a text field this surface cannot serve, and
    /// a ⌘-carrying press is never a tool key (⌘V is paste, ⌘Z undo). The
    /// state is detached from the app's preferences (T8/S6), and since S5
    /// it routes over the map the overlay handed in — the user's edited
    /// map, not the shipped standard one.
    func resolvesArmedKey(_ character: Character) -> Bool {
        guard let state else { return false }
        // S5: the router answers FIRST, against the map the user edited —
        // never the shipped standard one (T8/S6 kept the state's own map;
        // this keyed it with the overlay's live map). The overlay's rule: a
        // rebound tool entry keeps winning over a plain digit, and now over
        // the editor's own keys too. `G` (the background panel) and the
        // style digits (`9`/`0`) only run when the router declined the key.
        switch state.shortcutRouter.resolve(character, allowedTools: Tool.captureEditorTools) {
        case .tool(let tool):
            // toolbar-style-strip S2: pressed again, a styled tool cycles
            // its style instead.
            state.pressToolKey(tool)
            reassertCursor()
            return true
        case .ink(let ink):
            state.ink = ink
            return true
        case .none:
            break
        }
        // R23: `G` opens and closes the background panel, resolved only
        // after the router declined: a tool rebound onto the key keeps
        // winning, exactly the overlay's rule. The panel toggle is not a
        // drawing instrument, so it is not a `Tool` — a tool case would
        // have to declare a cursor, a symbol, palette groups and
        // persistence for what only opens a popover, and the router's arms
        // replace the drawn mark, which a toggle must not do. The editor's
        // own route is the smallest honest wiring: one case here, and the
        // state it toggles is the same one the toolbar pill drives and the
        // popover binds.
        if character == "G" || character == "g" {
            // A field editor that owns the key keeps it (the canvas's ⌘V
            // rule): with a text field focused the press belongs to the field,
            // so the panel stays shut and the letter lands where the human is
            // typing. Scoped to this branch on purpose — the tool keys' route
            // above is not ours to narrow here.
            guard !(window?.firstResponder is NSTextView) else { return false }
            state.showsBackgroundPanel.toggle()
            return true
        }
        // toolbar-style-strip S3: `C` arms the crop, resolved only after the
        // router declined, so a tool someone rebound onto C keeps winning.
        // The numbered step's default moved to N to leave C free.
        if character == "C" || character == "c" {
            guard !(window?.firstResponder is NSTextView) else { return false }
            beginCrop()
            return true
        }
        // S6: the style keys the router leaves free — the same order the
        // overlay keeps (its keyDown: router first, then `9`/`0`). `9`
        // toggles whether the next shape is filled; `0` cycles the next
        // arrow's head. Style of the coming mark, armed from anywhere the
        // way the ink digits are; it goes back to the overlay's session
        // state (A5 revised), never to Settings.
        // With marks selected the keys restyle those marks (one undo step);
        // a selection without a shape (or an arrow) arms as before.
        if character == "9", restyleSelection(SelectionStyle.toggledFill) {
            return true
        }
        if character == "0", restyleSelection(SelectionStyle.cycledArrowHead) {
            return true
        }
        if character == "9" {
            state.shapesFilled.toggle()
            Diag.log("editor shapes filled \(state.shapesFilled)")
            return true
        }
        if character == "0" {
            state.arrowHeadStyle = state.arrowHeadStyle.next
            Diag.log("editor arrow head \(state.arrowHeadStyle.rawValue)")
            return true
        }
        // tool-size-keys S1/S4: `[`/`]` resize the selected marks, or step
        // the armed tool's own size. A focused field keeps the character.
        if character == "[" || character == "]" {
            guard !(window?.firstResponder is NSTextView) else { return false }
            stepSize(by: character == "]" ? 1 : -1)
            return true
        }
        return false
    }

    /// `[`/`]` in the editor: the selection resized one step as one undo
    /// step, or the armed tool's own size stepped (tool-size-keys S2) and
    /// named in the hint pill, as the overlay names it (S5).
    func stepSize(by delta: Int) {
        guard let state else { return }
        if !selectedMarkIDs.isEmpty {
            commitSelectionEdit(selectedMarks.compactMap { MarkSize.resized($0, by: delta) })
            return
        }
        let step = state.stepSize(of: state.tool, by: delta)
        showHint(EditorState.sizeHint(for: state.tool, step: step), seconds: 1.2)
    }

    // MARK: - The hint pill (tool-size-keys S5)

    private var hintUntil: Date?
    /// The message the pill shows, read by the tests.
    private(set) var hintMessage = ""

    /// Shows `message` in the hint pill for `seconds`, over the canvas's
    /// bottom edge — the top is the bar's.
    func showHint(_ message: String, seconds: TimeInterval) {
        hintMessage = message
        let until = Date().addingTimeInterval(seconds)
        hintUntil = until
        needsDisplay = true
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self, self.hintUntil == until else { return }
            self.hintUntil = nil
            self.needsDisplay = true
        }
        Diag.log("editor hint: \(message)")
    }

    /// Whether the hint pill is up right now.
    var isHintShowing: Bool {
        guard let until = hintUntil else { return false }
        return Date() < until
    }

    private func drawHint(in context: CGContext) {
        guard isHintShowing else { return }
        let height = HintPill.frame(for: hintMessage, in: bounds, top: 0).height
        HintPill.draw(
            hintMessage,
            in: HintPill.frame(for: hintMessage, in: bounds, top: bounds.maxY - 28 - height),
            context: context)
    }

    /// `9`/`0` over a selection: true when the selection held marks of the
    /// kind `restyle` answers for, so the key is spent.
    private func restyleSelection(_ restyle: ([Stroke]) -> [Stroke]?) -> Bool {
        guard !selectedMarkIDs.isEmpty, let changed = restyle(selectedMarks) else { return false }
        commitSelectionEdit(changed)
        return true
    }

    private var selectedMarks: [Stroke] {
        selectedMarkIDs.compactMap { id in session.strokes.first { $0.id == id } }
    }

    /// Edited selected marks committed as one undo step, journalled the way a
    /// selection drag is.
    private func commitSelectionEdit(_ edited: [Stroke]) {
        guard let first = edited.first else { return }
        let changed = edited.count == 1 ? session.replace(first) : session.replaceBatch(edited)
        guard changed else { return }
        record.noteMark(named: first.tool.displayName)
        publishHistoryAvailability()
        needsDisplay = true
    }

    /// The window-facing key route (S4): one character, no ⌘ modifier, and
    /// the canvas's own resolver decides. All other keys are not the
    /// editor's armed-item keys.
    func handlesArmedItemKey(with event: NSEvent) -> Bool {
        guard !event.modifierFlags.contains(.command),
            let characters = event.charactersIgnoringModifiers,
            characters.count == 1,
            let character = characters.first else { return false }
        return resolvesArmedKey(character)
    }

    /// ⌘+ / ⌘− — one zoom step, anchored at the pointer like the board's
    /// keys, falling back to the canvas centre.
    func zoomIn() {
        applyZoom(EditorViewport.zoomStep)
    }

    func zoomOut() {
        applyZoom(1 / EditorViewport.zoomStep)
    }

    /// ⌘Z reverses the newest change — a crop, a mark or a canvas step, in
    /// the order they happened (S7, S19 slice 2). The armed palette item does
    /// not move: undo restores the previous region and re-entering the crop
    /// shows it again.
    func undo() {
        let orientation = record.orientation
        defer { if let floor = cropArmedDepth { cropArmedDepth = min(floor, record.depth) } }
        if let step = record.undo() {
            switch step {
            case .marks: _ = session.undo()
            case .canvas: adoptCanvasFromJournal()
            case .crop: break
            case .frame:
                adoptFrame(from: orientation)
                restageAfterFrameChange()
            case .backdrop: adoptBackdropFromJournal()
            }
        } else {
            _ = session.undo()
        }
        publishHistoryAvailability()
        needsDisplay = true
    }

    func redo() {
        let orientation = record.orientation
        if let step = record.redo() {
            switch step {
            case .marks: _ = session.redo()
            case .canvas: adoptCanvasFromJournal()
            case .crop: break
            case .frame:
                adoptFrame(from: orientation)
                restageAfterFrameChange()
            case .backdrop: adoptBackdropFromJournal()
            }
        } else {
            _ = session.redo()
        }
        publishHistoryAvailability()
        needsDisplay = true
    }

    /// Copies the journal's background restore into the dials (S5). The
    /// dials publish as usual — the canvas repaints and the document change
    /// is announced — and the journal hears its own value back, so the
    /// restore is never journalled again.
    private func adoptBackdropFromJournal() {
        guard let state, let restored = record.backdrop else { return }
        state.backdropSnapshot = restored
    }

    /// Journals the background as the dials now stand (S5), once the value
    /// has landed. A slider drag is one step: nothing is journalled while
    /// the drag runs, and its release journals the whole move.
    private func journalBackdropIfChanged() {
        guard let state, !state.isTuningBackdrop else { return }
        let current = state.backdropSnapshot
        guard current != record.backdrop else { return }
        record.changeBackdrop(to: current)
        publishHistoryAvailability()
    }

    /// Copies the journal's layer restore into the live composition: the ONE
    /// journal owns both directions of a canvas step, the composition stays
    /// its mirror.
    private func adoptCanvasFromJournal() {
        composition.restore(record.canvasLayers)
        if let id = selectedLayerID, composition.layer(withID: id) == nil {
            selectedLayerID = nil
        }
    }

    // MARK: - S3: the Edit menu and the bar's step names

    /// The name of the newest committed mark (S3): the journal records it so
    /// a mark step reads as the tool that minted it — "Undo Arrow", never a
    /// nameless step. Read after the session committed, which is where every
    /// journaling site stands.
    private var newestMarkTitle: String {
        session.strokes.last?.tool.displayName ?? "Mark"
    }

    /// Publishes what the bar's undo and redo buttons may offer and how they
    /// name it (S3). One place, called after every journal mutation, so the
    /// buttons disable themselves and say the step instead of lying: an
    /// empty stack is a disabled button, never a ⌘Z that does nothing.
    func publishHistoryAvailability() {
        // T3/S1: the fingerprint is read from the same journal the bar's
        // availability reads — every journal mutation publishes here, so
        // the unsaved-changes answer follows every edit without polling.
        onDocumentChange?()
        guard let state else { return }
        // crop-redesign S4: "Revert to Original" offers itself while a crop
        // is applied or the picture is turned or flipped (A2).
        let canRevert = record.region != nil || !record.orientation.isIdentity
        if state.cropCanRevert != canRevert { state.cropCanRevert = canRevert }
        let availability = EditorHistoryAvailability(
            canUndo: record.canUndo,
            undoTarget: record.undoTitle,
            canRedo: record.canRedo,
            redoTarget: record.redoTitle,
            // S2: the clear button offers itself only while there are marks
            // to remove; default true keeps the surfaces that never publish
            // exactly today's always-enabled clear (S9).
            canClear: !session.strokes.isEmpty
        )
        // Only publish a real change: the bar re-renders on every write, and
        // a journal that did not move must not cost a redraw.
        if state.historyAvailability != availability {
            state.historyAvailability = availability
        }
    }

    /// S3: the Edit menu's Undo, arriving from the responder chain instead of
    /// from the canvas's own key handling. Same route, same journal.
    @objc func undo(_ sender: Any?) {
        undo()
    }

    /// S3: the Edit menu's Redo (⇧⌘Z).
    @objc func redo(_ sender: Any?) {
        redo()
    }

    /// S3/S4: the Edit menu's Copy. With a canvas layer selected the key
    /// belongs to that layer's own vocabulary, so the editor declines and the
    /// chain decides (S4: "⌘C copia la imagen editada cuando no hay una capa
    /// seleccionada"). Otherwise it runs the editor's own copy route — the
    /// same closure the bar's Copy button runs, so the pill and the delivery
    /// are one behaviour.
    @objc func copy(_ sender: Any?) {
        guard selectedLayerID == nil else { return }
        onCopyDocument?()
    }

    /// S3: the Edit menu's Paste — the canvas's own ⌘V route.
    @objc func paste(_ sender: Any?) {
        guard !(window?.firstResponder is NSTextView) else { return }
        pasteFromClipboard()
    }

    /// S2: Clear all removes every mark as ONE undoable step. The drawing
    /// session journals the whole batch at once (`clearForUndo()`), and the
    /// shared journal records that step under "Clear All", so the bar and the
    /// Edit menu read "Undo Clear All" / "Redo Clear All" and one ⌘Z brings
    /// every mark back. The old route (`session.clear()` plus
    /// `clearMarkHistory()`) destroyed the history instead — an accidental
    /// Clear threw the session's work away. The pill says what the batch was
    /// ("Cleared N marks", or the singular) and carries the Undo link, held
    /// 4 s because there is something to click.
    /// The shared journal's name for the clear step (S2/S3) — `EditorCropRecord`
    /// keeps its titles private, so the canvas hands this one in.
    private static let clearStepName = "Clear All"

    /// How long the clear pill stays (S2): longer than the save pill's 2.4 s
    /// because it carries an Undo link there is something to click.
    static let clearPillSeconds: TimeInterval = 4

    /// The clear pill's lifetime on this canvas: `clearPillSeconds` in the
    /// app; a test that drives the real expiry shortens it instead of
    /// waiting the full 4 s.
    var clearPillDuration: TimeInterval = clearPillSeconds

    func clearMarks() {
        let count = session.strokes.count
        guard session.clearForUndo() else { return }
        record.noteMark(named: Self.clearStepName)
        publishHistoryAvailability()
        showTransientHint(
            "Cleared \(count) mark\(count == 1 ? "" : "s")",
            seconds: clearPillDuration,
            undoLink: true)
        needsDisplay = true
    }

    func beginCrop() {
        // Arming the gesture is arming the selection (S6). With a region
        // applied, the armed view shows its edges over the whole original so
        // they can be grabbed and adjusted again — nothing resets (S7).
        state?.selectCrop()
        needsDisplay = true
        Diag.log("editor crop armed region=\(record.region.map { "\($0)" } ?? "none")")
    }

    /// The image with the edit marks on top, at full capture resolution: the
    /// applied region cut from the ORIGINAL with the marks converted into
    /// that space (S7) — a crop after a crop composes from the original
    /// pixels, so repeated crops never lose pixels.
    /// The picture's own pixels per point for a pixelate's block
    /// (`PixelateEffect.pictureScale`): the block follows the picture — never
    /// the editor's zoom, its window size or the screen it sits on — and the
    /// canvas and the save cut the same lattice.
    private var pictureBlockScale: CGFloat {
        PixelateEffect.pictureScale(displayScales: NSScreen.screens.map(\.backingScaleFactor))
    }

    func composedImage() -> CGImage? {
        let space = displaySpace(armed: false)
        // The canvas layers flatten FIRST (S19 slice 2): `flattened()` returns
        // the base itself with no layers — the identity slice 1 pinned — so
        // today's save path runs untouched then, byte for byte.
        var base: CGImage
        if composition.layers.isEmpty {
            base = image
        } else if let flattened = composition.flattened() {
            base = flattened
        } else {
            base = image
        }
        if let region = record.region, region != fullBounds {
            guard let cropped = base.cropping(to: region) else { return nil }
            base = cropped
        }
        // The compositor places a mark at `point x scale` measured from the
        // base image's top-left corner, but the marks' view space is the
        // fitted display's, whose origin sits inside the letterbox. The one
        // mapping is `EditorCropSpace`: converting into a space whose display
        // is re-anchored at the base's origin subtracts that letterbox origin
        // while keeping the display's fit, so a mark drawn at a view point is
        // saved at the pixel that point maps to — on every window aspect,
        // the letterboxed axis included (S7/T11). The fit's scale (S16/T9):
        // the target is always the FIT-sized display, never the viewport's
        // zoomed one, so a mark drawn while the editor is zoomed or panned
        // converts through its recorded space into the same fit-sized target
        // — the same stroke drawn at 3× saves exactly the pixels the fit
        // drawing saves. Zoom changes where you look, never what lands in
        // the file. Applied over that mapping, the crop only cuts the base:
        // it never shifts the marks a second time, because the converted
        // coordinates are already region-relative.
        // The capture's background (T2/S2), composed at exactly this ONE
        // point: copy, the save panel and the history delivery all take their
        // pixels from here, so the three can no longer disagree — and the
        // stored default the editor seeded from is no longer silently
        // ignored by a save. With every parameter off the composition is
        // nothing and the arranged canvas is returned exactly as today,
        // byte for byte.
        let style = state?.backdropStyle ?? CaptureBackdropStyle()
        // S4: the wallpaper rides the ONE bank draw composes from and this
        // call uses from the same place — Copy's disk read is the bank, not
        // `CaptureBackdropImage.load(path:)`. The bank never changes what
        // this composes: the same image, full resolution.
        let wallpaper =
            style.background.kind == .wallpaper
            ? wallpaperVaulted(style.background.path) : nil
        // editor-canvas-tools S1/S2: the backdrop composes FIRST and the
        // marks land over the whole composed canvas, so a mark drawn on the
        // padding is delivered where the canvas showed it (the live draw
        // composes the same way: ground first, marks over it). The target's
        // coverage is the base's frame grown by the ONE layout's margins —
        // the coverage `surfaceCoverage` gives the live canvas — so a mark is
        // still anchored to the capture (S4) and the margins only extend the
        // frame it can reach. With no backdrop the canvas IS the base and the
        // coverage IS the base's frame, so an inactive backdrop keeps today's
        // bytes exactly.
        let baseCoverage = record.region ?? fullBounds
        let canvas = CaptureBackdrop.composed(base, style: style, wallpaper: wallpaper) ?? base
        var coverage = baseCoverage
        if canvas !== base {
            let layout = CaptureBackdrop.layout(
                for: CGSize(width: base.width, height: base.height), style: style)
            coverage = CGRect(
                x: baseCoverage.minX - CGFloat(layout.leftMargin),
                y: baseCoverage.minY - CGFloat(layout.topMargin),
                width: baseCoverage.width + CGFloat(layout.leftMargin + layout.rightMargin),
                height: baseCoverage.height + CGFloat(layout.topMargin + layout.bottomMargin))
        }
        let fitted = EditorCropSpace.fitted(coverage: coverage, inCanvas: bounds)
        let target = EditorCropSpace(
            display: CGRect(origin: .zero, size: fitted.display.size),
            coverage: coverage
        )
        let marks = session.strokes.map { target.convert($0, from: spaces[$0.id] ?? space) }
        return MarkCompositor.composite(
            marks: marks, over: canvas, scale: target.pixelsPerPoint, blockScale: pictureBlockScale)
    }

    /// The image the save panel encodes for `format` (T2/S2): the same
    /// composed pixels `composedImage()` hands the copy and history paths,
    /// plus the ONE extra step `CaptureFile.write` performs before its own
    /// encode — a format that cannot carry alpha would encode the backdrop's
    /// transparent margin as an undefined colour, so it is flattened onto
    /// the backdrop's opaque base. Only when a backdrop is actually applied
    /// (the same guard the composition applies), so an uncomposed save keeps
    /// today's bytes exactly.
    func composedImageForSave(format: CaptureFormat) -> CGImage? {
        guard let composed = composedImage() else { return nil }
        guard format == .jpeg, isActiveBackdrop, let flattened = CaptureBackdrop.flattened(composed) else {
            return composed
        }
        return flattened
    }

    /// Whether the canvas's per-capture background composes at all (T2/S2) —
    /// the same guard `CaptureBackdrop.composed` applies to its parameters.
    private var isActiveBackdrop: Bool {
        state.map { $0.backdropIsActive } ?? false
    }

    // MARK: - Test seam

    /// Replaces the session with one holding `marks`, recorded in the current
    /// display space. The tests use it to pin where a drawn mark lands
    /// without synthesizing a window event chain.
    func seedMarks(_ marks: [Stroke]) {
        let space = displaySpace(armed: false)
        spaces = [:]
        for mark in marks {
            spaces[mark.id] = space
        }
        session = DrawingSession.restored(strokes: marks)
        // The seam plays the production routes' one publish (T3/S1): the
        // journal and the fingerprint read from the same session, so a
        // re-seeded document updates the bar and the dirty state exactly
        // like a drawn mark would.
        publishHistoryAvailability()
        needsDisplay = true
    }

    func copyToPasteboard() -> Bool {
        guard let composed = composedImage() else { return false }
        let representation = NSBitmapImageRep(cgImage: composed)
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.declareTypes([.png, .tiff], owner: nil)
        if let png = representation.representation(using: .png, properties: [:]) {
            pasteboard.setData(png, forType: .png)
        }
        if let tiff = representation.tiffRepresentation {
            pasteboard.setData(tiff, forType: .tiff)
        }
        Diag.log("editor copied \(composed.width)x\(composed.height)")
        return true
    }

    /// The name the save panel's field defaults from — ONE call, used by
    /// the panel itself and by the Settings chain preview, so a template is
    /// never previewed under one name and written under another (S4).
    /// `app` and `displayName` (S5) are the capture's identity when the
    /// capture tail threaded it through the editor handoff, none when it
    /// is not; a missing value refuses its token and the template degrades
    /// to the prefix name, exactly as `fileName(at:)` refuses.
    static func savePanelFileName(
        preference: CapturePreference, at date: Date, calendar: Calendar = .current,
        app: String? = nil, displayName: String? = nil
    ) -> String {
        preference.fileName(at: date, calendar: calendar, app: app, display: displayName)
    }

    /// The save panel defaults to the persisted capture preference: the file
    /// name is `CapturePreference.fileName(at:)` rendered through the one
    /// `savePanelFileName` call with the naming identity THIS capture
    /// arrived with (S5) — the same values the capture tail's folder save
    /// and preview render from, so the panel's field and the written file
    /// can never disagree. The chosen format sets the panel's type and
    /// extension, instead of the hardcoded "Stare.png" (T11/S6).
    ///
    /// T4/S4: the panel owns NO write any more — the ONE write Save As has
    /// is `CaptureEditorContent.saveAs(to:)`, driven here through the
    /// required `onSave` (a URL in, a Bool out), so a write that did not
    /// land can never complete silently again: the `try?` is gone and a
    /// failing report is `saveAs`'s failure pill, not the panel's silence.
    func savePanel(preference: CapturePreference, onSave: @escaping (URL) -> Bool) {
        // The same viability gate the panel always had: no composed pixels
        // means no panel to confirm.
        guard composedImageForSave(format: preference.format) != nil else { return }
        let panel = NSSavePanel()
        let isPNG = preference.format == .png
        panel.allowedContentTypes = [isPNG ? UTType.png : UTType.jpeg]
        panel.nameFieldStringValue = Self.savePanelFileName(
            preference: preference, at: Date(),
            app: fileNameContext.app, displayName: fileNameContext.displayName
        )
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            _ = onSave(url)
        }
    }
}

/// The ONE the panel rides, with the request hook: a programmatic
/// `close()` is a dismissal REQUEST — AppKit consults
/// `NSPopoverDelegate.popoverShouldClose` only when a USER asks the popover
/// away (the outside click, Escape), never for one — so the request
/// reports into the ONE field before the close starts, the same instant
/// the chrome's `.popover` binding answered a dismissal request. The write
/// is guarded by the field itself: a state-driven close arrives with the
/// field already down, so the request is quiet and never re-enters the
/// present/close path.
final class BackgroundPanelPopover: NSPopover {
    /// Fired first inside `close()`, before the dismissal starts.
    private let onRequestClose: () -> Void

    init(onRequestClose: @escaping () -> Void) {
        self.onRequestClose = onRequestClose
        super.init()
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("BackgroundPanelPopover is created in code only")
    }

    override func close() {
        onRequestClose()
        super.close()
    }
}

/// The pop's half of the ONE state (R23, T3/S3): the dismissal lands in the
/// same field at the moment it is REQUESTED — `popoverShouldClose` runs
/// BEFORE the close starts for the pop's user-driven dismissals (the
/// transient outside click, Escape) — so a G press during the settle reads
/// the field down and toggles the panel open again, exactly what the
/// chrome's SwiftUI `.popover` binding answered when a dismissal was
/// requested. A programmatic `close()` reaches the same request through the
/// `BackgroundPanelPopover` above: this SDK never consults this method for
/// one. `popoverDidClose` only tears the pop down; it no longer writes the
/// field.
extension CaptureEditorContent: NSPopoverDelegate {
    func popoverShouldClose(_ popover: NSPopover) -> Bool {
        guard popover === backgroundPopover else { return true }
        // The identity is the recursion stop: the state-driven close
        // detaches the popover BEFORE calling `close()`, so this write
        // never fires on our own present/close path. Detaching first also
        // lets the subscription's move settle quietly — the pop's
        // disappearance has already been requested here.
        backgroundPopover = nil
        state.showsBackgroundPanel = false
        return true
    }

    func popoverDidClose(_ notification: Notification) {
        guard let popover = notification.object as? NSPopover,
            popover === backgroundPopover else { return }
        backgroundPopover = nil
        // The pop is GONE — with it every slider that could hold the drag
        // flag, including a close that never rode the field (AppKit dismisses
        // a pop without consulting anyone when the surface is destroyed).
        if state.isTuningBackdrop {
            state.isTuningBackdrop = false
        }
    }
}

// MARK: - S3: the Edit menu's validation

extension CaptureEditorCanvas: NSMenuItemValidation {
    /// S3 (E3): Undo and Redo disable themselves on an empty journal and name
    /// the step they would reverse — the menu says "Undo Arrow" where the
    /// bar's tooltip does, and an empty stack leaves the item disabled instead
    /// of offering a ⌘Z that does nothing. Copy declines while a canvas layer
    /// is selected (S4) and Paste steps aside for a field editor, exactly the
    /// way the canvas's own keys do.
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        let action = item.action
        if action == #selector(undo(_:)) {
            item.title = record.undoTitle.map { "Undo \($0)" } ?? "Undo"
            return record.canUndo
        }
        if action == #selector(redo(_:)) {
            item.title = record.redoTitle.map { "Redo \($0)" } ?? "Redo"
            return record.canRedo
        }
        if action == #selector(copy(_:)) {
            return selectedLayerID == nil
        }
        if action == #selector(paste(_:)) {
            return !(window?.firstResponder is NSTextView)
        }
        return true
    }
}
