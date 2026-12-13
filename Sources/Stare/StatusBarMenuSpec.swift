import AppKit
import StareCore

/// One row of the menu bar menu.
///
/// The menu's order, its titles and its shortcuts are decided here, with no
/// AppKit item behind them, so `StatusBarMenuSpecTests` can pin them without a
/// status item and the controller only maps one row onto one `NSMenuItem`.
enum StatusBarMenuRow: Equatable {
    case separator
    case item(StatusBarMenuItem)
}

/// One command of the menu, as the user sees it.
struct StatusBarMenuItem: Equatable {
    /// The command a row carries: the controller wires each one to its own
    /// selector and reads its enablement from the same value.
    enum Command: String {
        case draw
        case pointerHighlight
        case whiteboard
        case captureHistory
        case captureDisplay
        case captureApp
        case captureArea
        case recogniseText
        case settings
        case quit
        /// A newer Stare is out: opens its release page.
        case update
    }

    let command: Command
    let title: String
    /// The key equivalent AppKit draws right-aligned, the way `Delete Page`'s
    /// `⌘⌫` reads. Empty when the command has no shortcut.
    let keyEquivalent: String
    let modifiers: NSEvent.ModifierFlags
}

/// The menu bar menu, in the order it is drawn.
///
/// Two rules hold every row:
///
/// - **One shortcut convention.** A shortcut is a real key equivalent, never
///   glyphs pasted into the title: the menu used to carry `"Draw Over Screen
///   ⌥⇧A"`, with the glyphs as text and a double space to make room, beside
///   `Delete Page`'s `⌘⌫` drawn by AppKit. Now AppKit draws all of them.
/// - **The shortcut is the one that is live.** The shortcuts are rebindable
///   in Settings, so the rows read the current bindings instead of a string
///   frozen at launch; the controller re-reads them each time the menu opens.
/// - **Only what has no other surface.** The drawing pin answers to its
///   shortcut and the toolbar's pin button, the pinned image to the capture
///   card's own pin button, and the board's page actions have their own keys
///   and toolbar, so none of them takes a row here. Clearing the drawing
///   has its own key and the toolbar's button, so it left the menu too
///   (owner: "quiero quitar el clear drowing del menu bar").
///
/// The setup guide has no row either: it opens itself on the first launch and
/// Settings reopens it, so a permanent entry only cluttered the menu.
enum StatusBarMenuSpec {
    /// `availableUpdate`: a newer release found by the last update check. It
    /// takes the first row, above a separator — the one thing in the menu
    /// that is news — and the row opens its release page.
    static func rows(
        hotkeys: (HotkeyAction) -> HotkeyBinding = { $0.defaultBinding },
        availableUpdate: UpdateRelease? = nil
    ) -> [StatusBarMenuRow] {
        let update: [StatusBarMenuRow] = availableUpdate.map { release in
            [.item(item(.update, "Stare \(release.version.displayString) Is Available…")), .separator]
        } ?? []
        return update + [
            .item(item(.draw, "Draw Over Screen", from: hotkeys(.drawOverlay))),
            .item(item(.pointerHighlight, "Pointer Highlight", from: hotkeys(.pointerHighlight))),
            .item(item(.whiteboard, "Whiteboard", from: hotkeys(.whiteboard))),
            // A destination like the board: the capture history, with its
            // own live binding (owner: "falta por poner el del historial con
            // su keybind").
            .item(item(.captureHistory, "Capture History", from: hotkeys(.captureHistory))),
            .separator,
            // The four actions that work from anywhere on whatever is on
            // screen, with no mode to enter first: the three captures and
            // the OCR/QR gesture, whose binding rode the map since S7 and
            // still keeps ⇧⌘0 in the same digit group. These are the rows a
            // user opens the menu for.
            .item(item(.captureDisplay, "Capture Display", from: hotkeys(.captureFullDisplay))),
            .item(item(.captureApp, "Capture App", from: hotkeys(.captureApp))),
            .item(item(.captureArea, "Capture Area", from: hotkeys(.captureArea))),
            .item(item(.recogniseText, "Recognise Text", from: hotkeys(.recognizeText))),
            .separator,
            .item(item(.settings, "Settings…", key: ",", modifiers: .command)),
            .separator,
            .item(item(.quit, "Quit Stare", key: "q", modifiers: .command)),
        ]
    }

    private static func item(
        _ command: StatusBarMenuItem.Command,
        _ title: String,
        from binding: HotkeyBinding
    ) -> StatusBarMenuItem {
        item(
            command,
            title,
            key: String(binding.key.character),
            modifiers: binding.modifiers.menuFlags
        )
    }

    private static func item(
        _ command: StatusBarMenuItem.Command,
        _ title: String,
        key: String = "",
        modifiers: NSEvent.ModifierFlags = []
    ) -> StatusBarMenuItem {
        StatusBarMenuItem(
            command: command,
            title: title,
            keyEquivalent: key,
            modifiers: modifiers
        )
    }
}

extension HotkeyModifiers {
    /// The same modifiers as the AppKit flags a menu key equivalent draws.
    /// Only the four the app can bind are read; the order on screen is
    /// AppKit's own (⌃⌥⇧⌘), which is why nothing here builds a string.
    var menuFlags: NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if contains(.control) { flags.insert(.control) }
        if contains(.option) { flags.insert(.option) }
        if contains(.shift) { flags.insert(.shift) }
        if contains(.command) { flags.insert(.command) }
        return flags
    }
}
