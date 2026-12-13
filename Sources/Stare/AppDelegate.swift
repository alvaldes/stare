import AppKit
import Combine
import StareCore

/// S7 (round three): the object the app menu's `Settings…` item acts through.
/// A menu action is delivered to a RETAINED target, and a bare closure cannot
/// be one — this tiny target keeps the closure alive inside the menu and
/// translates the action into the call. It exists so `AppDelegate`
/// `makeMainMenu` stays testable: a test builds the real menu around a
/// witness target and drives ⌘, against it.
@MainActor
final class SettingsShortcutMenuTarget: NSObject {

    private let onOpenSettings: () -> Void

    init(onOpenSettings: @escaping () -> Void) {
        self.onOpenSettings = onOpenSettings
        super.init()
    }

    @objc func openSettings(_ sender: Any?) {
        onOpenSettings()
    }
}

/// Round four S8: the retained target the app menu's `Close Editor` (⌘W)
/// item acts through. Why it exists: Stare's menu-less accessory app gets
/// its key equivalents through the main menu's own key pass — before any
/// responder — and the menu never carried ⌘W, so the keystroke died there
/// and never reached the editor window at all. The route is the one the
/// window's own close button takes: the target closes the CAPTURE EDITOR
/// window only, the key window when the key window IS an editor's, through
/// its `performClose` and so through the window's close tail. The Settings
/// window, a floating panel and the app itself are never touched: the
/// guard reads nil for every other key window and the item's action is a
/// silent no-op for them.
@MainActor
final class EditorCloseShortcutTarget: NSObject {

    /// The dispatch's own question: the key window when it is an editor's,
    /// nil otherwise. Production reads `NSApp`; tests inject the witness.
    private let keyEditorWindow: () -> CaptureEditorWindow?
    /// The owner's pass on build 28 ("settings no se cierra si presiono
    /// cmd+w"): the Settings window when it holds the key, nil otherwise —
    /// the one other window ⌘W closes. A floating panel and any other window
    /// are still never touched.
    private let keySettingsWindow: () -> NSWindow?

    init(
        keyEditorWindow: @escaping () -> CaptureEditorWindow? = {
            NSApp.keyWindow as? CaptureEditorWindow
        },
        keySettingsWindow: @escaping () -> NSWindow? = {
            guard let key = NSApp.keyWindow, key.title == ScreenContent.settingsWindowTitle else { return nil }
            return key
        }
    ) {
        self.keyEditorWindow = keyEditorWindow
        self.keySettingsWindow = keySettingsWindow
        super.init()
    }

    @objc func closeEditorWindow(_ sender: Any?) {
        if let editor = keyEditorWindow() {
            editor.performClose(sender)
        } else {
            keySettingsWindow()?.performClose(sender)
        }
    }
}

/// editor-save-in-place S4: the retained target the app menu's `Save Editor`
/// (⌘S) item acts through, and the ⌘W item's exact shape: the same
/// retained-target contract (a menu action needs a retained target) and the
/// same key-window gate — the CAPTURE EDITOR key window when the key window
/// IS an editor's, so the Settings window, a floating panel and the app
/// itself are never touched: the gate reads nil for every other key window
/// and the item's action is a silent no-op for them.
@MainActor
final class EditorSaveShortcutTarget: NSObject {

    /// The dispatch's own question: the key window when it is an editor's,
    /// nil otherwise. Production reads `NSApp`; tests inject the witness.
    private let keyEditorWindow: () -> CaptureEditorWindow?

    init(keyEditorWindow: @escaping () -> CaptureEditorWindow? = {
        NSApp.keyWindow as? CaptureEditorWindow
    }) {
        self.keyEditorWindow = keyEditorWindow
        super.init()
    }

    @objc func saveEditorWindow(_ sender: Any?) {
        _ = keyEditorWindow()?.editorContent?.saveInPlace()
    }
}

/// E8/S8: the retained target the File menu's `Save As…` (⇧⌘S) item acts
/// through — the save target's exact shape (same retained contract, same
/// key-window gate): it asks the editor for its ONE Save As panel, the same
/// route the bar's Save chevron runs. A non-editor key window is never
/// given a panel.
@MainActor
final class EditorSaveAsShortcutTarget: NSObject {

    private let keyEditorWindow: @MainActor () -> CaptureEditorWindow?

    init(keyEditorWindow: @escaping @MainActor () -> CaptureEditorWindow? = {
        NSApp.keyWindow as? CaptureEditorWindow
    }) {
        self.keyEditorWindow = keyEditorWindow
        super.init()
    }

    @objc func openSaveAsPanel(_ sender: Any?) {
        keyEditorWindow()?.editorContent?.launchSaveAsPanel()
    }
}

/// E8/S8: the retained target the File menu's `Pin to screen` item acts
/// through — the same editor-only target shape the save/close targets
/// have, asked through the content's ONE pin route (the same one the bar's
/// pin button runs, which the overlay wires onto `OverlayController
/// .pinImage(_\:on\:)`, the capture card's own road). A non-editor key
/// window pins nothing.
@MainActor
final class EditorPinShortcutTarget: NSObject {

    private let keyEditorWindow: @MainActor () -> CaptureEditorWindow?

    init(keyEditorWindow: @escaping @MainActor () -> CaptureEditorWindow? = {
        NSApp.keyWindow as? CaptureEditorWindow
    }) {
        self.keyEditorWindow = keyEditorWindow
        super.init()
    }

    @objc func pinEditorImage(_ sender: Any?) {
        keyEditorWindow()?.editorContent?.pinToScreen()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let captureService = CaptureService()
    /// The single persisted owner of the app-wide preferences blob (T6
    /// slice 1): every control reads and writes through this instance, and
    /// nothing else loads the blob from the store. The model is main-actor
    /// isolated and the delegate is only ever created on the main thread,
    /// hence the assumed isolation here.
    private let preferences = MainActor.assumeIsolated { PreferencesModel() }
    private lazy var overlay = OverlayController(
        captureService: captureService,
        preferences: preferences,
        // The boot-scoped session archive (T10/S11): the production path —
        // the app's standard domain, tagged with the machine's boot instant.
        sessionStore: BootSessionStore(),
        // screen-permission T4/S7: the ONE permission model the pane and the
        // guide read is the same one the overlay's delivery seam reports real
        // captures to, so the panel's state cannot outlive its evidence. The
        // model is main-actor bound and this initializer first runs on the
        // main thread, with `applicationDidFinishLaunching` touching `overlay`.
        permission: MainActor.assumeIsolated { screenRecording }
    )
    private var statusBar: StatusBarController?
    /// The retained target the app menu's Settings item acts through (S7):
    /// `NSApp.mainMenu` holds the item, the item holds the target.
    private var settingsMenuTarget: SettingsShortcutMenuTarget?
    /// The retained target the app menu's `Close Editor` (⌘W) item acts
    /// through (round four S8) — the same retention contract
    /// `settingsMenuTarget` documents.
    private var editorCloseTarget: EditorCloseShortcutTarget?
    /// The retained target the app menu's `Save Editor` (⌘S) item acts
    /// through (S4) — the same retention contract `settingsMenuTarget`
    /// documents.
    private var editorSaveTarget: EditorSaveShortcutTarget?
    /// The retained targets the File menu acts through (E8/S8): `Save As…`
    /// (⇧⌘S) and `Pin to screen` — the same retention contract.
    private var editorSaveAsTarget: EditorSaveAsShortcutTarget?
    private var editorPinTarget: EditorPinShortcutTarget?
    /// The Settings shell now observes the single preferences owner and the
    /// shared permission model directly (T6 slice 2); it no longer goes
    /// through the overlay editor's mirrored state.
    @MainActor private lazy var settings: SettingsWindowController = SettingsWindowController(
        model: preferences,
        permission: screenRecording,
        // The setup guide lost its menu entry (the menu carries commands, not
        // a first-run tour), so Settings is where it reopens from.
        onShowGuide: { [weak self] in self?.onboarding.show() },
        // T3/S5: the History card's Open History opens the overlay's own
        // ⌥⇧I panel — the pane carries the decision, the overlay owns the
        // panel, which is why this is threaded and not a Settings feature.
        onOpenHistory: { [weak self] in self?.overlay.toggleCaptureHistory() }
    )
    /// One permission model for the whole app; the onboarding guide drives it.
    @MainActor private lazy var screenRecording = ScreenRecordingPermission(
        client: SystemScreenRecordingClient(captureService: captureService)
    )
    /// The OCR/QR gesture (T5/S7): ⌘⇧0, its own selection surface, on-device
    /// Vision, clipboard copy. Works with no drawing session; the recogniser
    /// reuses the capture service's permission preflight so the gesture never
    /// prompts mid-way. The one preferences owner is the chrome gate (T3/R6):
    /// the SAME `CapturePreference` the ⇧S drag, ⌘⇧4 and the board answer to
    /// is threaded into the flow at every open — the Settings toggles govern
    /// the OCR surface's loupe and guides exactly like every other capture.
    @MainActor private lazy var recognitionFlow = TextRecognitionFlow(
        client: TextRecognitionClient(captureService: captureService),
        capturePreference: { [preferences] in preferences.capture }
    )
    @MainActor private lazy var onboarding: OnboardingWindowController = OnboardingWindowController(
        permission: screenRecording,
        drawHotkey: { [weak self] in
            self?.preferences.hotkeys[.drawOverlay] ?? HotkeyAction.drawOverlay.defaultBinding
        },
        onDismissOverlay: { [weak self] in
            guard let self else { return }
            // The guide replaces whatever drawing surface is armed, through
            // its existing dismiss APIs: the overlay must not fight the
            // guide for z-order.
            if self.overlay.isActive {
                self.overlay.deactivate(restoringFocus: false)
            }
            if self.overlay.isBoardActive {
                self.overlay.toggleBoard()
            }
            if self.overlay.isPointerActive {
                self.overlay.togglePointer()
            }
        },
        onFinish: { [weak self] continueToSettings in
            self?.markOnboardingComplete()
            if continueToSettings {
                self?.settings.show()
            }
        }
    )
    /// The four global hotkeys, registered from the live `HotkeyBindings`
    /// (T9/S6) instead of hardcoded constants; the registration path re-runs
    /// whenever the bindings change in Settings.
    private let hotkeyManager = GlobalHotkeyManager()
    private var hotkeysCancellable: AnyCancellable?
    private var editorSaveCancellable: AnyCancellable?
    /// The bindings currently registered, so a changed action can be applied
    /// alone and a refused one can be reverted to what was live.
    private var appliedHotkeys: HotkeyBindings = .standard

    @MainActor
    func applicationDidFinishLaunching(_ notification: Notification) {
        Diag.reset()
        Diag.log("launched path=\(Bundle.main.bundlePath)")
        // A quit keeps a drop made moments before it; this is where the rest of
        // that folder goes, on the same rule the drag path applies. After
        // `Diag.reset` on purpose: a reset truncates the log, and the sweep's
        // own diagnostics would go with it.
        CaptureFileDragSource.pruneDragFiles(log: { Diag.log($0) })

        statusBar = StatusBarController(
            onDraw: { [weak self] in self?.overlay.toggle() },
            onPointerToggle: { [weak self] in self?.overlay.togglePointer() },
            onBoardToggle: { [weak self] in self?.overlay.toggleBoard() },
            onOpenSettings: { [weak self] in self?.openSettings() },
            onRecognizeText: { [weak self] in self?.runRecogniseTextRoute() },
            // The three captures run the same routes their hotkeys run
            // (`hotkeyHandlers`), so the menu and the keyboard never diverge.
            onCaptureFullDisplay: { [weak self] in self?.overlay.captureFullDisplayFromShortcut() },
            onCaptureApp: { [weak self] in self?.overlay.captureAppFromShortcut() },
            onCaptureArea: { [weak self] in self?.overlay.beginAreaCaptureFromShortcut() },
            // The same route the ⌥⇧I hotkey runs (`hotkeyHandlers`).
            onCaptureHistory: { [weak self] in self?.overlay.toggleCaptureHistory() },
            // The menu draws each shortcut as a key equivalent, so it reads the
            // binding that is live instead of a string.
            hotkeyBinding: { [weak self] action in
                self?.preferences.hotkeys[action] ?? action.defaultBinding
            },
            // The newer release the last update check found: the menu names
            // it in its first row.
            availableUpdate: { [weak self] in
                MainActor.assumeIsolated { self?.preferences.updateStatus.available }
            }
        )

        registerGlobalHotkeys(from: preferences.hotkeys)
        hotkeysCancellable = preferences.$hotkeys.dropFirst().sink { [weak self] bindings in
            guard let self else { return }
            MainActor.assumeIsolated { self.registerGlobalHotkeys(from: bindings) }
        }

        // T3/S5: while a keycap records, the app's own live registrations
        // stand down — a combination another action already owns has to
        // reach the recorder instead of firing its action (the owner's
        // report: "no puedo poner un shortcut que ya estaba ... porque se
        // ejecuta ese shortcut en vez de aplicarse"). The recording's own
        // lifecycle drives the hub, which routes here exactly once per
        // suspend and restore.
        GlobalHotkeySuspension.install(
            suspend: { [hotkeyManager] in hotkeyManager.suspendAll() },
            restore: { [hotkeyManager] in hotkeyManager.restoreAll() }
        )

        // S7: the app has no Dock icon, so it never had a standard AppKit
        // route to Settings either — ⌘, is delivered through the main menu's
        // key equivalents, and with no main menu the keystroke died in every
        // mode that held the keyboard: a drawing session, the board, the
        // history sheet. The app menu carries `Settings…` with ⌘, and routes
        // it through the ONE open path the status bar and the guide already
        // share. When Stare is not the active app the keystroke belongs to
        // whatever app is: intercepting it globally would take ⌘, away from
        // every other app, so the status-bar menu remains the route into
        // Settings from a background Stare.
        let target = SettingsShortcutMenuTarget { [weak self] in
            MainActor.assumeIsolated { self?.openSettings() }
        }
        settingsMenuTarget = target
        // Round four S8: ⌘W closes the editor window — the item rides the
        // retained target that closes the CAPTURE EDITOR key window only, so
        // the Settings window, a floating panel and the app itself stay out
        // of it.
        // E8/S8: the File menu rides its four editor-only targets — ⌘S
        // saves in place, ⇧⌘S opens the Save As panel, ⌘W closes the editor
        // and Pin to screen floats the composed image — all gated on the
        // key window being an editor's.
        let editorTarget = EditorCloseShortcutTarget()
        editorCloseTarget = editorTarget
        // editor-save-in-place S4: ⌘S saves the editor window's image in
        // place — the same editor-only gate ⌘W rides.
        let saveTarget = EditorSaveShortcutTarget()
        editorSaveTarget = saveTarget
        let saveAsTarget = EditorSaveAsShortcutTarget()
        editorSaveAsTarget = saveAsTarget
        let pinTarget = EditorPinShortcutTarget()
        editorPinTarget = pinTarget
        NSApp.mainMenu = Self.makeMainMenu(
            openSettings: target, closeEditor: editorTarget, saveEditor: saveTarget,
            saveAs: saveAsTarget, pinToScreen: pinTarget, editorSave: preferences.editorSave)
        // toolbar-style-strip S4: a new Save key in Settings moves the menu
        // item's key at once.
        editorSaveCancellable = preferences.$editorSave.dropFirst().sink { binding in
            MainActor.assumeIsolated {
                guard let menu = NSApp.mainMenu else { return }
                Self.applyEditorSave(binding, to: menu)
            }
        }

        // Round four S10: the ONE Dock census — this delegate owns both of
        // the app's user-facing window kinds (the editor through the
        // overlay, the Settings window here), so it feeds the Settings
        // window's 0/1 into the census the ONE policy rule decides from, and
        // the Settings window's open/close re-runs the ONE reflection the
        // editor open/close already ride.
        overlay.setDockCensusOfOtherUserWindows { [weak self] in
            guard let self else { return 0 }
            return MainActor.assumeIsolated { self.settings.isWindowOpen ? 1 : 0 }
        }
        settings.dockPresenceDidChange = { [weak self] in
            self?.overlay.refreshDockPresence()
        }

        // Updates (T10/S6): the persisted schedule decides whether a check is
        // due at launch, and again every hour, so a Stare that stays open for
        // weeks (or a Mac that slept) still checks on schedule. The app is not
        // notarized, so a check only informs and links to the release page;
        // nothing is ever installed. A newer version found by these automatic
        // checks posts one system notification per version.
        UpdateNotifier.install()
        runScheduledUpdateCheck()
        updateCheckTimer = Timer.scheduledTimer(withTimeInterval: 60 * 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.runScheduledUpdateCheck() }
        }

        // First run (T5/S3): the setup guide is the one asking for Screen
        // Recording now, so the launch-time prompt stays out of the way — the
        // user must not be asked twice. Every later launch keeps exactly
        // today's behaviour: request the permission at launch if it is
        // missing, so it never surfaces as a system prompt on the S key.
        if !preferences.hasCompletedOnboarding {
            Diag.log("first launch, showing setup guide")
            onboarding.show(startingAt: OnboardingFlow.initialStep(isFirstRun: true))
        } else if !captureService.hasPermission {
            Diag.log("screen recording missing, asking at launch")
            captureService.requestPermission()
        }

        Diag.log(
            "hotkeys \(hotkeyManager.registeredBindings.map { "\($0.key.rawValue)=\($0.value.displayTitle)" }.sorted().joined(separator: " ")) policy=\(NSApp.activationPolicy().rawValue) capture=\(captureService.hasPermission)"
        )
    }

    /// T2 + T3 + T4 (capture-hotkeys S1–S6) + T5/S7: the ONE handler map the
    /// registration runs from, rebuilt on every preference change exactly
    /// as before. The five original actions keep their routes; the three
    /// capture hotkeys add theirs: ⌘⇧1 the S2 display route, ⌘⇧2 the S3
    /// app-picker route (the window under the pointer highlights, a click
    /// captures that window, `Esc` cancels — the picker never in the pixels,
    /// the same tail every capture runs), ⌘⇧4 the ⇧S area gesture armed from
    /// outside the overlay, whose delivery ends the session it armed (S5).
    /// Recognise Text (S7) runs the same route the menu's row runs, handed
    /// in as a closure because the recognition flow is this delegate's own.
    /// Internal (not private) so the handler-map tests build the same map
    /// against a real OverlayController and drive the routing instead of
    /// asserting it.
    @MainActor
    static func hotkeyHandlers(
        overlay: OverlayController,
        recognizeText: @escaping () -> Void = {}
    ) -> [HotkeyAction: () -> Void] {
        [
            .drawOverlay: { [weak overlay] in overlay?.toggle() },
            .pointerHighlight: { [weak overlay] in overlay?.togglePointer() },
            .pin: { [weak overlay] in overlay?.togglePin() },
            .whiteboard: { [weak overlay] in overlay?.toggleBoard() },
            .captureHistory: { [weak overlay] in overlay?.toggleCaptureHistory() },
            .captureFullDisplay: { [weak overlay] in overlay?.captureFullDisplayFromShortcut() },
            .captureApp: { [weak overlay] in overlay?.captureAppFromShortcut() },
            .captureArea: { [weak overlay] in overlay?.beginAreaCaptureFromShortcut() },
            .recognizeText: recognizeText,
        ]
    }

    /// The one recognition route (S7), shared by the ⌘⇧0 hotkey inside the
    /// map and the menu's row — so the keyboard and the menu can never
    /// diverge (the capture rows' own convention). R6b (L7): the gesture is
    /// a capture seam too, and the owner's report named it — ⌘⇧0 left the
    /// history open and in the frame. It CLOSES rather than hides and
    /// restores: the panel's end state is the same either way, so a closed
    /// panel needs nothing put back.
    @MainActor
    private func runRecogniseTextRoute() {
        if overlay.isCaptureHistoryVisible {
            overlay.toggleCaptureHistory()
        }
        recognitionFlow.begin()
    }

    /// Registers (or re-registers) the global hotkeys from `bindings`. Every
    /// action registers independently, so one refusal at launch leaves the
    /// rest working (T9/S7). A refused binding is reverted to the previous
    /// one — which stayed registered — and reported to the Settings pane,
    /// where the refusal is visible instead of silent.
    @MainActor
    private func registerGlobalHotkeys(from bindings: HotkeyBindings) {
        let handlers = Self.hotkeyHandlers(
            overlay: overlay,
            recognizeText: { [weak self] in self?.runRecogniseTextRoute() }
        )
        var refused: (action: HotkeyAction, binding: HotkeyBinding)?
        for action in HotkeyAction.allCases {
            let binding = bindings[action]
            if hotkeyManager.apply(binding, to: action, handler: handlers[action] ?? {}) {
                appliedHotkeys.assigning(binding, to: action)
            } else if refused == nil {
                refused = (action, binding)
            }
        }
        if let refused {
            // The previous binding stayed registered, so the model goes back
            // to it too: what the pane shows is what the system answers to.
            preferences.hotkeys = appliedHotkeys
            preferences.hotkeyRejection = HotkeyRejection(action: refused.action, binding: refused.binding)
        } else {
            preferences.hotkeyRejection = nil
        }
        // What the system actually answers to after this pass, which is the
        // only thing a "the shortcut does nothing" report can be checked
        // against: the armed map, not the requested one.
        let armed = HotkeyAction.allCases.compactMap { action -> String? in
            guard let binding = hotkeyManager.registeredBindings[action] else { return nil }
            return "\(action.rawValue)=\(binding.displayTitle)"
        }
        Diag.log(
            "hotkeys armed=\(armed.joined(separator: " ")) "
                + "refused=\(refused.map { "\($0.action.rawValue)=\($0.binding.displayTitle)" } ?? "none")"
        )
    }

    /// S7: the ONE open path the keyboard's ⌘, and the status bar's Settings
    /// item share, so the two can never open Settings two different ways.
    /// A drawing session ends first (the owner's pass on build 28 reversed
    /// S7's keep-it-running rule); while the board or the pointer highlight
    /// holds the screen the open lifts Settings above it, or the window would
    /// open behind the `.screenSaver` panels and look like a no-op.
    @MainActor
    func openSettings() {
        Self.openSettings(settings, over: overlay)
    }

    /// The open itself, on the two objects it touches (testable without the
    /// delegate). The owner's pass on build 28 ("no se cierra el dibujo"):
    /// a drawing session ends first, so Settings opens at its ordinary level
    /// in front of the desk instead of being lifted over a live canvas. The
    /// board and the pointer highlight are not drawing; while one of them
    /// holds the screen the window is still lifted above it.
    @MainActor
    static func openSettings(_ settings: SettingsWindowController, over overlay: OverlayController) {
        if overlay.isActive { overlay.deactivate(restoringFocus: false) }
        settings.show(aboveOverlay: overlay.isAnyOverlaySurfaceActive)
        Diag.log("settings opened aboveOverlay=\(overlay.isAnyOverlaySurfaceActive)")
    }

    /// Round four S6: the Finder's "Open With" half. The declared image document
    /// types (Resources/Info.plist) make the system deliver this open-files
    /// event when a file is asked to open by Stare; every file lands in the
    /// editor through the ONE `openFileInEditor` route (the `openCaptureEditor`
    /// handoff). A file that is not an image changes nothing — the route
    /// refuses, nothing opens, and the accessory contract stands. It is the
    /// editor window's existence (the route opens exactly one) that puts Stare
    /// in the Dock (the runtime flip, `CaptureEditorController`'s rule).
    func application(_ application: NSApplication, openFiles filenames: [String]) {
        for filename in filenames {
            _ = overlay.openFileInEditor(at: URL(fileURLWithPath: filename))
        }
    }

    /// S7 (round three) through E8/S8: the app's main menu, built here
    /// rather than nib-loaded. The app menu carries `Settings…` with ⌘,;
    /// the File menu carries the editor's commands — Save ⌘S, Save As…
    /// ⇧⌘S, Close ⌘W and Pin to screen — routed through their editor-only
    /// targets. No window menu: nothing else in this app asked for one;
    /// the menus exist for the commands they carry.
    /// Internal so the tests build the same menu the app runs with and drive
    /// ⌘, ⌘S, ⇧⌘S and ⌘W against real witness targets.
    @MainActor
    static func makeMainMenu(
        openSettings: SettingsShortcutMenuTarget,
        closeEditor: EditorCloseShortcutTarget? = nil,
        saveEditor: EditorSaveShortcutTarget? = nil,
        saveAs: EditorSaveAsShortcutTarget? = nil,
        pinToScreen: EditorPinShortcutTarget? = nil,
        editorSave: HotkeyBinding = EditorSaveShortcut.standard
    ) -> NSMenu {
        let appMenu = NSMenu(title: "Stare")
        appMenu.addItem(
            NSMenuItem(
                title: "Settings…",
                action: #selector(SettingsShortcutMenuTarget.openSettings(_:)),
                keyEquivalent: ","
            )
        )
        for item in appMenu.items { item.target = openSettings }
        // ⌘Q quits Stare from any of its windows (the owner's choice, the
        // standard): the status item's own Quit answers only while that menu
        // is open, so the main menu's key pass needs its own. Nil target: the
        // action walks to NSApp, whose terminate runs the unsaved-edits walk.
        appMenu.addItem(.separator())
        appMenu.addItem(
            NSMenuItem(title: "Quit Stare", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        )
        let appMenuItem = NSMenuItem()
        appMenuItem.submenu = appMenu
        let menu = NSMenu(title: "Main")
        menu.addItem(appMenuItem)
        // E8/S8: the editor's commands live in the File menu, the "rest of
        // the app" vocabulary: Save ⌘S with Save As… ⇧⌘S under it and Close
        // ⌘W, each routed to its own retained editor-only target — no
        // nil-target validation, which would save, close or pin whatever
        // NON-editor window held the key. Any of the four targets present
        // builds the File menu; absent targets leave their item out, the
        // caller-shapes the tests build.
        if closeEditor != nil || saveEditor != nil || saveAs != nil || pinToScreen != nil {
            menu.addItem(makeFileMenuItem(
                closeEditor: closeEditor, saveEditor: saveEditor,
                saveAs: saveAs, pinToScreen: pinToScreen))
            applyEditorSave(editorSave, to: menu)
        }
        // S3: the Edit menu sits after the app menu, in the place macOS puts
        // it. Its items carry no target on purpose: each one belongs to the
        // responder chain, so whichever surface holds the focus answers —
        // the capture editor's canvas (or its window) for Undo, Redo, Copy
        // and Paste, and every text field's own field editor, which is what
        // makes Settings keep behaving like a text field (S3).
        menu.addItem(makeEditMenuItem())
        return menu
    }

    /// E8/S8: the File menu. Top-down: Save ⌘S, Save As… ⇧⌘S under it,
    /// Close ⌘W, Pin to screen. Each item keeps the editor-only targeting
    /// the first round-four items carried — they must never save, close or
    /// pin a non-editor window.
    @MainActor
    static func makeFileMenuItem(
        closeEditor: EditorCloseShortcutTarget?,
        saveEditor: EditorSaveShortcutTarget?,
        saveAs: EditorSaveAsShortcutTarget?,
        pinToScreen: EditorPinShortcutTarget?
    ) -> NSMenuItem {
        let fileMenu = NSMenu(title: "File")
        if let saveEditor {
            let save = NSMenuItem(
                title: "Save",
                action: #selector(EditorSaveShortcutTarget.saveEditorWindow(_:)),
                keyEquivalent: "s")
            save.target = saveEditor
            fileMenu.addItem(save)
        }
        if let saveAs {
            let saveAsItem = NSMenuItem(
                title: "Save As…",
                action: #selector(EditorSaveAsShortcutTarget.openSaveAsPanel(_:)),
                keyEquivalent: "s")
            saveAsItem.keyEquivalentModifierMask = [.command, .shift]
            saveAsItem.target = saveAs
            fileMenu.addItem(saveAsItem)
        }
        if let closeEditor {
            let close = NSMenuItem(
                title: "Close",
                action: #selector(EditorCloseShortcutTarget.closeEditorWindow(_:)),
                keyEquivalent: "w")
            close.target = closeEditor
            fileMenu.addItem(close)
        }
        if let pinToScreen {
            let pin = NSMenuItem(
                title: "Pin to screen",
                action: #selector(EditorPinShortcutTarget.pinEditorImage(_:)),
                keyEquivalent: "")
            // No key of its own launches it; the empty modifier mask keeps
            // the item's shape honest (an implicit ⌘ mask means nothing to
            // a keyless item).
            pin.keyEquivalentModifierMask = []
            pin.target = pinToScreen
            fileMenu.addItem(pin)
        }
        let item = NSMenuItem()
        item.submenu = fileMenu
        return item
    }

    /// toolbar-style-strip S4: puts the editor's Save key (a Settings choice)
    /// on the File menu's Save item; the other items keep theirs.
    @MainActor
    static func applyEditorSave(_ binding: HotkeyBinding, to menu: NSMenu) {
        let save = menu.items.compactMap(\.submenu).flatMap(\.items).first {
            $0.action == #selector(EditorSaveShortcutTarget.saveEditorWindow(_:))
        }
        save?.keyEquivalent = String(binding.key.character).lowercased()
        save?.keyEquivalentModifierMask = binding.modifiers.menuFlags
    }

    /// The key the File menu's Save item answers to, as a keycap reads it
    /// (⌃⌥⇧⌘ then the key) — what the editor's Save tooltip names. Without
    /// a menu (a detached test), the shipped ⌘S.
    @MainActor
    static func editorSaveTitle(in menu: NSMenu?) -> String {
        let save = menu?.items.compactMap(\.submenu).flatMap(\.items).first {
            $0.action == #selector(EditorSaveShortcutTarget.saveEditorWindow(_:))
        }
        guard let save, !save.keyEquivalent.isEmpty else { return EditorSaveShortcut.standard.displayTitle }
        let flags = save.keyEquivalentModifierMask
        var text = ""
        if flags.contains(.control) { text += "⌃" }
        if flags.contains(.option) { text += "⌥" }
        if flags.contains(.shift) { text += "⇧" }
        if flags.contains(.command) { text += "⌘" }
        return text + save.keyEquivalent.uppercased()
    }

    /// S3 (E3): the Edit menu. Four items and nothing else: Undo ⌘Z, Redo
    /// ⇧⌘Z, Copy ⌘C and Paste ⌘V. `autoenablesItems` stays the AppKit default,
    /// so each item is enabled only where the responder chain can actually
    /// run it — the editor responds to all four, a text field's field editor
    /// to its own, and a window that implements none of them (the drawing
    /// overlay, the whiteboard) leaves the item disabled, which is exactly
    /// what keeps their own key handling of the same keystroke working.
    @MainActor
    static func makeEditMenuItem() -> NSMenuItem {
        let editMenu = NSMenu(title: "Edit")
        let undo = NSMenuItem(
            title: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        undo.keyEquivalentModifierMask = [.command]
        let redo = NSMenuItem(
            title: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        let copy = NSMenuItem(
            title: "Copy", action: Selector(("copy:")), keyEquivalent: "c")
        copy.keyEquivalentModifierMask = [.command]
        let paste = NSMenuItem(
            title: "Paste", action: Selector(("paste:")), keyEquivalent: "v")
        paste.keyEquivalentModifierMask = [.command]
        for item in [undo, redo, copy, paste] { editMenu.addItem(item) }
        let item = NSMenuItem()
        item.submenu = editMenu
        return item
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    // MARK: - The quit road (S1, extended by the owner: "si sumalo")

    /// ⌘Q runs the SAME ask every other road out of the editor window runs
    /// (T3/S1 — Escape, ⌘W, the red button, and now the termination): it
    /// must never throw unsaved work away silently, and it must never ask
    /// about work that does not exist. The walk: with no dirty editor
    /// the termination proceeds NOW (`terminateNow` — quitting Stare never
    /// prompts about work that does not exist); with dirty editors the
    /// walk answers `terminateLater` and asks ONE WINDOW AT A TIME through
    /// `CaptureEditorWindow.resolveUnsavedEdits` — the same ONE sheet, its
    /// same frozen name, its same A4 re-entry guard, resolving IN PLACE so
    /// the walk never closes a window to move past it. A window that
    /// resolved (a Save that really landed, or an explicit Don't Save)
    /// moves the walk to the next; a Cancel — or a Save whose write never
    /// landed — resolves the termination away and the app STAYS ALIVE,
    /// every window, every edit standing. When every dirty window has
    /// answered, the reply seam says the app may die.
    ///
    /// The two seams exist so a test can drive
    /// `applicationShouldTerminate` directly and read the answer without a
    /// real quit; production takes both defaults.
    @MainActor
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // The system cannot re-ask while a later reply is pending; the
        // guard also keeps any candidate re-drive from forking the walk.
        guard !isTerminationPending else { return .terminateLater }
        pendingQuitWindows = quitEditorWindows()
            .filter { $0.editorContent?.hasUnsavedEdits == true }
        guard !pendingQuitWindows.isEmpty else {
            return .terminateNow
        }
        isTerminationPending = true
        askNextQuitWindow()
        return .terminateLater
    }

    /// The quit walk's window list (the seam): defaulted to the app's OWN
    /// windows filtered to the editors, so the walk only ever asks about an
    /// editor Stare owns — a test injects the list it drives the walk
    /// with.
    @MainActor
    var quitEditorWindows: () -> [CaptureEditorWindow] = {
        NSApp.windows.compactMap { $0 as? CaptureEditorWindow }
    }

    /// The quit walk's reply seam: `true` — the termination proceeds (the
    /// system's answer to `.terminateLater`); `false` — the termination is
    /// answered away and the app stays alive. Defaults to the NSApp reply
    /// a real quit resolves through; a test aims it at a witness.
    @MainActor
    var quitReply: (Bool) -> Void = {
        NSApp.reply(toApplicationShouldTerminate: $0)
    }

    /// The walk's own state (the quit road): the dirty windows still owed
    /// their ask, and whether the system is waiting for the walk's reply.
    @MainActor private var pendingQuitWindows: [CaptureEditorWindow] = []
    @MainActor private var isTerminationPending = false

    /// ONE WINDOW AT A TIME: the head of the pending list asks through the
    /// close seam's `resolveUnsavedEdits`; a resolved answer moves the walk
    /// to the next; an unresolved one (a Cancel, or a Save whose write
    /// never landed) stops it and answers the termination away.
    @MainActor
    private func askNextQuitWindow() {
        guard let window = pendingQuitWindows.first else {
            // Every dirty window resolved: the termination proceeds.
            pendingQuitWindows = []
            isTerminationPending = false
            quitReply(true)
            return
        }
        window.resolveUnsavedEdits { [weak self] resolved in
            guard let self else { return }
            MainActor.assumeIsolated {
                if resolved {
                    self.pendingQuitWindows.removeFirst()
                    self.askNextQuitWindow()
                } else {
                    self.pendingQuitWindows = []
                    self.isTerminationPending = false
                    self.quitReply(false)
                }
            }
        }
    }

    /// S11: at termination whatever is drawn and the boards' pages are stored
    /// one last time, so they come back at the next launch of the same boot.
    /// Cheap and lossless against the in-memory session by contract.
    func applicationWillTerminate(_ notification: Notification) {
        // S4: a board open at the quit leaves by the ordinary close path, so
        // the menu bar presentation goes back before the process goes away.
        overlay.closeBoardAtTermination()
        overlay.saveSession()
        // A dragged capture only lives on disk while a drop can take it, so the
        // quit sweeps what no drop can still be holding: files older than the
        // grace go, a drop made moments ago stays readable for the receiver.
        CaptureFileDragSource.removeAllDragFiles(
            olderThan: CaptureFileDragSource.quitGrace,
            log: { Diag.log($0) }
        )
    }

    /// The hourly tick behind the automatic update check; a check that is
    /// not due never reaches the network.
    @MainActor private var updateCheckTimer: Timer?

    /// One automatic update check, when checks are on.
    @MainActor
    private func runScheduledUpdateCheck() {
        guard preferences.updateSchedule != .never else { return }
        Task { @MainActor in await UpdateFlow.checkIfDue(model: preferences) }
    }

    /// Marks the guide as seen, once. Idempotent, so reopening it from Settings
    /// never flips the flag (S3); writing through the preferences model
    /// also carries the legacy per-key migration into the blob on the first
    /// save.
    @MainActor
    private func markOnboardingComplete() {
        guard !preferences.hasCompletedOnboarding else { return }
        preferences.hasCompletedOnboarding = true
        Diag.log("onboarding marked complete")
    }
}
