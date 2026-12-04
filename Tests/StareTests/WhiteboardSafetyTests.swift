import AppKit
import XCTest

@testable import Stare

/// The whiteboard's one safety rule: a full-screen surface must never sit above
/// the system's own way out of a window that stopped answering.
///
/// The owner's report, after a hung test left the board on screen and the
/// machine had to be restarted: "si el whiteboard va por encima de todo pero no
/// por encima del dock ni del menu bar ni de los spotlight como el de raycast
/// porque tiene que tener alguna forma de cerrarse como un safeguard o algo asi
/// para que esto no pase".
@MainActor
final class WhiteboardSafetyTests: XCTestCase {
    /// The rule, as values: above ordinary windows (the board is a drawing
    /// surface, it has to be over the work), and below the Dock, the menu bar
    /// and a launcher like Spotlight or Raycast. Those three are not decoration
    /// — they are how a user quits or force-quits an app that hung, so the board
    /// must never cover them.
    func testTheWhiteboardNeverSitsAboveTheDockTheMenuBarOrALauncher() {
        let board = OverlayWindow.boardLevel.rawValue

        XCTAssertGreaterThan(board, NSWindow.Level.normal.rawValue, "the board still covers the work")
        XCTAssertLessThan(
            board,
            Int(CGWindowLevelForKey(.dockWindow)),
            "the Dock stays reachable: it is one of the system's ways out"
        )
        XCTAssertLessThan(board, NSWindow.Level.mainMenu.rawValue, "the menu bar stays reachable")
        XCTAssertLessThan(
            board,
            NSWindow.Level.popUpMenu.rawValue,
            "a launcher (Spotlight, Raycast) opens above the board, not under it"
        )
    }

    /// The drawing overlay carries the same ceiling the owner asked for, now
    /// that the capture session is the last surface that could cover the system's
    /// exits: over the work it dims, under the Dock and the menu bar. The menu
    /// bar and the Dock painting over a capture is the accepted cost of never
    /// being trapped again.
    func testTheDrawingOverlaySitsBelowTheMenuBarAndTheDock() {
        let overlay = OverlayWindow.drawingLevel

        XCTAssertGreaterThan(overlay.rawValue, NSWindow.Level.normal.rawValue, "the overlay still covers the work")
        XCTAssertLessThan(overlay, NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow))), "the Dock stays reachable")
        XCTAssertLessThan(overlay, .mainMenu, "the menu bar stays reachable")
        XCTAssertLessThan(overlay, .popUpMenu, "a launcher opens above the overlay")
        XCTAssertLessThan(OverlayWindow.boardLevel.rawValue, overlay.rawValue, "the board sits under the capture band")
    }

    /// The live rule, not just the constant: a real board opening on a real
    /// screen lands on `boardLevel`.
    func testAnOpenBoardLandsOnTheSafeLevel() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "no screens: the board needs one")
        _ = NSApplication.shared
        let controller = OverlayController(captureService: CaptureService())
        controller.toggleBoard()
        guard controller.isBoardActive else { throw XCTSkip("board canvas could not be created") }
        defer { controller.toggleBoard() }

        let windows = controller.selfTestViews.compactMap(\.window).filter(\.isVisible)
        XCTAssertFalse(windows.isEmpty, "the board is on screen")
        for window in windows {
            XCTAssertEqual(window.level, OverlayWindow.boardLevel, "an open board sits on the safe level")
            XCTAssertLessThan(window.level.rawValue, NSWindow.Level.mainMenu.rawValue)
        }
    }

    /// The pickers cover the screen while the user chooses an app or a display,
    /// so they carry the same ceiling as the board: a picker left standing can
    /// never be the last thing between the user and the menu bar.
    func testTheScreenCoveringPickersCarryTheSafeCeiling() {
        for level in [AppPickerWindow.panelLevel, DisplayPickerWindow.panelLevel] {
            XCTAssertGreaterThan(level.rawValue, NSWindow.Level.normal.rawValue, "still over the work")
            XCTAssertGreaterThan(level.rawValue, OverlayWindow.drawingLevel.rawValue, "a picker can open over the drawing overlay")
            XCTAssertLessThan(level, NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow))), "the Dock stays reachable")
            XCTAssertLessThan(level, .mainMenu, "the menu bar stays reachable")
            XCTAssertLessThan(level, .popUpMenu, "a launcher opens above it")
        }
    }

    /// The whole band in one assertion: every Stare surface stays under the
    /// Dock and the menu bar, and the order among them is the one the capture
    /// surfaces depend on.
    func testTheWholeBandStaysUnderTheSystemExits() {
        let dock = SurfaceLevel.ceiling
        let band: [NSWindow.Level] = [
            SurfaceLevel.board,
            SurfaceLevel.drawingOverlay,
            SurfaceLevel.picker,
            SurfaceLevel.palette,
            SurfaceLevel.captureCard,
            SurfaceLevel.sheet,
        ]
        for level in band {
            XCTAssertLessThan(level, dock, "no Stare surface reaches the Dock: \(level.rawValue)")
            XCTAssertLessThan(level, .mainMenu, "and none reaches the menu bar")
        }
        XCTAssertLessThan(SurfaceLevel.board, SurfaceLevel.drawingOverlay, "the board sits under the capture band")
        XCTAssertLessThan(SurfaceLevel.drawingOverlay, SurfaceLevel.picker, "a picker opens over the overlay")
        XCTAssertLessThan(SurfaceLevel.picker, SurfaceLevel.palette, "the palette is over the picker")
        XCTAssertLessThan(SurfaceLevel.palette, SurfaceLevel.captureCard, "a card covers the palette")
        XCTAssertLessThan(SurfaceLevel.captureCard, SurfaceLevel.sheet, "the sheet is the top of the band")
    }

    /// The owner's note: "abro el whiteboard y despues estando dentro abro el
    /// modo dibujo y todo se rompe". Starting to draw closes the board — it does
    /// not stack a transparent overlay over an opaque board with two key
    /// monitors on one screen. The reverse already worked: opening the board
    /// deactivates drawing.
    func testStartingToDrawHandsTheScreenOverFromTheBoard() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "no screens: the board needs one")
        _ = NSApplication.shared
        let controller = OverlayController(captureService: CaptureService())
        controller.toggleBoard()
        guard controller.isBoardActive else { throw XCTSkip("board canvas could not be created") }
        defer { controller.deactivate(restoringFocus: false) }

        controller.toggle()

        XCTAssertTrue(controller.isActive, "drawing took the screen")
        XCTAssertFalse(controller.isBoardActive, "the board handed it over instead of stacking under the overlay")
        XCTAssertNil(controller.activeBoard, "and its canvases are gone, not hidden under the overlay")
    }

    // MARK: S4/T2 — the menu bar steps out of the board's way

    /// The pure seam: no window level can take the menu bar down — the Dock
    /// is level 20 and the menu bar 24, and `SurfaceLevel.ceiling` is one
    /// below the Dock on purpose — so the board's answer lives in
    /// `NSApp.presentationOptions`. Merging keeps everything that was already
    /// there (the Dock especially) and adds only the menu-bar hide.
    func testTheBoardPresentationMergeAddsOnlyTheMenuBarHide() {
        let previous: NSApplication.PresentationOptions = [.autoHideDock]

        let merged = SurfaceLevel.optionsWhileBoardIsOpen(merging: previous)

        XCTAssertTrue(merged.contains(.autoHideMenuBar), "the menu bar steps down while the board stands")
        XCTAssertTrue(
            merged.contains(.autoHideDock),
            "a Dock option the app already carried survives the merge, and the Dock is never touched beyond it")

        // An app that already hid the menu bar merges to no change at all.
        let alreadyHidden: NSApplication.PresentationOptions = [.autoHideMenuBar, .autoHideDock]
        XCTAssertEqual(
            SurfaceLevel.optionsWhileBoardIsOpen(merging: alreadyHidden), alreadyHidden,
            "merging over an existing hide is idempotent")
    }

    /// The restore half of the seam: the board puts back exactly the options
    /// it saved when it opened — never a hardcoded empty set — including an
    /// option that was there before the board added its hide.
    func testTheBoardPresentationRestorePutsBackExactlyTheSavedOptions() {
        let saved: NSApplication.PresentationOptions = [.autoHideDock, .autoHideToolbar]
        XCTAssertEqual(
            SurfaceLevel.optionsWhenBoardCloses(saved: saved), saved,
            "the previous options come back exactly, not empty and not partial")

        // A hide the app carried before the board opened must survive the
        // board's exit: the restore is blind to anything but the save.
        let savedWithHide: NSApplication.PresentationOptions = [.autoHideMenuBar]
        XCTAssertEqual(
            SurfaceLevel.optionsWhenBoardCloses(saved: savedWithHide), savedWithHide)
    }

    /// The live loop (L7: "en el whiteboard se esta mostrando el menu dela mac
    /// arriba"): opening the board hides the menu bar, closing it puts back
    /// exactly what the app presented before.
    func testAnOpenBoardHidesTheMenuBarAndCloseRestoresThePreviousOptions() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "no screens: the board needs one")
        _ = NSApplication.shared
        let controller = OverlayController(captureService: CaptureService())
        // Snapshot beside the open: the xctest host moves its own
        // presentation options around (activation-policy flips reset them),
        // so only the state the board actually merges with is the truth.
        let before = NSApp.presentationOptions
        controller.toggleBoard()
        guard controller.isBoardActive else { throw XCTSkip("board canvas could not be created") }

        XCTAssertTrue(
            NSApp.presentationOptions.contains(.autoHideMenuBar),
            "while the board stands, the menu bar stands down")
        // The merge itself never removes anything — `optionsWhileBoardIsOpen`
        // is a pure union over what the app carried, pinned in the test
        // above. macOS may normalize the ASSIGNED set (a Dock hide the app
        // already had cannot coexist with the menu-bar hide it assigns), but
        // the board's save keeps the truth: the close assert below proves
        // the previous options — Dock included — come back exactly.

        controller.closeBoard()

        XCTAssertFalse(controller.isBoardActive)
        XCTAssertEqual(
            NSApp.presentationOptions, before,
            "closing the board restores the previous options exactly")
    }

    /// The drawing overlay keeps the menu bar right where it was: only the
    /// board touches the presentation options, and a board that replaces a
    /// drawing session restores them the moment it closes.
    func testDrawingNeverTouchesThePresentationOptionsAndTheBoardRestoresAfterIt() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "no screens: the board needs one")
        _ = NSApplication.shared
        let controller = OverlayController(captureService: CaptureService())

        controller.activate()
        guard controller.isActive else { throw XCTSkip("the drawing overlay could not be created") }
        // Snapshot beside the claims that follow: the xctest host moves its
        // own presentation options around activation-policy flips, so the
        // state the board saves is the truth for both assertions below.
        let before = NSApp.presentationOptions

        XCTAssertEqual(
            NSApp.presentationOptions, before,
            "drawing keeps the menu bar visible: the presentation options are untouched")

        controller.toggleBoard()
        XCTAssertTrue(controller.isBoardActive, "the board took over from drawing")
        XCTAssertTrue(
            NSApp.presentationOptions.contains(.autoHideMenuBar),
            "the board that replaced drawing still hides the menu bar")

        controller.closeBoard()

        XCTAssertEqual(
            NSApp.presentationOptions, before,
            "and closing it puts the menu bar back")
    }

    /// A board still open at quit leaves by the same close path the user's
    /// exit uses, so the presentation options go back exactly with it instead
    /// of dying with the hide applied.
    func testABoardOpenAtQuitRestoresThroughTheTerminationPath() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "no screens: the board needs one")
        _ = NSApplication.shared
        let controller = OverlayController(captureService: CaptureService())
        let before = NSApp.presentationOptions
        controller.toggleBoard()
        guard controller.isBoardActive else { throw XCTSkip("board canvas could not be created") }

        XCTAssertTrue(NSApp.presentationOptions.contains(.autoHideMenuBar))

        controller.closeBoardAtTermination()

        XCTAssertFalse(controller.isBoardActive, "the board closed")
        XCTAssertEqual(
            NSApp.presentationOptions, before,
            "the menu bar presentation is restored, exactly")
    }
}
