import Combine
import Foundation
import StareCore

/// The one persisted owner of the app-wide preferences (T6 slice 1/S4):
/// everything the app stores lives in a single versioned `AppPreferences`
/// blob loaded once from the injected `PreferenceStore` and saved back on
/// every change.
///
/// Invariant: one blob in, one blob out — every value is a mirror of a field
/// of that one document, each setter updates its mirror, the document and
/// saves the whole blob immediately, and there are no key-per-control writes
/// anywhere; no other component may load the preferences from
/// `UserDefaults` (the capture editor and the selftest harness run detached
/// on in-memory defaults because they never see this instance).
///
/// The `@Published` mirrors exist so Settings panes (slice 2) can bind to
/// this model directly, while `EditorState` keeps its own mirrors in sync by
/// subscribing to them, so views that observe `EditorState` still re-render
/// when any value changes.
@MainActor
final class PreferencesModel: ObservableObject {
    private let store: PreferenceStore

    /// The persisted document the mirrors project from and persist into.
    private(set) var preferences: AppPreferences
    /// The retired choices' stored values (T6/S8, S9): no mirror publishes
    /// them any more — the Draw on row's scope and the Toolbar pane's
    /// Palette opens row are gone — but a save must not turn a document's
    /// stored value into a default, so the loaded value rides home on every
    /// save untouched (the board's retired scope, the same keepsake).
    private let retiredScope: OverlayScope
    private let retiredPalettePlacement: PalettePlacement

    /// Mirror of the pointer style; writing it persists the whole blob.
    @Published var pointer: PointerStyle {
        didSet { persist() }
    }
    /// Mirror of the armed frame switch; writing it persists the whole blob.
    @Published var showArmedFrame: Bool {
        didSet { persist() }
    }
    /// Mirror of the ONE display the drawing overlay covers (T6/S8): the
    /// choice the Draw on row edits and the overlay controller resolves when
    /// a session starts. Writing it persists the whole blob.
    @Published var drawingDisplay: OverlayDisplay {
        didSet { persist() }
    }
    /// Mirror of the laser lifetime; writing it persists the whole blob.
    @Published var laserLifetime: LaserLifetime {
        didSet { persist() }
    }
    /// Mirror of the toolbar's orientation (T9/S12); writing it persists the
    /// whole blob.
    @Published var toolbarOrientation: ToolbarOrientation {
        didSet { persist() }
    }
    /// Mirror of the toolbar's docked border (T9/S12); writing it persists
    /// the whole blob.
    @Published var toolbarBorder: ToolbarBorder {
        didSet { persist() }
    }
    /// Mirror of the drawing toolbar's tool layout (T8/S10): which tools the
    /// bar shows and in what order; writing it persists the whole blob.
    @Published var toolbarTools: ToolbarToolLayout {
        didSet { persist() }
    }
    /// Mirror of whether marks and whiteboard pages persist until the machine
    /// restarts (T10/S11); writing it persists the whole blob.
    @Published var persistsSession: Bool {
        didSet { persist() }
    }
    /// Mirror of the first-run flag; writing it persists the whole blob.
    @Published var hasCompletedOnboarding: Bool {
        didSet { persist() }
    }
    /// Mirror of the tool drawing starts with (T8/S6); writing it persists
    /// the whole blob.
    @Published var tool: Tool {
        didSet { persist() }
    }
    /// Mirror of the ink drawing starts with (T8/S6); writing it persists
    /// the whole blob.
    @Published var ink: Ink {
        didSet { persist() }
    }
    /// Mirror of the per-tool shortcut map (T8/S6): the Settings pane edits
    /// it and the overlay's routing reads it through `EditorState`; writing
    /// it persists the whole blob.
    @Published var toolShortcuts: ToolShortcutMap {
        didSet { persist() }
    }
    /// Mirror of the four global hotkeys (T9/S6): the Settings pane edits it
    /// and the AppDelegate's registration path reads it; writing it persists
    /// the whole blob.
    @Published var hotkeys: HotkeyBindings {
        didSet { persist() }
    }
    /// Mirror of the capture editor's Save key (toolbar-style-strip S4): the
    /// Shortcuts pane edits it and the File menu's Save item follows it.
    @Published var editorSave: HotkeyBinding {
        didSet { persist() }
    }
    /// Mirror of the capture settings (T11/S6; v3 delivery shape S4/IA):
    /// format and the copy/save/folder delivery decision; the overlay's
    /// capture tail reads them at capture time.
    @Published var capture: CapturePreference {
        didSet { persist() }
    }
    /// Mirror of the whiteboard defaults (T11/S6): what a new board opens
    /// with. The overlay's board creation reads them at open time.
    @Published var whiteboard: WhiteboardDefaults {
        didSet { persist() }
    }
    /// Mirror of how often to check for updates (T10/S6); writing it
    /// persists the whole blob.
    @Published var updateSchedule: UpdateCheckSchedule {
        didSet { persist() }
    }
    /// Mirror of what a blur mark produces over what it covers (T6b/S13):
    /// the audited gaussian blur or the randomized pixelate beside it. The
    /// Settings pane writes it, EditorState mirrors it, and every surface
    /// that mints a mark reads it through its state; writing it persists the
    /// whole blob.
    @Published var redactionStyle: RedactionStyle {
        didSet { persist() }
    }
    /// Mirror of the capture history's look (B1); writing it persists the
    /// whole blob.
    @Published var history: HistoryPreference {
        didSet { persist() }
    }
    /// Mirror of the capture card's placement (S1-S5): the corner the stack
    /// hangs from, the display it first appears on (a chosen one stored by
    /// its UUID) and the follow rule. The Settings rows rebind the fields
    /// and the overlay's controllers read the live value here; writing it
    /// persists the whole blob.
    @Published var card: CardPreference {
        didSet { persist() }
    }
    /// Mirror of when the last update check succeeded (T10/S6): nil until one
    /// does, stamped by `noteUpdateCheck` — and seedable when a test harness
    /// runs detached on an in-memory store; never guessed in production.
    @Published var updateLastCheck: Date? {
        didSet { persist() }
    }
    /// Mirror of the newest version an update notification announced: nil
    /// until one does, stamped by `noteUpdateNotified`, so a relaunch never
    /// announces the same version twice.
    @Published private(set) var updateLastNotifiedVersion: SemanticVersion? {
        didSet { persist() }
    }
    /// Runtime outcome of the last update check in this session (T10/S6):
    /// the release to offer if any, whether the last attempt failed — never
    /// persisted; the blob only stores the schedule and `lastCheck`. Starts
    /// at "not checked yet" every launch, honestly.
    @Published private(set) var updateStatus = UpdateStatus(available: nil, lastCheck: nil, lastCheckFailed: false)
    /// Runtime outcome of the last global-hotkey registration attempt
    /// (T9/S6), reported by the AppDelegate's registration path; never
    /// persisted. A rejection means the system refused the registration —
    /// usually another app owns the shortcut — and the previous binding
    /// stayed registered, with the model reverted to it.
    @Published var hotkeyRejection: HotkeyRejection?

    /// Loads the blob once through `AppPreferences(store:)`, which also
    /// carries the legacy per-key migration; no legacy key is ever written.
    init(store: PreferenceStore = UserDefaultsPreferenceStore()) {
        self.store = store
        let loaded = AppPreferences(store: store)
        self.preferences = loaded
        self.pointer = loaded.pointer
        self.showArmedFrame = loaded.general.showArmedFrame
        self.drawingDisplay = loaded.general.drawingDisplay
        self.retiredScope = loaded.general.scope
        self.retiredPalettePlacement = loaded.general.palettePlacement
        self.laserLifetime = loaded.general.laserLifetime
        self.toolbarOrientation = loaded.general.toolbarOrientation
        self.toolbarBorder = loaded.general.toolbarBorder
        self.toolbarTools = loaded.general.toolbarTools
        self.persistsSession = loaded.general.persistsSession
        self.hasCompletedOnboarding = loaded.hasCompletedOnboarding
        self.tool = loaded.tool
        self.ink = loaded.ink
        self.toolShortcuts = loaded.toolShortcuts
        self.hotkeys = loaded.hotkeys
        self.editorSave = loaded.editorSave
        self.capture = loaded.capture
        self.whiteboard = loaded.whiteboard
        self.updateSchedule = loaded.updates.schedule
        self.updateLastCheck = loaded.updates.lastCheck
        self.updateLastNotifiedVersion = loaded.updates.lastNotifiedVersion
        self.redactionStyle = loaded.redactionStyle
        self.history = loaded.history
        self.card = loaded.card
    }

    /// Writes the one blob from the mirrors. Everything else keeps reading
    /// the same document, so a save is always the whole state, never a lone
    /// key.
    private func persist() {
        preferences.pointer = pointer
        preferences.general = GeneralPreferences(
            showArmedFrame: showArmedFrame,
            drawingDisplay: drawingDisplay,
            scope: retiredScope,
            palettePlacement: retiredPalettePlacement,
            laserLifetime: laserLifetime,
            toolbarOrientation: toolbarOrientation,
            toolbarBorder: toolbarBorder,
            toolbarTools: toolbarTools,
            persistsSession: persistsSession
        )
        preferences.hasCompletedOnboarding = hasCompletedOnboarding
        preferences.tool = tool
        preferences.ink = ink
        preferences.toolShortcuts = toolShortcuts
        preferences.hotkeys = hotkeys
        preferences.editorSave = editorSave
        preferences.capture = capture
        preferences.whiteboard = whiteboard
        preferences.updates = UpdateSchedulePreference(
            schedule: updateSchedule,
            lastCheck: updateLastCheck,
            lastNotifiedVersion: updateLastNotifiedVersion
        )
        preferences.redactionStyle = redactionStyle
        preferences.history = history
        preferences.card = card
        preferences.save(to: store)
    }

    /// Records the outcome of one update check (T10/S6): the runtime status
    /// is published for the pane, and a successful check stamps its own date
    /// into the persisted `updates.lastCheck` — a failed check leaves the
    /// stored timestamp exactly as it was, matching the checker's semantics.
    func noteUpdateCheck(_ status: UpdateStatus) {
        updateStatus = status
        if let lastCheck = status.lastCheck {
            updateLastCheck = lastCheck
        }
    }

    /// Records that a notification announced `version`, so no later check
    /// announces it again.
    func noteUpdateNotified(_ version: SemanticVersion) {
        updateLastNotifiedVersion = version
    }
}
