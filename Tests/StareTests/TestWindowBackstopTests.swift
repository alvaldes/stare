import AppKit
import XCTest

@testable import Stare

/// The one shared window rule the suite runs under (test hygiene, S1):
///
/// - a test window reaches the screen only through `showForTest()` /
///   `showKeyedForTest()`, which parks it on the primary display's visible
///   frame before anything is ordered front — never on the monitor the
///   owner is watching;
/// - the moment a test finishes (pass or fail), the backstop sweep orders
///   out whatever is still visible, so a body that aborted between showing
///   a window and installing its `defer` leaves nothing behind.
///
/// These are the harness's own pins, in the same family as
/// `PrimaryScreenTestWindowTests`.
@MainActor
final class TestWindowBackstopTests: XCTestCase {
    func testShowForTestPutsTheWindowOnThePrimaryScreenAndRegisteringIt() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "the pointer-shaped default needs a real display")
        let primary = try XCTUnwrap(NSScreen.screens.first)
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: CGSize(width: 10, height: 10)),
            styleMask: [.borderless], backing: .buffered, defer: false)

        // Shown through the one entry point, from a global origin — the
        // placement a borderless window would otherwise inherit from the
        // pointer's display.
        window.showForTest()

        XCTAssertTrue(window.isVisible, "showForTest orders the window front")
        XCTAssertTrue(
            primary.visibleFrame.contains(window.frame),
            "\(window.frame) must sit inside the primary screen's visible frame \(primary.visibleFrame)")
        for screen in NSScreen.screens.dropFirst() {
            XCTAssertFalse(
                window.frame.intersects(screen.frame),
                "\(window.frame) may never reach another display: the owner watches them while tests run")
        }
    }

    func testShowKeyedForTestMakesTheWindowKeyWithTheSamePlacement() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "the keyed variant needs a real display")
        let primary = try XCTUnwrap(NSScreen.screens.first)
        let window = NSWindow(
            contentRect: CGRect(x: 4096, y: 4096, width: 10, height: 10),
            // A borderless window can never become key (AppKit refuses it
            // outright), so the keyed variant's pin runs on a titled one.
            styleMask: [.titled], backing: .buffered, defer: false)

        window.showKeyedForTest()

        XCTAssertTrue(window.isVisible, "showKeyedForTest orders the window front")
        XCTAssertTrue(window.canBecomeKey, "the keyed variant exists for real event routing")
        XCTAssertTrue(
            primary.visibleFrame.contains(window.frame),
            "keying does not exempt the window from the primary-screen placement")
    }

    /// The arranged spelling: the caller derives the frame from
    /// `PrimaryScreenTestWindow`, the window lands exactly there, registers
    /// in the backstop, and is visible — the arrangement two helper windows
    /// of one test need without folding onto each other.
    func testShowForTestAtPutsTheWindowExactlyAtTheGivenPrimaryFrame() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "the arranged variant needs a real display")
        let primary = try XCTUnwrap(NSScreen.screens.first)
        let frame = try XCTUnwrap(
            PrimaryScreenTestWindow.frame(for: CGSize(width: 60, height: 40)))
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: CGSize(width: 60, height: 40)),
            styleMask: [.borderless], backing: .buffered, defer: false)

        window.showForTest(at: frame)

        XCTAssertEqual(window.frame, frame, "the arranged variant honours the frame it was given")
        XCTAssertTrue(window.isVisible, "the arranged variant orders the window front")
        XCTAssertTrue(primary.visibleFrame.contains(window.frame))
    }

    /// The failure-path proof: the render helpers can throw between
    /// `showForTest()` and the `defer` that would have hidden the window —
    /// this pins the observable the sweep exists for, that a still-visible
    /// window of a finished test is ordered out by the sweep itself.
    func testTheSweepOrdersOutEveryWindowStillVisibleFromAFinishedTest() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "the sweep needs a real display")
        let window = NSWindow(
            contentRect: PrimaryScreenTestWindow.frame(for: CGSize(width: 10, height: 10))!,
            styleMask: [.borderless], backing: .buffered, defer: false)
        // The sweep's contract is registered windows only — a test reaches
        // the screen through `showForTest()`, which registers — so the
        // leak stand-in registers the same way before the sweep runs.
        window.orderFrontRegardless()
        TestWindowBackstop.register(window)
        XCTAssertTrue(window.isVisible, "the imaginary-but-real leak: visible at the end of its test")

        TestWindowBackstop.sweep()

        XCTAssertFalse(window.isVisible, "the sweep leaves nothing visible on the owner's monitors")
    }
}
