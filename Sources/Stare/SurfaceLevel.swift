import AppKit

/// Every Stare window level in one place, and the one rule above them all: no
/// Stare surface may reach the Dock or the menu bar.
///
/// Why the rule exists: the Dock (`kCGDockWindowLevel` = 20) and the menu bar
/// (`.mainMenu` = 24) are the system's own ways out of an app that stopped
/// answering — Force Quit, Quit, and the app switcher all live there. A surface
/// that covers them leaves a user with nothing to click. That happened here: a
/// test run hung with a full-screen window ordered front and the machine had to
/// be restarted. A launcher such as Spotlight or Raycast (`.popUpMenu` = 101 and
/// up) also opens above this whole band, which is what the user expects.
///
/// The band, bottom to top:
///
///   3   whiteboard — the lowest level that still covers ordinary windows (0)
///   10  drawing overlay — over the work it dims, under the system's exits
///   11  the app and display pickers — they can open over the overlay
///   12  the palette — the bar the user draws with, over the overlay
///   13  capture cards — where a finished capture lands
///   14  the history sheet, Settings and the onboarding window — the top of
///       the band, still below the Dock
///
/// The order among 10–14 matters as much as the ceiling: a capture card must
/// cover the palette, the palette must cover the drawing overlay, and a picker
/// must cover the overlay it was opened from.
enum SurfaceLevel {
    /// The highest level a Stare surface may use: one below the Dock, so the
    /// Dock, the menu bar and every launcher paint over Stare rather than under
    /// it.
    static var ceiling: NSWindow.Level {
        NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) - 1)
    }

    /// The whiteboard (T6): above ordinary windows, below everything else Stare
    /// draws, and below the ceiling.
    static let board: NSWindow.Level = .floating

    private static let captureBand = 10

    /// The drawing overlay: over the work a capture is being set up on, under
    /// the system's exits. A capture the user cannot get out of must never be
    /// able to take the menu bar away.
    static let drawingOverlay = NSWindow.Level(rawValue: captureBand)

    /// The app and display pickers: they can be opened while the overlay is up,
    /// so they sit just above it.
    static let picker = NSWindow.Level(rawValue: captureBand + 1)

    /// The palette: the bar the user draws and captures with.
    static let palette = NSWindow.Level(rawValue: captureBand + 2)

    /// A finished capture's card.
    static let captureCard = NSWindow.Level(rawValue: captureBand + 3)

    /// The top of the band: the history sheet, the Settings window and the
    /// onboarding window.
    static let sheet = NSWindow.Level(rawValue: captureBand + 4)
}
