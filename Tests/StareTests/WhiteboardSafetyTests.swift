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

    /// The drawing overlay keeps its own level: it is a capture-time surface
    /// that dims the screen for a moment and ends with Esc, not a place the user
    /// works for a whole session.
    func testTheDrawingOverlayKeepsItsScreenSaverLevel() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "no screens: a canvas needs one")
        _ = NSApplication.shared
        XCTAssertEqual(OverlayWindow.drawingLevel, NSWindow.Level.screenSaver)
        XCTAssertLessThan(OverlayWindow.boardLevel.rawValue, OverlayWindow.drawingLevel.rawValue)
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
            XCTAssertLessThan(level, NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow))), "the Dock stays reachable")
            XCTAssertLessThan(level, .mainMenu, "the menu bar stays reachable")
            XCTAssertLessThan(level, .popUpMenu, "a launcher opens above it")
        }
    }
}
