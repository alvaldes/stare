import AppKit
import ScreenCaptureKit

/// Reads screen pixels. Everything here needs the Screen Recording permission,
/// which is why drawing never touches this type.
protocol ScreenCapturing {
    var hasPermission: Bool { get }
    /// Asks macOS once; the user answers in System Settings.
    func requestPermission()
    /// One display at its native pixel size, with Stare's own windows excluded.
    func captureDisplay(_ displayID: CGDirectDisplayID) throws -> CGImage
    /// B11: what ONE capture operation runs over — the whole screen work one
    /// hotkey press does. The plain `captureDisplay(_:)` re-enumerated every
    /// on-screen window (`SCShareableContent.excludingDesktopWindows`, the
    /// expensive part of a capture) on every call, and one press touched it
    /// through several of those: the per-display canvas stock plus the capture
    /// of the result — measured at roughly one enumeration per display per
    /// press, with the main thread waiting on a semaphore the whole time.
    func beginCaptureOperation() -> CaptureOperation
}

/// What ONE capture operation carries (T11/B11): ONE snapshot of the
/// shareable content for every display that operation touches — the canvas
/// stocks and the result alike — and ONE screenshot per display, whose pixels
/// the operation's repeat asks return. A screenshot of the same display asks
/// may not happen twice inside one operation: the already-captured image is
/// the answer.
protocol CaptureOperation {
    /// This operation's pixels for one display: the first ask captures; any
    /// later ask in the SAME operation reuses what it captured.
    func captureDisplay(_ displayID: CGDirectDisplayID) throws -> CGImage
}

extension ScreenCapturing {
    /// The per-call behaviour for conformers with no capture machinery of
    /// their own: every `captureDisplay(_:)` call is one whole operation of
    /// its own — one snapshot, one screenshot — which is exactly what the
    /// plain method always meant. With this default in place, every fake the
    /// tests already have keeps compiling and keeps observing the calls it
    /// counts, only through the operation the routes now run over (B11).
    func beginCaptureOperation() -> CaptureOperation {
        FreshCaptureOperation { displayID in try self.captureDisplay(displayID) }
    }
}

/// The default operation: nothing carried between calls, one whole
/// enumeration and one screenshot per ask.
struct FreshCaptureOperation: CaptureOperation {
    private let capture: (CGDirectDisplayID) throws -> CGImage

    init(capture: @escaping (CGDirectDisplayID) throws -> CGImage) {
        self.capture = capture
    }

    func captureDisplay(_ displayID: CGDirectDisplayID) throws -> CGImage {
        try capture(displayID)
    }
}

/// The whole discipline of ONE capture operation — ONE snapshot, at most ONE
/// screenshot per display, pixels reused — over injected machinery, so the
/// test runner can count it against the real disciplinary code without Screen
/// Recording; production binds this type in
/// `CaptureService.beginCaptureOperation` (B11).
///
/// The capture stays synchronous to its caller: the slow path spawns the
/// detached ScreenCaptureKit task and waits on its semaphore, exactly the
/// shape `CaptureService.captureDisplay(_:)` always had. The operation's
/// calls serialize in the order callers make them — the whole slow path holds
/// the lock from the fast-path check to the semaphore wait — so even when
/// the arm's detached stock capture and the awaited capture of the result
/// cross in flight, the second ask cannot take a second snapshot or shoot
/// the same display again: it waits in line and then reads what the first
/// call stored. The detached task never touches `callLock`. The wait is
/// bounded by `timeout`: an ask whose capture does not answer in time throws
/// `CaptureError.timedOut`, cancels its task and marks its call abandoned, so
/// a capture that lands later stores neither snapshot nor pixels. Because a
/// timed-out task can outlive its caller, the operation's state is read and
/// written under `stateLock`, which also makes the task's writes visible to
/// the resumed caller.
final class OneSnapshotCapture<Snapshot>: CaptureOperation {
    /// The ONE shareable-content snapshot of this operation (B11 head 1),
    /// taken by the first ask that needs it. A FAILED enumeration leaves it
    /// nil, so the next ask takes it again — a failed operation never keeps
    /// a nothing and calls it taken.
    private var snapshot: Snapshot?
    /// The pixels each display's ONE shot produced (B11 head 2) — cached right
    /// in the detached task, before the ask's caller is signalled, so every
    /// later ask of the same display inside this operation answers with the
    /// very image. Only a successful shot caches anything.
    private var pixels: [CGDirectDisplayID: CGImage] = [:]
    /// Serializes the operation's capture calls (see the class comment for
    /// why the lock may be held across the slow path's semaphore wait).
    private let callLock = NSLock()
    /// Guards `snapshot`, `pixels` and each call's `PendingCall`. Never held
    /// across an await or a wait: a detached task that outlives its timed-out
    /// caller still writes through it, so the operation's state stays
    /// consistent with the asks that come after.
    private let stateLock = NSLock()
    /// How long one ask waits on its detached capture. ScreenCaptureKit can
    /// leave a request unanswered (measured under parallel test load); an
    /// unbounded wait parks the caller — the main thread — forever.
    private let timeout: TimeInterval

    /// One ask's rendezvous with its detached capture. `abandoned` is set when
    /// the ask timed out: whatever the capture produces afterwards is never
    /// stored as the operation's snapshot or pixels.
    private final class PendingCall {
        var outcome: Result<CGImage, Error> = .failure(CaptureError.noImage)
        var abandoned = false
    }

    private let hasPermission: () -> Bool
    private let enumerate: () async throws -> Snapshot
    private let shoot: (CGDirectDisplayID, Snapshot) async throws -> CGImage
    /// B11's diagnostics keep today's one log line per shot, so a repeated
    /// ask says here what it is — a REUSE, not a re-capture. Nil in the
    /// types the tests drive directly.
    private let onReuse: (CGDirectDisplayID, CGImage) -> Void

    init(
        hasPermission: @escaping () -> Bool,
        enumerate: @escaping () async throws -> Snapshot,
        shoot: @escaping (CGDirectDisplayID, Snapshot) async throws -> CGImage,
        onReuse: @escaping (CGDirectDisplayID, CGImage) -> Void = { _, _ in },
        timeout: TimeInterval = 5
    ) {
        self.hasPermission = hasPermission
        self.enumerate = enumerate
        self.shoot = shoot
        self.onReuse = onReuse
        self.timeout = timeout
    }

    private func withState<T>(_ body: () throws -> T) rethrows -> T {
        stateLock.lock()
        defer { stateLock.unlock() }
        return try body()
    }

    func captureDisplay(_ displayID: CGDirectDisplayID) throws -> CGImage {
        // The permission gate runs before any pixels, synchronously, with the
        // same plain rejection the plain method always threw — a missing
        // Screen Recording never enters the detached machinery at all.
        guard hasPermission() else { throw CaptureError.permissionDenied }

        callLock.lock()
        defer { callLock.unlock() }

        // B11 head 2: the pixels this operation already has for this display
        // are this ask's answer. Never a second screenshot of the same
        // display inside one operation.
        if let reused = withState({ pixels[displayID] }) {
            onReuse(displayID, reused)
            return reused
        }

        // The one detached capture the synchronous protocol waits on — the
        // shape the plain method always had. Nothing else runs on the caller
        // thread in between: the caller is the hotkey handler about to hand
        // the pixels to the delivery tail.
        let semaphore = DispatchSemaphore(value: 0)
        let call = PendingCall()
        let task = Task.detached(priority: .userInitiated) { [enumerate, shoot, displayID] in
            do {
                // B11 head 1: ONE snapshot per operation — the first ask that
                // needs it takes it, and every later use of this operation —
                // any display, any retry after a failed shot — reads that
                // same one: no second enumeration inside one operation.
                let snapshot: Snapshot
                if let held = self.withState({ self.snapshot }) {
                    snapshot = held
                } else {
                    snapshot = try await enumerate()
                    self.withState {
                        if !call.abandoned { self.snapshot = snapshot }
                    }
                }
                let image = try await shoot(displayID, snapshot)
                // A successful shot's pixels are the operation's reused ones;
                // the cache write lands before the ask's caller is signalled.
                // A capture whose ask already timed out stores nothing.
                self.withState {
                    if !call.abandoned { self.pixels[displayID] = image }
                    call.outcome = .success(image)
                }
            } catch {
                self.withState { call.outcome = .failure(error) }
            }
            semaphore.signal()
        }

        if semaphore.wait(timeout: .now() + timeout) == .timedOut {
            withState { call.abandoned = true }
            // Cancellation-aware capture work stops here; work that ignores
            // it still lands into the abandoned call and stores nothing.
            task.cancel()
            Diag.log("capture timed out display=\(displayID) after=\(timeout)s")
            throw CaptureError.timedOut
        }
        return try withState { call.outcome }.get()
    }
}

enum CaptureError: Error, Equatable {
    case permissionDenied
    case displayUnavailable
    case noImage
    /// The capture did not answer within the operation's timeout.
    case timedOut
}

/// The lookup both capture paths share: fresh shareable content, the requested
/// display inside it, and a filter that leaves Stare's own windows out of the
/// pixels — with ONE kept own window (S8, round three) — plus the display's
/// real framebuffer size.
enum ScreenContent {
    /// The window Stare's capture KEEPS in the pixels: Stare's own Settings
    /// window. The owner takes captures with Settings open and expects it
    /// inside the shot (S8, round three: "Aunque tenga settings abiertos, el
    /// historial debería permitir hacer capturas sobre estas pantallas … no
    /// toma settings como parte de la captura"). The controller names its
    /// window with this constant too, so the filter and the window cannot
    /// drift apart. Every other Stare surface — the drawing panels, the
    /// palette, the capture cards, the history sheet, the pinned images, the
    /// pointer highlight, the setup guide — stays out, because those are the
    /// overlay the capture must never photograph itself with.
    static let settingsWindowTitle = "Stare Settings"

    /// Whether a shareable window is left OUT of the capture's pixels (S8).
    /// Stare's own windows are excluded — that is what keeps the app's
    /// chrome out of the shot with no flicker and no timing race — EXCEPT
    /// the Settings window, keyed on the title above. Windows owned by
    /// another app (or by nobody) are never this exclusion's business: a
    /// window of another process titled like Stare is, pixel for pixel, that
    /// other app's window. Pure, so the test suite can pin the rule without
    /// constructing ScreenCaptureKit content.
    static func excludesOwnWindow(
        ownerPID: Int32?,
        title: String?,
        ownPID: Int32,
        settingsWindowTitle: String?
    ) -> Bool {
        guard ownerPID == ownPID else { return false }
        // The Settings window rides IN; the overlay (nothing of Stare's own
        // but Settings carries another distinguishing title) and every other
        // own surface stay out.
        guard let settingsWindowTitle, title == settingsWindowTitle else { return true }
        return false
    }

    struct Prepared {
        let filter: SCContentFilter
        let pixelWidth: Int
        let pixelHeight: Int
    }

    static func prepare(
        for displayID: CGDirectDisplayID,
        in content: SCShareableContent
    ) throws -> Prepared {
        guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
            throw CaptureError.displayUnavailable
        }

        // Excluding our own windows is what keeps the palette, the
        // drawing frame and the pointer highlight out of the shot, with
        // no flicker and no timing race — and S8 keeps the ONE own window
        // the owner wants in the shot: the Settings window.
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let ownWindows = content.windows.filter { window in
            excludesOwnWindow(
                ownerPID: window.owningApplication?.processID,
                title: window.title,
                ownPID: ownPID,
                settingsWindowTitle: settingsWindowTitle
            )
        }
        let filter = SCContentFilter(display: display, excludingWindows: ownWindows)

        // The display mode carries the real framebuffer size. CGDisplayPixelsWide
        // reports points here (1920 for a 3840-wide Retina screen), so
        // trusting CGDisplayPixelsWide would quietly halve the capture
        // resolution.
        let mode = CGDisplayCopyDisplayMode(displayID)
        return Prepared(
            filter: filter,
            pixelWidth: mode?.pixelWidth ?? Int(CGDisplayPixelsWide(displayID)),
            pixelHeight: mode?.pixelHeight ?? Int(CGDisplayPixelsHigh(displayID))
        )
    }
}

final class CaptureService: ScreenCapturing {
    var hasPermission: Bool { CGPreflightScreenCaptureAccess() }

    func requestPermission() {
        guard !hasPermission else { return }
        CGRequestScreenCaptureAccess()
        Diag.log("capture permission requested")
    }

    func captureDisplay(_ displayID: CGDirectDisplayID) throws -> CGImage {
        // B11: ONE capture operation of this call's own — the plain method
        // keeps its synchronous contract (one snapshot, one screenshot, the
        // detached capture the caller waits on) while the machinery lives in
        // `OneSnapshotCapture`, the same type every capture that touches more
        // than one call runs over.
        try beginCaptureOperation().captureDisplay(displayID)
    }

    /// The real operation B11 asks for: ONE `SCShareableContent` snapshot per
    /// capture operation, reused for every display that operation touches (the
    /// canvas stocks and the result alike), and ONE screenshot per display,
    /// whose pixels that operation's repeat asks reuse. The permission gate
    /// runs per call as it always did; the `enumerate`/`shoot` split keeps the
    /// enumeration — `SCShareableContent.excludingDesktopWindows`, the
    /// expensive part L2 measured — strictly once per operation, while each
    /// display's own snapshot of it is prepared from the shared snapshot
    /// without knowing anything about the operation's cache.
    func beginCaptureOperation() -> CaptureOperation {
        OneSnapshotCapture<SCShareableContent>(
            hasPermission: { [self] in self.hasPermission },
            enumerate: { () async throws -> SCShareableContent in
                try await SCShareableContent.excludingDesktopWindows(
                    false,
                    onScreenWindowsOnly: true
                )
            },
            shoot: { displayID, content -> CGImage in
                let prepared = try ScreenContent.prepare(for: displayID, in: content)
                let configuration = Self.makeConfiguration(
                    pixelWidth: prepared.pixelWidth,
                    pixelHeight: prepared.pixelHeight
                )
                let image = try await SCScreenshotManager.captureImage(
                    contentFilter: prepared.filter,
                    configuration: configuration
                )
                Diag.log("capture display=\(displayID) pixels=\(image.width)x\(image.height)")
                return image
            },
            // B11's diagnostics keep today's one `capture display=` line per
            // shot; a repeated ask is a REUSE, said where the reuse happened.
            onReuse: { displayID, image in
                Diag.log("capture reused display=\(displayID) pixels=\(image.width)x\(image.height)")
            }
        )
    }

    /// A frame at a reduced pixel size, for the live blur refresh (T5/S3). Same
    /// permission rule and same own-windows-excluded filter as the one-shot
    /// capture; only the pixel size differs, and it never blocks the caller:
    /// the live frame source awaits it.
    func captureDisplay(_ displayID: CGDirectDisplayID, downscale: CGFloat) async throws -> CGImage {
        guard hasPermission else { throw CaptureError.permissionDenied }
        let content = try await SCShareableContent.excludingDesktopWindows(
            false,
            onScreenWindowsOnly: true
        )
        let prepared = try ScreenContent.prepare(for: displayID, in: content)
        let configuration = Self.makeConfiguration(
            pixelWidth: max(1, Int((CGFloat(prepared.pixelWidth) * downscale).rounded())),
            pixelHeight: max(1, Int((CGFloat(prepared.pixelHeight) * downscale).rounded()))
        )
        return try await SCScreenshotManager.captureImage(
            contentFilter: prepared.filter,
            configuration: configuration
        )
    }

    private static func makeConfiguration(pixelWidth: Int, pixelHeight: Int) -> SCStreamConfiguration {
        let configuration = SCStreamConfiguration()
        // ScreenCaptureKit rejects a degenerate configuration, and a rejected
        // probe is indistinguishable from a missing permission, so the floor
        // lives here too and not only in the caller's downscale.
        configuration.width = max(2, pixelWidth)
        configuration.height = max(2, pixelHeight)
        configuration.showsCursor = false
        configuration.capturesAudio = false
        return configuration
    }
}
