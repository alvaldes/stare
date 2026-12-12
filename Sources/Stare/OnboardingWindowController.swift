import AppKit
import Combine
import SwiftUI
import StareCore

/// `OnboardingModel`, the observable shell over `ScreenRecordingPermission`
/// the guide's view binds to, lives in StareCore so its mirroring rules are
/// covered by tests. This file owns the window itself.

/// Owns the onboarding window (T5/S1–S3). Follows the pattern an `.accessory`
/// app needs to open a real key window (`NSApp.activate()` +
/// `orderFrontRegardless()` + a next-runloop re-assert, like
/// `SettingsWindowController` and `CaptureEditorController`), sits above every
/// window the drawing overlay owns, and drives the permission model while it
/// is visible.
///
/// Every close path — "Not now", Continue, the title-bar close button, or a
/// relaunch — reports the guide as finished, so closing it without granting
/// the permission still marks onboarding complete (S3: it never reappears on
/// its own).
@MainActor
final class OnboardingWindowController: NSObject, NSWindowDelegate {
    private let model: OnboardingModel
    /// Which step the guide shows: the welcome on a first run, then the
    /// permission. Read by the self test.
    let flow = OnboardingFlow()
    /// The binding the welcome shows for drawing over the screen, read when
    /// the welcome renders.
    private let drawHotkey: () -> HotkeyBinding
    /// The guide's window, once shown; read by the self test.
    private(set) var window: NSWindow?
    private var refreshTimer: Timer?
    private var didBecomeActiveObserver: NSObjectProtocol?
    private var finished = false

    /// Dismisses whatever drawing surface is armed before the guide opens, so
    /// the two never fight for z-order (the guide reads the screen, the
    /// overlay covers it).
    private let onDismissOverlay: () -> Void
    /// Reported exactly once per guide session: `true` when the user pressed
    /// Continue (the caller marks onboarding complete and opens Settings),
    /// `false` when the guide closed any other way.
    private let onFinish: (Bool) -> Void

    /// The permission state the guide is showing; read by the self test.
    var access: ScreenRecordingAccess { model.access }

    init(
        permission: ScreenRecordingPermission,
        drawHotkey: @escaping () -> HotkeyBinding = { HotkeyAction.drawOverlay.defaultBinding },
        onDismissOverlay: @escaping () -> Void,
        onFinish: @escaping (Bool) -> Void
    ) {
        self.model = OnboardingModel(permission: permission)
        self.drawHotkey = drawHotkey
        self.onDismissOverlay = onDismissOverlay
        self.onFinish = onFinish
        super.init()
        model.onAccessChanged = { [weak self] _ in self?.observeTerminalState() }
    }

    // MARK: Showing

    /// Opens the guide at `step`: `.welcome` on a first run, `.permission`
    /// (the default) when the guide is reopened from the menu bar or Settings.
    func show(startingAt step: OnboardingFlow.Step = .permission) {
        flow.start(at: step)
        onDismissOverlay()

        let window = self.window ?? makeWindow()
        self.window = window
        window.center()
        finished = false

        // An `.accessory` app opens a real key window by activating first,
        // ordering front regardless, and re-asserting once the activation
        // settles (next runloop turn).
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        clearInitialFocus(in: window)
        reassertActivationAfterShow(window: window)
        observeStepChanges()

        startObserving()
        refreshPermission()
        Diag.log("onboarding opened step=\(flow.step) state=\(model.access)")
    }

    /// A titled window in an accessory app already becomes key; the self test
    /// still asserts this, because the guide is useless if it cannot take the
    /// click that reaches System Settings.
    private func makeWindow() -> NSWindow {
        // Fixed content size: the guide is one card of copy and buttons.
        let size = CGSize(width: 460, height: 430)
        let hosting = NSHostingView(rootView: OnboardingStepsView(
            flow: flow,
            model: model,
            drawHotkey: drawHotkey,
            onContinue: { [weak self] in self?.continueToSettings() },
            onRestart: { [weak self] in self?.restartApp() },
            onNotNow: { [weak self] in self?.window?.close() }
        ))
        // The root view fills the window with a flexible `.frame`, so the
        // hosting view's default self-sizing constraints would drive the
        // window to the view's maximum fitting size. Self-sizing stays off:
        // the window is the fixed size, the view fills it.
        hosting.sizingOptions = []
        hosting.frame = CGRect(origin: .zero, size: size)

        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: size),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Stare"
        window.isReleasedWhenClosed = false
        window.delegate = self
        // The band is `SurfaceLevel`: the overlay lowest of it, then the
        // pickers, the palette and the capture cards. The sheet's level keeps
        // the guide readable no matter what the app has armed.
        window.level = SurfaceLevel.sheet
        window.collectionBehavior = [.fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.contentView = hosting
        window.setContentSize(size)
        return window
    }

    // MARK: Driving the model

    private func startObserving() {
        guard refreshTimer == nil, didBecomeActiveObserver == nil else { return }

        // Coming back from System Settings re-reads the state (S2).
        didBecomeActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refreshPermission()
        }

        // A short poll while the guide is visible catches the switch flip even
        // when activation does not change.
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.refreshPermission()
        }
    }

    private func stopObserving() {
        refreshTimer?.invalidate()
        refreshTimer = nil
        if let observer = didBecomeActiveObserver {
            NotificationCenter.default.removeObserver(observer)
            didBecomeActiveObserver = nil
        }
    }

    /// Re-reads the permission. Once a real capture has succeeded in this
    /// process the state is terminal: a per-process grant cannot become
    /// pending-restart again without a restart, so skipping the probe keeps
    /// the timer tick free of captures.
    private func refreshPermission() {
        guard model.access != .granted else { return }
        model.refresh()
    }

    /// Once granted there is nothing left to poll: the state cannot change
    /// without a restart.
    private func observeTerminalState() {
        if model.access == .granted {
            stopObserving()
        }
    }

    // MARK: Closing

    /// Continue (S2): enabled only when the access is granted. Reports the
    /// finish first so the flag is written before the Settings window opens,
    /// then closes the guide.
    private func continueToSettings() {
        finish(continueToSettings: true)
        window?.close()
    }

    /// Relaunches Stare via `NSWorkspace` so the per-process TCC grant lands
    /// in the fresh process (S2).
    private func restartApp() {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(
            at: Bundle.main.bundleURL,
            configuration: configuration
        ) { _, error in
            if let error { Diag.log("relaunch failed: \(error)") }
        }
        finish(continueToSettings: false)
        NSApp.terminate(nil)
    }

    private func finish(continueToSettings: Bool) {
        guard !finished else { return }
        finished = true
        stopObserving()
        onFinish(continueToSettings)
        Diag.log("onboarding finished continueToSettings=\(continueToSettings)")
    }

    func windowWillClose(_ notification: Notification) {
        // Any queued re-assert belongs to a window that no longer exists, so
        // it must not run into whatever the process does after the close.
        cancelQueuedReassert()
        // Any close without Continue still marks the guide as seen (S3).
        finish(continueToSettings: false)
    }

    /// The open's re-assert, one runloop turn later — the same pattern the
    /// settings window uses. The queued turn is a stored, cancellable item:
    /// the window's close path cancels it (its `windowWillClose`), a later
    /// `show` cancels and re-arms the latest, and the body's own `isVisible`
    /// guard answers nothing for an already-closed guide. This is the gate
    /// that keeps the queued `NSApp.activate` + `makeKeyAndOrderFront` re-assert
    /// from re-activating a dead state into whatever runs after the guide's
    /// owner is gone.
    private var queuedReassert: DispatchWorkItem?

    private func reassertActivationAfterShow(window: NSWindow) {
        queuedReassert?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, let window = self.window, window.isVisible else { return }
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
            window.orderFrontRegardless()
            self.clearInitialFocus(in: window)
        }
        queuedReassert = work
        DispatchQueue.main.async(execute: work)
    }

    // MARK: Initial focus

    private var stepObserver: AnyCancellable?

    /// No control of the guide holds keyboard focus when a step appears: the
    /// focus ring shows only after the user's first Tab. AppKit hands the
    /// first key view focus when a window is first made key, and SwiftUI
    /// gives it to the first focusable control of a new step, so the window
    /// takes first responder back after each. Return and Escape keep working,
    /// because they are key equivalents of the window.
    private func clearInitialFocus(in window: NSWindow) {
        window.makeFirstResponder(nil)
    }

    /// A new step replaces every control on screen, so it starts unfocused
    /// too. Cleared on the next turn, after SwiftUI has inserted the step.
    private func observeStepChanges() {
        guard stepObserver == nil else { return }
        stepObserver = flow.$step
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] _ in
                DispatchQueue.main.async {
                    guard let self, let window = self.window, window.isVisible else { return }
                    self.clearInitialFocus(in: window)
                }
            }
    }

    private func cancelQueuedReassert() {
        queuedReassert?.cancel()
        queuedReassert = nil
    }
}
