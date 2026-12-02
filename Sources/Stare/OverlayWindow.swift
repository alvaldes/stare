import AppKit

/// Borderless, transparent window stretched over one display. A plain `NSWindow`
/// subclass rather than `NSPanel`: panels add key-window and floating behaviour
/// that made the overlay a non-interactive layer. Only `canBecomeKey` is
/// overridden, which is all a borderless overlay needs to receive clicks and
/// keys.
final class OverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// The drawing overlay's level: above every ordinary window, because the
    /// whole point is to draw over what the user is working with while a
    /// capture is being set up. It lasts the length of that session and ends
    /// with Esc.
    static let drawingLevel: NSWindow.Level = .screenSaver

    /// The whiteboard's level, and the safety rule it carries: above ordinary
    /// windows, and deliberately BELOW the Dock (`kCGDockWindowLevel` = 20),
    /// the menu bar (`.mainMenu` = 24) and a launcher such as Spotlight or
    /// Raycast (`.popUpMenu` and up).
    ///
    /// The owner's report, after a hung test left the board on screen: the menu
    /// bar, the Dock and every launcher were covered by a window that stopped
    /// answering, so there was nothing left to click — the machine had to be
    /// restarted. Those three are the system's own way out of an app that hung,
    /// so a surface the user works on for a whole session must never cover them.
    /// `.floating` is the lowest level that still covers the work.
    static let boardLevel: NSWindow.Level = .floating

    /// A Stare surface that covers the whole screen for a MOMENT — the display
    /// and app pickers — takes the same safe level as the board. They are up
    /// while the user chooses, and one left standing after a bug is exactly the
    /// trap that forced a restart: above the work, below the Dock, the menu bar
    /// and a launcher.
    ///
    /// The drawing overlay is the ONE surface that stays at
    /// `drawingLevel`: a capture gesture has to own the whole screen, and it
    /// ends with Esc. That is a deliberate trade, not an oversight.
    static let screenCoverLevel: NSWindow.Level = .floating

    /// `opaqueBoard` builds the whiteboard layer (T6): same proven key and
    /// click configuration, but an opaque window since the board itself covers
    /// the screen instead of drawing over the desktop.
    init(screen: NSScreen, opaqueBoard: Bool = false) {
        super.init(
            contentRect: screen.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )

        level = opaqueBoard ? Self.boardLevel : Self.drawingLevel
        // Matches the palette's behaviour, which is the configuration that
        // provably receives clicks. Space changes re-order the window instead of
        // joining every Space.
        collectionBehavior = [
            .fullScreenAuxiliary,
            .stationary,
            .ignoresCycle,
        ]
        isOpaque = opaqueBoard
        backgroundColor = opaqueBoard ? .black : .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovable = false
        animationBehavior = .none
        acceptsMouseMovedEvents = true
        ignoresMouseEvents = false

        setFrame(screen.frame, display: false)
    }
}
