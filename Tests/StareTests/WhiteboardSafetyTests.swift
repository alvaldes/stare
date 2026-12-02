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
}
