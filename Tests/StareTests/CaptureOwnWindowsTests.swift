import AppKit
import XCTest

@testable import Stare

/// B6 (backdrop round two, spec R6): the owner decided (L2) Stare's own
/// windows ride IN every capture — the editor, the board pages on other
/// surfaces, the history pane, the cards, the toolbar — so Stare can finally
/// be photographed with its own hotkeys ("el editor es una app mas"). The
/// ONE exception is the overlay that IS the capture gesture in progress: a
/// naive include makes every area capture photograph its own crosshair,
/// guides, loupe and selection rectangle, and makes the drawing session's
/// live marks double-paint (the marks are composited again over the base).
///
/// The rule the filter therefore runs: a Stare-owned window is excluded from
/// the pixels exactly when it is one of the gesture surfaces the controller
/// registered at capture time — keyed by CG window number, never by title
/// (the gesture panels are borderless and carry none).
///
/// The audit L2 asked for:
/// - the board's area-drag freeze never rides this filter at all — it is the
///   page's own composition (`boardPageComposition` → `boardAreaBase`), no
///   Screen Recording — so the loupe magnifies the page, not a photograph
///   of the board window;
/// - the live blur path (`LiveFrameSource` →
///   `CaptureService.captureDisplay(_:downscale:)`) reads the same
///   `ScreenContent.prepare`, so a blur mark now shows a blurred copy of
///   the very screen the marquee capture will deliver — the gesture
///   surfaces excluded the same way, everything else of Stare included;
/// - a later capture may photograph an earlier capture's card, the history
///   pane or the editor showing its pixels — that is what "Stare is one
///   more app in the shot" means, and it is the owner's call.
final class CaptureOwnWindowsTests: XCTestCase {

    // MARK: The pure rule the filter runs

    /// The matrix the filter decides on: every Stare-owned window is part of
    /// the shot EXCEPT the registered gesture surfaces; other apps and
    /// unowned windows are never this rule's business.
    func testOwnWindowsRideInTheCaptureExceptTheGestureSurfaces() {
        let ownPID: Int32 = 4711
        let otherPID: Int32 = 9002
        let dragDisplayCanvas: CGWindowID = 101
        let otherDisplayCanvas: CGWindowID = 202

        // A Stare-owned window that is not the gesture's overlay — the
        // editor, the history sheet, a capture card, the toolbar — is IN.
        XCTAssertFalse(ScreenContent.excludesOwnWindow(
            ownerPID: ownPID, windowNumber: 31, ownPID: ownPID,
            gestureWindowNumbers: [dragDisplayCanvas, otherDisplayCanvas]
        ), "a Stare window that is not the gesture's chrome rides in the shot")

        // The gesture's own canvases — one per display, multi-display
        // included — stay out: an area capture must never photograph its
        // own crosshair and selection rectangle.
        XCTAssertTrue(ScreenContent.excludesOwnWindow(
            ownerPID: ownPID, windowNumber: dragDisplayCanvas, ownPID: ownPID,
            gestureWindowNumbers: [dragDisplayCanvas, otherDisplayCanvas]
        ), "the drag's canvas on the captured display stays out")
        XCTAssertTrue(ScreenContent.excludesOwnWindow(
            ownerPID: ownPID, windowNumber: otherDisplayCanvas, ownPID: ownPID,
            gestureWindowNumbers: [dragDisplayCanvas, otherDisplayCanvas]
        ), "another display's gesture canvas never lands in this display's pixels")

        // No gesture registered: nothing of Stare's own is excluded — the
        // owner's L2 decision, unconditionally.
        XCTAssertFalse(ScreenContent.excludesOwnWindow(
            ownerPID: ownPID, windowNumber: dragDisplayCanvas, ownPID: ownPID,
            gestureWindowNumbers: []
        ), "with no gesture surfaces live, everyshint of Stare rides in")

        // A window of another app — or with no owning application — is never
        // the gesture exclusion's business, even if it somehow numbered
        // like one of ours. Pure, so the suite pins the rule without
        // ScreenCaptureKit content.
        XCTAssertFalse(ScreenContent.excludesOwnWindow(
            ownerPID: otherPID, windowNumber: dragDisplayCanvas, ownPID: ownPID,
            gestureWindowNumbers: [dragDisplayCanvas]
        ), "a foreign window numbered like a gesture canvas is that app's window")
        XCTAssertFalse(ScreenContent.excludesOwnWindow(
            ownerPID: nil, windowNumber: dragDisplayCanvas, ownPID: ownPID,
            gestureWindowNumbers: [dragDisplayCanvas]
        ), "a window with no owning application is captured")
    }

    // MARK: The registry the service reads

    /// Whatever the controller last synced is exactly what the filter
    /// excludes — one truth, no timer, no sampling.
    func testTheRegisteredGestureNumbersAreWhatTheFilterExcludes() {
        ScreenContent.setGestureWindowNumbers([9, 99])
        XCTAssertEqual(ScreenContent.currentGestureWindowNumbers, [9, 99])
        XCTAssertTrue(ScreenContent.excludesOwnWindow(
            ownerPID: 4711, windowNumber: 99, ownPID: 4711,
            gestureWindowNumbers: ScreenContent.currentGestureWindowNumbers
        ), "the number the controller synced is what the filter excludes")

        // A tear-down sync clears the registry: nothing of Stare's own is
        // excluded while no gesture surface is live.
        ScreenContent.setGestureWindowNumbers([])
        XCTAssertEqual(ScreenContent.currentGestureWindowNumbers, [])
        XCTAssertFalse(ScreenContent.excludesOwnWindow(
            ownerPID: 4711, windowNumber: 9, ownPID: 4711,
            gestureWindowNumbers: ScreenContent.currentGestureWindowNumbers
        ))
    }

    // MARK: Which windows are gesture chrome at all

    /// The classification the controller's sync sweep runs over the live
    /// window list: exactly the windows a capture gesture shows — the full
    /// -display canvases (drawing overlay, board, pointer highlight), the
    /// display and app pickers, and the text-selection surface with its
    /// pill — never any window that carries Stare content the owner
    /// photographs (cards, toolbar, editor, history).
    @MainActor
    func testTheGestureSurfacesAreExactlyTheChromeOfACaptureGesture() throws {
        // Control: an ordinary Stare window is never gesture chrome.
        let plain = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 320, height: 120),
            styleMask: [.titled, .closable],
            backing: .buffered, defer: false
        )
        defer { plain.orderOut(nil) }
        plain.title = "Stare Settings"
        XCTAssertFalse(ScreenContent.isGestureSurface(plain),
                       "Settings — and any content window — is photographed, not excluded")

        // The display picker's panel and the app picker's panel.
        let displayPicker = DisplayPickerWindow(contentFrame: CGRect(x: 0, y: 0, width: 200, height: 120))
        defer { displayPicker.orderOut(nil) }
        XCTAssertTrue(ScreenContent.isGestureSurface(displayPicker),
                      "the display picker is the gesture being run — it never photographs itself")

        let appPicker = AppPickerWindow(contentFrame: CGRect(x: 0, y: 0, width: 200, height: 120))
        defer { appPicker.orderOut(nil) }
        XCTAssertTrue(ScreenContent.isGestureSurface(appPicker),
                      "the app picker is the gesture being run — it never photographs itself")

        // The text-recognition surface and its pill.
        let veil = TextSelectionWindow(pointerFrame: CGRect(x: 0, y: 0, width: 640, height: 400))
        defer { veil.orderOut(nil) }
        XCTAssertTrue(ScreenContent.isGestureSurface(veil),
                      "the text-recognition veil is the gesture being run")
        let pill = TextRecognitionHintWindow(
            screenFrame: CGRect(x: 0, y: 0, width: 640, height: 400), message: "hold and drag")
        defer { pill.orderOut(nil) }
        XCTAssertTrue(ScreenContent.isGestureSurface(pill),
                      "the text-recognition pill is the gesture's chrome")

        // The drawing canvas overlay — needs a real screen to conceive.
        try XCTSkipIf(NSScreen.main == nil, "no display: an OverlayWindow needs one")
        let canvas = OverlayWindow(screen: NSScreen.main!)
        defer { canvas.orderOut(nil) }
        XCTAssertTrue(ScreenContent.isGestureSurface(canvas),
                      "the drawing overlay's canvas is the gesture's chrome")
    }

    // MARK: The sweep the controller runs before every capture seam

    /// The live sweep picks the window numbers of the gesture surfaces out
    /// of the app's real window list, so the filter excludes exactly those
    /// panels — the mechanism that keeps the pickers' and the veil's own
    /// pixels out while the gesture is choosing.
    @MainActor
    func testTheSweepReadsTheNumbersOfTheGestureSurfacesOnScreen() throws {
        try XCTSkipIf(NSScreen.main == nil, "no display: a window cannot be ordered on screen")

        let displayPicker = DisplayPickerWindow(contentFrame: CGRect(x: 0, y: 0, width: 200, height: 120))
        defer { displayPicker.orderOut(nil) }
        displayPicker.orderFrontRegardless()

        let plain = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 320, height: 120),
            styleMask: [.titled, .closable],
            backing: .buffered, defer: false
        )
        defer { plain.orderOut(nil) }
        plain.orderFrontRegardless()

        let numbers = ScreenContent.gestureWindowNumbers(in: NSApp.windows)
        XCTAssertTrue(
            numbers.contains(CGWindowID(displayPicker.windowNumber)),
            "the sweep reads the gesture panel's window number — the picker stays out of its own capture")
        XCTAssertFalse(
            numbers.contains(CGWindowID(plain.windowNumber)),
            "the sweep never lifts a Stare content window — it photographs like the editor itself")
    }
}
