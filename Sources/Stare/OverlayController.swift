import AppKit
import Combine
import ImageIO
import StareCore

/// One entry of the global history. A `mark` is a single mark that was added
/// or transformed on one display; a `clear` is a display's whole layer erased
/// in one step (the Escape clear, T4/S5) — one undo step, not one per mark.
private enum HistoryEntry {
    case mark(displayID: CGDirectDisplayID, strokeID: UUID)
    /// `page` is the index of the whiteboard page the clear happened on — how
    /// the entry remembers its page (T4/S5). nil on the plain overlay, which
    /// has no pages: there the entry routes to the display's own session.
    /// The index is kept in step with structural page changes by the
    /// controller's remap (see `remappingPage`), so it still names the same
    /// page after pages are deleted or reordered.
    case clear(displayID: CGDirectDisplayID, page: Int?)
    /// A group move (T6b/S8): every mark of one display's multi-selection
    /// moved together in one drag — ONE undo step, never one per mark, the
    /// same batch routing the clear entry keeps. `page` works exactly like
    /// the clear entry's: the page the move happened on, nil on the overlay.
    case batchMove(displayID: CGDirectDisplayID, page: Int?)
    /// A board image-layer edit (L8): a paste, a move, a resize, a delete or an
    /// Escape cleared the page's images. Carries the FULL image stack of the
    /// page BEFORE and AFTER, so undo puts back the exact stack the page
    /// carried (empty when the page had none) and redo re-applies the edit —
    /// every layer of the page at once, never one (S6). `page` works exactly
    /// like the other page-carrying entries. The layers share their
    /// `CGImage`s: an entry holds two references, never two copies of any
    /// picture.
    case boardImage(
        displayID: CGDirectDisplayID, page: Int?, before: [BoardImage], after: [BoardImage]
    )
    /// A board stacking-order arrange (T3/S1, T4/S5): one of the four actions
    /// moved the page's layers — only `layerOrder` changed, so the entry
    /// carries the WHOLE order of the page (marks and image layers, bottom
    /// first) BEFORE and AFTER, and undo/redo puts either side back as one.
    /// The page works exactly like the other page-carrying entries. It rides
    /// the same global stream the marks and the image entries use (S5: no
    /// second system of undo) — a sibling of `boardImage`, not a part of it,
    /// because a reorder leaves the image stack untouched and that entry's
    /// equal-stack guard would refuse it.
    case boardOrder(
        displayID: CGDirectDisplayID, page: Int?, before: [BoardLayer], after: [BoardLayer]
    )
    /// A MIXED group move (T3/S3+S4): one drag travelled a selection holding
    /// marks AND captures at once. It carries the page's whole image stack
    /// before and after exactly like `boardImage`, because the captures
    /// moved; the marks side rides the page session's own batch journal
    /// exactly like `batchMove`, because it carries no strokes. Neither
    /// sibling alone can restore a step that changed both kinds, hence a
    /// sibling case rather than a widened payload.
    case boardMove(
        displayID: CGDirectDisplayID, page: Int?,
        beforeImages: [BoardImage], afterImages: [BoardImage]
    )

    /// The entry's kind, for the diagnostics: which step was skipped and why the
    /// undo loop could not apply it.
    var debugKind: String {
        switch self {
        case .mark: return "mark"
        case .clear: return "clear"
        case .batchMove: return "batchMove"
        case .boardImage: return "boardImage"
        case .boardOrder: return "boardOrder"
        case .boardMove: return "boardMove"
        }
    }

    /// The display the entry routes to.
    var owningDisplayID: CGDirectDisplayID {
        switch self {
        case let .mark(displayID, _): return displayID
        case let .clear(displayID, _): return displayID
        case let .batchMove(displayID, _): return displayID
        case let .boardImage(displayID, _, _, _): return displayID
        case let .boardOrder(displayID, _, _, _): return displayID
        case let .boardMove(displayID, _, _, _): return displayID
        }
    }

    /// Follows a structural page change of one display: this display's
    /// page-carrying entries take the page's new index, and an entry whose
    /// page no longer exists — the page was deleted (⌘⌫) — leaves the history
    /// (returns nil, which the caller's compactMap drops), so a popped entry
    /// can never land on a neighbour's slot and mutate another page. Entries
    /// of other displays and page-less overlay entries are returned unchanged.
    func remappingPage(displayID: CGDirectDisplayID, mapping: (Int) -> Int?) -> HistoryEntry? {
        switch self {
        case .mark:
            return self
        case let .clear(id, page):
            guard id == displayID else { return self }
            guard let page else { return self }
            // Staleness case this covers: the entry's page was deleted, the
            // mapping retires it — the step has nothing left to undo anywhere,
            // so it leaves the history instead of sitting beside a stale index.
            guard let moved = mapping(page) else { return nil }
            return .clear(displayID: id, page: moved)
        case let .batchMove(id, page):
            guard id == displayID else { return self }
            guard let page else { return self }
            // Same staleness case as the clear above: the move's page was
            // deleted, the entry leaves.
            guard let moved = mapping(page) else { return nil }
            return .batchMove(displayID: id, page: moved)
        case let .boardImage(id, page, before, after):
            guard id == displayID else { return self }
            guard let page else { return self }
            guard let moved = mapping(page) else { return nil }
            return .boardImage(displayID: id, page: moved, before: before, after: after)
        case let .boardOrder(id, page, before, after):
            guard id == displayID else { return self }
            guard let page else { return self }
            // Same staleness case as the clear above: the arrange's page was
            // deleted, the entry leaves.
            guard let moved = mapping(page) else { return nil }
            return .boardOrder(displayID: id, page: moved, before: before, after: after)
        case let .boardMove(id, page, beforeImages, afterImages):
            guard id == displayID else { return self }
            guard let page else { return self }
            // Same staleness case as the clear above: the mixed move's page
            // was deleted, the entry leaves.
            guard let moved = mapping(page) else { return nil }
            return .boardMove(displayID: id, page: moved, beforeImages: beforeImages, afterImages: afterImages)
        }
    }

    /// The entry moves to another display id (S6): the board carried its
    /// shared pages onto a different screen. The page the entry names travels
    /// with the board, so only the display id changes.
    func remappingDisplay(from old: CGDirectDisplayID, to new: CGDirectDisplayID) -> HistoryEntry {
        guard owningDisplayID == old else { return self }
        switch self {
        case let .mark(_, strokeID):
            return .mark(displayID: new, strokeID: strokeID)
        case let .clear(_, page):
            return .clear(displayID: new, page: page)
        case let .batchMove(_, page):
            return .batchMove(displayID: new, page: page)
        case let .boardImage(_, page, before, after):
            return .boardImage(displayID: new, page: page, before: before, after: after)
        case let .boardOrder(_, page, before, after):
            return .boardOrder(displayID: new, page: page, before: before, after: after)
        case let .boardMove(_, page, beforeImages, afterImages):
            return .boardMove(displayID: new, page: page, beforeImages: beforeImages, afterImages: afterImages)
        }
    }

    /// Whether this entry was wiped out of the owning display's session by a
    /// hard clear of the page the clear ran on: marks with these ids are gone
    /// with no journal trail and that page's journal itself was emptied, so
    /// both kinds are unroutable and leave the history. A hard clear in board
    /// mode only wipes the page it ran on (the presented one, `page`), so only
    /// the entries naming that page die — another page's clear keeps its undo
    /// step. A batch entry dies with its page's journal the same way a clear
    /// entry does. On the plain overlay (nil page) every entry names the one
    /// session, so every page-carrying entry of the display dies as before.
    func isWipedByHardClear(displayID: CGDirectDisplayID, clearedIDs: Set<UUID>, onPage page: Int?) -> Bool {
        switch self {
        case let .mark(id, strokeID): return id == displayID && clearedIDs.contains(strokeID)
        case let .clear(id, entryPage): return id == displayID && entryPage == page
        case let .batchMove(id, entryPage): return id == displayID && entryPage == page
        // The image layer is session state like the pages themselves, so the
        // board's boot archive never held it and a hard clear cannot have wiped
        // it: the entry survives with its placement intact.
        case .boardImage: return false
        // The same holds for the stacking order: session state under the
        // images, no journal trail to wipe. An order entry whose page was
        // hard-cleared still restores honestly — the marks it names are gone,
        // and the model's reconciling order drops them as it reads.
        case .boardOrder: return false
        // The mixed move is the same precedent, one step further: the images
        // side survives honestly like `boardImage`'s, and the refused marks
        // side is refused by the session's own guard — a hard clear emptied
        // the page's journal, so the batch the marks half named has nothing
        // left to undo.
        case .boardMove: return false
        }
    }

    /// Whether this entry names one of the marks removed by an erase or a
    /// per-mark delete — the session op it named is stale where it sits.
    /// Clear and batch-move entries are never touched here: the batch each
    /// names holds the marks' snapshots inside the display's journal, and
    /// the session op skips a member gone by hand — so the entry keeps its
    /// routing.
    func namesErasedMark(displayID: CGDirectDisplayID, erasedIDs: Set<UUID>) -> Bool {
        guard case let .mark(id, strokeID) = self, id == displayID else { return false }
        return erasedIDs.contains(strokeID)
    }
}

/// The {app}/{display} identity a delivered capture was resolved with (S5),
/// kept so a later editor handoff — which carries only the image — can name
/// THAT capture truthfully. Keyed by the image's object identity, and the
/// RETAINED image sits in the entry: a non-retaining key proved unsound in
/// the RED run, because a freed CGImage's address gets recycled by a later
/// allocation and the identity of one capture silently reaches for another
/// (the worker's own eviction probe caught a count that never grew past
/// four). Retaining is bounded by the cap and holds nothing the session
/// history does not already hold for the session; whatever is not here —
/// an edited variant, a capture from a previous session, an evicted one —
/// reads back as `.unknown`, and BOTH paths (the save panel's preview and
/// the file it writes) agree on the same refusal into the prefix fallback.
final class EditorIdentityLedger {
    private let limit: Int
    private var entries: [(image: CGImage, identity: CaptureEditorIdentity)] = []

    init(limit: Int) { self.limit = max(1, limit) }

    /// Registers the capture tail's ONE resolution for an image, replacing
    /// any older entry for the same image, trimming to the bound.
    func register(_ image: CGImage, identity: CaptureEditorIdentity) {
        let key = ObjectIdentifier(image)
        entries.removeAll { ObjectIdentifier($0.image) == key }
        entries.append((image, identity))
        if entries.count > limit {
            entries.removeFirst(entries.count - limit)
        }
    }

    /// The identity a capture was resolved with, or `.unknown` — never a
    /// stale name for a capture the ledger evicted. The lookup is the
    /// object's identity: a pixel-equal but distinct capture inherits
    /// nothing, because an identical capture is a different capture.
    func identity(for image: CGImage) -> CaptureEditorIdentity {
        let key = ObjectIdentifier(image)
        return entries.reversed().first { ObjectIdentifier($0.image) == key }?.identity ?? .unknown
    }
}

/// Owns the drawing overlay: one panel per display, the editor state shared
/// with the toolbar, and the activate/deactivate lifecycle.
final class OverlayController {
    let state: EditorState
    private(set) var isActive = false
    /// Pinned drawing: the marks stay on screen and every click goes to the app
    /// underneath, so the user can keep working while the drawing stays visible.
    private(set) var isPinned = false
    /// Read by the self test: drawing layers that still take clicks.
    var interactiveCanvasCount: Int {
        canvases.values.filter { !$0.panel.ignoresMouseEvents }.count
    }

    private var canvases: [CGDirectDisplayID: DisplayCanvas] = [:]
    /// B11: the capture operation the armed canvases' stock sweep runs over —
    /// and, for a lean ⌘⇧4 press, the whole gesture's screen work afterwards:
    /// the drag's own ask and the capture it delivers. ONE operation, so the
    /// press pays ONE shareable-content enumeration instead of one per display
    /// and per canvas stock, and never photographs the same display twice:
    /// when the drag's frozen frame has not landed by the time the release
    /// composes, the delivery reuses the pixels the operation already took
    /// (the frame the user framed — the S11 frozen-base contract) instead of
    /// capturing fresh. A drawing session's arm is NOT one gesture: there the
    /// operation ends with the sweep, and every later ask, restock and
    /// capture opens its own, so those pixels are always the pixels of
    /// THAT moment. Main-thread state: opened, kept, read and dropped only
    /// where the press's synchronous tail runs.
    private var areaStockOperation: CaptureOperation?
    /// Whiteboard mode (T6/board-single-display): ONE opaque board canvas on
    /// the display it was called from, with ONE shared set of pages for the
    /// whole app — opening it again, from any display, shows the same board.
    private(set) var isBoardActive = false
    /// S4: the presentation options the app carried the moment the board
    /// opened. Non-nil exactly while a board is on screen — the same pair
    /// flag `isBoardActive` guards, held separately so the restore puts back
    /// what WAS, not what IS.
    private var boardMenuBarPresentation: NSApplication.PresentationOptions?
    /// The board's canvases by display id. The dictionary shape stays — every
    /// `boardCanvases.values` loop reads one element — but nothing may hold
    /// more than one: `buildBoardCanvases` builds exactly one canvas, on the
    /// display under the pointer (S1).
    private var boardCanvases: [CGDirectDisplayID: DisplayCanvas] = [:]
    /// The one board's pages (S2): shared state for the whole app, not one per
    /// display. `board(for:)` hands the call sites this one instance.
    private var boardPages: WhiteboardPages?
    /// Global history across displays, in real order: draws, cursor transforms
    /// and layer clears interleave exactly as they happened, newest last, so
    /// Command-Z replays the session backwards no matter which display each
    /// change happened on. Each entry routes to the owning view's session,
    /// which decides whether it removes a mark, restores geometry or brings a
    /// cleared batch back.
    private var historyOrder: [HistoryEntry] = []
    /// Undone entries waiting for Shift-Command-Z, newest last, across displays.
    private var redoOrder: [HistoryEntry] = []

    /// The page each board-committed mark was drawn on, kept parallel to the
    /// mark entries the controller maintains in its own history (one record
    /// per mark entry, dropped wherever the entry is retired). A page delete
    /// and a hard clear have to retire the mark entries naming that page even
    /// when the marks are no longer live — already inside the page's cleared
    /// journal batch, which neither a live-stroke snapshot nor an id check on
    /// the present session can see (T4/S5). Overlay marks record nothing:
    /// the drawing overlay has no pages, and its hard clear empties the whole
    /// history anyway.
    private struct MarkLocation: Hashable {
        let displayID: CGDirectDisplayID
        let strokeID: UUID
    }
    private var pageOfMark: [MarkLocation: Int] = [:]
    /// The display id the board's history entries and page records are keyed
    /// by right now (S6). When the board's canvas binds to another display —
    /// a rebuild after a layout change, an open from another display — every
    /// board entry is remapped onto the new id, so ⌘Z still resolves.
    private var boardHistoryDisplay: CGDirectDisplayID?

    /// Whether this mark entry names one of `strokeIDs` of `displayID` — the
    /// retire rule the page deletion and the hard clear apply to the mark
    /// side of the history.
    private func namesMark(_ entry: HistoryEntry, ofDisplay displayID: CGDirectDisplayID, in strokeIDs: Set<UUID>) -> Bool {
        guard case let .mark(id, strokeID) = entry, id == displayID else { return false }
        return strokeIDs.contains(strokeID)
    }

    /// Retires the mark entries of one display's page: the page's journal was
    /// emptied (hard clear), so every entry naming a mark ever committed
    /// there is dead and its record is dropped with it. Entries of other
    /// pages — including marks that a previous clear on another page left
    /// waiting under their clear entry — stay exactly as they were. The page
    /// is never nil at these call sites (board mode always carries one).
    private func retireMarkEntries(ofDisplay displayID: CGDirectDisplayID, onPage page: Int?) {
        let retired = Set(
            pageOfMark
                .filter { $0.key.displayID == displayID && $0.value == page }
                .map(\.key.strokeID)
        )
        guard !retired.isEmpty else { return }
        for id in retired {
            pageOfMark.removeValue(forKey: MarkLocation(displayID: displayID, strokeID: id))
        }
        historyOrder.removeAll { self.namesMark($0, ofDisplay: displayID, in: retired) }
        redoOrder.removeAll { self.namesMark($0, ofDisplay: displayID, in: retired) }
    }
    private var toolbar: ToolbarPanel?
    /// Whether the exiting mode may write the session archive (S11/T7).
    /// Drawing mode and the board restore exactly what they store, so their
    /// opens set true; the ⌘⇧4 lean arm (S7) sets false — it owns no marks,
    /// so its exits never touch the archive (`saveSession` reads this guard,
    /// which termination routes through too), and every later open restores
    /// the mode that can store. Reset at every exit so a mode that follows a
    /// lean session never inherits the lean rule.
    private var storesSessionOnExit = true

    /// The hidden tools' own window (T6), alive only while the bar asks for it.
    private var overflowPanel: ToolbarOverflowPanel?
    /// Closes the extras panel on the first interaction that is not one of its
    /// own tools: a press anywhere else in the app, a key, a scroll, or the app
    /// itself going away. Without it the panel stayed up while the bar was dragged
    /// by its gripper and the hidden tools were left floating on their own.
    private var overflowDismissMonitor: Any?
    private var appResignedObserver: (any NSObjectProtocol)?
    /// The event monitor that gives the bar its cursor over its whole area
    /// (T6/S6). The bar's own per-view cursor paths cannot do it: the panel
    /// can never become key, so its cursor rectangles are never honoured, and
    /// the pointer events SwiftUI's hosting machinery tracks shadow the
    /// hosting view's own cursor-update handler everywhere but the gripper —
    /// which is why only the gripper's hand ever showed. The monitor runs in
    /// front of that dispatch: every pointer event the panel receives answers
    /// through `ToolbarGripperView.barCursor` — the hand pair over the
    /// gripper, the arrow over the rest of the bar — so the active tool's
    /// cursor never survives a hover over the bar. Installed while the bar is
    /// on screen, removed when it goes away, so nothing stale is left behind.
    private var toolbarCursorMonitor: Any?
    /// Re-answers the pointer while it is over a capture card (B9).
    private var cardCursorMonitor: Any?
    private var previousApplication: NSRunningApplication?
    private let captureService: ScreenCapturing
    /// The one preferences owner (T6 slice 1), kept so the capture tail can
    /// read the format/destination at capture time (T11/S6) and the board
    /// creation can read the whiteboard defaults at open time. Nil in the
    /// selftest harness paths that run detached on defaults.
    private let preferences: PreferencesModel?
    /// The boot-scoped session archive store (T10/S11): where the drawing
    /// sessions are written at the mode exits and at termination, and read
    /// from when a mode opens. nil in the harness paths that run detached —
    /// nothing is stored there.
    private let sessionStore: BootSessionStore?
    /// The board's DURABLE home (T7/S10): its own non-boot-scoped storage
    /// key, carried by the same backing store the archive uses, so the white
    /// board outlives a machine restart. nil exactly when `sessionStore` is
    /// (they are created together at the wiring), which keeps every detached
    /// harness path — and every test without an injected store — from
    /// touching any persistence at all.
    private let boardStore: BoardDurableStore?
    /// Whether the session archive is active (T10/S11): the persisted switch
    /// reads through the preferences owner, and a detached harness keeps the
    /// shipped default, which is on.
    private var sessionPersistenceEnabled: Bool {
        guard let preferences else { return GeneralPreferences.standard.persistsSession }
        return MainActor.assumeIsolated { preferences.persistsSession }
    }
    /// Live screen frames for blur marks (T5/S3). Captures run only while the
    /// overlay is active and at least one display has a visible blur mark.
    private let liveFrames: LiveFrameSource
    private let cards = CaptureCardController()
    /// The pinned capture images (T4/S6): the shared coordinator every entry
    /// point floats into — the card's pin button and the global shortcuts.
    /// Deliberately outside the canvas lifecycle: a pinned image is not part
    /// of a drawing session, so neither `activate` nor `deactivate` touches
    /// it, and windows here outlive both.
    let pinnedImages = PinnedImageCoordinator.shared
    /// Assigned in init: the handoff closure captures the same instance, so
    /// the editor is created exactly once per controller.
    private let editor: CaptureEditorController
    /// The editor handoff the capture card's click and the session history's
    /// reopen share (T3): production is `CaptureEditorController.open`; tests
    /// inject a witness so the routing is verifiable without opening a window.
    /// The fourth argument (T5/S5) is the capture's naming identity the
    /// handoff threads into the editor's save panel; the injected test
    /// witness is the old (image, capture) contract — its assertions were
    /// never about which app was captured. The fifth (T8/S2) is the Save
    /// target the opening names.
    private let openEditor: (CGImage, CapturePreference, RedactionStyle, CaptureEditorIdentity, CaptureEditorSaveTarget, ToolShortcutMap) -> Void

    /// The {app}/{display} identity per capture kept for the editor handoff
    /// (S5): the capture tail resolves them once and registers them here, so
    /// the card's click or a history reopen names THAT capture truthfully
    /// even when the destination was the clipboard and nothing was written.
    /// Bounded and identity-keyed, the images retained — see the ledger's
    /// own doc above for why the retention is exact and capped.
    private let editorIdentities: EditorIdentityLedger
    /// How many captures' identities the editor handoff keeps (S5): recent,
    /// but a session-history-sized cap on the entries, so an old capture
    /// reopens with the refused tokens rather than a stale name.
    static let identityLedgerLimit = 16
    /// The session capture history (T3/S12): every delivered capture is
    /// remembered here in memory only, and the History pane reopens entries
    /// through the same editor handoff the card uses. The shared store is the
    /// default so the pane can read what the overlay recorded (S4); detached
    /// instances keep tests off it.
    private let history: CaptureHistory
    /// The ONE Screen Recording model the real captures report themselves to
    /// (screen-permission T4/S7): the delivery seam `composedOverlayMarks` —
    /// the one body every whole-display, area and window capture runs through —
    /// records each real capture's outcome there, so the permission state is
    /// only ever as fresh as the last capture: success proves `.granted`, a
    /// permission failure demotes a proven grant. Nil (a detached controller,
    /// as the tests build) means the observations stay wireless: no capture
    /// reports anything, exactly as before S7. Production wires
    /// `AppDelegate.screenRecording`, the model the pane and the guide read.
    private let permission: ScreenRecordingPermission?
    /// The persisted capture history (T2a/S2a) and its paste-style panel.
    /// The panel's pick routes through `deliverHistoryPick`, the seam T2b
    /// extends with a whiteboard route. Internal so the tests can drive the
    /// panel's real event path and observe where its hiding sends focus.
    /// Injectable (T7/S10): the pin reconcile runs off this same store, and a
    /// test that seeds a board into an injected session store MUST also
    /// inject its own throwaway capture store here — the reconcile against
    /// the shared real store would otherwise write pins (and delete orphan
    /// files) into somebody's real capture history.
    private let captureHistoryStore: CaptureHistoryStore
    private(set) lazy var captureHistoryPanel = CaptureHistoryPanel(
        store: captureHistoryStore,
        // Read on every open, so the thumbnail size chosen in Settings (B1)
        // reaches the next panel instead of the one built at launch.
        thumbnailSize: { [weak self] in
            self?.preferences?.history.thumbnailSize ?? HistoryPreference.defaultThumbnailSize
        },
        // S1/S7: what the sheet's footer says a click does — the same decision
        // the pick runs, so the hint cannot drift from the delivery.
        pickTarget: { [weak self] in self?.historyPickTarget ?? .clipboard },
        // S3/S10: the ONE date-style value. Read on every open and re-read,
        // written back into the preferences, and followed while the sheet
        // stands open so the Settings row and the header switch never drift.
        dateStyle: { [weak self] in self?.preferences?.history.dateStyle ?? .standard },
        setDateStyle: { [weak self] style in self?.preferences?.history.dateStyle = style },
        dateStyleChanges: { [weak self] in
            self?.preferences?.$history.map(\.dateStyle).removeDuplicates().eraseToAnyPublisher()
        },
        onPick: { [weak self] image in self?.deliverHistoryPick(image, source: nil) },
        onPickWithSource: { [weak self] image, source in
            self?.deliverHistoryPick(image, source: source)
        },
        // The context menu's Edit (S2) goes through the ONE editor handoff
        // the capture card and the session history share — a history re-open
        // from an earlier session reads as no identity, and the handoff's
        // own contract refuses the {app}/{display} tokens into the prefix
        // fallback for it.
        onEdit: { [weak self] image in self?.openCaptureEditor(image) },
        // B1/S3: the history's Float — the menu's own door to the floating
        // image, on the same coordinator road the card's pin and float take,
        // with no screen of its own: a sheet is not a card, so the float lands
        // where the user is instead of beside the card that is not there.
        onFloat: { [weak self] image in self?.pinImage(image, on: nil) }
    )
    private var cancellables: Set<AnyCancellable> = []
    private var keyMonitor: Any?
    private var pointerTimer: Timer?
    private(set) var isPointerActive = false
    /// Click pulse of the pointer highlight, shared by every display. The
    /// timer below detects click edges and drives the pulse from there.
    private var pointerPulse = PointerPulse()
    /// Button state from the previous timer tick, for click-edge detection.
    private var pointerButtonWasDown = false

    init(
        captureService: ScreenCapturing = CaptureService(),
        liveFrames: LiveFrameSource = LiveFrameSource(),
        preferences: PreferencesModel? = nil,
        sessionStore: BootSessionStore? = nil,
        captureHistoryStore: CaptureHistoryStore = CaptureHistoryStore.shared,
        history: CaptureHistory = .shared,
        editorHandoff: ((CGImage, CapturePreference) -> Void)? = nil,
        permission: ScreenRecordingPermission? = nil
    ) {
        self.captureService = captureService
        self.liveFrames = liveFrames
        self.preferences = preferences
        self.sessionStore = sessionStore
        self.boardStore = sessionStore?.boardStore
        self.captureHistoryStore = captureHistoryStore
        self.history = history
        self.permission = permission
        // The state is created before the editor handoff is wired: the
        // overlay's mirrors no longer seed the editor (S4 withdrew the
        // snapshot, L4), but the state must still exist for the overlay
        // itself.
        let editorState = EditorState(preferences: preferences)
        self.state = editorState
        let editor = CaptureEditorController()
        self.editor = editor
        self.editorIdentities = EditorIdentityLedger(limit: Self.identityLedgerLimit)
        // T1/S4: the ONE route a preset saved on the editor's panel reaches
        // the store through — a preset-only writer into the model's capture
        // mirror, not the model itself: EditorState's mirror plumbing would
        // persist the tool and the ink picks too, which flips the read-only
        // contract T1 established (L1-L3). Without the model (a detached
        // controller in the tests) the writer is nil and saving stays per
        // capture, as before.
        let presetWriter: (([CaptureBackdropPreset]) -> Void)? = preferences.map { model in
            { presets in MainActor.assumeIsolated { model.capture.backdropPresets = presets } }
        }
        self.openEditor = editorHandoff.map { handoff in
            { image, capture, _, _, _, _ in handoff(image, capture) }
        } ?? { image, capture, redactionStyle, identity, saveTarget, toolShortcuts in
            // S4: the editor's chrome is always the horizontal row at the
            // top — the read-only snapshot T1 once took of the user's bar
            // configuration is withdrawn (L4) — so the handoff carries only
            // the capture itself plus its naming identity (S5) and the Save
            // target the opening names (S2). The editor still never receives
            // the preferences model; the preset writer below is the ONE
            // stored write the editor can make (T1), never a tool or an ink
            // pick.
            editor.open(
                image: image, capture: capture, redactionStyle: redactionStyle,
                app: identity.app, displayName: identity.displayName,
                saveTarget: saveTarget,
                persistPresets: presetWriter,
                // S5: the editor resolves its tool keys against the map the
                // user edited in Settings — the overlay state's own live
                // mirror, threaded at the handoff. The map is all that
                // crosses: the state stays detached from the model.
                toolShortcuts: toolShortcuts,
                // toolbar-style-strip A5 (revised): the editor starts from
                // the overlay's armed styles, and its style picks come back
                // to them — the blur mode reaching Settings through the
                // overlay's own mirror, the same as the overlay's strip.
                // Tool and ink picks still never leave the editor.
                toolStyles: editorState.toolStyles,
                persistToolStyles: { [weak editorState] styles in editorState?.toolStyles = styles }
            )
        }
        wireEditor()
        // The panel's hiding hands key focus back to whatever was working
        // before it: the open board's canvas, or the app underneath. R6b:
        // the capture's own close parks that hand-off — the gesture takes
        // the foreground itself (its remember/activate) and hands it back at
        // its own exit; a previous-app restore fired by the close would race
        // the gesture's activation and fight it for the keyboard.
        captureHistoryPanel.onHidden = { [weak self] in
            guard let self else { return }
            guard !self.consumeCaptureHistoryClose() else { return }
            self.captureHistoryPanelDidHide()
        }
        // Interest is asked from the canvases, so it is whatever the sessions
        // actually hold: only capture while the drawing overlay is active and
        // at least one display has a visible blur mark. The board never asks
        // for frames (S1): its blur diffs the board's own content.
        liveFrames.displaysNeedingFrames = { [weak self] in
            guard let self, self.isActive else { return [] }
            return self.canvases.values
                .filter { $0.view.hasLiveBlurMarks }
                .map { $0.displayID }
        }
        liveFrames.onFrame = { [weak self] displayID in
            guard let self, self.isActive, let canvas = self.canvases[displayID] else { return }
            canvas.view.invalidateLiveBlurMarks()
        }
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screenParametersChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(activeSpaceChanged),
            name: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil
        )
        // T3/S4: the focus-follow observer is app activation — NSWorkspace
        // fires whenever the owner moves to another app, anywhere, while the
        // (possibly already-up) cards answer only when the follow rule says
        // so and there is a stack to move.
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(activeApplicationChanged(_:)),
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil
        )

        // The armed frame and the numbered badges follow the current ink, so a
        // change has to repaint even when nothing else moved.
        // An ink change recolors a text being typed instead of confirming it,
        // on the drawing displays and the board alike.
        state.$ink.map { _ in () }.eraseToAnyPublisher()
            .sink { [weak self] in self?.repaintCanvases(keepingText: true) }
            .store(in: &cancellables)
        for publisher in [state.$showArmedFrame.map { _ in () }.eraseToAnyPublisher(),
                          state.$laserLifetime.map { _ in () }.eraseToAnyPublisher(),
                          state.$pointerSize.map { _ in () }.eraseToAnyPublisher(),
                          state.$pointerShape.map { _ in () }.eraseToAnyPublisher(),
                          state.$pointerGlow.map { _ in () }.eraseToAnyPublisher(),
                          state.$pointerFadeWhenIdle.map { _ in () }.eraseToAnyPublisher()] {
            publisher.sink { [weak self] in self?.repaintCanvases() }.store(in: &cancellables)
        }
        // Leaving the edit cursor gives the selection up: a selection is only
        // meaningful while the cursor can act on it.
        state.$tool
            .sink { [weak self] tool in
                guard let self else { return }
                if !tool.isSelection { self.clearAllSelections() }
                self.repaintCanvases()
            }
            .store(in: &cancellables)
        // S2: the border preference repaints the open board at once.
        state.$boardShowBorder.map { _ in () }.eraseToAnyPublisher()
            .sink { [weak self] in self?.repaintBoardCanvases() }
            .store(in: &cancellables)
        // The dot grid is the board's own choice too: flipping it repaints the
        // open board at once.
        state.$boardShowsDotGrid.map { _ in () }.eraseToAnyPublisher()
            .sink { [weak self] in self?.repaintBoardCanvases() }
            .store(in: &cancellables)
        // S11: with the switch off nothing is stored, and anything already
        // stored is dropped, so the next launch is empty. T7/S10: the board's
        // durable home goes WITH it — persistence off means nothing survives,
        // and the board sending nothing back on a relaunch is part of that
        // — and every pin the board held is released with it (nothing would
        // restore to name those files). The subscription also fires once at
        // launch, so stale data behind a switch that has been off for a while
        // never lingers.
        MainActor.assumeIsolated {
            preferences?.$persistsSession.sink { [weak self] persists in
                guard let self, !persists else { return }
                MainActor.assumeIsolated {
                    self.sessionStore?.drop()
                    self.boardStore?.drop()
                    self.captureHistoryStore.setPinned(fileNames: [])
                }
            }
            .store(in: &cancellables)
        }
        // T2-T4: the Capture pane's card rows answer the open stack at once —
        // a corner, display or follow change is ONE repack of the same cards,
        // never a rebuild. The subscription also fires once at launch, so
        // the stack is born on the placed side (laid out on the first `show`).
        MainActor.assumeIsolated {
            preferences?.$card.sink { [weak self] placement in
                guard let self else { return }
                self.cards.apply(preference: placement)
            }
            .store(in: &cancellables)
        }
        // The refused-capture feedback seam (R3-001/R3-002): the showHint pill
        // on the surface that is up — the one vocabulary the app already says
        // a refused capture with. Tests inject a witness instead.
        self.showCaptureRefusal = { [weak self] message in
            guard let self else { return }
            if let canvas = self.activeCanvasUnderPointer(), self.isAnyOverlaySurfaceActive {
                canvas.view.showHint(message, seconds: 3.5)
            }
            Diag.log("capture refused: \(message)")
        }
        // T7/S10: the pins are established at launch, before the board ever
        // opens, from the board a reopen would restore — so the capture
        // store's cap never evicts a board-named file in the window between
        // relaunch and the first board open.
        reconcileBoardPins()
    }

    // MARK: - The capture store's board pins (T7/S10)

    /// The file names the board names RIGHT NOW, from the one overwrite rule
    /// the current board has: the board in memory (authoritative while it is
    /// one), else the board a reopen would restore. That is the set the
    /// capture store's pins must hold — never more, never less, so the pin
    /// stays exactly the set of files the board's restore will ask for by
    /// name.
    private func boardCaptureFileNames() -> Set<String> {
        if let board = boardPages {
            return board.persistedBoard().captureHistoryFileNames
        }
        guard sessionPersistenceEnabled else { return [] }
        if let durable = boardStore?.load() {
            return durable.captureHistoryFileNames
        }
        return legacyArchiveBoard()?.board.captureHistoryFileNames ?? []
    }

    /// Reconciles the capture store's pins to the current board's names
    /// (`CaptureHistoryStore.setPinned(fileNames:)`): a replace, so a layer
    /// removed twice, a page deleted or a board closed over another one all
    /// shrink the pin set back — pins never accumulate beyond what the board
    /// actually names. Detached harness paths (no durable home, no board in
    /// memory) touch nothing.
    func reconcileBoardPins() {
        guard boardStore != nil || boardPages != nil else { return }
        captureHistoryStore.setPinned(fileNames: boardCaptureFileNames())
    }

    // MARK: Round four S7: the history close's focus rule (CORRECTED)

    /// Where closing the capture history hands key focus. CORRECTED (round
    /// four) with the owner's own words as the reason — "ahora cada que cierro
    /// el capture history con la combinacion de keys hace foco en finder y no
    /// en la app que estaba usando, eso esta mal" — a correction of the
    /// previous round, which built the rule he had asked for ("editor o
    /// finder") literally: an editor standing open still takes the key
    /// first; the open board's canvas keeps the standing rule the picks'
    /// delivery has always served; with NEITHER, the foreground returns to
    /// THE APP THE USER WAS IN before the history opened. There is NO Finder
    /// fallback any more.
    enum HistoryFocusDestination: Equatable {
        case editor
        case boardCanvas
        /// The app the user was in when the history opened — the remembered
        /// frontmost restore the controller has always kept. It replaced the
        /// Finder fallback (S7 CORRECTED).
        case previousApp

        static func destination(hasOpenEditorWindow: Bool, isBoardActive: Bool) -> HistoryFocusDestination {
            if hasOpenEditorWindow { return .editor }
            if isBoardActive { return .boardCanvas }
            return .previousApp
        }
    }

    /// The previous-app restore seam (round four S7 CORRECTED): the history's
    /// close hands the foreground back to the app the user was in. The
    /// default is the controller's own standing restore
    /// (`restoreFrontmostApplication` — the remembered candidate
    /// re-activated, then forgotten); the headless harness cannot answer
    /// frontmost truth, so tests inject a witness instead.
    var restorePreviousFrontmost: (() -> Void)?

    /// The restore the close runs for the `.previousApp` destination: the
    /// injected witness when a test provides one, the standing restore
    /// otherwise — one route either way.
    func restoreTheAppTheUserWasIn() {
        if let restorePreviousFrontmost {
            restorePreviousFrontmost()
        } else {
            restoreFrontmostApplication()
        }
    }

    /// The editor-activation seam (round four S7): how the standing editor
    /// window takes the foreground back. Default to the REAL AppKit
    /// activation — the window made key and front; the headless harness
    /// cannot answer `isKeyWindow`, so a test witnesses the route instead.
    var makeEditorKey: (CaptureEditorWindow) -> Void = { $0.makeKeyAndOrderFront(nil) }

    /// At most one mark is selected in the whole app: this drops every view's
    /// selection, used when a view selects elsewhere or the tool changes.
    private func clearAllSelections() {
        for canvas in canvases.values { canvas.view.clearSelection() }
        for canvas in boardCanvases.values { canvas.view.clearSelection() }
    }

    /// The refusal feedback seam (R3-001/R3-002): how a refused capture-hotkey
    /// click says why. Injectable so the route tests pin the surfacing without
    /// drawing a pill (the `frontWindowTarget` pattern).
    var showCaptureRefusal: (String) -> Void = { _ in }

    /// The one message a refused capture-hotkey click says (R3-001/R3-002): the
    /// vocabulary the overlay's own `showHint` pill already carries — a click
    /// on a picker card or a highlight ring while an overlay surface is up
    /// either captures or says why, never dies in silence.
    static let surfaceShowingRefusal = "Capture skipped · a capture surface is already open"

    /// The one message a highlight-ring click whose capture target cannot be
    /// built says (R3-004): the situation the delivery tail's own crop refusal
    /// names, named the way the delivery tail names it.
    static let unbuildableTargetRefusal = "That window isn't on a display"

    /// The canvases that are live right now: the drawing overlay, or the
    /// whiteboard while it replaces it. History entries always route here.
    private var activeCanvases: [CGDirectDisplayID: DisplayCanvas] {
        isBoardActive ? boardCanvases : canvases
    }

    /// The drawing layers the controller owns right now, exposed for
    /// `--selftest`: it has to drive the real views through the real
    /// ⌘Z/⇧⌘Z routing, which a StareCore unit test cannot reach.
    var selfTestViews: [OverlayView] {
        activeCanvases.values.map(\.view)
    }

    private func activeCanvasUnderPointer() -> DisplayCanvas? {
        isBoardActive ? boardCanvasUnderPointer() : canvasUnderPointer()
    }

    private func repaintCanvases(keepingText: Bool = false) {
        if keepingText {
            for canvas in boardCanvases.values { canvas.view.applyInkToPendingText() }
        }
        for canvas in canvases.values {
            if keepingText {
                canvas.view.applyInkToPendingText()
            } else {
                canvas.view.finishPendingTextEditing()
            }
            canvas.view.syncPreferences()
            canvas.view.syncPointerFromScreen()
            canvas.view.needsDisplay = true
        }
    }

    /// Same repaint the drawing canvases get, for the open board: preference
    /// changes (the border, for one) reach every board display at once.
    private func repaintBoardCanvases() {
        for canvas in boardCanvases.values {
            canvas.view.finishPendingTextEditing()
            canvas.view.syncPreferences()
            canvas.view.needsDisplay = true
        }
    }

    /// Command-Z must work from any display, whichever window is key, so it is
    /// intercepted before it is dispatched.
    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if event.modifierFlags.contains(.command),
               event.charactersIgnoringModifiers?.lowercased() == "z" {
                Diag.log("key monitor saw command-z shift=\(event.modifierFlags.contains(.shift))")
                if event.modifierFlags.contains(.shift) {
                    self.redo()
                } else {
                    self.undo()
                }
                return nil
            }
            // Command and nothing else (the provider's R3-002): ⇧⌘V and the
            // rest of that family are other gestures and must not be taken.
            // Command, without Option or Control (the provider's R3-modifier-strip:
            // Shift-Command-V is a paste gesture by muscle memory and stays a
            // paste; Option and Control make it somebody else's command).
            if event.modifierFlags.intersection([.command, .option, .control]) == .command,
               event.charactersIgnoringModifiers?.lowercased() == "v" {
                // The owner's report: "no puedo poner ninguna captura en el
                // board... pegando". ⌘V puts the clipboard's image on the page
                // through the same `pasteImage` a history pick takes, so the
                // placement rule is written once.
                let pasted = (self.isBoardActive ? self.boardCanvasUnderPointer() : self.canvasUnderPointer())?
                    .boardView?.pasteFrom(NSPasteboard.general) ?? false
                Diag.log("key monitor saw command-v pasted=\(pasted)")
                if pasted { return nil }
            }
            return event
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    /// The one editor handoff (T3): the capture card's click and the session
    /// history's reopen both land here. A mode still on screen gives way first
    /// — an armed layer would sit above the editor eating every click — and
    /// with no mode active both guards no-op. The composed image is opened as
    /// it arrived: never recomposed over what the session holds now. The
    /// capture's naming identity (S5) is read from the ledger the capture
    /// tail filled at delivery — the same resolution the folder save wrote
    /// with, so the save panel this opens previews and writes the very name
    /// that capture owns; an image the ledger does not hold (a previous
    /// session's, an edited variant, an evicted one) arrives as none, and
    /// the {app}/{display} tokens refuse into the prefix fallback exactly
    /// as the contract says both paths agree on. The Save target (S2) is
    /// resolved here too: a history-sheet Edit hands over the image the
    /// store's own cache holds, so a holding entry IS what its editor's
    /// Save rewrites; a foreign image keeps the capture save.
    func openCaptureEditor(_ image: CGImage) {
        let target = captureHistoryStore.entry(for: image)
            .map { CaptureEditorSaveTarget.historyEntry($0.id) } ?? .capture
        openCaptureEditor(image, captureIdentity: editorIdentities.identity(for: image), saveTarget: target)
    }

    /// The handoff with the Save target threaded explicitly (editor
    /// -save-in-place S2): the Finder's path threads `.storedFile(url)`,
    /// the card's route threads `.capture`, and no caller guesses.
    func openCaptureEditor(_ image: CGImage, saveTarget: CaptureEditorSaveTarget) {
        openCaptureEditor(image, captureIdentity: editorIdentities.identity(for: image), saveTarget: saveTarget)
    }

    /// The handoff with the naming identity threaded (S5): the overload the
    /// image-only one dispatches through, split so a test can pin what the
    /// ledger resolves without driving a deliver. The Save target rides
    /// alongside it (S2). Internal so the tests drive the routing without
    /// opening a window.
    func openCaptureEditor(
        _ image: CGImage, captureIdentity: CaptureEditorIdentity,
        saveTarget: CaptureEditorSaveTarget = .capture
    ) {
        if isBoardActive {
            closeBoard(restoringFocus: false)
        } else {
            deactivate(restoringFocus: false)
        }
        openEditor(image, capturePreference(), state.redactionStyle, captureIdentity, saveTarget, state.toolShortcuts)
    }

    /// The capture tail's ONE identity registration (S5), exposed internal so
    /// the tests pin the ledger's per-image keys and its bound without
    /// driving a real deliver: the tests register the exact resolution the
    /// tail makes and read back through the same lookup the handoff makes.
    func registerCaptureIdentity(_ image: CGImage, _ identity: CaptureEditorIdentity) {
        editorIdentities.register(image, identity: identity)
    }

    /// The windows the editor stands open — the seam a Dock/open-route test
    /// reads the produced windows through (round four S6).
    var editorWindowsForTesting: [CaptureEditorWindow] { editor.windowsForTesting }

    /// The Finder's "Open With" route (round four S6): a file the system asks
    /// Stare to open becomes an editor handoff — the SAME ONE
    /// `openCaptureEditor` the capture cards and the session history share,
    /// identity resolution included (an opened file is a foreign image: an
    /// unknown naming identity, the same refusal into the prefix fallback).
    /// The decode happens here, never in the delegate, and a file that is not
    /// an image changes nothing. Returns whether a handoff ran.
    @discardableResult
    func openFileInEditor(at url: URL) -> Bool {
        let noCache = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, noCache),
            let image = CGImageSourceCreateImageAtIndex(source, 0, noCache) else {
            Diag.log("open with stare: \(url.lastPathComponent) decoded to no image")
            return false
        }
        openCaptureEditor(image, saveTarget: .storedFile(url))
        return true
    }

    /// The identity for an image, read the way the handoff reads it (S5) —
    /// internal for the tests, the same lookup production makes.
    func editorIdentity(for image: CGImage) -> CaptureEditorIdentity {
        editorIdentities.identity(for: image)
    }

    // MARK: Round four S10: the ONE Dock census (the Settings window shares it)

    /// Round four S10: the app delegate — the owner that sees both kinds of
    /// user-facing windows — feeds the Settings window's 0/1 into the census
    /// the ONE Dock rule decides from. The reflection itself stays in the
    /// editor controller, the one site it has had since S6.
    func setDockCensusOfOtherUserWindows(_ provider: @escaping () -> Int) {
        editor.otherUserWindowCount = provider
    }

    /// Round four S10: re-runs the ONE Dock reflection — the Settings
    /// window's open/close rides it, exactly as the editor's open/close
    /// already do.
    func refreshDockPresence() {
        editor.refreshDockPresence()
    }

    private func wireEditor() {
        // The editor's own captures come back through the same recording an
        // overlay capture goes through (L7).
        editor.onDeliver = { [weak self] composed in self?.deliverEdited(composed) }
        // editor-save-in-place S2 + the open-sheet rule: the ONE store call
        // an in-place history save makes — every editor window routes through
        // this rewrite — AND, when it succeeds, the open sheet's own re-read:
        // the store cannot tell a visible sheet, so the seam runs the panel
        // model's refresh, and the sheet shows the saved pixels and the front
        // position the changed capture took (the store moves the rewritten
        // entry to the front) the moment the save lands.
        editor.rewriteHistoryEntry = { [weak self] composed, id in
            guard let self else { return false }
            let rewrote = self.captureHistoryStore.rewrite(entryID: id, with: composed)
            if rewrote {
                // The save ran on the editor's main thread; the model is
                // main-actor isolated, the same assumed hop the app's launch
                // path owns.
                MainActor.assumeIsolated {
                    self.captureHistoryPanel.model.refresh()
                }
            }
            return rewrote
        }
        // The editor is a normal window: opening it while a layer is still
        // armed would leave it above, eating every click. The card's click and
        // the History pane's reopen share the handoff above; the card's route
        // names its Save explicitly (S2): the capture save — a folder
        // destination's write, a clipboard's Save As fallback — never the
        // history sheet's entry-rewrite.
        cards.onOpen = { [weak self] image in
            self?.openCaptureEditor(image, saveTarget: .capture)
        }
        history.onReopen = { [weak self] entry in
            self?.openCaptureEditor(entry.image)
        }
        // R3: the card's lock has no route out — it keeps the card and nothing
        // else, so the controller does not install a road for it at all.
        // The card's copy control (C3/S4): the capture tail's ONE pasteboard
        // write — the same `copy(_:to:)` the delivery, the history pick and
        // the write-failure fallback answer. The card carries no writer of
        // its own, so the row can never produce bytes a delivery would not.
        cards.onCopy = { [weak self] image in
            guard let self else { return }
            self.copy(image, to: self.pasteboard)
        }
        cards.onDownload = { [weak self] image in
            self?.saveFromCard(image)
        }
        // Show in Finder (card redesign S3): the file the delivery wrote,
        // selected in a Finder window — the history row's reveal does the same.
        cards.onShowInFinder = { url in
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
        // The card's Pin to screen takes the same road as the ⌥⇧I pin — the
        // shared coordinator, on the card's own screen — and the card closes
        // itself afterwards unless it is kept open. One road to the floating
        // image, two ways in.
        cards.onPinToScreen = { [weak self] image, screen in
            self?.pinImage(image, on: screen)
        }
        // E8/S8: the editor's Pin to screen rides the ONE road the capture
        // card's pin and the history's Float take — `pinImage(_\:on\:)` —
        // so the editor pins exactly what the card pins and keeps no pin
        // implementation of its own. A pin from the editor has no card to
        // anchor beside, so the screen is nil: "where the user is", the same
        // placement rule the history's Float uses. Read at call time through
        // the content's `onPin` seam, so an editor opened before this wiring
        // still routes.
        editor.onPin = { [weak self] image in self?.pinImage(image, on: nil) }
    }

    /// The card path's pin: floats one capture near the card it came from.
    func pinImage(_ image: CGImage, on screen: NSScreen?) {
        pinnedImages.pin(image, on: screen)
    }

    /// The card's download control (C3/S4, B5/S2): the capture tail's OWN file
    /// path — `CaptureFile.write` into the persisted capture destination, read
    /// at action time like the delivery path reads it. Its failure rule is the
    /// one `deliver` applies: nothing writable, the capture lands on the
    /// clipboard instead of being lost — which is exactly the clipboard
    /// destination's own behaviour too. The write is NOT a new capture: the
    /// card never re-commits (S2), so neither history sees another entry —
    /// the one this capture earned was written at delivery. Internal so the
    /// tests drive the real routing.
    func saveFromCard(_ image: CGImage) {
        let date = Date()
        if let url = CaptureFile.write(image, preference: capturePreference(), date: date) {
            Diag.log("card saved \(url.lastPathComponent)")
            return
        }
        copy(image, to: pasteboard)
        Diag.log("card save not writable; copied \(image.width)x\(image.height)")
    }

    /// The card stack, so the tests can drive the cards the capture tail
    /// feeds into and reach the card's corner controls through the wiring
    /// this controller installed (C3/S4). Detached tests close what they open.
    var captureCardsForTesting: CaptureCardController { cards }

    /// The global shortcut's pin (⌥⇧I): floats the session's latest capture
    /// where the user is. Nothing captured yet is a logged no-op.
    func pinLatestCapture() {
        pinnedImages.pinLatestCapture(from: history)
    }

    /// Read by tests: how many pinned images the controller currently has.
    var pinnedImageCount: Int { pinnedImages.windows.count }

    /// Read by the self test: the display a capture would target while a
    /// mode is active, and the board a fresh whiteboard opened with.
    var firstCanvasDisplayID: CGDirectDisplayID? { activeCanvases.values.first?.displayID }
    var activeBoard: WhiteboardPages? { isBoardActive ? boardPages : nil }

    /// Internal, for the tests: how many entries the global undo history
    /// holds, and what its page-carrying entries name, oldest first — nil for
    /// a mark or a page-less overlay entry. Lets a test observe that a page
    /// deletion takes the deleted page's entries out of the history while the
    /// surviving pages' entries stay.
    var historyEntryCount: Int { historyOrder.count }
    var historyNamedPages: [Int?] {
        historyOrder.map { entry -> Int? in
            switch entry {
        case .mark: return nil
            case .clear(_, let page): return page
            case .batchMove(_, let page): return page
            case .boardImage(_, let page, _, _): return page
            case .boardOrder(_, let page, _, _): return page
            case .boardMove(_, let page, _, _): return page
            }
        }
    }

    /// The drawing shortcut's own toggle. Mode switching (the owner: "tiene que
    /// ser capaz de saltar de un modo a otro sin que se rompa nada"): starting
    /// to DRAW while the board is up hands the screen over — the board stores
    /// its pages and puts its canvases away, the reverse of what `openBoard`
    /// does to drawing. A CAPTURE is a different entry and goes through
    /// `activate()` directly, keeping the board it found so the capture lands
    /// in it (S1/S2); closing the board there broke exactly that.
    func toggle() {
        if isActive {
            deactivate()
            return
        }
        if isBoardActive { closeBoard(restoringFocus: false) }
        activate()
    }

    // MARK: Capture history (T2a/S2)

    /// Whether the capture history panel is on screen.
    var isCaptureHistoryVisible: Bool { captureHistoryPanel.isVisible }

    /// ⌥⇧I: opens and closes the capture history. An open drawing session
    /// yields to the panel — it is closed first (S2) — while the whiteboard
    /// stays: the panel floats above it and the board keeps its pages and
    /// marks.
    func toggleCaptureHistory() {
        if captureHistoryPanel.isVisible {
            captureHistoryPanel.hide()
            return
        }
        if isActive { deactivate(restoringFocus: false) }
        // The panel is a non-activating window: it can be key inside Stare and
        // still receive nothing while another app is frontmost, so the arrows,
        // Return and Esc would die and Return would land in the app underneath
        // and paste its stale clipboard. Activating here is what makes the
        // keyboard work at all; the hide hook hands the foreground back.
        rememberFrontmostApplication()
        NSApp.activate(ignoringOtherApps: true)
        captureHistoryPanel.showPanel()
        Diag.log("capture history visible entries=\(captureHistoryStore.entries.count) active=\(NSApp.isActive)")
    }
    /// What picking a history item does with its image (T2b/S2): while the
    /// whiteboard is open the pick pastes the capture onto the board's current
    /// page as its image layer; otherwise the clipboard, the same PNG + TIFF
    /// write the capture tail uses. The decision itself is the pure
    /// `HistoryPickDestination`, so the routing is testable without windows.
    /// While the board is open but has no view under the pick (a rebuild in
    /// flight), the pick falls back to the clipboard instead of being
    /// silently dropped. Internal for the tests, which drive it directly.
    /// `source` is the pick's durable identity (board persistence S5): the
    /// identity seam passes the entry's file name, so a pick pasted onto the
    /// board carries it and the layer survives the quit (S1).
    func deliverHistoryPick(_ image: CGImage, source: BoardImageSource? = nil) {
        let boardView = isBoardActive ? boardCanvasUnderPointer()?.boardView : nil
        switch HistoryPickDestination.destination(isBoardActive: isBoardActive, hasBoardView: boardView != nil) {
        case .whiteboardPage:
            boardView?.pasteImage(image, source: source)
            // T7/S10: the layer the pick just pasted names its capture's file
            // from this moment — pin reconcile happens at the paste, not only
            // at the next save, so the file cannot be evicted by captures
            // taken while the board stands open without a save happening.
            if source != nil {
                reconcileBoardPins()
            }
        case .clipboard:
            copy(image, to: pasteboard)
        }
    }

    /// Where the pixels behind a restored layer's source live (board
    /// persistence S3/S4): a capture's history file name is resolved through
    /// the ONE persisted store's own route, a file's path through the file
    /// itself. A miss is nil AND logged — the layer asking is then skipped
    /// (S4) —, the page is never built with a half-layer.
    func boardImagePixels(for source: BoardImageSource) -> CGImage? {
        switch source {
        case .captureHistory(let fileName):
            guard let image = captureHistoryStore.image(forFileName: fileName) else {
                Diag.log("board restore: capture \(fileName) cannot resolve; its layer is skipped (S4)")
                return nil
            }
            return image
        case .file(let path):
            guard let image = NSImage(contentsOfFile: path)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                Diag.log("board restore: file \(path) cannot resolve; its layer is skipped (S4)")
                return nil
            }
            return image
        }
    }

    /// What a history pick would do right now (S1, S7): the SAME decision
    /// `deliverHistoryPick` runs, exposed so the sheet's footer names it instead
    /// of describing behaviour the panel does not have.
    var historyPickTarget: CaptureHistoryPickTarget {
        let boardView = isBoardActive ? boardCanvasUnderPointer()?.boardView : nil
        switch HistoryPickDestination.destination(isBoardActive: isBoardActive, hasBoardView: boardView != nil) {
        case .whiteboardPage: return .board
        case .clipboard: return .clipboard
        }
    }

    /// The editor's capture tail (L7): a composed variant the user copies or
    /// saves is a new capture like any other, so it lands in both histories the
    /// way `deliver` puts one there — the on-disk store and the session list.
    /// No canvas, no display and no destination preference are involved: the
    /// editor's own save panel already wrote the file the user chose, and the
    /// card stays away so the editor in front is not covered by its own copy.
    func deliverEdited(_ composed: CGImage) {
        let date = Date()
        captureHistoryStore.add(composed, date: date)
        if boardPages != nil {
            reconcileBoardPins()  // T7/S10: the cap just moved; re-narrow the pins
        }
        history.record(composed, at: date)
        Diag.log("editor delivered \(composed.width)x\(composed.height)")
    }

    /// The capture history panel hid (pick, Esc, the toggle-off): hand key
    /// focus where it belongs. S7 CORRECTED — the owner's words are the
    /// reason ("hace foco en finder y no en la app que estaba usando, eso
    /// esta mal"): to the editor window when one stands open (a REAL
    /// activation, the editor made key — e.g. the Edit action from the
    /// sheet's own context menu), else to the open board's canvas (the
    /// standing rule the picks' delivery keeps), else back to THE APP THE
    /// USER WAS IN before the history opened (the standing
    /// remember/restore) — the Finder fallback is gone. Pick and refused
    /// deliveries are untouched.
    private func captureHistoryPanelDidHide() {
        switch HistoryFocusDestination.destination(
            hasOpenEditorWindow: editor.hasOpenWindow, isBoardActive: isBoardActive
        ) {
        case .editor:
            guard let window = editor.frontmostWindow else { return }
            makeEditorKey(window)
        case .boardCanvas:
            for canvas in boardCanvases.values {
                canvas.panel.makeFirstResponder(canvas.view)
            }
            boardCanvasUnderPointer()?.panel.makeKey()
        case .previousApp:
            restoreTheAppTheUserWasIn()
        }
    }

    // MARK: - R6b: the card and the history leave the shot

    /// Whether the history panel's current hide was fired by the capture's
    /// entry (`hideShotSurfacesForCapture`) — consumed by the onHidden hook.
    private var isHistoryClosingForCapture = false

    /// Consumes the close's origin once: true (and the flag cleared) when
    /// the hiding close is the capture's own — its focus hand-off stays
    /// parked — false for an ordinary close.
    private func consumeCaptureHistoryClose() -> Bool {
        let consumed = isHistoryClosingForCapture
        isHistoryClosingForCapture = false
        return consumed
    }

    /// The truthful acknowledgement behind the shot's surfaces (R6b): the
    /// pixels must not ride on a guess that an ordered-out window is already
    /// out of the picture — the window server decides what a capture holds,
    /// so the decision is read from it: the on-screen window list is
    /// queried until it no longer holds the windows this press is taking
    /// out, bounded by a cap so a press never hangs. Paid only for the
    /// windows the press ACTUALLY hid (a press with no history and no cards
    /// pays nothing).
    ///
    /// The commit gate, measured after the owner's L9 (build 11: every press
    /// burned the cap because `did not acknowledge the hide in 0.25s` fired
    /// with the history alone up): AppKit hands an `orderOut` to the window
    /// server on the main thread's NEXT run-loop turn — in the standalone
    /// probe the on-screen list drops the panel ~11 ms after the first
    /// turn — and a main thread pinned in `usleep` never supplies that turn,
    /// so the server kept listing the closed panel for a full second of
    /// raw polls and the cap expired on EVERY press. The hide itself is not
    /// slow: `hide(suppressingAnimation: true)` orderOuts plainly, and the
    /// number survives `orderOut` unchanged. So each poll buys one bounded
    /// run-loop turn (~2 ms) before it re-reads the list, and the deadline
    /// still ends the wait. When the cap runs out anyway, the wait does not
    /// leave the reader guessing: it names the numbers this press waited for
    /// and the ones the server still listed, through `shotSurfaceWaitReport`.
    func awaitWindowServerDrop(of windows: [NSWindow], cap: TimeInterval = 0.25) {
        guard !windows.isEmpty else { return }
        let numbers = windows.map(\.windowNumber)
        let deadline = Date().addingTimeInterval(cap)
        while true {
            let onScreen = CGWindowListCopyWindowInfo(
                [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID
            ) as? [[String: Any]] ?? []
            let onScreenNumbers = Set(onScreen.compactMap { $0[kCGWindowNumber as String] as? Int })
            let stillListed = numbers.filter { onScreenNumbers.contains($0) }
            if stillListed.isEmpty { return }
            guard Date() < deadline else {
                shotSurfaceWaitReport(
                    "capture surfaces: the window server did not acknowledge the hide in \(cap)s"
                        + " waited=[\(numbers.map(String.init).joined(separator: ", "))]"
                        + " still=[\(stillListed.map(String.init).joined(separator: ", "))]")
                return
            }
            // One run-loop turn per poll: the turn AppKit needs to commit the
            // order-out this press already issued. Sleeping here blind would
            // starve the commit out and guarantee the cap's expiry.
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.002))
        }
    }

    /// Where the wait's outlived cap is reported (tests inject a witness, so
    /// the exact numbers reach the assertion without depending on the Diag
    /// switch; production keeps the Diag trace).
    var shotSurfaceWaitReport: (String) -> Void = Diag.log

    /// The capture's entry (R6b, the owner's L7): "el historial se cierra al
    /// disparar la captura, y la card se oculta mientras la captura dura y
    /// vuelve a mostrarse cuando se toma". The history closes through its
    /// own close route — permanently, the close is the press's own, never a
    /// mode of the gesture — with its focus hand-off parked, because the
    /// gesture takes the foreground itself and hands it back at its own
    /// exit. The visible cards hide through their controller's route,
    /// remembered for the restore. Then one bounded, truthful wait: the
    /// window server's own on-screen list no longer holds what this press
    /// is taking out, so the pixels asked right after never sit on a guess.
    /// Every capture gesture's entry route runs this exactly once: the runs
    /// themselves are idempotent (a second call — the picker press and its
    /// click's capture seam, say — adds nothing and pays nothing).
    func hideShotSurfacesForCapture() {
        var takingOut: [NSWindow] = []
        var historyClosed = false
        if captureHistoryPanel.isVisible {
            isHistoryClosingForCapture = true
            captureHistoryPanel.hide(suppressingAnimation: true)
            if captureHistoryPanel.isVisible {
                // The close did not run — the panel is on its way down
                // through a slide it started. Its own completion owns the
                // hook, so the parked-hand-off claim does not outlive our
                // attempt.
                isHistoryClosingForCapture = false
            } else {
                historyClosed = true
                takingOut.append(captureHistoryPanel)
            }
        }
        let hiddenCards = cards.hideForCapture()
        takingOut.append(contentsOf: hiddenCards)
        // L8: the drawing mode's floating bar and every pinned image leave the
        // shot too. The bar is ordered out rather than torn down, so the mode
        // that survives a refused capture gets its own panel straight back.
        if isToolbarShowing, let toolbar {
            toolbar.orderOut(nil)
            isToolbarHeldForCapture = true
            takingOut.append(toolbar)
        }
        let hiddenPins = pinnedImages.hideForCapture()
        takingOut.append(contentsOf: hiddenPins)
        awaitWindowServerDrop(of: takingOut)
        if historyClosed { Diag.log("shot surfaces: history closed for the capture") }
        if !hiddenCards.isEmpty { Diag.log("shot surfaces: cards hidden for the capture count=\(hiddenCards.count)") }
    }

    /// The capture is over and nothing of the gesture owns the screen any
    /// more (R6b): the remembered cards come back where they were, kept
    /// open where they were kept, never counting what was already closed.
    /// The guard keeps an exit that hands over INSIDE this app (a picker's
    /// Esc while an overlay surface is coming up) from popping cards over a
    /// live gesture: that surface's own exit is the restore.
    func restoreShotCardsIfNoSurfaceIsUp() {
        guard !isAnyOverlaySurfaceActive else { return }
        restoreShotSurfaces()
    }

    /// R6b (L8): everything a press took out comes back — the cards, the pins
    /// and the drawing mode's bar. The bar returns only while the mode still
    /// stands (a refused capture), never after the shot that ended it; and a pin
    /// that closed during the gesture is not resurrected by the coordinator.
    func restoreShotSurfaces() {
        cards.restoreAfterCapture()
        pinnedImages.restoreAfterCapture()
        if isToolbarHeldForCapture {
            isToolbarHeldForCapture = false
            if isActive, let toolbar { toolbar.orderFrontRegardless() }
        }
    }

    /// Whether this press took the drawing mode's bar out of the picture (L8).
    private var isToolbarHeldForCapture = false

    /// Leaves the marks on screen and stops taking input, so the next click lands
    /// in the app underneath. Nothing else about the session changes, so the
    /// drawing is still there to continue when it is unpinned.
    func togglePin() {
        if isPinned { unpin() } else { pin() }
    }

    func pin() {
        guard isActive, !isPinned else {
            Diag.log("pin ignored active=\(isActive)")
            return
        }
        isPinned = true
        for canvas in canvases.values {
            canvas.panel.ignoresMouseEvents = true
        }
        // A pinned toolbar would still swallow clicks in its corner, and its
        // buttons cannot be used anyway while the overlay is click-through.
        hideToolbar()
        Diag.log("pin on displays=\(canvases.count)")
    }

    func unpin() {
        guard isPinned else { return }
        isPinned = false
        for canvas in canvases.values {
            canvas.panel.ignoresMouseEvents = false
            canvas.view.syncPreferences()
            canvas.panel.makeFirstResponder(canvas.view)
            canvas.view.needsDisplay = true
        }
        showToolbar()
        canvasUnderPointer()?.panel.makeKey()
        Diag.log("pin off")
    }

    /// Presentation mode: a click-through layer that follows the pointer so the
    /// audience sees where the user is while they keep working in another app.
    func togglePointer() {
        if isPointerActive { stopPointerMode() } else { startPointerMode() }
    }

    private func startPointerMode() {
        guard !isPointerActive, !isActive, !NSScreen.screens.isEmpty else { return }
        isPointerActive = true
        state.pointerActive = true

        // The pointer highlight is not a drawing session: nothing is ever
        // drawn on it, so the drawing choice never gates its canvases (T1's
        // rule, kept) — presentation follows the pointer across every
        // attached display.
        buildCanvases(plan: .everyScreen)
        for canvas in canvases.values {
            canvas.view.showsOnlyPointer = true
            canvas.panel.ignoresMouseEvents = true
            canvas.panel.orderFrontRegardless()
            canvas.panel.level = OverlayWindow.drawingLevel
        }
        canvasUnderPointer()?.view.followPointerFromScreen()
        // Pointer mode is for working in other apps: leave the system cursor
        // alone instead of inheriting the drawing crosshair.
        NSCursor.arrow.set()
        startPointerTimer()
        Diag.log("pointer mode on displays=\(canvases.count)")
    }

    private func stopPointerMode() {
        guard isPointerActive else { return }
        isPointerActive = false
        state.pointerActive = false
        stopPointerTimer()
        tearDownCanvases()
        Diag.log("pointer mode off")
    }

    private func startPointerTimer() {
        guard pointerTimer == nil else { return }
        pointerTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            let now = ProcessInfo.processInfo.systemUptime
            // Click pulse: the mouse button is polled through the combined
            // session event source, which reports button state without any
            // permission — no Accessibility, no Input Monitoring, no prompt —
            // so pointer mode stays permission-free like the rest of the app.
            // The down edge of a click restarts the pulse.
            let isDown = CGEventSource.buttonState(.combinedSessionState, button: .left)
            if isDown, !self.pointerButtonWasDown {
                self.pointerPulse.start(at: now)
            }
            self.pointerButtonWasDown = isDown
            let pulseScale = self.pointerPulse.scale(at: now)
            for canvas in self.canvases.values {
                canvas.view.followPointerFromScreen(pulseScale: pulseScale)
            }
        }
    }

    private func stopPointerTimer() {
        pointerTimer?.invalidate()
        pointerTimer = nil
    }

    func activate() {
        guard !isActive, !NSScreen.screens.isEmpty else { return }
        // B3/T3: the board is NOT closed here. A capture taken with a board open
        // on another display lands in it (see deliver), so the board it found
        // stays exactly where the user left it.
        if isPointerActive { stopPointerMode() }
        isActive = true
        // A real drawing session stores like it restores (S11/T7).
        storesSessionOnExit = true
        // R6b: the capture gesture's own start — the shot's surfaces (the
        // history and the cards) leave the screen now, before any pixel this
        // gesture asks for, the arm's stock sweep included.
        hideShotSurfacesForCapture()

        // The drawing layer has to be the thing receiving clicks and keys. As an
        // accessory app Stare shows no Dock icon and no window, so activating it
        // is invisible; the app underneath gets focus back on exit.
        rememberFrontmostApplication()
        NSApp.activate(ignoringOtherApps: true)

        // T6/S8: the ONE display the choice names is resolved NOW — when
        // the session starts, never while it runs — and the canvas stays
        // there until drawing ends.
        buildCanvases(plan: .drawing())
        restoreDrawingSessions()
        for canvas in canvases.values {
            canvas.view.syncPreferences()
            canvas.panel.orderFrontRegardless()
            canvas.panel.makeFirstResponder(canvas.view)
            canvas.view.showIntroHint()
        }
        // The area drag's frozen base is stocked now, not when ⇧S is
        // pressed: the capture's latency must not sit between the drag's
        // start and its base. B11: the sweep runs ONE capture operation over
        // every canvas — one enumeration, not one per display.
        armCanvasesStocks(keepsForGestureSession: false)
        canvasUnderPointer()?.panel.makeKey()
        NSCursor.crosshair.set()
        showToolbar()
        installKeyMonitor()
        installCardCursorMonitor()
        Diag.log("activate displays=\(canvases.count) active=\(NSApp.isActive)")

        // Ordering the panels and taking the keyboard are asynchronous: a mode
        // cycle can lose that race (the log shows `active=false key=false`), and
        // an inactive app never sees ⌘Z — this controller routes undo from a
        // LOCAL monitor, which only receives our own events. That was the
        // "undo stops working after closing and opening a mode" report.
        for canvas in canvases.values { canvas.panel.orderFrontRegardless() }
        toolbar?.orderFrontRegardless()
        NSCursor.crosshair.set()
        assertActivation()
    }

    /// S7 (round three): whether one of the app's own screen-holding overlay
    /// surfaces is up — drawing, the board, or the pointer highlight. Opening
    /// Settings while one holds the screen needs the window lifted above the
    /// app's own levels, or it opens behind the band `SurfaceLevel` describes
    /// and the ⌘, that opened it looks like a keystroke that did nothing; this is the
    /// one question the open path asks, so a caller never couples to which
    /// flags make a mode a mode.
    var isAnyOverlaySurfaceActive: Bool {
        isActive || isBoardActive || isPointerActive
    }

    /// Makes Stare the active app with its mode's panel key, retrying while the
    /// system settles. One `async` hop is not enough: after a mode cycle the
    /// activation loses to the app that was handed focus back, and it stays lost.
    private func assertActivation(attempt: Int = 0) {
        guard isActive || isBoardActive else { return }
        NSApp.activate(ignoringOtherApps: true)
        // B3/T3: by OWNER. A capture running over an open board keeps the
        // keyboard, so Escape reaches the capture instead of the board's own
        // escape handler, which closes it.
        let canvas =
            OverlayOwner.owner(isActive: isActive, isBoardActive: isBoardActive).keyGoesToBoard
            ? boardCanvasUnderPointer() : canvasUnderPointer()
        canvas?.panel.orderFrontRegardless()
        canvas?.panel.makeKeyAndOrderFront(nil)
        if let canvas { canvas.panel.makeFirstResponder(canvas.view) }
        let active = NSApp.isActive
        let key = canvas?.panel.isKeyWindow == true
        if active && key {
            Diag.log("activation settled attempt=\(attempt) active=true key=true")
            return
        }
        guard attempt < 10 else {
            Diag.log("activation gave up attempt=\(attempt) active=\(active) key=\(key)")
            return
        }
        requeueActivationRetry(attempt: attempt + 1)
    }

    /// The retry's queued turn is a stored, cancellable work item, not an
    /// anonymous `asyncAfter` closure. This is the gate that keeps the queued
    /// `NSApp.activate` / `makeKeyAndOrderFront` re-asserts from firing into
    /// whatever runs after the mode's owner is gone — a pump can fire a queued
    /// turn after the test (or the caller) tore the mode down, and an open
    /// closure would run blind work that re-activates a dead state into the
    /// next window that measures itself. Two layers:
    /// 1. the owner's exits (`deactivate`, `closeBoard`) cancel the item, so a
    /// cancelled turn never runs at all, even while the controller itself is
    /// still alive (a test's property may retain it past the mode's exit);
    /// 2. the attempt body's own mode guard (`isActive || isBoardActive`)
    /// answers nothing once the mode flags are down, for any turn that does
    /// slip through.
    private var activationRetry: DispatchWorkItem?

    private func requeueActivationRetry(attempt: Int) {
        activationRetry?.cancel()
        let retry = DispatchWorkItem { [weak self] in
            self?.assertActivation(attempt: attempt)
        }
        activationRetry = retry
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: retry)
    }

    /// Cancels the queued retry turn. Every exit of the owning mode calls this,
    /// so nothing queued re-activates after the mode left the screen.
    private func cancelActivationRetry() {
        activationRetry?.cancel()
        activationRetry = nil
    }

    /// `restoringFocus` is false when something of ours takes over: handing focus
    /// back to the previous app would race with our own window and bury it.
    func deactivate(restoringFocus: Bool = true) {
        guard isActive else { return }
        isActive = false
        isPinned = false
        // B11: a lean press's shared capture operation ends with the session
        // that began it — whatever a later press arms opens its own.
        areaStockOperation = nil

        // S11: what is drawn survives leaving the mode, so the sessions are
        // stored before the canvases clear — the next activation restores
        // them. A failed write leaves the in-memory session untouched, and
        // the clear below still runs like every deactivation always has.
        saveSession()
        for canvas in canvases.values { canvas.panel.orderOut(nil) }
        // B3/F1: the drawing bar is what goes away. A board that survives this
        // deactivation gets its own palette back, or it would stay on screen
        // with its pages and marks and no way to reach its controls.
        if isBoardActive { showToolbar() } else { hideToolbar() }
        // B3/T3: this clear is the drawing mode's own. Taking a capture while a
        // board is open runs this deactivation with the board still up, and its
        // board branch would clear the page's own session — the user's marks.
        // The flag skips THAT branch only: the drawing canvases are still
        // cleared below it, exactly as every deactivation has always done.
        clearAll(keepingBoard: isBoardActive)
        tearDownCanvases()
        liveFrames.stop()
        removeKeyMonitor()
        removeCardCursorMonitor()
        if restoringFocus { restoreFrontmostApplication() }
        NSCursor.arrow.set()
        cancelActivationRetry()
        // R6b: leaving the drawing mode ends its gesture — the cards it hid
        // at its start come back (the Esc path, the Done, the editor hand-off:
        // a card hidden and never restored is the defect this change would
        // most easily introduce).
        restoreShotSurfaces()
        // The lean ⌘⇧4 session's rule never follows it into a later mode:
        // whatever opens next stores like a mode again (S11/T7).
        storesSessionOnExit = true
        Diag.log("deactivate")
    }

    // MARK: - Session persistence (T10/S11)

    /// Writes the current drawing sessions and the boards' pages into the
    /// boot-scoped archive, at the mode exits (deactivate, board close) and
    /// at app termination. Cheap by contract: one JSON encode over the marks
    /// plus one store write, all on the caller thread — a failed encode or a
    /// skipped write never blocks, never crashes and leaves the in-memory
    /// session exactly as it was. With the persisted switch off nothing is
    /// stored, and anything already stored is dropped (S11).
    /// The lean ⌘⇧4 area session (S7/T7) never stores: it holds no marks of
    /// its own, and its exits (deactivate) must never overwrite the display
    /// entries the user's last real drawing session archived with empty
    /// ones — a lean session neither reads nor writes the archive.
    func saveSession() {
        guard storesSessionOnExit else { return }
        guard let sessionStore else { return }
        guard sessionPersistenceEnabled else {
            // S11: the persisted switch off means NOTHING stored — and since
            // T7/S10 the board's durable home goes with it (nothing may
            // survive), exactly as the archive is dropped.
            sessionStore.drop()
            boardStore?.drop()
            return
        }
        // The stored drawing is carried forward, so a save taken while a mode
        // is closed (termination) never wipes a drawing an earlier mode exit
        // already stored; the drawing canvas that exists now overwrites the
        // ONE shared drawing (whatever display it covers), so cleared marks
        // really are gone and every display opens on the same marks.
        let previous = sessionStore.load()
        var drawing = SessionArchive(displays: previous?.displays ?? [:], boards: [:])
        if let canvas = canvases.values.first {
            drawing.storeSharedDrawing(canvas.view.session.persistedStrokes.map(\.persisted))
        }
        let displays = drawing.displays
        var storedBoards = previous?.boards ?? [:]
        if let board = boardPages {
            // T7/S10: the board's real home is its OWN durable key — where it
            // outlives the machine's restart. A save is never the adoption
            // moment (that is the first board open); this is every later
            // version of the same board.
            let persisted = board.persistedBoard()
            boardStore?.save(persisted)
            // T7/S10 fix (the verifier's second advisory, and the save's own
            // cheap-or-nothing contract grown a read): the write has no failure
            // signal, so the retirement of the archive's copy is CONDITIONAL on
            // the durable copy actually landing — read back what was just
            // stored and compare. A failed encode (or a store that refused the
            // set) then leaves BOTH copies standing — the archive's board row
            // and whatever of the durable write happened — instead of leaving
            // the board with no stored form at all. The next restore at worst
            // repeats an earlier state; it never meets nothing.
            let durableVerified = boardStore.map { $0.load() == persisted } ?? false
            if durableVerified {
                // And once the durable home owns a board, the archive stops
                // carrying one: the stable-key entry is set down — including the
                // one an old build wrote and this run never read again (a
                // previous boot's archive is dead on load anyway, so nothing was
                // lost).
                storedBoards.removeValue(forKey: SessionArchive.boardStorageKey)
            } else {
                Diag.log("session save: durable board write could not be verified; the archive keeps its board copy")
            }
            reconcileBoardPins()
        }
        // A run whose owner has not opened the board yet (and no board is in
        // memory now) carries every legacy board the archive had forward
        // UNTOUCHED: the adoption at the first board open is what moves ONE
        // of them to the durable home, and a save beforehand is not the place
        // to pick one or destroy work nobody asked to lose.
        if let adopted = adoptedBoardKey {
            storedBoards.removeValue(forKey: adopted)
        }
        sessionStore.save(SessionArchive(displays: displays, boards: storedBoards))
        Diag.log("session saved displays=\(displays.count) boards=\(storedBoards.count)")
    }

    /// Rebuilds the drawing canvases' sessions from the boot-scoped archive
    /// at activation time — what was there when the app closed or the mode
    /// was left is there again, marks with their geometry, ink, tool and
    /// numbering. Nothing stored, nothing restored: a fresh launch behaves
    /// fresh.
    private func restoreDrawingSessions() {
        guard sessionPersistenceEnabled, let archive = sessionStore?.load() else { return }
        for canvas in canvases.values {
            // One drawing for every display: the shared entry, whatever
            // display this canvas covers (a legacy per-display archive is
            // adopted here, its own display's entry first).
            guard let stored = archive.sharedDrawing(preferring: String(canvas.displayID)), !stored.isEmpty
            else { continue }
            let restored = DrawingSession.restoredUndoable(strokes: stored.compactMap(Stroke.init(persisted:)))
            guard !restored.isEmpty else { continue }
            canvas.view.session = restored
            // The marks came back; their undo steps come back with them, so ⌘Z
            // after a mode cycle removes what the user is looking at instead of
            // finding an empty history (the log showed `entries=2 / undo empty`:
            // the steps that existed named work the restored session no longer
            // held).
            for stroke in restored.strokes {
                historyOrder.append(.mark(displayID: canvas.displayID, strokeID: stroke.id))
            }
            Diag.log("sessions restored display=\(canvas.displayID) strokes=\(restored.strokes.count)")
        }
    }

    // MARK: - Whiteboard

    func toggleBoard() {
        if isBoardActive { closeBoard() } else { openBoard() }
    }

    /// T6: an opaque board that covers the screen. Opening it needs no Screen
    /// Recording permission; it replaces the drawing overlay, clearing the
    /// marks the same way leaving drawing mode always has (esc = clear and
    /// leave). The pages stay in memory for the whole session.
    private func openBoard() {
        guard !isBoardActive, !NSScreen.screens.isEmpty else { return }
        // NOT `deactivate()`: its default restores focus to the app the user came
        // from, and that activation can land AFTER the `NSApp.activate` below —
        // Stare ends up in the background with its panel non-key, so ⌘Z (which
        // this controller routes from a local monitor and therefore needs our app
        // to be the active one) never arrives. Switching modes is not leaving to
        // another app.
        if isActive { deactivate(restoringFocus: false) }
        if isPointerActive { stopPointerMode() }
        isBoardActive = true
        // S4: the menu bar steps out of the board's way, and comes back
        // exactly on close. The Dock and every other presentation option
        // are untouched: the merge is a union over what the app had.
        installBoardMenuBarSuppression()
        // A board stores its pages like a drawing session stores its marks
        // (S11/T7).
        storesSessionOnExit = true

        rememberFrontmostApplication()
        NSApp.activate(ignoringOtherApps: true)

        buildBoardCanvases()
        for canvas in boardCanvases.values {
            canvas.view.syncPreferences()
            canvas.panel.orderFrontRegardless()
            canvas.panel.makeFirstResponder(canvas.view)
            canvas.view.showIntroHint()
        }
        boardCanvasUnderPointer()?.panel.makeKey()
        Diag.log("board open active=\(NSApp.isActive) key=\(boardCanvasUnderPointer()?.panel.isKeyWindow == true) canvases=\(boardCanvases.count)")
        syncBoardIndicator()
        NSCursor.crosshair.set()
        showToolbar()
        installKeyMonitor()
        installCardCursorMonitor()
        Diag.log("board open displays=\(boardCanvases.count)")

        assertActivation()
    }

    /// Closing the board returns to the previous behaviour: the transparent
    /// overlay behaves exactly as it did before this feature. Pages stay in
    /// memory for the session and are not persisted to disk. Internal (not
    /// private) so the quit path can leave by the same close the user's exit
    /// uses (S4).
    func closeBoard(restoringFocus: Bool = true) {
        guard isBoardActive else { return }
        isBoardActive = false
        state.whiteboardPage = nil
        // S4: the menu bar comes back exactly as the app presented it before
        // the board opened.
        uninstallBoardMenuBarSuppression()
        for canvas in boardCanvases.values {
            canvas.boardView?.storeBoardState()
            canvas.panel.orderOut(nil)
        }
        boardCanvases.removeAll()
        // B6: see `syncGestureWindowRegistry`.
        syncGestureWindowRegistry()
        // S11: the pages survive the board closing — they already stayed in
        // memory for the session, and the persisted switch keeps them across
        // app launches, stored here at the mode exit.
        saveSession()
        hideToolbar()
        // The history is KEPT (L35): the pages and the marks survive the board
        // closing, and they come back with their ids, so their undo steps still
        // apply. Clearing here left the owner looking at a stroke on screen with
        // nothing to undo — `entries=0` in the log right after returning.
        liveFrames.stop()
        removeKeyMonitor()
        removeCardCursorMonitor()
        if restoringFocus { restoreFrontmostApplication() }
        NSCursor.arrow.set()
        cancelActivationRetry()
        // R6b: the board's exit restores the cards its captures hid
        // (the capture tails that run while the board stands restore them
        // at the delivery; a board capture that delivered nothing waits
        // for this exit).
        restoreShotSurfaces()
        Diag.log("board close pages kept=\(boardPages == nil ? 0 : 1)")
    }

    /// The board's S4 loop: while it stands, the menu bar stands down, saved
    /// beside whatever else the app had on, and its exit puts that save back
    /// exactly. The drawing overlay and its captures never enter this path,
    /// so drawing keeps the menu bar visible; only openBoard/closeBoard call
    /// it, and the pair is balanced by the same mode flag that already
    /// guards them.
    private func installBoardMenuBarSuppression() {
        guard boardMenuBarPresentation == nil else { return }
        let previous = NSApp?.presentationOptions ?? []
        boardMenuBarPresentation = previous
        NSApp?.presentationOptions = SurfaceLevel.optionsWhileBoardIsOpen(merging: previous)
        Diag.log("board menu bar hidden previous=\(previous.rawValue)")
    }

    private func uninstallBoardMenuBarSuppression() {
        guard let saved = boardMenuBarPresentation else { return }
        boardMenuBarPresentation = nil
        NSApp?.presentationOptions = SurfaceLevel.optionsWhenBoardCloses(saved: saved)
        Diag.log("board menu bar restored options=\(saved.rawValue)")
    }

    /// A board still open when the app quits leaves by this path instead of
    /// the death of the process (S4): the ordinary close runs — pages saved,
    /// monitors down, focus to nobody — and the menu bar presentation is
    /// restored with it, rather than the app dying with its own hide applied.
    func closeBoardAtTermination() {
        guard isBoardActive else { return }
        closeBoard(restoringFocus: false)
    }

    private func rememberFrontmostApplication() {
        guard let application = NSWorkspace.shared.frontmostApplication,
              application.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
            return
        }
        previousApplication = application
    }

    private func restoreFrontmostApplication() {
        defer { previousApplication = nil }
        previousApplication?.activate()
    }

    /// Capture, recompose the marks at pixel resolution, and put the result on
    /// the pasteboard. Nothing of Stare's interface ends up in the image: the
    /// capture filter excludes our own windows and the marks are redrawn.
    /// While the whiteboard is open the base is the page's own solid background
    /// at display pixel size — the desktop is hidden behind the board, the
    /// result must never be transparent or black by accident, and no Screen
    /// Recording permission is needed.
    func capture(displayID: CGDirectDisplayID, area: CGRect?) {
        if isBoardActive, let canvas = boardCanvases.values.first {
            // S5: any capture that lands on the board resolves the board's ONE
            // canvas, never `boardCanvases[displayID]` for the captured
            // display — capturing display B while the board sits on A must
            // reach the board, and the composition stays the board canvas's
            // own geometry (S5: never distorted). The capture is named after
            // the display the board covers, not the aimed one: the file names
            // what the page holds, and that page lives on the board's display.
            captureBoardMarks(canvas, displayID: displayID, area: area)
            return
        }

        guard let canvas = canvases[displayID] else { return }
        // R6b (L8): this is the drawing mode's own capture tail — the `S` press
        // inside the mode — and it asks for pixels like any other seam, so the
        // bar and the pins leave the screen here too. Idempotent: a press that
        // already hid them at its entry pays nothing.
        hideShotSurfacesForCapture()
        // Whatever this press took out comes back when the press ends, taken or
        // refused — a refusal has no delivery tail of its own to do it.
        // Idempotent: the delivery's own restore already cleared the hold.
        defer { restoreShotSurfaces() }
        // An area capture composes over the frame the drag froze (S11/T2b
        // slice A): the captured pixels are exactly what the user framed,
        // even if the screen changed while the drag ran. Whole-display and
        // window captures never see a frozen base. The capture operation runs
        // over the lean press's shared one when the press has one (B11: the
        // pixels the arm captured are the pixels this tail reuses, never a
        // second photograph of the display inside one press); every other
        // capture — a drawing session's, a fresh delivery on its own — passes
        // none and opens its own, so its pixels are this moment's pixels.
        let frozenBase = area != nil ? canvas.view.frozenAreaBase : nil
        guard let composed = composedOverlayMarks(
            canvas,
            displayID: displayID,
            frozenBase: frozenBase,
            operation: areaStockOperation
        ) else { return }
        deliver(composed, area: area, canvas: canvas, displayID: displayID)
    }

    /// ⌥S: the front window only, with the marks over it. The pixels come from
    /// the same display capture every other path uses, so the marks land exactly
    /// where they were drawn; the window only decides what gets cropped out.
    func captureFrontWindow() {
        let target = frontWindowTarget()
        guard let target else {
            canvasUnderPointer()?.view.showHint("No window to capture · press S for the display", seconds: 3.5)
            Diag.log("window capture skipped: no eligible window")
            return
        }
        runWindowCapture(target)
    }

    /// The one window-delivery body every window-target capture path shares —
    /// the drawing mode's ⌥S front-window path and the app picker's chosen
    /// window (T4/S3) alike: the crop is the WINDOW's rect on its own
    /// display (clamped by `WindowCaptureGeometry.cropRect` at the display's
    /// edge, so a partly off-screen window delivers what its rect truly
    /// holds — never a display-padded region), and `deliver` runs the same
    /// tail every capture runs. Callers must already have their canvases up.
    ///
    /// B11 (T12): the click's picker — when this run started from a picker
    /// click and armed its close — is asked for its pixels while still
    /// shown (its panels are Stare's own windows, excluded by PID), and the
    /// close runs right after the pixels exist, before the delivery; a
    /// refused crop path closes it too, so the click's picker never
    /// survives the capture attempt.
    private func runWindowCapture(_ target: WindowCaptureTarget) {
        guard let canvas = canvases[target.displayID] else {
            runPickerCloseInFlight()
            Diag.log("window capture skipped: no canvas for display \(target.displayID)")
            return
        }
        guard let composed = composedOverlayMarks(canvas, displayID: target.displayID) else {
            runPickerCloseInFlight()
            return
        }
        // B11 (T12): the pixels exist — the close's own place, before the
        // delivery. Marked only when a close ran, so the next L4 measurement
        // attributes the wait the picker's panels pay.
        let closeStarted = Date()
        if runPickerCloseInFlight() {
            Diag.log("window capture timing picker-close cost=\(Self.timing(since: closeStarted))")
        }

        // Same scale `deliver` uses for an area: the image's pixels against the
        // panel's points. A window that hangs off the display clips instead of
        // failing, and no overlap at all is a miss we say out loud.
        let scale = CGFloat(composed.width) / max(canvas.panel.frame.width, 1)
        let crop = WindowCaptureGeometry.cropRect(
            windowBounds: target.bounds,
            displayBounds: CGDisplayBounds(target.displayID),
            scale: scale,
            imageSize: CGSize(width: composed.width, height: composed.height)
        )
        guard !crop.isEmpty, let result = composed.cropping(to: crop) else {
            runPickerCloseInFlight()
            canvas.view.showHint("That window isn't on this display", seconds: 3.5)
            Diag.log("window capture skipped: empty crop")
            return
        }
        Diag.log("window capture window=\(target.windowID) crop=\(crop)")
        deliver(result, area: nil, canvas: canvas, displayID: target.displayID)
    }

    /// The window the ⌥S path shoots. Production is the real
    /// `WindowCaptureTarget.frontWindow()` lookup; internal and injectable so
    /// the handler-map test can name a target without relying on some other
    /// app's window being frontmost during the run (headless harnesses have
    /// only Stare's own windows, and those are excluded by policy).
    var frontWindowTarget: () -> WindowCaptureTarget? = { WindowCaptureTarget.frontWindow() }

    /// T1 (capture-hotkeys S5): ONE full-display capture from outside the
    /// drawing mode — the seam the global hotkeys reach with a display id.
    /// It arms exactly what one capture needs (canvases for the displays,
    /// including the requested one whatever the drawing scope says), captures
    /// that display, and delivers through the same `deliver` tail every
    /// overlay capture uses — crop, identity registration, session history,
    /// folder or clipboard per the user's preference, history record and
    /// card — then tears the canvases back down.
    ///
    /// The "already showing" rule stays: when any overlay surface is up, this
    /// entry point refuses cleanly (R3-001, review-3ff0ece8607a6998) — it
    /// never touches the live canvases, and the click speaks through the
    /// refusal feedback seam instead of dying in silence. Nothing needs
    /// restoring: the drawing mode is never entered and the card is a
    /// non-activating panel.
    ///
    /// One call is one capture and one history entry: an unknown display id,
    /// a failed composition or a missing permission leaves nothing running
    /// (the `defer` tears down whatever was built) and nothing delivered.
    ///
    /// B11 (T12): when this capture began from a picker click, the picker's
    /// close belongs to THIS seam — the click's picker arrives still shown
    /// (its panels cost the capture nothing, being excluded by PID), the
    /// close runs once the pixels exist, and every refusal path closes it
    /// before it returns, so no refusal ever leaves a picker floating.
    func captureFullDisplay(displayID: CGDirectDisplayID) {
        guard !isAnyOverlaySurfaceActive else {
            // The click's picker outlives no refusal: close it here, before
            // the refusal is said (R3-001). The arm is never both: this path
            // captured nothing, the delivery tail never runs, and the close
            // still has to have happened.
            runPickerCloseInFlight()
            showCaptureRefusal(Self.surfaceShowingRefusal)
            Diag.log("display capture skipped: an overlay surface is already showing")
            return
        }
        // An unknown display has nothing to build and nothing to tear down:
        // refuse before any canvas exists.
        guard screen(for: displayID) != nil else {
            runPickerCloseInFlight()
            restoreShotSurfaces()
            Diag.log("display capture skipped: unknown display \(displayID)")
            return
        }
        // R6b: the press hides the history and the cards before the pixels
        // are asked for — one turn later for the single-display press, at the
        // picker's open for the multi-display one. Whatever this entry does
        // from here on, the cards are restored on its exit: the shot's
        // restore below, or the failure's own.
        hideShotSurfacesForCapture()
        defer { restoreShotSurfaces() }
        // B11 (T11): the press's own timing marks. The lag the owner feels is
        // between the click and the pixels, and it is NOT the capture: this
        // split says which of the steps pays it — arming the canvases,
        // reading the display's pixels, the picker close, or the delivery
        // tail (which writes the file). Only Diag builds read them.
        let pressStarted = Date()
        buildCanvases(plan: .everyScreen)
        Diag.log("capture timing canvases=\(Self.timing(since: pressStarted))")
        defer { tearDownCanvases() }
        guard let canvas = canvases[displayID] else {
            runPickerCloseInFlight()
            return
        }
        // The permission gate lives in `composedOverlayMarks`, the one every
        // other capture path runs through: no Screen Recording, no capture,
        // no crash when it is missing.
        guard let composed = composedOverlayMarks(canvas, displayID: displayID) else {
            runPickerCloseInFlight()
            return
        }
        Diag.log("capture timing pixels=\(Self.timing(since: pressStarted))")
        // B11 (T12): the pixels exist. The click's picker — still shown, and
        // kept out of the pixels by the gesture-surface registry beyond the
        // capture seam synced the picker's panels into — leaves NOW, before
        // anything is delivered: the card can never show under it. The mark
        // says how much of the press's remaining wait was this close, so the
        // next L4 measurement attributes it.
        let closeStarted = Date()
        if runPickerCloseInFlight() {
            Diag.log("capture timing picker-close=\(Self.timing(since: pressStarted)) cost=\(Self.timing(since: closeStarted))")
        }
        deliver(composed, area: nil, canvas: canvas, displayID: displayID)
        Diag.log("capture timing delivered=\(Self.timing(since: pressStarted))")
    }

    /// The millisecond reading the B11 timing marks print.
    static func timing(since start: Date) -> String {
        String(format: "%.0fms", Date().timeIntervalSince(start) * 1000)
    }

    /// T3 (capture-hotkeys S2): what ⌘⇧1 runs — the S2 decision, replacing
    /// the T2 shortcut-scope rule. Exactly one attached display: the capture
    /// happens immediately through `captureFullDisplay(displayID:)` with NO UI
    /// at all — no picker, no window, nothing between the press and the
    /// delivery. Two or more: the display picker, one thumbnail card per
    /// display, one click on a card captures that display, Escape
    /// cancels with nothing captured (see `DisplayPickerWindow` for the
    /// thumbnail decision). No attached display at all: a logged refusal.
    /// The displays come from `displayPickerDisplays` — the real screens in
    /// production, injectable in the tests — and `captureFullDisplay` stays
    /// the one capture entry: the picker is a chooser in front of it, never a
    /// second capture path, and the delivery tail keeps being the one every
    /// other capture shares.
    func captureFullDisplayFromShortcut() {
        let attached = displayPickerDisplays()
        switch DisplayPickerLayout.route(for: attached.map(\.display)) {
        case .refused:
            Diag.log("display capture skipped: no attached display")
        case let .capture(display):
            if let target = attached.first(where: { $0.display == display }) {
                captureFullDisplay(displayID: target.displayID)
            }
        case let .choose(_):
            presentDisplayPicker(attached)
        }
    }

    // MARK: - Display picker (T3, capture-hotkeys S2)

    /// The attached displays as ⌘⇧1 sees them, each joined to the display id
    /// the capture seam answers to — `NSScreen.screens` in production;
    /// injectable so the route tests drive one-display and several-display
    /// presses without real hardware.
    var displayPickerDisplays: () -> [AttachedDisplay] = {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        let screens = NSScreen.screens
        guard let primary = screens.first else { return [] }
        return screens.compactMap { screen -> AttachedDisplay? in
            guard let number = screen.deviceDescription[key] as? NSNumber else { return nil }
            return AttachedDisplay(
                displayID: CGDirectDisplayID(number.uint32Value),
                display: PickerDisplay(
                    name: screen.localizedName,
                    frame: screen.frame,
                    isPrimary: screen == primary))
        }
    }

    /// The picker the ⌘⇧1 route opened, while it is up. Present for the tests
    /// to inspect and clean; nil whenever no picker is showing.
    private(set) var displayPickerController: DisplayPickerController?
    /// B11 (T12): the close step of the picker that launched the capture in
    /// flight. The old rule closed BOTH pickers' panels first, synchronously,
    /// on every delivering click — the picker's belt over its own window
    /// exclusion (B6 since: the capture's own-window exclusion is gone — every
    /// Stare window rides in — and the picker stays out of its own pixels
    /// because the capture seam syncs its panels into the gesture-surface
    /// registry) — and that belt spent the press's first round trips ordering
    /// windows out before a pixel was even asked for (L5: the close itself
    /// measures single-digit milliseconds). The new order is: the pixels, the
    /// close, the delivery — so, instead of closing inside the picker, the
    /// pickers' `onSelect` arms this closure and the capture seam runs it
    /// once the pixels exist (or outright, when the capture is refused and
    /// will deliver nothing). The panels are still gone before the card is
    /// shown, so the user never sees a picker over the card. Every exit path
    /// of the capture entries runs or nils it, so no armed close ever
    /// outlives its capture; nil outside a picker capture.
    private var pickerCloseInFlight: (() -> Void)?

    /// Runs the armed picker close once and disarms it — B11 (T12)'s hinge:
    /// it is the step between the pixels and the delivery. Returns whether a
    /// close ran, so the callers' Diag marks only speak when there IS a close
    /// to attribute; a second call closes nothing, because the arm is taken
    /// when it is first read.
    @discardableResult
    private func runPickerCloseInFlight() -> Bool {
        guard let closePicker = pickerCloseInFlight else { return false }
        pickerCloseInFlight = nil
        closePicker()
        return true
    }

    /// Shows the multi-display picker on the host screen. The picker is NOT an
    /// overlay surface (`isAnyOverlaySurfaceActive` stays false while it is
    /// up), so a chosen card's `captureFullDisplay(displayID:)` run is never
    /// refused for the picker's sake — and the picker itself refuses when an
    /// overlay surface IS up, exactly as every other outside-the-mode entry
    /// does. S9: the chooser costs no capture at all — each display carries a
    /// border instead of a preview, and the delivery is the fresh capture at
    /// click time (`DisplayPickerWindow`'s doc comment).
    private func presentDisplayPicker(_ attached: [AttachedDisplay]) {
        guard !isAnyOverlaySurfaceActive else {
            Diag.log("display picker skipped: an overlay surface is already showing")
            return
        }
        guard displayPickerController?.isShowing != true else {
            Diag.log("display picker skipped: one is already showing")
            return
        }
        // The other picker kind's surface must never be up at the same time
        // as one of these: an app-picker press while this picker is showing
        // is refused cleanly (S3: never two pickers over the user).
        guard appPickerController?.isShowing != true else {
            Diag.log("display picker skipped: an app picker is showing")
            return
        }
        guard let host = screenUnderPointer() ?? NSScreen.main ?? NSScreen.screens.first else {
            Diag.log("display picker skipped: no host screen")
            return
        }
        // R6b: the ⌘⇧1 press is the capture gesture's start even when it
        // shows the chooser first — the history closes and the cards hide
        // now, and the chooser's own click captures from surfaces already
        // out.
        hideShotSurfacesForCapture()
        let displays = DisplayPickerLayout.ordered(attached.map(\.display))
        let ordered = orderedAttached(attached, in: displays)
        let picker = DisplayPickerController(
            cardFrames: DisplayPickerLayout.cardFrames(for: displays, in: host.visibleFrame),
            displayIDs: ordered.map(\.displayID),
            onSelect: { [weak self] displayID in
                // B11 (T12): the click captures FIRST now. The picker's panels
                // are Stare's own windows and the capture still excludes
                // them — by the gesture-surface registry the capture seam
                // syncs (`syncGestureWindowRegistry`), so the B6 rule
                // (all own windows included) carves the gesture's own UI
                // out — so the old close-FIRST rule — the picker's belt over
                // its own exclusion — waited on both panels' synchronous
                // `orderOut` before a pixel was asked for. Pixels first: the
                // picker stays up
                // (harmless — it is out of the pixels) while the capture runs,
                // and the close moves into `captureFullDisplay`, between the
                // pixels and the delivery, so the card never shows under it.
                // Every one of that seam's exits closes or drops this arm.
            guard let self else { return }
            self.pickerCloseInFlight = { [weak self] in
                self?.displayPickerController?.close()
                self?.displayPickerController = nil
            }
            self.captureFullDisplay(displayID: displayID)
            },
            onCancel: { [weak self] in
                self?.displayPickerController = nil
                // R6b: the chooser's Esc is an exit of its gesture — the
                // cards it hid come back. Only with no surface rising over
                // it: a surface's own exit is the restore then.
                self?.restoreShotCardsIfNoSurfaceIsUp()
            })
        displayPickerController = picker
        picker.show()
        Diag.log("display picker shown displays=\(displays.count) host=\(host.localizedName)")
    }

    /// The attached displays reordered into the picker's order, ids kept
    /// paired with their own display value.
    private func orderedAttached(
        _ attached: [AttachedDisplay], in displays: [PickerDisplay]
    ) -> [AttachedDisplay] {
        displays.compactMap { display in attached.first { $0.display == display } }
    }

    // MARK: - App picker (T4, capture-hotkeys S3)

    /// The process id Stare's own windows carry — the exclusion key every
    /// eligibility flow (`AppPickerResolution.windowAt`, the front-window
    /// selection) runs against. A stored constant so tests can read it.
    let ownPID: Int32 = ProcessInfo.processInfo.processIdentifier

    /// The candidates the app picker resolves and clicks against; injectable
    /// for the route tests (the display picker's `displayPickerDisplays`
    /// pattern), with the same real list the front-window capture enumerates.
    var appPickerWindows: () -> [WindowCandidate] = { FrontWindowLocator.windowCandidates() }

    /// The T4 target a chosen window becomes: the same resolution the
    /// front-window target uses (the candidate's own screen behind its
    /// bounds, the display id behind that screen) — injectable for the route
    /// tests like `appPickerWindows` is.
    var appPickerTargetBuilder: (WindowCandidate) -> WindowCaptureTarget? = { candidate in
        guard let screen = FrontWindowLocator.screen(forWindowBounds: candidate.bounds),
              let displayID = DisplayCanvas.displayID(of: screen)
        else { return nil }
        return WindowCaptureTarget(
            windowID: candidate.windowID,
            bounds: candidate.bounds,
            displayID: displayID)
    }

    /// The picker the ⌘⇧2 route opened, while it is up. Present for the
    /// tests to inspect and clean; nil whenever no picker is showing. Opened
    /// and landed on from OUTSIDE the drawing mode; the panel doc records
    /// why it is NOT an overlay surface.
    private(set) var appPickerController: AppPickerController?

    /// Shows the app picker on every attached screen, hosted by the screen
    /// the pointer is on, as `presentDisplayPicker` hosts its picker there.
    /// The picker is NOT an overlay surface (`isAnyOverlaySurfaceActive`
    /// stays false while it is up), so a chosen window's capture run is
    /// never refused for the picker's sake — and the picker itself refuses
    /// when an overlay surface IS up, exactly as every other
    /// outside-the-mode entry does. Only on-screen windows resolve beyond it
    /// (S6): Stare's own windows are excluded from resolution (S6). While it
    /// is up the two pickers never stack: an app-picker press is refused
    /// when the display picker is showing, for the display picker's own
    /// mirror-guard reason. On a delivering click the picker's panels stay
    /// up while the pixels are taken (B11 (T12): they are Stare's own
    /// windows, excluded from the pixels because the capture seam syncs
    /// them into the gesture-surface registry (`syncGestureWindowRegistry`),
    /// so the old close-FIRST wait bought nothing) and the close runs inside
    /// `captureChosenWindow`, between the pixels and the delivery — the card
    /// never shows under the picker.
    private func presentAppPicker() {
        guard !isAnyOverlaySurfaceActive else {
            Diag.log("app picker skipped: an overlay surface is already showing")
            return
        }
        guard appPickerController?.isShowing != true else {
            Diag.log("app picker skipped: one is already showing")
            return
        }
        guard displayPickerController?.isShowing != true else {
            Diag.log("app picker skipped: a display picker is showing")
            return
        }
        // A press with nothing eligible shows nothing at all — T2's refusal
        // semantics ("no eligible window, nothing captured"). `frontmost`
        // returns the first candidate that passes every eligibility filter,
        // so non-nil here probes exactly "at least one eligible window
        // exists" — one function, no duplicated eligibility rules.
        guard FrontWindowSelection.frontmost(in: appPickerWindows(), excluding: ownPID) != nil else {
            Diag.log("app picker skipped: no eligible window")
            return
        }
        guard let host = screenUnderPointer() ?? NSScreen.main ?? NSScreen.screens.first else {
            Diag.log("app picker skipped: no host screen")
            return
        }
        // R6b: the ⌘⇧2 press is the capture gesture's start — the surfaces
        // leave before the picker's screens go up, and the chosen window's
        // capture seam runs with them already out.
        hideShotSurfacesForCapture()
        // The resolution and every click re-resolve against this LIVE list
        // (the panel doc's hover decision), Stare's own windows excluded.
        appPickerController = AppPickerController(
            screenFrames: NSScreen.screens.map(\.frame),
            candidates: { [weak self] in
                guard let self else { return [] }
                return self.appPickerWindows()
            },
            ownPID: ownPID,
            primaryScreenTop: NSScreen.screens.first?.frame.maxY ?? 0,
            makeTarget: { [weak self] window in self?.appPickerTargetBuilder(window) },
            onSelect: { [weak self] target in
                guard let self else { return }
                // B11 (T12): pixels first, the close at the capture seam —
                // the arm the close runs in `captureChosenWindow`, whose
                // every exit closes or drops it. The panels' synchronous
                // `orderOut` never stands between the click and the pixels:
                // the own-window exclusion keeps them out anyway, and the
                // close still lands before anything is delivered.
                self.pickerCloseInFlight = { [weak self] in
                    self?.appPickerController?.close()
                    self?.appPickerController = nil
                }
                self.captureChosenWindow(target)
            },
            onCancel: { [weak self] in
                self?.appPickerController = nil
                // R6b: the app picker's Esc is an exit of its gesture — the
                // cards it hid come back (never over a rising surface).
                self?.restoreShotCardsIfNoSurfaceIsUp()
            })
        appPickerController?.show(hostFrame: host.frame)
        Diag.log("app picker shown host=\(host.localizedName)")
    }

    /// The `Esc` path while the picker is up — routed through the same
    /// `cancel` the panel's keyDown uses, so the behavior is one path.
    func cancelAppPickerIfShowing() {
        appPickerController?.cancel()
    }

    /// T4 (capture-hotkeys S3): the ⌘⇧2 route — the app picker. The press
    /// refuses while any overlay surface is up (T1's already-showing rule:
    /// never a second surface over a live one), otherwise opens the picker
    /// (`presentAppPicker`). The picker resolves the window under the
    /// pointer by `AppPickerResolution` (topmost at the point, on-screen
    /// only, Stare's own windows never offered — S6), highlights it and
    /// delivers exactly one chosen window through `captureChosenWindow`,
    /// which runs the same tail every capture runs; `Esc` cancels cleanly
    /// (nothing captured, nothing delivered) and a click over nothing
    /// eligible neither captures nor cancels — the picker stays up until
    /// Esc or a real choice.
    func captureAppFromShortcut() {
        presentAppPicker()
    }

    /// T4 (capture-hotkeys S3): the app picker's one delivery seam. The
    /// picker's panels are still up while this runs (B11 (T12): the click
    /// asks for the pixels FIRST — the panels are Stare's own windows, and
    /// it is the gesture-surface registry (`syncGestureWindowRegistry`, run
    /// at the capture seam the pixels are taken through) that keeps them
    /// out of the pixels, not the close). The close runs HERE, once the
    /// pixels exist and before anything is delivered — the card never shows
    /// under the picker — and a refusal closes with it, so no refusal leaves
    /// a picker floating.
    /// The app picker is not an overlay surface, so nothing here is blocked
    /// by `isAnyOverlaySurfaceActive` while the picker is up.
    ///
    /// The delivered image is the WINDOW's rect on its OWN display: the
    /// candidate's CG window-list bounds name the window's exact corner
    /// rects, `FrontWindowDisplay.displayIndex` picks the display whose
    /// frame contains or overlaps it most (the crossover display rule the
    /// front-window capture and the boundary tests already pin), and
    /// `WindowCaptureGeometry.cropRect`'s clamp does the rest — so the
    /// two-display rule here is the front-page rule: a window spanning two
    /// displays of one recognition delivers the piece that its own bounds
    /// and its DOMINANT display's edge both contain — a display-padded
    /// region is never delivered; the choice is by pixels the window truly
    /// covers, the rest simply falls outside the one capture the delivery is.
    func captureChosenWindow(_ target: WindowCaptureTarget) {
        guard !isAnyOverlaySurfaceActive else {
            // The click's picker outlives no refusal, exactly as the display
            // route's: the close runs before the refusal is said (R3-001).
            // The cards stay held by the surface that is up: its own exit is
            // their restore.
            runPickerCloseInFlight()
            showCaptureRefusal(Self.surfaceShowingRefusal)
            Diag.log("window capture skipped: an overlay surface is already showing")
            return
        }
        // R6b: idempotent — the picker's own open already took the surfaces
        // out — but this run's restored on ITS exit too (the failure's own;
        // a delivery restores them before the new card, making this a no-op).
        hideShotSurfacesForCapture()
        defer { restoreShotSurfaces() }
        buildCanvases(plan: .everyScreen)
        defer { tearDownCanvases() }
        runWindowCapture(target)
    }

    /// T7 (capture-hotkeys S4, S7): what ⌘⇧4 runs — the ⇧S area gesture armed
    /// from outside the overlay, and NOTHING ELSE WITH IT. The gesture itself
    /// is never duplicated: the canvas under the pointer starts the SAME
    /// `beginAreaSelection` a ⇧S press starts, on a frozen frame the arm
    /// stocked before the drag can begin (the same per-canvas stock `activate`
    /// arms). But the lean arming runs only what ONE gesture needs — the
    /// panels that hold the screen, the pointer display's key window, the
    /// crosshair — and leaves everything drawing mode's `activate` adds
    /// behind: no toolbar, no intro hint, no session restore (restored marks
    /// would sit on the canvases AND be composited into the captured area),
    /// and no armed edge frame (the view's lean-session flag keeps drawing
    /// mode's own surface chrome off while the gesture lasts). The delivery
    /// keeps S5 exactly: the wrapped `onCaptureRequest` runs the one capture
    /// tail — crop, identity, history, destination, card — and the delivery's
    /// standing exit-when-active rule tears the lean session down with focus
    /// restored; `Esc` (the view's own cancel) and a release that captures
    /// nothing close it the same way, because a lean session has no drawing
    /// sessions behind it to hand control back to. One press is one capture,
    /// and the screen goes back to the app the user was in.
    func beginAreaCaptureFromShortcut() {
        guard !isAnyOverlaySurfaceActive else {
            // R3-003 (review-3ff0ece8607a6998): the area route refuses while
            // any overlay surface is up, exactly like the display and app
            // routes — pressing it inside a live session used to re-run
            // activation's wiring over the live canvases: every canvas's
            // onCaptureRequest was overwritten with the deliver-then-
            // deactivate tail, so the user's own session was repurposed and
            // ended by the repurposed delivery. Nothing is touched, nothing
            // captured: the session is left exactly as it was, and the refusal
            // says so through the same seam the other two routes speak with
            // (R3-area-refusal-not-surfaced).
            showCaptureRefusal(Self.surfaceShowingRefusal)
            return
        }
        guard !NSScreen.screens.isEmpty else {
            showCaptureRefusal("Capture skipped · no display to aim at")
            return
        }
        // R6b: the ⌘⇧4 press is the capture gesture's start — the shot's
        // surfaces leave now, before the screens and any stock the arm takes.
        hideShotSurfacesForCapture()
        // The lean arm: exactly what the panels need to hold the screen and
        // the keyboard (Esc has to arrive), in the remember-then-activate
        // order every mode open runs — the previous app is remembered BEFORE
        // Stare activates, so every exit below can hand it back.
        rememberFrontmostApplication()
        NSApp.activate(ignoringOtherApps: true)
        isActive = true
        storesSessionOnExit = false
        // The lean arm is ONE gesture aimed at the press's display: not a
        // drawing session, so the stored choice never gates the canvas — it
        // opens wherever the pointer is (the canvas plan's `.pointerScreen`).
        buildCanvases(plan: .pointerScreen)
        for canvas in canvases.values {
            canvas.view.syncPreferences()
            canvas.panel.orderFrontRegardless()
            canvas.panel.makeFirstResponder(canvas.view)
            // The drag's frozen base is stocked in the background right now —
            // the same per-canvas stock activate arms, so the drag starts on
            // a frame that already exists.
            canvas.view.isLeanAreaSession = true
        }
        // B11: the whole lean press runs over ONE capture operation — this
        // sweep, the drag's ask and the capture the release delivers — so the
        // press pays one shareable-content enumeration and photographs each
        // display once.
        armCanvasesStocks(keepsForGestureSession: true)
        let host = canvasUnderPointer()
        host?.panel.makeKey()
        let hostDisplayID = host?.displayID
        for liveCanvas in canvases.values {
            let displayID = liveCanvas.displayID
            liveCanvas.view.onCaptureRequest = { [weak self] area in
                self?.capture(displayID: displayID, area: area)
                // The delivery through the capture tail has run; the shortcut
                // session ends here, exactly one press ending one capture.
                self?.deactivate()
            }
            // S7: only the display the gesture is armed on serves it. The
            // other panels go click-through, so no tool can behave anywhere —
            // none is armed.
            liveCanvas.panel.ignoresMouseEvents = liveCanvas.displayID != hostDisplayID
        }
        host?.view.beginAreaSelection()
        Diag.log("area capture armed from shortcut canvases=\(canvases.count) lean host=\(host?.displayID ?? 0)")

        // Same activation settlement `activate` runs: the ordering is
        // asynchronous and the keyboard only arrives while the panel really
        // is key.
        assertActivation()
    }

    /// Captures one full frame of the display for a running area drag or to
    /// stock the drag's next base (S11/T2b slice A). Off the main thread, so
    /// the drag's first updates never wait for the capture; a frame that lands
    /// after its drag ended is stale and dropped by the view's lifecycle. The
    /// same own-windows-excluded one-shot capture every other capture path
    /// uses, so the frozen base is Stare's capture of the display, never the
    /// overlay's own pixels.
    private enum AreaFrameLanding {
        /// A drag in flight asked for its own frame (the fallback when no
        /// stocked frame exists); it lands through the drag's token lifecycle.
        case drag
        /// The pre-armed base: captured at activation and refreshed after each
        /// area capture, so ⇧S freezes on a frame that already exists.
        case stock
    }

    private func captureAreaFreezeFrame(
        displayID: CGDirectDisplayID,
        landing: AreaFrameLanding
    ) {
        syncGestureWindowRegistry()
        guard let canvas = isBoardActive ? boardCanvases.values.first : canvases[displayID] else { return }
        // R5/T3: an OPEN board freezes on its own content — the page's
        // background with its image layer, composed right here (a page
        // composition is the same CG work a board capture already runs on
        // the main thread), so the base is exact at the arm and the drag
        // never waits on a capture. A failure lands nil, releasing the
        // pending state: the drag runs live, the display path's own
        // no-truthful-base contract.
        if isBoardActive {
            canvas.view.landAreaFrame(boardAreaBase(for: canvas, displayID: canvas.displayID))
            return
        }
        // B11: the armed sweep's own operation answers this ask when one is
        // running — the arm's stocked frame, a lean press's drag ask and the
        // press's delivery all share ONE operation, so no press enumerates the
        // shareable content twice or photographs its display twice. Any ask
        // outside one (a drawing session's drag ask or restock, a post-capture
        // restock opening the next drag's frame) opens its own capture
        // operation: its pixels are THAT moment's pixels.
        let operation = areaStockOperation ?? captureService.beginCaptureOperation()
        Task.detached(priority: .userInitiated) {
            let image = try? operation.captureDisplay(displayID)
            DispatchQueue.main.async {
                switch landing {
                case .drag: canvas.view.landAreaFrame(image)
                case .stock: canvas.view.landStockFrame(image)
                }
            }
        }
    }

    /// The permission gate, the display's pixels and the marks composited on top:
    /// shared by the whole-display, area and window captures, so all three can
    /// only differ in what they crop afterwards. Nil after saying why. An area
    /// capture passes the drag's frozen base, so the composed pixels are the
    /// frame the user framed; every other caller captures fresh.
    private func composedOverlayMarks(
        _ canvas: DisplayCanvas,
        displayID: CGDirectDisplayID,
        frozenBase: CGImage? = nil,
        operation: CaptureOperation? = nil
    ) -> CGImage? {
        // B11 (T12): the panel fact stays fresh at every capture seam. B6 — the
        // gesture's own windows are excluded from the pixels, and everything
        // else of Stare (B6: the owner's L2 decision) rides in, so the
        // panels of the gesture's own picker (if this capture runs under one)
        // land in the registry BEFORE the pixels are asked for.
        syncGestureWindowRegistry()

        // Never interrupt a session with a system prompt: the permission is asked
        // for when the app starts, and here we only say what is missing.
        guard captureService.hasPermission else {
            canvas.view.showHint("Screen Recording permission needed · System Settings → Privacy", seconds: 3.5)
            Diag.log("capture skipped: no permission")
            return nil
        }

        do {
            // B11: one capture tail runs over ONE operation. The caller passes
            // one when the operation is shared (a lean press's arm + delivery);
            // otherwise this opens one — still a single operation for the
            // single capture the tail takes, so no route ever enumerates the
            // shareable content twice or photographs a display twice.
            //
            // screen-permission S7: a capture that returns pixels is a real
            // capture that succeeded — the one proof the permission state
            // reports. It is recorded on the seam exactly once, right here,
            // where success and the permission denial below are both seen; the
            // observation itself starts no capture. A delivered frozen base is
            // no fresh evidence: those pixels are an earlier capture's, so they
            // prove nothing about capturing now and record nothing.
            let base: CGImage
            if let frozenBase {
                base = frozenBase
            } else {
                base = try (operation ?? captureService.beginCaptureOperation())
                    .captureDisplay(displayID)
                // The capture seam runs on the main thread only, like every
                // capture-path caller; the model is main-actor bound.
                if let permission {
                    MainActor.assumeIsolated { permission.noteCaptureSucceeded() }
                }
            }
            let scale = CGFloat(base.width) / max(canvas.panel.frame.width, 1)

            guard let composed = MarkCompositor.composite(
                marks: canvas.view.session.strokes,
                over: base,
                scale: scale
            ) else {
                Diag.log("capture failed: composition returned nil")
                return nil
            }
            return composed
        } catch CaptureError.permissionDenied {
            // screen-permission S7: the system refused the real capture for a
            // missing Screen Recording grant — the same seam saw the successes
            // — so the failed capture is reported too. A grant an earlier
            // capture proved is demoted here, in the same run, and no refresh
            // can keep claiming "on" while the next capture fails.
            // The capture seam runs on the main thread only; the model is
            // main-actor bound.
            if let permission {
                MainActor.assumeIsolated { permission.noteCaptureDenied() }
            }
            canvas.view.showHint("Screen Recording permission needed · System Settings → Privacy", seconds: 3.5)
            Diag.log("capture denied by the system")
            return nil
        } catch CaptureError.timedOut {
            // ScreenCaptureKit never answered within the operation's bound:
            // nothing was captured, and the user can simply try again.
            canvas.view.showHint("The screen did not answer in time · try the capture again", seconds: 3.5)
            Diag.log("capture timed out")
            return nil
        } catch {
            Diag.log("capture failed: \(error)")
            return nil
        }
    }

    /// Whiteboard capture: marks over a solid image of the page's background
    /// colour at the display's pixel size — never transparent, never a bare
    /// background-coloured image with nothing drawn.
    ///
    /// S1: a blur mark here diffs the board's own content — the page colour
    /// and the marks painted before it — so `diffusesContent` is on and no
    /// live frame is involved: the board never needs Screen Recording for its
    /// blur, and the desktop behind the board never shows through a patch.
    private func captureBoardMarks(_ canvas: DisplayCanvas, displayID: CGDirectDisplayID, area: CGRect?) {
        guard let boardView = canvas.boardView else { return }
        // The base here carries the page colour and NO image layers: the whole
        // stack — marks and captures interleaved — is composed once, in the
        // page's own order, below (T2b/S2).
        // S5: the composition is the BOARD canvas's own geometry, never the
        // aimed display's pixel mode — an aim at another display must not
        // distort the composed page.
        guard let (base, scale) = boardPageComposition(
            for: canvas,
            displayID: canvas.displayID,
            includingImages: false
        ) else {
            Diag.log("board capture failed: background base image")
            return
        }
        guard let composed = boardView.board.currentPage.composed(
            over: base,
            scale: scale,
            // S1: a blur mark here diffs the board's own content — the page
            // colour and everything composed before it in the order, never
            // what the user put above it — so no live frame is involved: the
            // board never needs Screen Recording for its blur, and the desktop
            // behind the board never shows through a patch.
            diffusesContent: true
        ) else {
            Diag.log("board capture failed: composition returned nil")
            return
        }
        deliver(composed, area: area, canvas: canvas, displayID: displayID)
    }

    /// The page's own pixels at one board display (T3/R5): the background
    /// base at the display's real framebuffer size with the page's image
    /// layer composited at the page transform — everything EXCEPT the live
    /// marks, which the caller layers on. Where the board capture delivers
    /// this composition (the capture the area crop composes over), and
    /// `boardAreaBase` hands the same composition to the open board's area
    /// drag as its frozen base (R5) — the loupe magnifies the page the user
    /// is framing, never the desktop behind the board's own window, and
    /// never a second composition of either shape. On the board MARKS are
    /// NOT part of the base either: they draw live over it during the drag
    /// (the ⇧S display path's frozen base also has none in it — the screen
    /// capture excludes Stare's windows), and every mark already committed
    /// paints below the loupe through the view's own pass.
    private func boardPageComposition(
        for canvas: DisplayCanvas,
        displayID: CGDirectDisplayID,
        includingImages: Bool = true
    ) -> (page: CGImage, scale: CGFloat)? {
        guard let boardView = canvas.boardView else { return nil }
        let frameSize = canvas.panel.frame.size
        var pixelSize = frameSize
        // Retina captures need the pixel mode, not `CGDisplayPixelsWide`.
        if let mode = CGDisplayCopyDisplayMode(displayID) {
            pixelSize = CGSize(width: mode.pixelWidth, height: mode.pixelHeight)
        }
        let scale = pixelSize.width / max(frameSize.width, 1)

        guard let base = boardView.board.currentPage.background.captureBase(
            width: Int(pixelSize.width),
            height: Int(pixelSize.height),
            isDark: boardView.isDarkAppearance
        ) else { return nil }
        // The page's image layers (several per page) are part of everything
        // the board shows: composited over the base in paste order — the
        // newest on top — at exactly the pixels the view shows them at, the
        // same page transform the marks move by. The capture path asks for the
        // bare base and composes the whole order itself (T2b/S2).
        guard includingImages else { return (base, scale) }
        let withImage = BoardImage.composited(
            boardView.board.currentPage.images,
            over: base,
            transform: boardView.board.currentPage.transform,
            scale: scale
        ) ?? base
        return (withImage, scale)
    }

    /// The board's frozen area-drag base (T3/R5): the page's own composition
    /// for this display, landed through the same area-frame lifecycle the
    /// display canvases serve. Nil means no truthful base — the ask then
    /// releases the pending drag and it runs live, the same contract the
    /// display capture keeps on failure.
    private func boardAreaBase(for canvas: DisplayCanvas, displayID: CGDirectDisplayID) -> CGImage? {
        boardPageComposition(for: canvas, displayID: displayID)?.page
    }

    /// The shared capture tail: crop to the requested area, then put the
    /// result where the persisted capture preference says (T11/S6; the v3
    /// shape S4/IA rides `copyToClipboard` + `saveToFile` + the ONE
    /// remembered `folder`). The pasteboard copy is today's behaviour
    /// exactly — PNG and TIFF on the pasteboard — and a file write goes into
    /// the remembered folder, named by `CapturePreference.fileName(at:)` in
    /// the chosen format, saying where it went in the in-overlay pill; a
    /// failed or refused write falls back to the clipboard instead of
    /// losing the capture (S5: the name and the editor handoff both take the
    /// identity resolved below, one place).
    ///
    /// The v3 fields fold the old five-case post-delivery rule into this
    /// one site (see the derived table below the legacy note): the copy the
    /// rule's case 1 made after a file delivery is exactly
    /// `copyToClipboard && savedFile != nil`, and the fallback file the
    /// rule's case 4 wrote for a clipboard+save preference is exactly a
    /// `saveToFile` preference whose folder is the fresh-install default
    /// — the same folder the old fallback
    /// (`saveAfterCaptureFallbackFolder`) wrote into.
    private func deliver(_ composed: CGImage, area: CGRect?, canvas: DisplayCanvas, displayID: CGDirectDisplayID) {
        let scale = CGFloat(composed.width) / max(canvas.panel.frame.width, 1)
        let result: CGImage
        if let area {
            let pixelRect = CoordinateMapping.toPixels(area, scale: scale).integral
            result = composed.cropping(to: pixelRect) ?? composed
        } else {
            result = composed
        }

        let preference = capturePreference()
        // One instant for the name and the pill, so they always agree.
        let date = Date()
        // The naming identity, resolved ONCE for every destination (S5): the
        // folder save's {app}/{display} tokens and the later editor handoff
        // (the card's click, a history reopen) must take the same values, so
        // the save panel previews and writes the name this capture was
        // resolved with. {app} must name what was captured, never Stare
        // itself: during a capture from the whiteboard, or straight after
        // the overlay opens, Stare can be the frontmost application, and a
        // file named after the tool is a silent lie.
        let frontmost = NSWorkspace.shared.frontmostApplication
        let appName = CaptureAppIdentity.appName(
            frontmostName: frontmost?.localizedName,
            frontmostProcessIdentifier: frontmost?.processIdentifier
        )
        let displayName: String? = screen(for: canvas.displayID)?.localizedName
        // The history holds what the user actually got (T2a): every finished
        // capture funnels through here, whatever destination the preference
        // chose. A store write failure never breaks the capture — the store
        // keeps it in memory for the session and logs. The identity is
        // registered for the S5 handoff before anything else, so the editor
        // opens from this capture with the values the resolution made, not
        // ones a later frontmost report would say.
        editorIdentities.register(
            result, identity: CaptureEditorIdentity(app: appName, displayName: displayName))
        // The durable identity the card's drag will carry (board persistence
        // S5): the file name the capture's own history entry was written
        // under, so a drag off the card onto the board carries enough to put
        // the capture back where it was after a quit (S1).
        let deliveredEntry = captureHistoryStore.add(result, date: date)
        // T7/S10: the cap just moved — one more capture makes the oldest
        // unpinned entry the one it deletes. With a board in memory this is
        // the cheapest correct moment to re-narrow the pins to what it names,
        // so a capture a layer already dragged onto the board (S5's card drag
        // never crosses this controller) does not wait for the next save to
        // become non-evictable.
        if boardPages != nil {
            reconcileBoardPins()
        }
        // What this delivery did with the capture, so the card offers what is
        // left (card redesign S3): the clipboard write and the file it wrote.
        //
        // The v3 delivery decision (S4/IA), with each of the eight v2
        // combinations and the legacy five-case rule it maps to:
        //
        //  destination .folder(p), flags off         -> saveToFile on, folder p:
        //     the file write, no pasteboard (rule 3 = nothing, rule 5).
        //  destination .folder(p), copy on           -> saveToFile on, copy on:
        //     the file write, THEN the FULL delivered image copied — never a
        //     downscaled save rendition (rule 1; the same `copy(_:to:)` the
        //     delivery, the history pick and the card's copy control answer
        //     through).
        //  destination .folder(p), save on           -> same as flags off: the
        //     file already went there; a second write is refused (rule 3).
        //  destination .clipboard, flags off         -> copyToClipboard on:
        //     the pasteboard copy (rule 2 = nothing extra, rule 5).
        //  destination .clipboard, save on           -> saveToFile stays on and
        //     the folder is the fresh-install default: one file written into
        //     the same folder the rule's case 4 pointed at (the migrated
        //     preference carries that folder itself now), plus the copy.
        //
        // No user-facing hints beyond `deliver`'s own three below.
        var delivery = CaptureCardDelivery(copied: false, savedFile: nil)
        // The one folder a preference carrying the fresh-install default
        // writes into. In the v2 shape the post-delivery rule resolved its
        // fallback file here; in the v3 shape the migrating preference
        // carries that folder itself, and the seam remains the tests' way
        // of keeping the real `~/Downloads` out of the suite.
        var resolved = preference
        if resolved.folder == CapturePreference.defaultDestinationFolder {
            resolved.folder = saveAfterCaptureFallbackFolder
        }
        let savesFile = preference.saveToFile && resolved.isUsableFolder
        if savesFile {
            if let url = CaptureFile.write(
                result, preference: resolved, date: date, scale: scale,
                app: appName, displayName: displayName
            ) {
                delivery.savedFile = url
                canvas.view.showHint("Capture saved to \(url.lastPathComponent)", seconds: 3)
                Diag.log("capture saved \(result.width)x\(result.height) marks=\(canvas.view.session.strokes.count) file=\(url.lastPathComponent)")
            } else {
                copy(result, to: pasteboard)
                delivery.copied = true
                canvas.view.showHint("Capture couldn't be saved; copied it to the clipboard", seconds: 3.5)
                Diag.log("capture file write failed; pasted \(result.width)x\(result.height) marks=\(canvas.view.session.strokes.count)")
            }
        } else {
            copy(result, to: pasteboard)
            delivery.copied = true
            canvas.view.showHint("Capture copied to the clipboard", seconds: 2.2)
            Diag.log("capture copied \(result.width)x\(result.height) marks=\(canvas.view.session.strokes.count)")
        }
        // The copy the v3 fields ask for beside the file: the FULL delivered
        // image, the same `copy(_:to:)` every other pasteboard write rides.
        // Once per delivery — a failed file write already copied, and a
        // second clearContents would re-declare the same bytes needlessly.
        if preference.copyToClipboard, !delivery.copied {
            copy(result, to: pasteboard)
            delivery.copied = true
            Diag.log("copied the full delivered image \(result.width)x\(result.height) beside the file")
        }
        // The session history (T3/S12): the composed capture as delivered —
        // the image the card shows and would open in the editor — is what
        // the History pane remembers and reopens.
        history.record(result, at: date)
        // R6b: the capture is TAKEN — the remembered cards come back first,
        // then the capture's own card joins the stack.
        restoreShotSurfaces()
        cards.show(result, on: screen(for: displayID), delivery: delivery, historyFileName: deliveredEntry.fileName)
        // A capture no longer lands on the board by itself: the owner asked for the
        // insert to be his decision, so what the session produces is the capture —
        // history, card, pasteboard or folder — and putting it on a page is an
        // explicit act (⌘V, or picking it from the history while the board is open).
        // A capture ends the drawing mode (owner's call): the result is what was
        // asked for, so the overlay gives way instead of staying over the card it
        // just produced. Every capture path — display, area and window — delivers
        // through here, so the exit happens once and in one place.
        //
        // The focus comes back with it: the card is a non-activating panel, so it
        // stays on screen while the app the user came from gets the keyboard
        // again. Leaving Stare frontmost was the bug this closed.
        if isActive { deactivate(restoringFocus: true) }
    }

    /// Today's pasteboard write, extracted unchanged: both types, because
    /// some apps take PNG and others only TIFF.
    private func copy(_ image: CGImage, to pasteboard: NSPasteboard) {
        let representation = NSBitmapImageRep(cgImage: image)
        pasteboard.clearContents()
        pasteboard.declareTypes([.png, .tiff], owner: nil)
        if let png = representation.representation(using: .png, properties: [:]) {
            pasteboard.setData(png, forType: .png)
        }
        if let tiff = representation.tiffRepresentation {
            pasteboard.setData(tiff, forType: .tiff)
        }
    }

    /// The persisted capture preference, read at capture time so a change in
    /// Settings applies to the very next capture. The controller runs on the
    /// main thread only, like every capture-path caller.
    /// The pasteboard every capture write goes through. The real one in the
    /// app; a test points it at a board of its own so the comparison it makes
    /// cannot be parked behind a live `NSDraggingSession`, which keeps the
    /// general pasteboard claimed until a session nobody will ever end.
    var pasteboard: NSPasteboard = .general

    /// The folder `saveAfterCapture` (B9/S1) resolved for a
    /// clipboard-destination preference in the v2 shape; since the v3 shape
    /// (S4/IA) the folder a preference carrying the fresh-install default
    /// (`folder == defaultDestinationFolder`) writes into in `deliver` —
    /// `CapturePreference.defaultDestinationFolder`. A stored property on
    /// the seam's pattern of `pasteboard`: the tests point it at a temp
    /// directory so the suite never writes into the user's real Downloads.
    var saveAfterCaptureFallbackFolder: String = CapturePreference.defaultDestinationFolder

    private func capturePreference() -> CapturePreference {
        guard let preferences else { return .standard }
        return MainActor.assumeIsolated { preferences.capture }
    }

    /// The persisted whiteboard defaults, read at board-open time (T11/S6).
    private func whiteboardDefaults() -> WhiteboardDefaults {
        guard let preferences else { return .standard }
        return MainActor.assumeIsolated { preferences.whiteboard }
    }

    /// Whether the app is currently in dark appearance (T13/S8), read through
    /// `NSApp.effectiveAppearance` and `bestMatch`. The fallback is light: when
    /// the current appearance best-matches neither (aqua, darkAqua) the board
    /// stays white — the same default the white choice implies.
    private func isDarkAppearance() -> Bool {
        NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }

    private func screen(for displayID: CGDirectDisplayID) -> NSScreen? {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        return NSScreen.screens.first { screen in
            guard let number = screen.deviceDescription[key] as? NSNumber else { return false }
            return CGDirectDisplayID(number.uint32Value) == displayID
        }
    }

    /// - Parameter keepingBoard: true when the caller is the DRAWING mode's
    ///   exit while a board stands open on some display (B3/T3). The board's own
    ///   Clear — the toolbar button and the menu item — leaves it false, so a
    ///   hard clear the user asked for still wipes the page. The flag can only
    ///   be a parameter: `deactivate()` sets `isActive = false` before it calls
    ///   this, which is the same flag state the board's Clear runs in, so no
    ///   combination of the two flags can tell the two callers apart.
    func clearAll(keepingBoard: Bool = false) {
        if isBoardActive && !keepingBoard {
            for canvas in boardCanvases.values {
                // A hard clear only wipes the presented page's session, so
                // only the entries naming that page die (the staleness case
                // the page predicate covers); the other pages' undo steps
                // stay live. The mark side retires the page's own entries
                // through the page record, which reaches the marks that a
                // clear already folded into the same page's journal.
                let clearedPage = canvas.view.historyPage
                let ids = Set(canvas.view.session.strokes.map(\.id))
                historyOrder.removeAll {
                    $0.isWipedByHardClear(displayID: canvas.displayID, clearedIDs: ids, onPage: clearedPage)
                }
                redoOrder.removeAll {
                    $0.isWipedByHardClear(displayID: canvas.displayID, clearedIDs: ids, onPage: clearedPage)
                }
                retireMarkEntries(ofDisplay: canvas.displayID, onPage: clearedPage)
                canvas.clear()
            }
            return
        }
        for canvas in canvases.values { canvas.clear() }
        // Same reason as the board's close: the sessions are stored and restored
        // with their stroke ids, so the undo steps stay valid across a cycle.
        liveFrames.stop()
    }

    /// Command-Z: first the mark being dragged, then the newest entry in the
    /// global history — a draw, a transform, or a layer clear on whichever
    /// display it happened. The owning view's session agrees before it acts,
    /// so a popped entry can never undo a different change than the one it
    /// names.
    func undo() {
        let canvases = activeCanvases
        Diag.log(
            "undo called active=\(NSApp.isActive) key=\(NSApp.keyWindow != nil) entries=\(historyOrder.count) canvases=\(canvases.count) board=\(isBoardActive) overlay=\(isActive)"
        )
        if let canvas = activeCanvasUnderPointer(), canvas.discardActiveMark() { return }
        // An entry that cannot be applied is KEPT, not discarded: a stale step
        // sitting on top used to take the whole history down with it, which is
        // exactly how ⌘Z went silent after a mode cycle. Walk past what cannot
        // apply, undo the newest that can, and put the skipped ones back on top.
        var skipped: [HistoryEntry] = []
        while let last = historyOrder.popLast() {
            if let canvas = canvases[last.owningDisplayID], canvas.undo(entry: last) {
                historyOrder.append(contentsOf: skipped.reversed())
                redoOrder.append(last)
                Diag.log("undo display=\(last.owningDisplayID) remaining=\(historyOrder.count) skipped=\(skipped.count)")
                return
            }
            Diag.log("undo skipped kind=\(last.debugKind) display=\(last.owningDisplayID)")
            skipped.append(last)
        }
        historyOrder.append(contentsOf: skipped.reversed())
        Diag.log("undo empty entries=\(historyOrder.count)")
    }

    /// Shift-Command-Z: puts back the newest undone change, on the display it
    /// came from — a removed mark, a transform, or the cleared batch.
    func redo() {
        let canvases = activeCanvases
        Diag.log("redo called active=\(NSApp.isActive) entries=\(redoOrder.count) board=\(isBoardActive) overlay=\(isActive)")
        var skipped: [HistoryEntry] = []
        while let last = redoOrder.popLast() {
            if let canvas = canvases[last.owningDisplayID], canvas.redo(entry: last) {
                redoOrder.append(contentsOf: skipped.reversed())
                historyOrder.append(last)
                Diag.log("redo display=\(last.owningDisplayID) remaining=\(redoOrder.count) skipped=\(skipped.count)")
                return
            }
            skipped.append(last)
        }
        redoOrder.append(contentsOf: skipped.reversed())
        Diag.log("redo empty entries=\(redoOrder.count)")
    }

    // MARK: - Canvases

    /// Internal so the tests can drive the real observers: the capture
    /// history sheet's re-place (B3) rides on both.
    @objc func screenParametersChanged() {
        // The bottom sheet (B3/S1): a screen-configuration change re-derives
        // the sheet's anchored frame on the screen under the pointer while it
        // is visible. The early return below guards only the overlay/board
        // work; the sheet is re-placed first, whatever else is active.
        captureHistoryPanel.repositionIfVisible()
        guard isActive || isBoardActive else { return }
        // S7 (T7): the lean ⌘⇧4 session was aimed at the layout that just went
        // away. Rebuilding it as a drawing session would bring the chrome back
        // and leave the gesture with no live selection to cancel, so the session
        // ends here instead — nothing was captured, and the screen goes back to
        // the app it came from.
        if isActive, !storesSessionOnExit {
            Diag.log("area capture closed: screen parameters changed")
            deactivate(restoringFocus: true)
            return
        }
        if isBoardActive {
            rebuildBoardCanvases()
            return
        }
        // T6/S8: a display change mid-session keeps the canvas on the
        // display it covers while that display still answers — the board's
        // S7 rebuild rule, mirrored — and a choice display that left hands
        // the canvas to the fallback, its history riding along with it
        // (the F1 remap, inside `buildCanvases`).
        let keeping = canvases.keys.first
        tearDownCanvases()
        buildCanvases(plan: .drawing(keeping: keeping))
        for canvas in canvases.values {
            canvas.panel.orderFrontRegardless()
            canvas.panel.makeFirstResponder(canvas.view)
        }
        // B11: the rebuilt sweep runs ONE capture operation over every canvas.
        armCanvasesStocks(keepsForGestureSession: false)
        canvasUnderPointer()?.panel.makeKey()
    }

    /// Windows no longer join every Space, so a Space switch is what brings the
    /// drawing layer back over the new Space.
    /// Internal so the tests can drive the real observers: the capture
    /// history sheet's re-place (B3) rides on both.
    @objc func activeSpaceChanged() {
        // The bottom sheet (B3/S1): the sheet follows to the screen under the
        // pointer when the visible Space changes, the same observers the
        // drawing layers ride on.
        captureHistoryPanel.repositionIfVisible()
        guard isActive || isBoardActive else { return }
        for canvas in (isBoardActive ? boardCanvases : canvases).values {
            canvas.panel.orderFrontRegardless()
        }
        toolbar?.orderFrontRegardless()
        (isBoardActive ? boardCanvasUnderPointer() : canvasUnderPointer())?.panel.makeKey()
        NSCursor.crosshair.set()
    }

    /// T3/S4: the focus rule's one answering observer — NSWorkspace says the
    /// owner moved to a (possibly different) app. Only a stack that exists,
    /// has a visible card, and belongs to a follow-on rule answers; the
    /// resolution itself lives in the controller (`FrontWindowLocator` reads
    /// the moving app's own window list entry), never here.
    @objc func activeApplicationChanged(_ notification: Notification) {
        let placement = cardPlacement()
        guard placement.follow == .focus, cards.openCards.contains(where: \.isVisible) else { return }
        cards.reposition(preference: placement)
    }

    /// T1-T3: the card placement preference as this controller reads it on
    /// every follow answer. Detached harness paths (no preferences model,
    /// `SelfTest`) stay at the shipped default, today's behaviour.
    private func cardPlacement() -> CardPreference {
        guard let preferences else { return .standard }
        return MainActor.assumeIsolated { preferences.card }
    }

    /// How a canvas-building turn decides its screens (T6/S8): the ONE
    /// drawing display the choice names, every attached display, or the
    /// pointer's. The board has its own build (`buildBoardCanvases`).
    enum CanvasPlan {
        /// ONE drawing canvas on the display the stored choice resolves. A
        /// mid-session rebuild passes `keeping` — the display the canvas
        /// already covers — so a display change or focus run can never move
        /// the canvas under the owner's hand: it stays while its display
        /// still answers, and only a display that left hands it to the
        /// fallback (the board's S7 rule, mirrored).
        case drawing(keeping: CGDirectDisplayID? = nil)
        /// Every attached display: the consumers that never draw — the one
        /// shot display capture (T1) and the app-window capture, whose
        /// hotkeys pick any display, and the pointer highlight (⌥⇧M), whose
        /// presentation follows the pointer wherever it goes. The drawing
        /// choice never gates their canvases (T1's rule, kept verbatim).
        case everyScreen
        /// ONE canvas on the display under the pointer: the lean ⌘⇧4 area
        /// arm, aimed at the press's display whatever the drawing choice
        /// says — the hotkey picks the display, the choice never gates it
        /// (the same T1 rule).
        case pointerScreen
    }

    /// The drawing overlay's display resolution (T6/S8 — the capture card's
    /// rule in ONE place, `CaptureCardController.resolve` mirrored): a
    /// chosen attached display by its UUID, the Mac's own main display
    /// otherwise, and every unresolvable answer escaping to the main display
    /// like the card's every fallback. `pointer`/`focused` are injected so
    /// the order is pinneable without a window; production reads them
    /// through the same route the card and the toolbar read (`followTarget`,
    /// `FrontWindowLocator`).
    static func resolveDrawingDisplay(
        choice: OverlayDisplay,
        attached: [NSScreen],
        pointer: NSScreen?,
        focused: NSScreen?
    ) -> NSScreen? {
        switch choice {
        case .main:
            return attached.first
        case .chosen(let stored):
            return attached.first { CaptureCardController.uuid(of: $0) == stored } ?? attached.first
        case .focus:
            return focused ?? attached.first ?? pointer
        case .pointer:
            return pointer ?? attached.first
        }
    }

    /// The follow routes the drawing choice's orientation needs: focus reads
    /// the front window's screen through the permission-free window list
    /// (the same route the capture card and the toolbar palette read,
    /// `CaptureCardController.followTarget`), and the pointer the display
    /// the pointer is over. Injected for the tests.
    var pointerDisplayTarget: () -> NSScreen? = { CaptureCardController.followTarget(for: .pointer) }
    var focusedDisplayTarget: () -> NSScreen? = { CaptureCardController.followTarget(for: .focus) }

    /// Resolves the screen the ONE drawing canvas covers. `keeping` is the
    /// display the canvas already covers, passed by a mid-session rebuild:
    /// it keeps that display while it still answers (never a move under the
    /// owner's hand), and only the fallback answers when the display left.
    func drawingScreen(keeping displayID: CGDirectDisplayID?) -> NSScreen? {
        if let displayID, let kept = screen(for: displayID) { return kept }
        return Self.resolveDrawingDisplay(
            choice: state.drawingDisplay,
            attached: NSScreen.screens,
            pointer: pointerDisplayTarget(),
            focused: focusedDisplayTarget()
        )
    }

    private func buildCanvases(plan: CanvasPlan) {
        // The screens this plan covers: ONE display for a drawing session
        // (T6/S8 — "every display" is gone), every attached display for the
        // never-drawing consumers, the pointer's display for the lean area
        // gesture. See `CanvasPlan` for which is which and why.
        let screens: [NSScreen]
        switch plan {
        case .drawing(let kept):
            screens = drawingScreen(keeping: kept).map { [$0] } ?? []
        case .everyScreen:
            screens = NSScreen.screens
        case .pointerScreen:
            screens = (screenUnderPointer() ?? NSScreen.screens.first).map { [$0] } ?? []
        }

        for screen in screens {
            guard let canvas = DisplayCanvas(
                screen: screen,
                state: state,
                onEscape: { [weak self] in self?.deactivate() }
            ) else { continue }

            let displayID = canvas.displayID
            wireHistoryAndSelection(canvas.view, displayID: displayID)
            canvas.view.onCaptureRequest = { [weak self] area in
                self?.capture(displayID: displayID, area: area)
            }
            canvas.view.onCaptureWindowRequest = { [weak self] in
                self?.captureFrontWindow()
            }
            // The live blur path: the view reads its display's latest frame and
            // reports blur interest changes so the frame source starts and
            // stops its timer on its own.
            canvas.view.displayID = displayID
            canvas.view.liveFrameSource = liveFrames
            canvas.view.onBlurMarksChanged = { [weak self] in
                // B6: the blur frames read the same filter the capture runs,
                // so the registry must say what the canvases are before the
                // frame source starts fetching — the canvases stay out of the
                // pixels the blur mark blurs, exactly the contract the whole
                // display capture keeps (one compositing, never two).
                self?.syncGestureWindowRegistry()
                self?.liveFrames.wake()
            }
            // The area drag's frozen frame (S11/T2b slice A): the drag asks
            // for one capture of this display only when no stocked frame
            // exists. The board's canvases ask for the page's own composed
            // content instead (R5) — the wiring call is the same one; the
            // controller decides what the base is.
            canvas.view.onAreaSelectionFrame = { [weak self] in
                self?.captureAreaFreezeFrame(displayID: displayID, landing: .drag)
            }
            // S11/T2b slice B: a display canvas remembers its confirmed
            // areas — the board's never do (its view space moves with the
            // page's pan and zoom).
            canvas.view.isAreaCaptureCanvas = true
            // The source of the stocked frame (S11/T2b follow-up): captured
            // when the canvas is built and again after each capture, so the
            // frame exists before ⇧S is ever pressed. Board canvases stock
            // nothing either.
            canvas.view.onAreaSelectionStockFrame = { [weak self] in
                self?.captureAreaFreezeFrame(displayID: displayID, landing: .stock)
            }
            canvases[displayID] = canvas
        }

        // The F1 lesson (and the board's S6 remap, mirrored): the drawing
        // entries are keyed by display id, so a canvas that moved — a chosen
        // display that left handed it to the fallback display at a mid-session
        // rebuild — remaps its entries onto the display it now covers instead
        // of stranding them under a display the canvas no longer answers. A
        // fresh session start resolves here with a nil `keeping` and does not
        // remap: its restore reads the one shared drawing, whatever display
        // the canvas covers.
        if case let .drawing(kept) = plan, let kept, let displayID = canvases.keys.first,
            kept != displayID {
            remapOverlayHistory(from: kept, to: displayID)
        }
    }

    /// Moves the drawing history's entries and page records onto the display
    /// id the one drawing canvas now covers (T6/S8, the board's `remap
    /// BoardHistory` mirrored): the entries' strokes travel in the display's
    /// stored session, so only the key changes; routing by the old id could
    /// never find the canvas again once the canvas answers another display.
    /// Internal so the tests can drive the real rerouting without hardware
    /// changes.
    func remapOverlayHistory(from old: CGDirectDisplayID, to new: CGDirectDisplayID) {
        guard old != new else { return }
        historyOrder = historyOrder.map { $0.remappingDisplay(from: old, to: new) }
        redoOrder = redoOrder.map { $0.remappingDisplay(from: old, to: new) }
        guard pageOfMark.contains(where: { $0.key.displayID == old }) else { return }
        var remapped: [MarkLocation: Int] = [:]
        for (location, page) in pageOfMark {
            let key = location.displayID == old
                ? MarkLocation(displayID: new, strokeID: location.strokeID)
                : location
            remapped[key] = page
        }
        pageOfMark = remapped
    }

    /// One wiring for the global history and the single-selection rule, shared
    /// by the overlay and the board canvases: both draw marks, both transform
    /// them, and both report against the same cross-display history.
    private func wireHistoryAndSelection(_ view: OverlayView, displayID: CGDirectDisplayID) {
        view.onCommit = { [weak self] stroke in
            guard let self else { return }
            // Board marks record the page they were committed on. The record
            // is what lets a page deletion (or a hard clear) retire the
            // entry even when the mark is no longer live — already inside
            // the page's cleared journal batch, where no live snapshot
            // can see it. Overlay marks record nothing (there are no pages).
            if let page = view.historyPage {
                self.pageOfMark[MarkLocation(displayID: displayID, strokeID: stroke.id)] = page
            }
            historyOrder.append(.mark(displayID: displayID, strokeID: stroke.id))
            redoOrder.removeAll()
        }
        view.onTransform = { [weak self] stroke in
            guard let self else { return }
            // A transform is a history entry like a draw, in real order; the
            // session forked its own redo journal, so the global one forks too.
            // The entry carries the page the move happened on (nil on the
            // overlay), so the undo reaches that page's journal.
            if let page = view.historyPage {
                self.pageOfMark[MarkLocation(displayID: displayID, strokeID: stroke.id)] = page
            }
            historyOrder.append(.mark(displayID: displayID, strokeID: stroke.id))
            redoOrder.removeAll()
        }
        view.onBatchTransform = { [weak self, weak view] strokes in
            guard let self, let view else { return }
            // The group move (T6b/S8) is ONE global-history entry: ⌘Z pops it
            // and the owning view's batch journal restores every mark, ⇧⌘Z
            // moves them all again. The session forked its redo journal too.
            // The entry carries the page the move happened on (nil on the
            // overlay), so the undo reaches that page's journal.
            historyOrder.append(.batchMove(displayID: displayID, page: view.historyPage))
            redoOrder.removeAll()
        }
        view.onDelete = { [weak self] id in
            guard let self else { return }
            // Deleting is its own undo: the mark's entries leave the history
            // and it waits for redo, exactly like a Command-Z left it.
            historyOrder.removeAll { $0.namesErasedMark(displayID: displayID, erasedIDs: [id]) }
            redoOrder.removeAll { $0.namesErasedMark(displayID: displayID, erasedIDs: [id]) }
            redoOrder.append(.mark(displayID: displayID, strokeID: id))
            // The mark's page record goes with the retired entries (the redo
            // entry besides is a re-add the redo journal answers by id).
            self.pageOfMark.removeValue(forKey: MarkLocation(displayID: displayID, strokeID: id))
        }
        // Board only: the image layer exists on a whiteboard page. One step per
        // edit, on the same stream the marks use, carrying the page it happened
        // on (L8) — and an edit that changed nothing is no step.
        if let boardView = view as? WhiteboardView {
            boardView.onBoardImageEdited = { [weak self] before, after, page in
                guard let self, before != after else { return }
                // T7/S10 (the FIX pass): EVERY path that puts a capture-sourced
                // layer on a page — a drag off a card or a history row, a ⌘V
                // paste, a history pick — funnels through the one
                // `WhiteboardView.pasteImage` that reports here, while only two
                // of those doors reconciled on their own. A capture-history name
                // the page just gained is pinned NOW, not at the next save or the
                // next capture: with the history at its cap, the entry an
                // unpinned layer names is the next eviction, and an eviction
                // deletes the very pixels the layer lives on.
                // The other direction needs nothing here: a reconcile is a
                // REPLACE computed from the current board, so a layer's move or
                // resize, and a later save or capture, all shrink the pin set
                // back the same way.
                if after.contains(where: { image in
                    guard case let .captureHistory(fileName) = image.source else { return false }
                    return !before.contains { $0.source == image.source }
                }) {
                    reconcileBoardPins()
                }
                // The step carries the page's whole stack on both sides, so
                // ⌘Z and ⇧⌘Z restore every layer at once (S6).
                historyOrder.append(
                    .boardImage(displayID: displayID, page: page, before: before, after: after)
                )
                redoOrder.removeAll()
            }
            // Board only: the page's stacking order (T3/S1). ONE arrange
            // action is ONE step of the same stream the marks and the image
            // edits use (S5), and an arrange that changed nothing is no step.
            // The whole order rides on both sides, so a popped entry restores
            // it exactly (the view's restore is the model's public seam).
            boardView.onBoardOrderChanged = { [weak self] before, after, page in
                guard let self, before != after else { return }
                historyOrder.append(
                    .boardOrder(displayID: displayID, page: page, before: before, after: after)
                )
                redoOrder.removeAll()
            }
            // Board only: the MIXED move (T3/S3+S4) — marks and captures
            // together, ONE step. The captures' whole stack rides both sides
            // like `boardImage`'s, so a pop restores every placement, and the
            // marks' repositioning rides the page's batch journal the undo
            // applies beside the stack restore.
            boardView.onBoardMixedMove = { [weak self] before, after, page in
                guard let self, before != after else { return }
                historyOrder.append(
                    .boardMove(displayID: displayID, page: page, beforeImages: before, afterImages: after)
                )
                redoOrder.removeAll()
            }
        }
        view.onClearMarks = { [weak self, weak view] in
            guard let self, let view else { return }
            // Escape with nothing selected (T4/S5): this display's marks (the
            // current whiteboard page in board mode) are cleared and drawing
            // keeps going there, and the clear enters the global history as
            // ONE undoable step — Command-Z restores everything it removed,
            // Shift-Command-Z clears it again. A clear is an edit like the
            // eraser, so the redo history forks; an empty layer is a no-op
            // that adds no history step.
            guard view.clearForUndo() else { return }
            // The entry carries the page the clear happened on (the view's
            // current page, nil on the plain overlay), so the popped entry
            // reaches that page's session whatever page is presented then.
            historyOrder.append(.clear(displayID: displayID, page: view.historyPage))
            redoOrder.removeAll()
        }
        view.onErase = { [weak self] ids in
            guard let self else { return }
            let erased = Set(ids)
            historyOrder.removeAll { $0.namesErasedMark(displayID: displayID, erasedIDs: erased) }
            redoOrder.removeAll { $0.namesErasedMark(displayID: displayID, erasedIDs: erased) }
            // The erased marks' page records go with their retired entries.
            for id in erased {
                self.pageOfMark.removeValue(forKey: MarkLocation(displayID: displayID, strokeID: id))
            }
        }
        view.onUndo = { [weak self] in self?.undo() }
        view.onRedo = { [weak self] in self?.redo() }
        view.onSelectionChanged = { [weak self] id in
            guard let self else { return }
            // One selection per app: every other display gives its own up.
            for canvas in self.activeCanvases.values where canvas.displayID != displayID {
                canvas.view.clearSelection()
            }
        }
    }

    /// B11: the sweep ONE capture operation owns — the canvas stocks armed in
    /// one go (a drawing mode's activation, the lean ⌘⇧4 arm, a post-change
    /// rebuild) run over ONE shareable-content snapshot, so arming N displays
    /// pays ONE enumeration, not one per canvas. `keepsForGestureSession` (
    /// the lean ⌘⇧4 press) keeps the operation for the whole gesture — the
    /// drag's ask and the capture it delivers — so its result reuses the
    /// pixels the arm already captured (B11) instead of photographing the
    /// same display again; a drawing session's arm is not one gesture, there
    /// the operation ends with the sweep.
    private func armCanvasesStocks(keepsForGestureSession: Bool) {
        // B6: the stock's pixels are later reused as the area drag's frozen
        // base — synced HERE too, so the canvases being armed never photograph
        // their own chrome (lines included) in the frame the loupe magnifies.
        syncGestureWindowRegistry()
        let operation = captureService.beginCaptureOperation()
        if keepsForGestureSession {
            areaStockOperation = operation
        }
        for canvas in canvases.values {
            canvas.view.stockAreaFrame()
        }
        // A drawing session's stock sweep is over once it is asked: every
        // later drag ask, restock and capture opens its own operation, so
        // those pixels are always the pixels of the moment they are asked.
        if !keepsForGestureSession {
            areaStockOperation = nil
        }
    }

    private func tearDownCanvases() {
        for canvas in canvases.values { canvas.panel.orderOut(nil) }
        canvases.removeAll()
        liveFrames.stop()
        // B6: the gesture's panels are gone — the registry must say so, or a
        // later capture keeps excluding numbers whose windows are finished
        // (the window server can reuse a number for a content window).
        syncGestureWindowRegistry()
    }

    /// B6: the gesture-surface window numbers the capture service excludes,
    /// synced from the app's live window list. Run on the main thread, at
    /// every capture seam (the pixels are asked for right after) and at every
    /// gesture lifecycle change — so the rule "everything of Stare rides in
    /// EXCEPT the overlay that IS the gesture in progress" is fresh exactly
    /// when it is read, never a stale snapshot: the sweep re-derives the
    /// numbers every time, so a number the window server reuses for a
    /// content window can never inherit a previous gesture's exclusion.
    /// It covers the drawing overlays' panels and the board's (both the
    /// `OverlayWindow` canvases keep), and the pickers and the
    /// text-recognition surface and its pill at the seams that run under
    /// them — the display picker's own pixels stay out of the capture its
    /// click runs (the panels are up at that moment), and no later capture
    /// inherits their exclusion because the next entry re-syncs from the
    /// live list.
    private func syncGestureWindowRegistry() {
        ScreenContent.setGestureWindowNumbers(
            ScreenContent.gestureWindowNumbers(in: NSApp.windows)
        )
    }

    /// Orders out the board's one canvas and builds it again. Display-
    /// parameter changes land here. With the scope retired (S4), the board
    /// always covers ONE display: the one it is already on while that display
    /// still exists (a rebuild keeps it, L3), the main display after the one
    /// it sat on vanished (S7, same state, same current page — the pages are
    /// the one shared board), the pointer's display on a fresh open (S1).
    private func rebuildBoardCanvases() {
        // The display the board sits on NOW decides where it rebuilds: the
        // canvases are ordered out below, so this is the last moment their id
        // is known.
        let keeping = boardCanvases.keys.first
        for canvas in boardCanvases.values { canvas.panel.orderOut(nil) }
        boardCanvases.removeAll()
        buildBoardCanvases(keeping: keeping)
        for canvas in boardCanvases.values {
            canvas.view.syncPreferences()
            canvas.panel.orderFrontRegardless()
            canvas.panel.makeFirstResponder(canvas.view)
        }
        boardCanvasUnderPointer()?.panel.makeKey()
        syncBoardIndicator()
        Diag.log("board rebuild displays=\(boardCanvases.count)")
    }

    /// The screen the board's canvas covers. `keeping` is the display the board
    /// already sits on, passed by a rebuild: it keeps that display while it
    /// still answers, and only a display that left the layout hands the board
    /// to the main screen (S7 — moved, never closed, same state and page).
    /// Without `keeping` the board is opening: the calling display is the one
    /// under the pointer (S1, L3), never NSScreen.main, which is whatever
    /// display the key window happens to be on — another app's, usually.
    private func boardScreen(keeping displayID: CGDirectDisplayID?) -> NSScreen? {
        guard let displayID else { return screenUnderPointer() ?? NSScreen.main }
        if let kept = NSScreen.screens.first(where: { DisplayCanvas.displayID(of: $0) == displayID }) {
            return kept
        }
        return NSScreen.main ?? NSScreen.screens.first
    }
    // MARK: - Board canvases

    /// The archive key a legacy per-display board was adopted from (S3), so the
    /// save can drop that one entry once its pages live under the stable key.
    /// Nil while the stable entry answered, and for a board that started fresh.
    private var adoptedBoardKey: String?

    /// The legacy board the boot archive carries for the FIRST-READ adoption
    /// (T7/S10): the old stable key's entry first, else this display's
    /// per-display entry, else the smallest key in string order — the same
    /// preference order `board(for:)` has always used. nil when the archive
    /// holds none (or is from an earlier boot, which reads as none). This
    /// NEVER answers the durable home; it is read only while no durable board
    /// exists yet.
    private func legacyArchiveBoard(for displayID: CGDirectDisplayID? = nil) -> (board: PersistedBoard, key: String)? {
        guard let archive = sessionStore?.load(), !archive.boards.isEmpty else { return nil }
        if let stable = archive.boards[SessionArchive.boardStorageKey] {
            return (stable, SessionArchive.boardStorageKey)
        }
        if let displayID, let mine = archive.boards[String(displayID)] {
            return (mine, String(displayID))
        }
        guard let smallest = archive.boards.keys.sorted().first,
            let board = archive.boards[smallest]
        else { return nil }
        return (board, smallest)
    }

    /// The ONE board's shared pages (S2). The first ask builds and restores
    /// them; every display that asks for the board afterwards gets the same
    /// instance — and since exactly one canvas is ever built (S1), the board
    /// carries its pages across a close and a reopen from any display.
    private func board(for displayID: CGDirectDisplayID) -> WhiteboardPages {
        if let existing = boardPages { return existing }
        // A fresh board starts from the persisted whiteboard defaults: the
        // background is the user's, and the extra pages are created the same way
        // the toolbar's › does, so each one inherits that background.
        // The System choice (T13/S8) is resolved at board-open time, from the
        // app's effective appearance; the board is cached until it closes, so a
        // system theme change later never repaints an already open board — it
        // applies to the next board. The border lives in the same blob's
        // defaults and is read while the board is open.
        let defaults = whiteboardDefaults()
        let background = defaults.resolvedBackground(isDarkAppearance: isDarkAppearance())
        // T7/S10 — the stored board, from ONE home at a time:
        //   1. the DURABLE key first: whatever an earlier run left there —
        //      this boot or any previous one (this is the key a machine
        //      restart restores from now); and
        //   2. while NO durable board exists yet, the OLD boot archive's
        //      ONCE: the stable key's entry if an old build wrote it, else
        //      this display's per-display entry, else the smallest key in
        //      string order (deterministic, so the same board is adopted on
        //      every launch). The adopted entry is recorded in
        //      `adoptedBoardKey` — its archive row is set down at the next
        //      save — and the restored pages are COPIED into the durable
        //      home on this very open: pages, marks, backgrounds, pan, zoom,
        //      image records and order, nothing lost. From then on the
        //      durable home answers first and the archive is never visited
        //      for it again; the unread legacy entries stay archived whole,
        //      because a save is not the place to destroy work nobody asked
        //      to lose ("two boards worth of names" never pile up either
        //      way: the durable home is the only reader these pins ever
        //      render).
        // Only a board that is not already in memory restores; a live board
        // keeps being authoritative.
        let durableBoard: PersistedBoard? = {
            guard sessionPersistenceEnabled, let boardStore else { return nil }
            return boardStore.load()
        }()
        let legacy: (board: PersistedBoard, key: String)? = durableBoard == nil
            ? legacyArchiveBoard(for: displayID)
            : nil
        if let adopted = legacy {
            adoptedBoardKey = adopted.key
        }
        let stored: PersistedBoard? = durableBoard ?? legacy?.board
        let fresh = stored.flatMap {
            // The resolver runs inside the restore, BEFORE the first canvas
            // exists — the view paints layers by id at draw time, so the
            // first frame already carries the captures (L4).
            WhiteboardPages(
                restoring: $0, fallbackBackground: background,
                resolvingImage: { source in self.boardImagePixels(for: source) })
        } ?? WhiteboardPages(background: background)
        if stored == nil {
            for _ in 1..<max(defaults.pagesOnOpen, 1) {
                _ = fresh.selectNext()
            }
        }
        boardPages = fresh
        if legacy != nil {
            // The adoption is committed NOW, not at the next save: the durable
            // home holds the adopted board from its very first open, so a
            // quit or a crash right after cannot re-run the adoption (the
            // archive's row, still standing, is simply shadowed forever). The
            // form written is the restored board's own re-save — a layer its
            // pixels could not resolve is already out of the records, exactly
            // what a later save would persist.
            boardStore?.save(fresh.persistedBoard())
        }
        if stored != nil {
            // T7/S10: the pins are reconciled against the board that actually
            // came back — a layer whose pixels are missing is NOT pinned, so
            // its capture, if the store still holds it, goes back to the
            // normal rule instead of being pinned forever.
            reconcileBoardPins()
        }
        return fresh
    }

    /// Builds the board's ONE canvas, on the display it was called from (S1):
    /// the screen `boardScreen` answers — the pointer's display at the moment
    /// the board opens, the display it already sits on when a rebuild keeps it.
    /// No other display is dimmed or covered by a board canvas.
    private func buildBoardCanvases(keeping kept: CGDirectDisplayID? = nil) {
        guard let screen = boardScreen(keeping: kept),
            let displayID = DisplayCanvas.displayID(of: screen),
            let canvas = DisplayCanvas(
                screen: screen,
                state: state,
                onEscape: { [weak self] in self?.closeBoard() },
                board: board(for: displayID)
            )
        else { return }

        wireHistoryAndSelection(canvas.view, displayID: displayID)
        canvas.view.onCaptureRequest = { [weak self] area in
            self?.capture(displayID: displayID, area: area)
        }
        // R5/T3: the board's area drag freezes on the page's own content
        // through the SAME freeze ask and lifecycle the display canvases
        // keep — one chrome system everywhere — served by the controller
        // as a composition of the page (no Screen Recording, no stale
        // stock: the page cannot change while the drag owns the pointer).
        canvas.view.onAreaSelectionFrame = { [weak self] in
            self?.captureAreaFreezeFrame(displayID: displayID, landing: .drag)
        }
        // S1: nothing on the board asks for frames or Screen Recording —
        // a board canvas never gets a live frame source or a display id;
        // its blur diffs the board's own content.
        canvas.boardView?.onPageChanged = { [weak self] in
            self?.syncBoardIndicator()
        }
        // Structural page changes (⌘⌫ delete, ⌥← ⌥→ reorder) also feed
        // the global history: page-carrying entries follow their pages
        // instead of sliding onto a neighbour's index.
        canvas.boardView?.onPageStructureChanged = { [weak self] mapping in
            self?.remapHistoryPages(displayID: displayID, mapping: mapping)
        }
        // S6: entries recorded while the board sat on another display follow
        // the board onto the display it now covers — undo and redo keep
        // resolving the canvas they route to.
        remapBoardHistory(to: displayID)
        boardCanvases = [displayID: canvas]
        // B6: the board's panels are the gesture chrome while the board holds
        // the screen — and the registry must never hold numbers for panels
        // just replaced (the number can be reused by the window server).
        syncGestureWindowRegistry()
    }

    /// Moves the board's history entries and page records onto the display id
    /// its canvas now covers (S6). The shared pages keep the same stroke ids,
    /// so only the display key changes; routing by the old id could never
    /// find a canvas again once the board sits elsewhere. Drawing entries
    /// keyed under the same old display move too but can never apply — the
    /// owning view's session guard skips them, exactly the staleness case
    /// the undo loop was already built to walk past.
    private func remapBoardHistory(to displayID: CGDirectDisplayID) {
        defer { boardHistoryDisplay = displayID }
        guard let old = boardHistoryDisplay, old != displayID else { return }
        historyOrder = historyOrder.map { $0.remappingDisplay(from: old, to: displayID) }
        redoOrder = redoOrder.map { $0.remappingDisplay(from: old, to: displayID) }
        guard pageOfMark.contains(where: { $0.key.displayID == old }) else { return }
        var remapped: [MarkLocation: Int] = [:]
        for (location, page) in pageOfMark {
            let key = location.displayID == old
                ? MarkLocation(displayID: displayID, strokeID: location.strokeID)
                : location
            remapped[key] = page
        }
        pageOfMark = remapped
    }

    /// Keeps one display's entries on the pages they name through a
    /// structural page change (⌘⌫ delete, ⌥← ⌥→ reorder): the surviving
    /// page-carrying entries follow their pages, and everything that named
    /// the deleted page leaves the history safely — undo and redo skip it
    /// instead of landing on another page's slot (T4/S5, T6b/S8). The page's
    /// mark entries leave with it too: the page record knows the page each
    /// mark entry came from, so the marks that live on only inside the
    /// page's cleared journal batch — invisible to a live-stroke snapshot —
    /// are retired the same way their clear entry is; never pruned before,
    /// they would linger until a pop loop wasted a step refusing each one.
    private func remapHistoryPages(displayID: CGDirectDisplayID, mapping: (Int) -> Int?) {
        historyOrder = historyOrder.compactMap {
            $0.remappingPage(displayID: displayID, mapping: mapping)
        }
        redoOrder = redoOrder.compactMap {
            $0.remappingPage(displayID: displayID, mapping: mapping)
        }
        // The record follows the same mapping: pages that survive slide with
        // it, and the ids whose page vanished name the deleted page — those
        // entries retire with the page, in either order.
        var deletedIDs = Set<UUID>()
        var remapped: [MarkLocation: Int] = [:]
        for (location, page) in pageOfMark {
            if location.displayID != displayID {
                remapped[location] = page
            } else if let moved = mapping(page) {
                remapped[location] = moved
            } else {
                deletedIDs.insert(location.strokeID)
            }
        }
        pageOfMark = remapped
        guard !deletedIDs.isEmpty else { return }
        historyOrder.removeAll { self.namesMark($0, ofDisplay: displayID, in: deletedIDs) }
        redoOrder.removeAll { self.namesMark($0, ofDisplay: displayID, in: deletedIDs) }
    }

    /// The toolbar's ‹ › indicator follows the one board's pages: there is
    /// exactly one page set for the whole app (S2), so the display the
    /// pointer sits on no longer decides which pages are shown.
    private func syncBoardIndicator() {
        guard let board = boardPages, !boardCanvases.isEmpty else {
            state.whiteboardPage = nil
            return
        }
        state.whiteboardPage = (current: board.currentIndex + 1, total: board.count)
    }

    private func boardCanvasUnderPointer() -> DisplayCanvas? {
        let location = NSEvent.mouseLocation
        if let canvas = boardCanvases.values.first(where: { $0.panel.frame.contains(location) }) {
            return canvas
        }
        return boardCanvases.values.first
    }

    /// The toolbar's clear only erases the page under the pointer: the other
    /// pages and their marks stay untouched.
    private func clearCurrentBoardPage() {
        guard let canvas = boardCanvasUnderPointer() else { return }
        // Same page-scoped purge as `clearAll`'s board branch: only the
        // presented page's entries die, the other pages keep their steps.
        let clearedPage = canvas.view.historyPage
        let ids = Set(canvas.view.session.strokes.map(\.id))
        historyOrder.removeAll {
            $0.isWipedByHardClear(displayID: canvas.displayID, clearedIDs: ids, onPage: clearedPage)
        }
        redoOrder.removeAll {
            $0.isWipedByHardClear(displayID: canvas.displayID, clearedIDs: ids, onPage: clearedPage)
        }
        retireMarkEntries(ofDisplay: canvas.displayID, onPage: clearedPage)
        canvas.clear()
    }

    private func screenUnderPointer() -> NSScreen? {
        let location = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(location) }
    }

    private func canvasUnderPointer() -> DisplayCanvas? {
        let location = NSEvent.mouseLocation
        if let canvas = canvases.values.first(where: { $0.panel.frame.contains(location) }) {
            return canvas
        }
        return canvases.values.first
    }

    // MARK: - Toolbar

    private func showToolbar() {
        // The board's palette carries the page controls and Done closes the
        // board, so the panel is rebuilt when the mode changes. B3/F1: the mode
        // is the OWNER's — with a capture running over an open board the palette
        // is the drawing one, so the board's bin (which deletes a page with no
        // undo) and its Done never sit under the user's cursor mid-capture.
        let ownsBoard = OverlayOwner.owner(isActive: isActive, isBoardActive: isBoardActive).showsBoardPalette
        let mode = ownsBoard ? "board" : "draw"
        if toolbarMode != mode {
            toolbar?.orderOut(nil)
            toolbar = nil
            toolbarMode = mode
        }
        // B3/F1: the page indicator is the BOARD palette's, and it goes with it.
        // While the capture owns the palette the indicator is cleared, and the
        // board's own palette gets it back from the model when it returns.
        if ownsBoard {
            syncBoardIndicator()
        } else {
            state.whiteboardPage = nil
        }
        let toolbar = toolbar ?? (ownsBoard
            ? ToolbarPanel(
                state: state,
                onUndo: { [weak self] in self?.undo() },
                onRedo: { [weak self] in self?.redo() },
                onClear: { [weak self] in self?.clearCurrentBoardPage() },
                onDone: { [weak self] in self?.closeBoard() },
                onPreviousPage: { [weak self] in
                    self?.boardCanvasUnderPointer()?.boardView?.selectPreviousPage()
                },
                onNextPage: { [weak self] in
                    self?.boardCanvasUnderPointer()?.boardView?.selectNextPage()
                },
                // The board bar alone carries the delete affordance; the
                // drawing bar is built without it (nil hides the button).
                onDeletePage: { [weak self] in
                    self?.boardCanvasUnderPointer()?.boardView?.deleteCurrentPage()
                },
                onOverflowToggle: { [weak self] in self?.toggleOverflowPanel() }
            )
            : ToolbarPanel(
                state: state,
                onUndo: { [weak self] in self?.undo() },
                onRedo: { [weak self] in self?.redo() },
                onClear: { [weak self] in self?.clearAll() },
                onDone: { [weak self] in self?.deactivate() },
                onOverflowToggle: { [weak self] in self?.toggleOverflowPanel() }
            ))
        self.toolbar = toolbar
        // S9 (T6): the palette follows the ONE display the mode's canvas
        // covers — the drawing display, whatever the stored choice says and
        // wherever the pointer happened to drift — so the "Palette opens"
        // placement has no meaning and its row is retired. A canvas that is
        // not live (which happens only in detached test harnesses) keeps the
        // panel's own pointer fallback.
        toolbar.positionNearDisplay(activeCanvases.values.first.flatMap { canvas in
            canvas.panel.screen ?? screen(for: canvas.displayID)
        })
        toolbar.orderFrontRegardless()
        // The bar's cursor monitor needs the move events the panel receives;
        // panels do not accept them by default (the overlay window opts in
        // itself for the same reason).
        toolbar.acceptsMouseMovedEvents = true
        installToolbarCursorMonitor()
    }

    /// Watches the pointer while the bar is on screen (T6/S6): every move,
    /// entry or cursor-update the panel receives re-answers the bar's cursor
    /// through `ToolbarGripperView.barCursor` — the hand pair over the
    /// gripper, the arrow over the rest of the bar, the tool cursor untouched
    /// everywhere off the bar. Re-answering on every event (not only on rect
    /// crossings) is what keeps a hover over the bar from ever showing the
    /// active tool's drawing cursor.
    private func installToolbarCursorMonitor() {
        guard toolbarCursorMonitor == nil else { return }
        toolbarCursorMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.mouseMoved, .mouseEntered, .cursorUpdate]
        ) { [weak self] event in
            guard let self, let toolbar = self.toolbar, event.window === toolbar else { return event }
            ToolbarGripperView.barCursor(at: event.locationInWindow, in: toolbar).set()
            return event
        }
    }

    /// Stops watching when the bar goes away (T6/S6): the monitor must not
    /// outlive the panel, and whatever sits under the bar re-asserts its own
    /// cursor on its first pointer event — the same hand-off the gripper's
    /// abandoned drag uses.
    private func removeToolbarCursorMonitor() {
        if let monitor = toolbarCursorMonitor { NSEvent.removeMonitor(monitor) }
        toolbarCursorMonitor = nil
    }

    /// Which pointer events must be dropped while the pointer is over a card: the
    /// canvas re-asserts its cursor on the move as well as on the cursor update,
    /// so only swallowing both keeps the arrow (B9).
    static func swallowsPointerEvent(_ type: NSEvent.EventType, overCard: Bool) -> Bool {
        overCard && (type == .cursorUpdate || type == .mouseMoved)
    }

    /// Whether an event came from one of the cards, which are windows of ours.
    /// A move with no window at all is not a card's — it takes the same path as
    /// a canvas move, so the swallow keeps holding for synthesized events.
    static func isCardWindow(_ window: NSWindow?, cards: [CaptureCard]) -> Bool {
        guard let window else { return false }
        return cards.contains { $0 === window }
    }

    /// The B9 probe, off unless asked for: `STARE_CURSOR_PROBE=1` logs what the
    /// monitor saw and decided while the pointer is over a card. Two blind passes
    /// at this cursor were enough; the next one reads instead of guessing.
    static let cursorProbeEnabled = ProcessInfo.processInfo.environment["STARE_CURSOR_PROBE"] == "1"

    /// Whether the pointer over a capture card keeps the arrow, in either live
    /// mode: the overlay sets its own crosshair and the board sets its tool
    /// cursor, and over a card neither may win (B9). `openBoard` sets
    /// `isBoardActive` and never `isActive`, which is why both modes count —
    /// the board was the one that stayed wrong longest.
    ///
    /// Takes the pointer and the frames so a test can ask the question:
    /// `NSEvent.mouseLocation` is not something a test can move.
    func cursorSkipsTheCard(at pointer: CGPoint, cardFrames: [CGRect]) -> Bool {
        guard isActive || isBoardActive else { return false }
        return CardCursor.isOverCard(pointer, cardFrames: cardFrames)
    }

    /// Watches the pointer for the capture cards (B9). The drawing layer sets
    /// one crosshair for a whole display, so a card's own tracking area never
    /// wins against it; re-answering the arrow on every event is what the bar's
    /// monitor already does for its own cursor. `CardCursor` owns the rule and
    /// this monitor only feeds it the pointer and the visible card frames.
    private func installCardCursorMonitor() {
        guard cardCursorMonitor == nil else { return }
        cardCursorMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.mouseMoved, .mouseEntered, .cursorUpdate]
        ) { [weak self] event in
            guard let self else { return event }
            let overCard = self.cursorSkipsTheCard(
                at: NSEvent.mouseLocation, cardFrames: self.cards.visibleCardFrames
            )
            guard overCard else { return event }
            // A move that already belongs to a card window stays where it is: the
            // card's own hover is a consumer of moves too. What is dropped is the
            // move that would land on the canvas *because* the card does not take
            // mouse-moved events, which is the one that re-asserts the tool cursor.
            let fromACard = Self.isCardWindow(event.window, cards: self.cards.openCards)
            if Self.cursorProbeEnabled {
                Diag.log(
                    "card cursor type=\(event.type.rawValue) swallow=\(!fromACard && Self.swallowsPointerEvent(event.type, overCard: true)) window=\(fromACard ? "card" : "other")"
                )
            }
            guard !fromACard else { return event }
            NSCursor.arrow.set()
            // Both the move and the cursor update have to be dropped: the canvas
            // re-asserts its tool cursor on either, and dropping only the update
            // is why the board kept the tool cursor after the overlay gave way.
            // A move over a card belongs to the card anyway — it is a window of
            // ours sitting on top of that stretch of canvas.
            return Self.swallowsPointerEvent(event.type, overCard: true) ? nil : event
        }
    }

    private func removeCardCursorMonitor() {
        if let monitor = cardCursorMonitor { NSEvent.removeMonitor(monitor) }
        cardCursorMonitor = nil
    }

    private(set) var toolbarMode: String?

    /// Read by the route tests (S7/T7): whether a drawing-mode toolbar panel
    /// is on screen right now. The ⌘⇧4 lean arm never builds one; drawing
    /// mode does — the regression tests read it through the same question.
    var isToolbarShowing: Bool { toolbar?.isVisible == true }

    private func hideToolbar() {
        removeToolbarCursorMonitor()
        hideOverflowPanel()
        toolbar?.orderOut(nil)
    }

    /// Opens the hidden tools beside the bar, or closes them if they are already
    /// there (T6). The panel is rebuilt each time it opens, so it always shows
    /// the layout as it is now and lands where the bar currently sits; it never
    /// outlives the bar or the mode.
    private func toggleOverflowPanel() {
        if overflowPanel?.isVisible == true {
            hideOverflowPanel()
            return
        }
        guard let toolbar, let screen = toolbar.screen ?? NSScreen.main else { return }
        hideOverflowPanel()
        let panel = ToolbarOverflowPanel(
            state: state,
            hidden: state.toolbarTools.hiddenTools,
            vertical: state.toolbarOrientation == .vertical,
            onPick: { [weak self] tool in
                self?.state.select(tool)
                self?.hideOverflowPanel()
                // toolbar-style-strip L8: picking a styled tool here opens
                // its strip at the ⁞, waiting for the pointer to arrive.
                self?.state.revealStyleStrip(for: tool, pointerOnAnchor: false)
            }
        )
        panel.place(
            beside: toolbar.frame,
            border: state.toolbarBorder.docked(for: state.toolbarOrientation),
            screen: screen,
            anchor: toolbar.overflowButtonScreenCentre()
        )
        overflowPanel = panel
        // toolbar-style-strip A2: the style strip opens on the same side, so
        // it steps aside while the extras are open.
        toolbar.isStyleStripSuppressed = true
        panel.orderFrontRegardless()
        installOverflowDismissMonitor()
    }

    private func hideOverflowPanel() {
        removeOverflowDismissMonitor()
        overflowPanel?.orderOut(nil)
        overflowPanel = nil
        toolbar?.isStyleStripSuppressed = false
    }

    /// Whether an event that arrived at `point` (in `window`'s own coordinates,
    /// origin bottom-left; nil whenever the event carries no pointer position —
    /// a key, say) closes the extras panel. The old rule was "any window but the
    /// panel's own", and it closed the panel on the press over the more button
    /// itself: the monitor hid the panel first, then the button's own toggle saw
    /// a closed panel and reopened it, so the owner's second press could never
    /// close it (S12/L31). The fix lives here, in the pure rule: a press inside
    /// the more button's frame in the bar's own window does not close — that
    /// button's toggle owns the open state, one press opens, the next closes.
    /// `moreButtonFrame` is the frame `ToolbarPanel` already reports for the
    /// panel's placement, flipped into the same window coordinates. An unknown
    /// frame (nil — no first layout pass yet) or a foreign window falls back to
    /// the old rule and closes. Pure, so the rule is pinned without a live
    /// event stream.
    static func closesOverflow(
        forEventAt point: CGPoint?,
        in window: NSWindow?,
        panel: NSWindow?,
        moreButtonFrame: (window: NSWindow, frame: CGRect)? = nil
    ) -> Bool {
        guard let panel else { return false }
        if window === panel { return false }
        if let moreButtonFrame, window === moreButtonFrame.window,
           let point, moreButtonFrame.frame.contains(point) {
            return false
        }
        return true
    }

    private func installOverflowDismissMonitor() {
        guard overflowDismissMonitor == nil else { return }
        overflowDismissMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown, .scrollWheel]
        ) { [weak self] event in
            guard let self else { return event }
            // A key event carries no pointer position, so it can never name a
            // press inside the more button; every other matched event does.
            let pressPoint = event.type == .keyDown ? nil : event.locationInWindow
            let moreButton: (window: NSWindow, frame: CGRect)? = self.toolbar.flatMap { toolbar in
                toolbar.overflowButtonWindowFrame().map { (toolbar, $0) }
            }
            if Self.closesOverflow(
                forEventAt: pressPoint,
                in: event.window,
                panel: self.overflowPanel,
                moreButtonFrame: moreButton
            ) {
                self.hideOverflowPanel()
            }
            return event
        }
        // Another app taking over closes it too: the panel is not a thing that
        // waits in the background.
        appResignedObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.hideOverflowPanel() }
        }
    }

    private func removeOverflowDismissMonitor() {
        if let monitor = overflowDismissMonitor { NSEvent.removeMonitor(monitor) }
        overflowDismissMonitor = nil
        if let observer = appResignedObserver { NotificationCenter.default.removeObserver(observer) }
        appResignedObserver = nil
    }
}

/// One display's overlay or whiteboard panel and its marks.
final class DisplayCanvas {
    let displayID: CGDirectDisplayID
    let panel: OverlayWindow
    let view: OverlayView

    init?(screen: NSScreen, state: EditorState, onEscape: @escaping () -> Void, board: WhiteboardPages? = nil) {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        guard let number = screen.deviceDescription[key] as? NSNumber else { return nil }

        displayID = CGDirectDisplayID(number.uint32Value)
        panel = OverlayWindow(screen: screen, opaqueBoard: board != nil)
        view = board.map {
            WhiteboardView(frame: CGRect(origin: .zero, size: screen.frame.size), state: state, board: $0, onEscape: onEscape)
        } ?? OverlayView(frame: CGRect(origin: .zero, size: screen.frame.size), state: state, onEscape: onEscape)
        panel.contentView = view
    }

    static func displayID(of screen: NSScreen) -> CGDirectDisplayID? {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        guard let number = screen.deviceDescription[key] as? NSNumber else { return nil }
        return CGDirectDisplayID(number.uint32Value)
    }

    /// The whiteboard view, nil on the plain overlay.
    var boardView: WhiteboardView? { view as? WhiteboardView }

    var isEmpty: Bool { view.isEmpty }

    func clear() { view.clear() }
    func discardActiveMark() -> Bool { view.discardActiveMark() }
    func redoMark(id: UUID) -> Bool { view.redoMark(id: id) }
    func undoMark(id: UUID) -> Bool { view.undoMark(id: id) }

    /// Routes one global-history entry against this display's session: a
    /// single mark (draw or transform), the batch the Escape clear took
    /// away (T4/S5), or the batch a group move transformed (T6b/S8). An
    /// entry that carries a page routes to that page's session (see
    /// WhiteboardView's `onPage` variants) — never to the presented page.
    /// A false return leaves the entry to the controller's pop loop, which
    /// skips it safely; that is the routing for every staleness case:
    /// - an entry whose page index the board no longer has (the board was
    ///   rebuilt with different pages, or a page was deleted without the
    ///   controller's remap, which cannot happen through the view's own ops),
    /// - an entry whose page the remap mapped away (page deleted, ⌘⌫),
    /// - an entry whose page the controller's hard clear already purged
    ///   (`isWipedByHardClear`) — those never reach here at all,
    /// - an entry whose named op is no longer the page journal's newest live
    ///   one — the session's own guard refuses it.
    fileprivate func undo(entry: HistoryEntry) -> Bool {
        switch entry {
        case let .mark(_, id): return undoMark(id: id)
        case let .clear(_, page):
            guard let page, let boardView = whiteboardView(forPage: page) else { return view.undoClearedMarks() }
            return boardView.undoClearedMarks(onPage: page)
        case let .batchMove(_, page):
            guard let page, let boardView = whiteboardView(forPage: page) else { return view.undoBatchMove() }
            return boardView.undoBatchMove(onPage: page)
        case let .boardImage(_, page, before, _):
            guard let page, let boardView = whiteboardView(forPage: page) else { return false }
            return boardView.restorePageImages(before, onPage: page)
        case let .boardOrder(_, page, before, _):
            guard let page, let boardView = whiteboardView(forPage: page) else { return false }
            return boardView.restoreLayerOrder(before, onPage: page)
        case let .boardMove(_, page, beforeImages, _):
            guard let page, let boardView = whiteboardView(forPage: page) else { return false }
            // One popped mixed step undoes BOTH kinds (S4): the marks' batch
            // through the session journal, and the captures' stack beside it.
            // Either side applying is the entry applied.
            let marks = boardView.undoBatchMove(onPage: page)
            let images = boardView.restorePageImages(beforeImages, onPage: page)
            return marks || images
        }
    }

    fileprivate func redo(entry: HistoryEntry) -> Bool {
        switch entry {
        case let .mark(_, id): return redoMark(id: id)
        case let .clear(_, page):
            guard let page, let boardView = whiteboardView(forPage: page) else { return view.redoClearedMarks() }
            return boardView.redoClearedMarks(onPage: page)
        case let .batchMove(_, page):
            guard let page, let boardView = whiteboardView(forPage: page) else { return view.redoBatchMove() }
            return boardView.redoBatchMove(onPage: page)
        case let .boardImage(_, page, _, after):
            guard let page, let boardView = whiteboardView(forPage: page) else { return false }
            return boardView.restorePageImages(after, onPage: page)
        case let .boardOrder(_, page, _, after):
            guard let page, let boardView = whiteboardView(forPage: page) else { return false }
            return boardView.restoreLayerOrder(after, onPage: page)
        case let .boardMove(_, page, _, afterImages):
            guard let page, let boardView = whiteboardView(forPage: page) else { return false }
            // The mirrored pair of the undo side above.
            let marks = boardView.redoBatchMove(onPage: page)
            let images = boardView.restorePageImages(afterImages, onPage: page)
            return marks || images
        }
    }

    /// The whiteboard view a page-carrying entry routes through, or nil:
    /// nil when this canvas is not a whiteboard — the plain overlay's
    /// entries carry no page, and both cases act on the view's own session
    /// exactly as they always have.
    fileprivate func whiteboardView(forPage page: Int?) -> WhiteboardView? {
        view as? WhiteboardView
    }
}

