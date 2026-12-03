import AppKit
import StareCore
import os

/// The capture calls the probe makes, narrowed from `CaptureService` so the
/// adapter's wiring can run against a fake in the `StareTests` runner. (The
/// capture-key protocol `ScreenCapturing` does not carry the reduced-size
/// async capture the probe uses.) `CaptureService` conforms implicitly, so
/// callers keep passing it unchanged.
protocol ProbeCaptureService: AnyObject {
    var hasPermission: Bool { get }
    func requestPermission()
    func captureDisplay(_ displayID: CGDirectDisplayID, downscale: CGFloat) async throws -> CGImage
}

extension CaptureService: ProbeCaptureService {}

/// The real `ScreenRecordingClient` Stare ships: every method answers the same
/// TCC question with the same call the capture path makes, so the onboarding
/// model observes exactly what a real capture would run into.
///
/// - `preflight()` is `CGPreflightScreenCaptureAccess()`, the non-prompting
///   check `CaptureService.hasPermission` uses.
/// - `request()` is `CGRequestScreenCaptureAccess()`, what
///   `CaptureService.requestPermission()` does at launch.
/// - `canCapture()` runs the smallest real capture the app knows how to do:
///   the live-blur frame path (`CaptureService.captureDisplay(_:downscale:)`,
///   which is `SCShareableContent.excludingDesktopWindows` +
///   `ScreenContent.prepare` + `SCScreenshotManager.captureImage`, at a
///   reduced pixel size instead of full framebuffer size, falling back to the
///   full size before it answers false). Since B6 the probe's pixels include
///   every Stare window like the real capture does — the same gesture-surface
///   registry the capture seams sync — but a probe runs with no gesture live,
///   so the filter it rides reduces to "nothing of Stare's own excluded",
///   which never blocks it: the probe still answers what it always did —
///   whether a real capture succeeds. It is a fair probe because it is the
///   production capture path end to end — sharing content, filter and
///   screenshot included — on the same display the capture key targets, so
///   a pass means a real capture succeeds, which is exactly what drawing over
///   the screen needs, and a per-process grant that has not landed yet fails
///   it. It blocks the calling thread on a semaphore, the same way the
///   synchronous `CaptureService.captureDisplay(_:)` already blocks its caller.
/// - `openPrivacySettings()` opens System Settings exactly on the Screen
///   Recording privacy pane.
final class SystemScreenRecordingClient: ScreenRecordingClient, @unchecked Sendable {
    /// Where the probe reports why a capture failed. The permission pane shows
    /// the same failure as "granted, restart needed", so without this line the
    /// real ScreenCaptureKit error is unrecoverable after the fact.
    private static let log = Logger(subsystem: "dev.alvaldes.stare", category: "screenRecording")

    private let captureService: any ProbeCaptureService

    /// The size the last successful probe answered with, per display, so a
    /// display that only works at full size stops paying for a reduced attempt
    /// on every refresh. `ProbeCapturePlan` owns the rule and its tests; this
    /// adapter only performs the captures. Touched from the main-thread refresh
    /// only.
    private var plan = ProbeCapturePlan()

    /// While one probe is still in flight, the refresh returns the last known
    /// answer instead of launching another capture. The bounded wait does not
    /// cancel the detached capture it abandoned, so a persistently stalled
    /// ScreenCaptureKit call would otherwise accumulate one orphaned capture
    /// per refresh tick while the caller has already returned. `ProbeInFlight`
    /// owns the rule and its tests; this adapter only obeys it. Touched from
    /// the main-thread refresh only.
    private var inFlight = ProbeInFlight()

    /// Reuses the app's own capture service, so the probe cannot drift from
    /// what capturing actually does.
    /// How long one probe attempt waits: `ProbeCaptureSize.timeout` in the
    /// app; tests that drive a hung capture shorten it.
    private let probeTimeout: TimeInterval

    init(captureService: any ProbeCaptureService, probeTimeout: TimeInterval = ProbeCaptureSize.timeout) {
        self.captureService = captureService
        self.probeTimeout = probeTimeout
    }

    func preflight() -> Bool {
        captureService.hasPermission
    }

    func request() -> Bool {
        captureService.requestPermission()
        return captureService.hasPermission
    }

    func canCapture() -> Bool {
        // A second call while a probe pass is still in flight returns the last
        // known answer without starting another capture the timeout will never
        // reap. Once that pass has stalled for longer than `rearmAfter`, the
        // guard retires it and this call starts a fresh probe, so a hung
        // ScreenCaptureKit call cannot answer "cannot capture" until restart.
        switch inFlight.begin() {
        case .answer(let known):
            return known
        case .proceed(let pass):
            return runProbe(pass: pass)
        }
    }

    /// One probe pass: pick the display the front-most window sits on and try
    /// the sizes `ProbeCapturePlan` allows for it.
    private func runProbe(pass: ProbeInFlight.Pass) -> Bool {
        // The probe must vouch for the capture the app actually performs, and
        // that capture targets the display holding the front-most window. A
        // probe pointed at a different display — the main one, or a display
        // that cannot be captured at all — fails while capturing works, and
        // the permission UI reads that failure as a missing permission.
        guard let screen = FrontWindowLocator.frontmostNormalWindowScreen()
            ?? NSScreen.screens.first,
            let displayID = Self.displayID(of: screen) else {
            Self.log.error("probe: no display to capture")
            inFlight.finish(pass, answer: false)
            return false
        }

        // The reduced capture is the cheap answer, the full-size one is the
        // capture the capture key takes, so the probe is never stricter than the
        // capture it vouches for. `ProbeCapturePlan` owns which sizes are tried
        // and remembers the one that worked — one capture per refresh once a
        // size is known, instead of two every second.
        //
        // Captures started by this pass, so a completion from an abandoned
        // attempt cannot free the pass while a later attempt is still running.
        var started = 0
        var lastAttemptTimedOut = false
        let captured = plan.run(displayID: displayID, displayDownscale: Self.probeDownscale(for: screen)) { downscale in
            started += 1
            let attempt = started
            lastAttemptTimedOut = false
            let failure = Self.capture(
                displayID: displayID,
                downscale: downscale,
                using: captureService,
                timeout: probeTimeout
            ) { error in
                // This capture ended after the wait stopped waiting for it —
                // or is confirming an answer this pass already recorded. Only
                // the newest attempt of the pass may free the guard, and
                // `ProbeInFlight` ignores a pass a newer probe displaced.
                DispatchQueue.main.async {
                    guard attempt == started else { return }
                    self.inFlight.finish(pass, answer: error == nil)
                }
            }
            if let failure {
                lastAttemptTimedOut = failure is ProbeTimeout
                let error = failure as NSError
                Self.log.error(
                    "probe capture failed display=\(displayID) downscale=\(downscale, privacy: .public) error=\(error.domain, privacy: .public)/\(error.code) \(error.localizedDescription, privacy: .public)"
                )
            }
            return failure
        }

        // When the last attempt's wait expired, the capture it abandoned may
        // still be running, so the pass stays in flight — the next refresh
        // repeats this answer instead of launching another capture — and the
        // capture's completion frees the guard with the real answer. A pass
        // that stays abandoned longer than `ProbeInFlight.rearmAfter` is
        // retired by the next probe, so this hold can never last until a
        // restart. A pass whose last capture answered within the wait is
        // finished here.
        if lastAttemptTimedOut {
            inFlight.timeOut(pass, answer: false)
        } else {
            inFlight.finish(pass, answer: captured)
        }
        return captured
    }

    /// One capture attempt, blocked on until it finishes or until
    /// `timeout` (`ProbeCaptureSize.timeout` in the app) runs out: `captureDisplay` is async and
    /// `ScreenRecordingClient` is not, so a detached task does the work and this
    /// thread waits, exactly like the synchronous capture path. The main thread
    /// has nothing else to do in between — the caller is the permission model's
    /// refresh — but a stalled ScreenCaptureKit call must not hang it, so the
    /// wait is bounded. Worst case for a first probe on an unknown display is
    /// one attempt per size, each bounded by that timeout.
    ///
    /// The timeout does not cancel the capture: it keeps running detached, and
    /// `onCompletion` reports how it really ended — `nil` for success — on an
    /// arbitrary queue, possibly long after this call returned. That is what
    /// lets the in-flight guard free the pass only when the abandoned capture
    /// is actually gone.
    ///
    /// Returns the failure, or nil when the capture succeeded.
    private static func capture(
        displayID: CGDirectDisplayID,
        downscale: CGFloat,
        using captureService: any ProbeCaptureService,
        timeout: TimeInterval,
        onCompletion: @escaping (Error?) -> Void
    ) -> Error? {
        let semaphore = DispatchSemaphore(value: 0)
        var failure: Error?

        Task.detached(priority: .userInitiated) {
            defer { semaphore.signal() }
            do {
                _ = try await captureService.captureDisplay(
                    displayID,
                    downscale: downscale
                )
                onCompletion(nil)
            } catch {
                failure = error
                onCompletion(error)
            }
        }

        if semaphore.wait(timeout: .now() + timeout) == .timedOut {
            return ProbeTimeout()
        }
        return failure
    }

    func openPrivacySettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!
        NSWorkspace.shared.open(url)
        Diag.log("opened screen recording privacy pane")
    }

    /// How much the probe divides the primary display's pixels by.
    ///
    /// The factor follows the display instead of being a fixed constant: a
    /// constant tuned for one display collapses a bigger one into a
    /// configuration ScreenCaptureKit rejects, and a rejected probe reads as a
    /// missing permission. `ProbeCaptureSize` owns the floor and its rationale.
    private static func probeDownscale(for screen: NSScreen) -> CGFloat {
        let scale = screen.backingScaleFactor
        return ProbeCaptureSize.downscale(
            pixelWidth: Int((screen.frame.width * scale).rounded()),
            pixelHeight: Int((screen.frame.height * scale).rounded())
        )
    }

    /// The display behind a screen, the one a capture of "the screen" starts
    /// from.
    private static func displayID(of screen: NSScreen) -> CGDirectDisplayID? {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        return (screen.deviceDescription[key] as? NSNumber)?.uint32Value
    }
}

/// The probe waited as long as it is allowed to and ScreenCaptureKit never
/// answered. Reported as a plain failure: no capture happened, so the probe may
/// not claim the permission works.
struct ProbeTimeout: LocalizedError {
    var errorDescription: String? {
        "The capture probe timed out after \(ProbeCaptureSize.timeout) s"
    }
}
