import AppKit
import XCTest

@testable import Stare

// MARK: - Leave-as-found hooks for the process's live AppKit state

/// The leave-as-found hooks the hooked classes share (round four, the
/// cross-test contamination follow-ups in `odd/tasks/round-four.md`): the
/// xctest runner spins no AppKit state away between classes, so a `.set()`
/// cursor, an activation, a Dock-presence policy flip and a standing key
/// window all outlive the class that made them. `TextSelectionWindowTests`
/// shares this process and reads exactly that state — its baseline reads
/// `NSCursor.current` and its keyings read `NSApp.keyWindow` — so each
/// hooked class captures here in `setUp` and restores in `tearDown`: one
/// implementation of the invariant, in the same family as
/// `PrimaryScreenTestWindow`'s screen placement.
@MainActor
enum LeaveAsFound {
    /// What the process looked like before the class ran.
    struct State {
        let cursor: NSCursor?
        let isActive: Bool
        let policy: NSApplication.ActivationPolicy
    }

    /// Called in `setUp`. This may create the shared application itself: the
    /// hooks run outside the class's test bodies, so they cannot read the
    /// nil-before-init `NSApp` global (the crash the first hook run felt),
    /// but `NSApplication.shared` always answers.
    static func capture() -> State {
        let app = NSApplication.shared
        return State(
            cursor: NSCursor.current,
            isActive: app.isActive,
            policy: app.activationPolicy())
    }

    /// Called in `tearDown`. The order keeps each hook from undoing the next:
    /// the policy first (a flip can deactivate the app as a side effect),
    /// then the active flag the way `NSApp` gives it up, then the key window
    /// — resigning is the same exit the window's own close and order-out
    /// path takes — and the cursor last so nothing in between re-asserts
    /// one. Restoration is only ever `set()`: no cursor stack push/pop that
    /// the product code does not participate in.
    static func restore(_ found: State) {
        let app = NSApplication.shared
        if app.activationPolicy() != found.policy {
            app.setActivationPolicy(found.policy)
        }
        if app.isActive != found.isActive, app.isActive {
            app.deactivate()
        }
        app.keyWindow?.resignKey()
        found.cursor?.set()
    }
}

/// The backstop: a test that aborts must not leave its windows on screen.
///
/// The per-test `defer { window.orderOut(nil) }` is the first line of the
/// S1 rule, but a defer only guards the path its own statement reached: a
/// test that throws between showing a window and installing the defer (the
/// render helpers do exactly that — `try XCTUnwrap` sits between
/// `orderFrontRegardless` and `orderOut`), or one that forgets the defer
/// entirely, leaves a borderless box floating over the owner's work.
///
/// So every window a test shows registers itself here, and one
/// `XCTestObservation` observer — registered once, by the first
/// registration — wipes whatever is still visible the moment the test
/// DID finish, pass or fail (`testCaseDidFinish` fires for both). The
/// sweep is `orderOut` on purpose, never `close()`: AppKit windows a test
/// builds may keep `isReleasedWhenClosed = true` (see DEVELOPMENT.md), and
/// `close()` on one of those releases it in ObjC terms while ARC still
/// owns it — the over-release that used to cost this bundle its last 120
/// tests.
@MainActor
enum TestWindowBackstop {
    private static let live = NSHashTable<NSWindow>.weakObjects()
    private static let observer = BackstopObserver()
    private static var observing = false

    /// Called when a test window is shown, so the sweep knows it exists.
    /// Weak storage: a window the test or its teardown already released
    /// vanishes from the table by itself.
    static func register(_ window: NSWindow) {
        live.add(window)
        startObserving()
    }

    /// Whether the after-test sweep is installed (read by its own test).
    static var isObserving: Bool { observing }

    /// Installs the after-test sweep once. Called when the bundle builds its
    /// suite (see `TestWindowBackstopInstaller`), so the transient-surface
    /// sweep runs from the first test on — not only after some test happened
    /// to show a window of its own.
    static func startObserving() {
        guard !observing else { return }
        observing = true
        // This SDK's XCTest renamed the registration pair: the method is
        // `addTestObserver(_:)` (the classic `addObserver(_:)` spelling
        // now resolves to NSObject's KVO and fails to compile).
        XCTestObservationCenter.shared.addTestObserver(observer)
    }

    /// The after-test sweep: order out every registered window that is
    /// still on screen. Runs in `testCaseDidFinish`, after the test's own
    /// teardown, so it only ever catches what got away.
    static func sweep() {
        for window in live.allObjects where window.isVisible {
            window.orderOut(nil)
        }
        // The app's own transient surfaces never pass through `register`: the
        // product code builds them. A test that leaves one up (a capture's
        // corner card, the history sheet, a full-screen picker) used to leave
        // it over the screen for hundreds of tests after it.
        for window in NSApp?.windows ?? [] where window.isVisible && isTransientSurface(window) {
            window.orderOut(nil)
        }
    }

    /// The product surfaces that only live while a gesture or a capture runs:
    /// none of them may outlive the test that opened it.
    private static func isTransientSurface(_ window: NSWindow) -> Bool {
        window is CaptureCard
            || window is CaptureHistoryPanel
            || window is DisplayPickerWindow
            || window is AppPickerWindow
    }

    private final class BackstopObserver: NSObject, XCTestObservation {
        // XCTestObservation's witnesses are nonisolated; XCTests's own runner
        // reports on the main thread (the thread every test, teardown and
        // window state raced on), so the hop below is a no-op in practice —
        // and a synchronous hop elsewhere, never a lost notification when a
        // test bundle tears down.
        nonisolated func testCaseDidFinish(_ testCase: XCTestCase) {
            if Thread.isMainThread {
                MainActor.assumeIsolated {
                    TestWindowBackstop.sweep()
                }
            } else {
                DispatchQueue.main.sync {
                    TestWindowBackstop.sweep()
                }
            }
        }
    }
}

/// Installs `TestWindowBackstop` when the bundle builds its suite: XCTest asks
/// every test class for its `defaultTestSuite` before the first test runs, so
/// this is the earliest hook a SwiftPM test bundle has (it has no principal
/// class of its own).
final class TestWindowBackstopInstaller: XCTestCase {
    override class var defaultTestSuite: XCTestSuite {
        MainActor.assumeIsolated { TestWindowBackstop.startObserving() }
        return super.defaultTestSuite
    }

    @MainActor
    func testTheBackstopSweepIsInstalledBeforeAnyTestRuns() {
        XCTAssertTrue(TestWindowBackstop.isObserving)
    }
}

extension NSWindow {
    /// The one way a test window may reach the screen: parked on the primary
    /// display's visible frame, registered in the backstop sweep, then
    /// ordered front without becoming key.
    ///
    /// This replaces the per-test pair `confineToPrimaryScreen()` +
    /// `orderFrontRegardless()` (and the ad-hoc placements it copied —
    /// a window built at `CGRect(x: 0, y: 0, …)` lands wherever the global
    /// origin's display is) with one call that cannot forget either half of
    /// the invariant.
    @discardableResult
    func showForTest() -> Self {
        confineToPrimaryScreen()
        TestWindowBackstop.register(self)
        orderFrontRegardless()
        return self
    }

    /// The keyed spelling: the same parking and registration, ordered front
    /// and made key — for the surfaces whose event routing needs a real key
    /// window.
    @discardableResult
    func showKeyedForTest() -> Self {
        confineToPrimaryScreen()
        TestWindowBackstop.register(self)
        makeKeyAndOrderFront(nil)
        return self
    }

    /// The arranged spelling: the same registration and ordering, at an
    /// explicit frame the caller derived from `PrimaryScreenTestWindow` — for
    /// the tests that need several windows in one relative arrangement, which
    /// the centring of `showForTest()` would fold onto each other. The frame
    /// is the caller's contract: it must already sit on the primary screen,
    /// the way `PrimaryScreenTestWindow.frame(for:)` produces.
    @discardableResult
    func showForTest(at frame: CGRect) -> Self {
        setFrame(frame, display: false)
        TestWindowBackstop.register(self)
        orderFrontRegardless()
        return self
    }

    /// Keeps a test's window on the primary display's visible frame before it
    /// is ordered front.
    ///
    /// A borderless window ordered front lands where the system puts it — the
    /// screen with the pointer — so a test run can flash windows on whatever
    /// monitor the human happens to be reading. The arithmetic lives in
    /// `PrimaryScreenTestWindow` so there is exactly one implementation of the
    /// invariant; this method is the size-preserving spelling of it.
    func confineToPrimaryScreen() {
        guard let frame = PrimaryScreenTestWindow.frame(for: frame.size) else { return }
        setFrame(frame, display: false)
    }
}
