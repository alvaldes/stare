import XCTest
import StareCore

/// toolbar-style-strip S4: the editor's Save key is a preference, ⌘S by
/// default, and a combination another shortcut already uses is refused.
final class EditorSaveShortcutTests: XCTestCase {
    func testTheDefaultIsCommandS() {
        XCTAssertEqual(EditorSaveShortcut.standard, HotkeyBinding(key: .s, modifiers: [.command]))
        XCTAssertEqual(AppPreferences.standard.editorSave, EditorSaveShortcut.standard)
    }

    func testACommandCombinationNobodyUsesIsAccepted() {
        let binding = HotkeyBinding(key: .s, modifiers: [.command, .option])
        XCTAssertEqual(EditorSaveShortcut.validate(binding, hotkeys: .standard), .success(binding))
    }

    func testAKeyWithoutCommandIsRefused() {
        XCTAssertEqual(
            EditorSaveShortcut.validate(HotkeyBinding(key: .s, modifiers: [.option]), hotkeys: .standard),
            .failure(.needsCommand))
    }

    func testTheFixedMenuKeysAreRefused() {
        XCTAssertEqual(
            EditorSaveShortcut.validate(HotkeyBinding(key: .s, modifiers: [.command, .shift]), hotkeys: .standard),
            .failure(.takenByMenu("Save As…")))
        XCTAssertEqual(
            EditorSaveShortcut.validate(HotkeyBinding(key: .w, modifiers: [.command]), hotkeys: .standard),
            .failure(.takenByMenu("Close")))
    }

    func testAGlobalHotkeyIsRefused() {
        XCTAssertEqual(
            EditorSaveShortcut.validate(HotkeyBinding(key: .one, modifiers: [.command, .shift]), hotkeys: .standard),
            .failure(.takenByHotkey(.captureFullDisplay)))
    }

    func testTheBindingPersistsAndAnOlderBlobLoadsTheDefault() throws {
        var preferences = AppPreferences.standard
        preferences.editorSave = HotkeyBinding(key: .k, modifiers: [.command, .option])
        let data = try JSONEncoder().encode(preferences)
        XCTAssertEqual(try JSONDecoder().decode(AppPreferences.self, from: data).editorSave, preferences.editorSave)

        let older = try JSONDecoder().decode(AppPreferences.self, from: Data("{}".utf8))
        XCTAssertEqual(older.editorSave, EditorSaveShortcut.standard)
    }

    func testAStoredBindingWithoutCommandLoadsTheDefault() throws {
        let json = #"{"editorSave": {"key": "s", "modifiers": 2}}"#
        let decoded = try JSONDecoder().decode(AppPreferences.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.editorSave, EditorSaveShortcut.standard)
    }
}
