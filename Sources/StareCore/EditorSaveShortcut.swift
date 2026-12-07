import Foundation

/// Why a recorded combination cannot become the editor's Save key.
public enum EditorSaveShortcutError: Error, Equatable, Sendable {
    /// The press carried no ⌘: a plain key belongs to the editor's tools.
    case needsCommand
    /// One of the app's fixed menu items already answers to it (its title).
    case takenByMenu(String)
    /// A global hotkey already answers to it.
    case takenByHotkey(HotkeyAction)
}

/// The capture editor's Save (in place, the editor stays open) as a
/// rebindable key (toolbar-style-strip S4). It is a menu key equivalent, not a
/// global hotkey: it only answers while an editor window holds the key.
public enum EditorSaveShortcut {
    /// The shipped key: ⌘S.
    public static let standard = HotkeyBinding(key: .s, modifiers: [.command])

    /// The app menu's fixed key equivalents, by title. Save may not take any
    /// of them, or one press would mean two things.
    public static let menuKeys: [(title: String, binding: HotkeyBinding)] = [
        ("Save As…", HotkeyBinding(key: .s, modifiers: [.command, .shift])),
        ("Close", HotkeyBinding(key: .w, modifiers: [.command])),
        ("Quit Stare", HotkeyBinding(key: .q, modifiers: [.command])),
        ("Undo", HotkeyBinding(key: .z, modifiers: [.command])),
        ("Redo", HotkeyBinding(key: .z, modifiers: [.command, .shift])),
        ("Copy", HotkeyBinding(key: .c, modifiers: [.command])),
        ("Paste", HotkeyBinding(key: .v, modifiers: [.command])),
    ]

    /// Checks a recorded combination for the Save row: it needs ⌘, and no
    /// fixed menu item or global hotkey may already answer to it.
    public static func validate(
        _ binding: HotkeyBinding,
        hotkeys: HotkeyBindings
    ) -> Result<HotkeyBinding, EditorSaveShortcutError> {
        guard binding.modifiers.contains(.command) else { return .failure(.needsCommand) }
        if let menu = menuKeys.first(where: { $0.binding == binding }) {
            return .failure(.takenByMenu(menu.title))
        }
        if let action = hotkeys.conflictingAction(for: binding) {
            return .failure(.takenByHotkey(action))
        }
        return .success(binding)
    }
}
