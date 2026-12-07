import XCTest
import AppKit

@testable import Stare
import StareCore

/// toolbar-style-strip S4: Settings → Shortcuts lists the editor's Save with
/// its live key, records a new one (refusing a taken one), and the File
/// menu's Save item follows it.
@MainActor
final class EditorSaveShortcutSettingsTests: XCTestCase {
    private final class InMemoryPreferenceStore: PreferenceStore {
        private var storage: [String: Any] = [:]
        func object(forKey key: String) -> Any? { storage[key] }
        func set(_ value: Any?, forKey key: String) { storage[key] = value }
    }

    private func makePane() -> (ShortcutsPane, PreferencesModel, InMemoryPreferenceStore) {
        let store = InMemoryPreferenceStore()
        let model = PreferencesModel(store: store)
        let pane = ShortcutsPane(model: model, cardsWidth: 600, saveRecording: EditorSaveRecording())
        return (pane, model, store)
    }

    func testTheSaveRowShowsCommandSByDefault() {
        let (pane, _, _) = makePane()
        XCTAssertEqual(pane.editorSaveTitle, "⌘S")
        XCTAssertEqual(ShortcutsPane.editorSaveDetail, "Writes to the same file; the editor stays open.")
    }

    /// The other direction (follow-up to L7's advisory): a global shortcut
    /// recorded on the combination the editor's Save holds is refused, and
    /// the action keeps its key; any other combination still goes through.
    func testAGlobalShortcutOnTheSaveKeyIsRefusedWithWords() {
        let model = PreferencesModel(store: InMemoryPreferenceStore())
        let recorder = ShortcutRecording(model: model)
        let before = model.hotkeys[.captureArea]

        recorder.start(.captureArea)
        recorder.captured(EditorSaveShortcut.standard)
        XCTAssertEqual(model.hotkeys[.captureArea], before, "the action keeps its key")
        XCTAssertEqual(recorder.notice, "⌘S is already used by the editor's Save.")

        // A rebound Save frees ⌘S and holds its new combination instead.
        let moved = HotkeyBinding(key: .s, modifiers: [.command, .option])
        model.editorSave = moved
        recorder.start(.captureArea)
        recorder.captured(moved)
        XCTAssertEqual(model.hotkeys[.captureArea], before)
        XCTAssertEqual(recorder.notice, "⌥⌘S is already used by the editor's Save.")

        recorder.start(.captureArea)
        recorder.captured(EditorSaveShortcut.standard)
        XCTAssertEqual(model.hotkeys[.captureArea], EditorSaveShortcut.standard, "⌘S is free again")
        XCTAssertNil(recorder.notice)
    }

    func testRecordingANewKeyStoresAndPersistsIt() {
        let (pane, model, store) = makePane()
        pane.startSaveRecording()
        XCTAssertTrue(pane.isRecordingSave)
        let binding = HotkeyBinding(key: .s, modifiers: [.command, .option])
        pane.record(binding)
        XCTAssertFalse(pane.isRecordingSave, "one keystroke ends one recording")
        XCTAssertEqual(model.editorSave, binding)
        XCTAssertNil(pane.saveNotice)
        XCTAssertEqual(pane.editorSaveTitle, "⌥⌘S")
        XCTAssertEqual(PreferencesModel(store: store).editorSave, binding, "the choice survives a relaunch")
    }

    func testATakenKeyIsRefusedWithWordsAndTheOldKeyStays() {
        let (pane, model, _) = makePane()
        pane.startSaveRecording()
        pane.record(HotkeyBinding(key: .s, modifiers: [.command, .shift]))
        XCTAssertEqual(model.editorSave, EditorSaveShortcut.standard)
        XCTAssertEqual(pane.saveNotice, "⇧⌘S is Save As…'s key; Save kept ⌘S.")

        pane.startSaveRecording()
        pane.record(HotkeyBinding(key: .k, modifiers: []))
        XCTAssertEqual(pane.saveNotice, "Save needs ⌘; Save kept ⌘S.")

        pane.startSaveRecording()
        pane.record(HotkeyBinding(key: .one, modifiers: [.command, .shift]))
        XCTAssertEqual(pane.saveNotice, "⇧⌘1 is Capture Display's shortcut; Save kept ⌘S.")
        XCTAssertEqual(model.editorSave, EditorSaveShortcut.standard)
    }

    func testRestoreDefaultsPutsSaveBackOnCommandS() {
        let (pane, model, _) = makePane()
        model.editorSave = HotkeyBinding(key: .k, modifiers: [.command])
        pane.restoreDefaults()
        XCTAssertEqual(model.editorSave, EditorSaveShortcut.standard)
    }

    func testTheFileMenuSaveItemFollowsTheBinding() throws {
        _ = NSApplication.shared
        let settings = SettingsShortcutMenuTarget {}
        let save = EditorSaveShortcutTarget(keyEditorWindow: { nil })
        let saveAs = EditorSaveAsShortcutTarget(keyEditorWindow: { nil })
        let menu = AppDelegate.makeMainMenu(openSettings: settings, saveEditor: save, saveAs: saveAs)
        let item = try XCTUnwrap(menu.items.compactMap(\.submenu).flatMap(\.items).first { $0.title == "Save" })
        XCTAssertEqual(item.keyEquivalent, "s")
        XCTAssertEqual(item.keyEquivalentModifierMask, [.command])

        AppDelegate.applyEditorSave(HotkeyBinding(key: .k, modifiers: [.command, .option]), to: menu)
        XCTAssertEqual(item.keyEquivalent, "k")
        XCTAssertEqual(item.keyEquivalentModifierMask, [.command, .option])
        let saveAsItem = try XCTUnwrap(menu.items.compactMap(\.submenu).flatMap(\.items).first { $0.title == "Save As…" })
        XCTAssertEqual(saveAsItem.keyEquivalent, "s", "Save As stays where it is")
    }

    func testTheEditorsSaveTooltipNamesTheKeyTheMenuCarries() throws {
        _ = NSApplication.shared
        let settings = SettingsShortcutMenuTarget {}
        let save = EditorSaveShortcutTarget(keyEditorWindow: { nil })
        let menu = AppDelegate.makeMainMenu(openSettings: settings, saveEditor: save)
        XCTAssertEqual(AppDelegate.editorSaveTitle(in: menu), "⌘S")
        AppDelegate.applyEditorSave(HotkeyBinding(key: .e, modifiers: [.command, .option]), to: menu)
        XCTAssertEqual(AppDelegate.editorSaveTitle(in: menu), "⌥⌘E")
        XCTAssertEqual(AppDelegate.editorSaveTitle(in: nil), "⌘S", "no menu: the shipped key")

        let content = CaptureEditorContent(
            image: try XCTUnwrap(CGContext(
                data: nil, width: 10, height: 10, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage()),
            capture: .standard, redactionStyle: .blur)
        content.saveKeyTitle = { AppDelegate.editorSaveTitle(in: menu) }
        XCTAssertTrue(content.saveTooltip.hasPrefix("Save (⌥⌘E) · overwrites "), content.saveTooltip)
    }
}
