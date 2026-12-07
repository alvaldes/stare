import AppKit
import StareCore

/// While the Shortcuts pane records a global hotkey, macOS answers all its
/// own Screenshots combinations (⇧⌘3 "Save picture of screen as a file",
/// ⇧⌘4 "Save picture of selected area as a file", ⇧⌘5 and the two ⇧⌃⌘
/// copies) before any app sees the keystroke, so a focused recorder
/// receives nothing and a press of one of these looks like a silent
/// refusal — exactly what the owner reported trying to bind ⇧⌘3 (v0.8 R8).
///
/// While one global hotkey is being recorded, the probe registers those few
/// combinations as temporary Carbon hotkeys of its own — the same
/// `RegisterEventHotKey` path every live binding travels — so the press
/// reaches the recorder through Stare instead of being eaten by the system.
/// A combination the app already has registered live cannot be probed (the
/// same process can register one combination once), which is today's
/// behaviour for those keys anyway, and every temporary registration lets
/// go the moment the recording ends, so nothing lingers consuming presses.
///
/// See `ReservedMacOSShortcut` (StareCore) for the owned combinations and
/// the macOS entry each of them answers as.
@MainActor
final class ReservedShortcutProbe {
    /// The temporary registrations, one per combination that actually
    /// registered. Releasing the dictionary releases every `GlobalHotkey`,
    /// whose deinit unregisters it.
    private var registered: [HotkeyBinding: GlobalHotkey] = [:]
    /// The routes the recorder drives; the test-facing entrance into the
    /// same capture each temporary registration would deliver.
    private(set) var routes: [HotkeyBinding: () -> Void] = [:]

    /// The combinations currently probed (the temporary registrations).
    var armed: Set<HotkeyBinding> {
        Set(registered.keys)
    }

    /// Arms the probe for one recording. Idempotent: arming over an armed
    /// probe lets the old registrations go first. Combinations this process
    /// already owns cannot be probed — Carbon refuses the duplicate — and
    /// simply stay with their live registration.
    func arm(onCapture: @escaping (HotkeyBinding) -> Void) {
        disarm()
        for reserved in ReservedMacOSShortcut.screenshotsPane {
            let binding = reserved.binding
            guard let hotkey = GlobalHotkey(
                keyCode: binding.key.keyCode,
                carbonModifiers: binding.modifiers.carbonFlags,
                label: "shortcut-recorder",
                action: { onCapture(binding) }
            ) else { continue }
            registered[binding] = hotkey
            routes[binding] = { onCapture(binding) }
        }
    }

    /// Lets every temporary registration go. Always safe: a probe left
    /// armed routes presses into a recording that no longer exists, so
    /// every recording end — completion, refusal, esc, the pane going away
    /// — disarms through this.
    func disarm() {
        registered = [:]
        routes = [:]
    }
}

/// The Shortcuts pane's recording state machine (v0.8 R8): which action is
/// waiting for a keystroke, and the one-line notice its last attempt left.
/// Every refusal keeps today's pane wording word for word; the addition is
/// the macOS-owned binding, which completes exactly like any other binding
/// and carries the line reminding where macOS's own twin of that
/// combination is unticked.
@MainActor
final class ShortcutRecording: ObservableObject {
    private let model: PreferencesModel
    private let probe = ReservedShortcutProbe()
    @Published private(set) var recording: HotkeyAction?
    @Published private(set) var notice: String?

    init(model: PreferencesModel) {
        self.model = model
    }

    /// Arms one recording: the pane's record button. The macOS-owned
    /// combinations are probed for its length, so a press of one of them
    /// reaches the recorder even though macOS answers its own twin first.
    /// And the app's own live registrations stand down first (T3/S5): a
    /// combination another action already owns reaches the recorder as an
    /// ordinary keystroke instead of firing its action before the recorder
    /// ever sees it. The suspension rides every recording edge here, so
    /// every surface that enters a recording — the Shortcuts pane's rows,
    /// the tool grid, the feature-pane chips — inherits it.
    func start(_ action: HotkeyAction) {
        notice = nil
        model.hotkeyRejection = nil
        // A recording that replaces a waiting one does not deepen the hold:
        // one suspend per recording entered, one restore per recording ended.
        if recording == nil { GlobalHotkeySuspension.suspend() }
        recording = action
        probe.arm { [weak self] binding in
            self?.captured(binding)
        }
    }

    /// Ends the recording (esc, or the pane going away) without touching
    /// the map, exactly as the pane always did — and puts the app's own
    /// live registrations back exactly as they were (T3/S5).
    func cancel() {
        recording = nil
        probe.disarm()
        GlobalHotkeySuspension.restore()
    }

    /// The probe's route for a combination — the closure real Carbon fire
    /// calls. The tests drive it to deliver the press exactly as the one
    /// real delivery path would; production never calls it directly.
    func probeRoute(for binding: HotkeyBinding) -> (() -> Void)? {
        probe.routes[binding]
    }

    /// One recorded keystroke, or nil for an unmappable one. The binding is
    /// accepted, refused, or kept back exactly as the pane's own record
    /// path always decided — the probe's delivery enters this same path, so
    /// a press of a macOS-owned combination is recorded once, through here.
    func captured(_ binding: HotkeyBinding?) {
        // Disarm BEFORE anything is written: the registration path the
        // assignment triggers must be free to own the combination itself,
        // and the probe's temporary registration of the same combination
        // would block that as a duplicate.
        probe.disarm()
        let action = recording
        recording = nil
        // Restore BEFORE anything is written, too (T3/S5): the app's own
        // registrations come back exactly as they were — a refused
        // assignment leaves them working, and an accepted one is then
        // re-applied through the ordinary preference change, which needs a
        // registry that nothing is holding down.
        GlobalHotkeySuspension.restore()
        guard let action else { return }
        guard let binding else {
            notice = "That key can't be a shortcut."
            return
        }
        guard binding.isValid else {
            notice = "Add a modifier — a shortcut needs at least one modifier key."
            return
        }
        // The editor's Save (toolbar-style-strip S4) is a menu key, not a
        // global hotkey, but a global one on the same combination would take
        // every press away from it: refused, as Save refuses a global's key.
        guard binding != model.editorSave else {
            notice = "\(binding.displayTitle) is already used by the editor's Save."
            return
        }
        var bindings = model.hotkeys
        switch bindings.assigning(binding, to: action) {
        case .success:
            model.hotkeys = bindings
            // An accepted binding macOS itself also answers carries the
            // reminder: the macOS entry that holds the same combination,
            // named exactly as macOS names it, and where it is unticked.
            notice = ReservedMacOSShortcut.owner(for: binding).map { owner in
                "\(binding.displayTitle) also answers to macOS's “\(owner.menuEntry)”. "
                    + "Untick that entry in \(ReservedMacOSShortcut.settingsPath) "
                    + "so the press always reaches Stare."
            }
        case .failure(.conflict(let holder)):
            notice = "\(binding.displayTitle) is already used by \(holder.title)."
        case .failure(.invalidBinding):
            notice = "A shortcut needs at least one modifier key."
        }
    }
}
