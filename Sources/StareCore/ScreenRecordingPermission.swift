import Foundation

/// A client the app implements to answer the three Screen Recording questions
/// with real system calls, so the permission model can be tested with a fake
/// (T4/S1–S2). Each method stands for one TCC query on
/// `kTCCServiceScreenCapture`:
///
/// - `preflight()` — `CGPreflightScreenCaptureAccess`: a non-prompting,
///   synchronous "does TCC say this process may capture?" check.
/// - `request()` — `CGRequestScreenCaptureAccess`: shows the TCC consent
///   prompt if the decision is still undecided; its return value only
///   reflects the current process, and a fresh grant usually lands only
///   after the user flips the switch and the app restarts.
/// - `canCapture()` — a real capture probe (whatever the app already tries
///   when it captures a frame): answers whether a capture actually succeeds
///   right now, which can be false even when preflight is true, because TCC
///   applies the grant per process. Only `ScreenRecordingPermission.probe()`
///   — the explicit, user-triggered operation — may call this; a plain
///   `refresh()` never does (screen-permission S1).
/// - `openPrivacySettings()` — opens System Settings on the Screen Recording
///   pane (`x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture`).
public protocol ScreenRecordingClient: Sendable {
    /// Non-prompting TCC check: may this process capture the screen?
    func preflight() -> Bool
    /// Prompts the TCC consent dialog if undecided and reports whether the
    /// current process can capture afterwards.
    func request() -> Bool
    /// Real probe: does an actual capture succeed right now?
    func canCapture() -> Bool
    /// Opens System Settings on the Screen Recording privacy pane.
    func openPrivacySettings()
}

/// What Screen Recording looks like from inside this process, with English
/// copy for the onboarding and Settings UI.
public enum ScreenRecordingAccess: Equatable, Sendable {
    /// TCC has not granted Screen Recording to this app.
    case denied
    /// TCC granted it and a capture actually succeeds in this process.
    case granted
    /// TCC granted it, but this process still cannot capture: the app has to
    /// be restarted for the per-process grant to take effect.
    case grantedPendingRestart

    public var title: String {
        switch self {
        case .denied: "Screen Recording off"
        case .granted: "Screen Recording on"
        case .grantedPendingRestart: "Screen Recording on"
        }
    }

    public var detail: String {
        switch self {
        case .denied:
            "Stare needs Screen Recording to draw over the screen."
        case .granted:
            "Stare can draw over the screen."
        case .grantedPendingRestart:
            "Screen Recording is granted, but this Stare cannot capture yet. Quit and reopen Stare to finish; if it still says this after a restart, switch Stare off and on in System Settings → Screen Recording."
        }
    }

    /// Invariant: true only for `.granted`. A pending-restart state must
    /// never be mistaken for a working permission.
    public var isGranted: Bool {
        if case .granted = self { return true }
        return false
    }
}

/// Observes a state change reported by `ScreenRecordingPermission`. Tag a
/// registration from `addObservation(_:)` with it, and release it with
/// `removeObservation(_:)` — an observation the caller drops this way hears
/// no more.
public struct ScreenRecordingObservation: Hashable, Sendable {
    fileprivate let id: UUID
}

/// Observable state machine over the injected `ScreenRecordingClient`
/// (T4/S1–S2). This class is **`@MainActor`-confined**: the app reads and
/// drives it from AppKit callbacks on the main thread, so `onChange` always
/// fires there too.
///
/// It owns no timers and no AppKit: nothing refreshes itself. The app (T5)
/// calls `refresh()` when the onboarding window is open — on a short interval
/// and on `NSApplication.didBecomeActiveNotification`, so returning from
/// System Settings re-reads the state — calls `requestAccess()` from the
/// guide's primary button, and calls `openSettings()` to send the user to the
/// Screen Recording pane.
///
/// `refresh()` is **capture-free**: it consults the non-prompting TCC answers
/// only and never starts the real capture probe, so opening the board, the
/// guide's poll and the Permissions pane can never produce a system dialog
/// (screen-permission S1/S2). The real capture runs only through `probe()`,
/// the explicit operation a user action alone triggers — the Permissions
/// pane's Refresh button today.
@MainActor
public final class ScreenRecordingPermission {
    /// Set when the app sends the user into System Settings (image-frame-rotation
    /// follow-up): from that moment the proof this process holds is stale by
    /// construction — the grant may have been switched off and on while we were
    /// away — so the state must not claim `.granted` until a probe or a real
    /// capture proves it again.
    private var proofIsStale = false
    private let client: any ScreenRecordingClient
    public private(set) var access: ScreenRecordingAccess = .denied

    /// Called on the main thread whenever `access` actually changes; a
    /// repeated `refresh()` with the same answers fires nothing.
    
    /// The onboarding guide owns this single callback (`OnboardingModel.init`),
    /// so every OTHER consumer — today the settings probe (`PermissionProbe`),
    /// owner pass 2026-12-04, S1 — registers on the observer list instead with
    /// ``addObservation(_:)``, and releases with
    /// ``removeObservation(_:)``.
    public var onChange: ((ScreenRecordingAccess) -> Void)?

    /// The small observer list beside the single `onChange`: every consumer
    /// beyond the onboarding guide registers here and holds its entry until
    /// it releases it.
    ///
    /// Stored nonisolated so a consumer can still release its entry from its
    /// own `deinit` — which runs nonisolated even for a `@MainActor` class.
    /// In practice every register, release and report happens on the main
    /// thread: the whole permission is main-actor-confined, and its callers
    /// — the guide and the settings probe — live and die on the main thread
    /// with it.
    nonisolated(unsafe) private var observations: [UUID: (ScreenRecordingAccess) -> Void] = [:]

    /// Registers an observer that is called on the main thread whenever
    /// `access` actually changes — the same rule `onChange` lives by, and a
    /// state the permission already held fires nothing. Returns the
    /// observation to release with ``removeObservation(_:)`` when the
    /// consumer goes away.
    @discardableResult
    public nonisolated func addObservation(
        _ observe: @escaping (ScreenRecordingAccess) -> Void
    ) -> ScreenRecordingObservation {
        let id = UUID()
        observations[id] = observe
        return ScreenRecordingObservation(id: id)
    }

    /// Releases an observation: the permission drops the handler and never
    /// calls it again. `onChange` is unaffected. Nonisolated so a consumer
    /// can release from its own `deinit` (see the list's note above).
    public nonisolated func removeObservation(_ observation: ScreenRecordingObservation) {
        observations[observation.id] = nil
    }

    /// - Parameter client: the system-backed answers (`ScreenRecordingClient`
    ///   documents which TCC query each method stands for).
    public init(client: any ScreenRecordingClient) {
        self.client = client
    }

    /// Re-reads the permission **without capturing anything** and returns the
    /// observed state — answers from the non-prompting TCC queries only.
    ///
    /// Rules:
    /// - `preflight()` false → `.denied`; nothing else is consulted.
    /// - `preflight()` true → the state the last real capture evidence
    ///   established (screen-permission S7): `.granted` while real capture
    ///   evidence proven it and no later real capture has demoted it, else
    ///   `.grantedPendingRestart`. The state is only as fresh as its
    ///   evidence: a refresh cannot re-prove anything without capturing
    ///   (screen-permission S1) and does not — the proof arrives when the app
    ///   captures for real (`noteCaptureSucceeded()`, an explicit `probe()`,
    ///   or observation of a failed capture). `.denied` reports the TCC word
    ///   whatever the evidence said; a demoted grant is
    ///   `.grantedPendingRestart`, the state's copy names the honest ways out.
    ///
    /// `onChange` fires only when the value actually changes.
    ///
    /// `onChange` fires only when the value actually changes.
    @discardableResult
    public func refresh() -> ScreenRecordingAccess {
        if client.preflight() {
            let stillProven = access == .granted && !proofIsStale
            return report(stillProven ? .granted : .grantedPendingRestart)
        } else {
            return report(.denied)
        }
    }

    /// The explicit real-capture probe: runs a real capture through the client
    /// (`canCapture()`) and reports what it proved. **Only a user action may
    /// trigger this** — the Permissions pane's Refresh button and the guide's
    /// Check again today — because a real capture with the per-process grant
    /// missing is exactly what shows macOS's "bypass the system private
    /// window picker" dialog. Its capture is real capture evidence too, so its
    /// answer holds until another real capture says otherwise (S7).
    ///
    /// Rules:
    /// - `preflight()` false → `.denied`, the same short-circuit the refresh
    ///   rule has, without any capture: TCC says no, so the probe has nothing
    ///   to prove.
    /// - `preflight()` true and the capture succeeds → `.granted`; the state
    ///   is proven from now on, so later capture-free `refresh()` calls keep
    ///   it.
    /// - `preflight()` true and the capture fails → `.grantedPendingRestart`:
    ///   granted, but this process cannot capture yet (the restart talk of
    ///   the state's copy applies; see `refresh()`).
    ///
    /// `onChange` fires only when the value actually changes.
    @discardableResult
    public func probe() -> ScreenRecordingAccess {
        proofIsStale = false
        guard client.preflight() else { return report(.denied) }
        return report(client.canCapture() ? .granted : .grantedPendingRestart)
    }

    /// Observes a real capture the app performed and that succeeded: the
    /// capture succeeded, so Screen Recording is proven for this process
    /// (screen-permission S7). The observation itself never captures — its
    /// evidence is a capture that already happened elsewhere — so the state
    /// passes to `.granted` and later capture-free refreshes keep reporting it.
    /// `onChange` fires only when the value actually changes.
    @discardableResult
    public func noteCaptureSucceeded() -> ScreenRecordingAccess {
        proofIsStale = false
        return report(.granted)
    }

    /// Observes a real capture the app performed that failed because Screen
    /// Recording is missing (`CaptureError.permissionDenied` at the delivery
    /// seam). The observation itself never captures. When TCC still grants the
    /// permission (`preflight()` true), the failure is the honest per-process
    /// truth: `.grantedPendingRestart` — even when an earlier capture in this
    /// run had proven `.granted`, because the state can only be as fresh as
    /// its evidence (screen-permission S7). When TCC has not granted at all,
    /// the same failure reads `.denied`, the same short-circuit the refresh
    /// rule has: a missing grant is never "granted pending". `onChange` fires
    /// only when the value actually changes.
    @discardableResult
    public func noteCaptureDenied() -> ScreenRecordingAccess {
        proofIsStale = false
        guard client.preflight() else { return report(.denied) }
        return report(.grantedPendingRestart)
    }

    /// Publishes the state when it actually changed; a repeated answer fires
    /// nothing. `onChange` fires first — the onboarding guide's own callback —
    /// then the registered observations (owner pass 2026-12-04, S1).
    private func report(_ newState: ScreenRecordingAccess) -> ScreenRecordingAccess {
        if newState != access {
            access = newState
            onChange?(newState)
            for observe in observations.values {
                observe(newState)
            }
        }
        return access
    }

    /// Asks the system for the permission (`request()`, exactly once per
    /// call) and then refreshes, so the caller observes the post-request
    /// state — which is `.grantedPendingRestart` or `.denied` in practice,
    /// because a fresh TCC grant only becomes usable after a restart. No
    /// capture is started: proving the grant is `probe()`'s job.
    @discardableResult
    public func requestAccess() -> ScreenRecordingAccess {
        _ = client.request()
        return refresh()
    }

    /// Forwards to the client exactly once per call: opens System Settings on
    /// the Screen Recording privacy pane.
    public func openSettings() {
        // The user is going where the grant lives: after this nothing here can
        // claim `.granted` until it has been proven again (S7).
        proofIsStale = true
        client.openPrivacySettings()
    }
}
