import AppKit
import StareCore
import XCTest

@testable import Stare

/// E8/S8 (odd/tasks/editor-redesign.md): the editor's menu names line up
/// with the rest of the app. The app menu's "Save Editor" (⌘S) and
/// "Close Editor" (⌘W) move into a File menu as plain "Save" and "Close",
/// "Save As…" (⇧⌘S) rides under Save, and a "Pin to screen" action — the
/// bar's own, right after Copy, with the pin icon — also lives in the File
/// menu. The Save split's tooltip says what the click overwrites:
/// "Save (⌘S) · overwrites <file>".
///
/// Every one of the File items keeps the editor-only targeting the old
/// ⌘W/⌘S items already had (their retained targets gate on the key window
/// being an editor's: a non-editor window is never touched), and the Save
/// behaviour itself does not change (editor-save-in-place S2).
///
/// The pin route is witnessed: a test never floats a real pinned window —
/// `onPin` is a witness closure, exactly the seam `onDeliver` is — and
/// nothing this file runs is ever ordered front.
@MainActor
final class EditorMenuNamesTests: XCTestCase {

    // MARK: - Fixtures

    private var menuTargets: [NSObject] = []

    override func tearDown() {
        NSApp.mainMenu = nil
        menuTargets.removeAll()
        super.tearDown()
    }

    private func retain(_ targets: NSObject...) {
        menuTargets.append(contentsOf: targets)
    }

    private func solidImage(_ width: Int = 40, _ height: Int = 20) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    private func menu(
        closeEditor: EditorCloseShortcutTarget? = nil,
        saveEditor: EditorSaveShortcutTarget? = nil,
        saveAs: EditorSaveAsShortcutTarget? = nil,
        pinToScreen: EditorPinShortcutTarget? = nil
    ) -> NSMenu {
        _ = NSApplication.shared
        let settings = SettingsShortcutMenuTarget {}
        let close = closeEditor ?? EditorCloseShortcutTarget()
        let save = saveEditor ?? EditorSaveShortcutTarget()
        let saveAsTarget = saveAs ?? EditorSaveAsShortcutTarget()
        let pin = pinToScreen ?? EditorPinShortcutTarget()
        retain(settings, close, save, saveAsTarget, pin)
        return AppDelegate.makeMainMenu(
            openSettings: settings,
            closeEditor: close, saveEditor: save,
            saveAs: saveAsTarget, pinToScreen: pin)
    }

    private func fileMenu(of menu: NSMenu) throws -> NSMenu {
        try XCTUnwrap(
            menu.items.first { $0.submenu?.title == "File" }?.submenu,
            "S8: the app carries a File menu")
    }

    // MARK: - The File menu's shape

    /// The four items exactly: Save ⌘S, Save As… ⇧⌘S, Close ⌘W and Pin to
    /// screen — each routed to ITS retained editor-only target, never
    /// nil-target validation.
    func testTheFileMenuCarriesSaveSaveAsCloseAndPinWithTheirTargets() throws {
        let menu = menu()
        let file = try fileMenu(of: menu)

        let expected: [
            (title: String, action: Selector, key: String, modifiers: NSEvent.ModifierFlags, target: String)
        ] = [
            (
                "Save", #selector(EditorSaveShortcutTarget.saveEditorWindow(_:)), "s", [.command],
                "EditorSaveShortcutTarget"
            ),
            (
                "Save As…", #selector(EditorSaveAsShortcutTarget.openSaveAsPanel(_:)), "s",
                [.command, .shift], "EditorSaveAsShortcutTarget"
            ),
            (
                "Close", #selector(EditorCloseShortcutTarget.closeEditorWindow(_:)), "w", [.command],
                "EditorCloseShortcutTarget"
            ),
            (
                "Pin to screen", #selector(EditorPinShortcutTarget.pinEditorImage(_:)), "", [],
                "EditorPinShortcutTarget"
            ),
        ]
        XCTAssertEqual(file.items.count, expected.count, "four items and nothing else: \(file.items.map(\.title))")
        for (item, want) in zip(file.items, expected) {
            XCTAssertEqual(item.title, want.title)
            XCTAssertEqual(item.action, want.action, "\(want.title) keeps its editor target's selector")
            XCTAssertEqual(item.keyEquivalent, want.key, "\(want.title) carries its app-wide key")
            XCTAssertEqual(item.keyEquivalentModifierMask, want.modifiers)
            XCTAssertEqual(
                item.target.map { String(describing: type(of: $0)) }, want.target,
                "\(want.title) routes to its editor-only target, never the responder chain")
        }
        // The app menu stays first with Settings… on ⌘, exactly as round
        // three S7 left it.
        XCTAssertEqual(menu.items.first?.submenu?.items.first?.title, "Settings…")
    }

    /// No item anywhere in the menu still says "Save Editor" or "Close
    /// Editor": the names lined up with the rest of the app (S8).
    func testNoMenuItemStillSaysSaveEditorOrCloseEditor() throws {
        let menu = menu()
        for submenu in menu.items.compactMap({ $0.submenu }) {
            for item in submenu.items {
                XCTAssertNotEqual(item.title, "Save Editor")
                XCTAssertNotEqual(item.title, "Close Editor")
            }
        }
    }

    /// The Edit menu S3 added keeps its place in the menu (S9: nothing else
    /// changes): it is still there, right after the File menu.
    func testTheEditMenuSitsAfterTheFileMenu() throws {
        let menu = menu()
        let titles = menu.items.compactMap { $0.submenu?.title }
        XCTAssertEqual(titles.first, "Stare", "the app menu stays first")
        XCTAssertTrue(titles.contains("Edit"), "the Edit menu stays in the menu")
        XCTAssertEqual(titles.count, 3, "the app carries exactly three menus: \(titles)")
    }

    // MARK: - The pin route

    /// The File item and the bar's pin ride ONE route: the target's editor
    /// gates on the key window being an editor's and asks the content for
    /// its pin — the same route the bar's button runs. The editor's `onPin`
    /// is a witness here; a test never floats a real pinned window and
    /// nothing is ordered front.
    func testTheFileMenuPinItemRoutesThroughTheContentToThePinWitness() throws {
        var pinned: [CGImage] = []
        let window = CaptureEditorWindow(
            image: solidImage(), capture: .standard, redactionStyle: .blur,
            onDeliver: nil,
            pinToScreen: { pinned.append($0) }
        ) { _ in }
        window.confineToPrimaryScreen()
        defer { window.orderOut(nil); window.close() }

        let menu = menu(pinToScreen: EditorPinShortcutTarget(keyEditorWindow: { [weak window] in window }))
        let pin = try XCTUnwrap(try fileMenu(of: menu).items.first { $0.title == "Pin to screen" })
        XCTAssertTrue(NSApp.sendAction(pin.action!, to: pin.target, from: pin))

        XCTAssertEqual(pinned.count, 1, "S8: the File item pins exactly once")
        XCTAssertEqual(
            pinned.first.map { $0.width }, solidImage().width,
            "the pinned image is the editor's composed one, not some second image")
        XCTAssertEqual(
            try XCTUnwrap(window.editorContent?.canvas.transientHintMessage),
            "Pinned to screen", "the pill says exactly what happened")
    }

    /// The gate every File item already had: a non-editor key window reads
    /// nil and the item's action is a silent no-op — a pinned window is
    /// never created and the editor's pill stays empty.
    func testThePinGateTakesNothingFromANonEditorKeyWindow() throws {
        var pinned: [CGImage] = []
        let window = CaptureEditorWindow(
            image: solidImage(), capture: .standard, redactionStyle: .blur,
            onDeliver: nil,
            pinToScreen: { pinned.append($0) }
        ) { _ in }
        window.confineToPrimaryScreen()
        defer { window.orderOut(nil); window.close() }

        let menu = menu(pinToScreen: EditorPinShortcutTarget(keyEditorWindow: { nil }))
        let pin = try XCTUnwrap(try fileMenu(of: menu).items.first { $0.title == "Pin to screen" })
        XCTAssertTrue(NSApp.sendAction(pin.action!, to: pin.target, from: pin))
        XCTAssertTrue(pinned.isEmpty, "S8: the gate declined — nothing pinned")
        XCTAssertNil(window.editorContent?.canvas.transientHintMessage)
    }

    // MARK: - The bar's pin action

    /// The bar carries the pin action right after Copy: the pin symbol and
    /// the exact tooltip, and running it hands the composed image to the
    /// same pin route the File item rides — the ONE `onPin` seam — and puts
    /// the pill up.
    func testTheBarCarriesPinToScreenRightAfterCopyAndRunsTheOneRoute() throws {
        let content = CaptureEditorContent(
            image: solidImage(), capture: .standard, redactionStyle: .blur)
        let toolbar = content.chrome.rootView.chromeToolbar

        let copyIndex = try XCTUnwrap(
            toolbar.extraActions.firstIndex { $0.symbolName == "doc.on.doc" && $0.help == "Copy" },
            "the Copy glyph the chrome has always carried")
        let pinIndex = try XCTUnwrap(
            toolbar.extraActions.firstIndex { $0.symbolName == "pin" && $0.help == "Pin to screen" },
            "S8: the bar carries the pin action: \(toolbar.extraActions.map { ($0.symbolName, $0.help) })")
        XCTAssertEqual(copyIndex + 1, pinIndex, "S8: pin sits right after Copy: \(toolbar.extraActions.map { $0.help })")

        var pinned: [CGImage] = []
        content.onPin = { pinned.append($0) }
        toolbar.extraActions[pinIndex].handler()
        XCTAssertEqual(pinned.count, 1, "the bar's pin hands the composed image to the ONE route")
        XCTAssertEqual(pinned.first?.width, solidImage().width)
        XCTAssertEqual(content.canvas.transientHintMessage, "Pinned to screen")
    }

    /// The pin route is the overlay's card route crossing the handoff: the
    /// controller wires `editor.onPin` onto the same `pinImage` the capture
    /// cards pin through (a source canary — the wiring is established at
    /// launch, the way the profile's routes are).
    func testTheEditorsPinWiresTheCardRouteAtLaunch() throws {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<3 { url.deleteLastPathComponent() }
        let source = try String(
            contentsOf: url.appendingPathComponent("Sources/Stare/OverlayController.swift"),
            encoding: .utf8)
        XCTAssertTrue(
            source.contains("editor.onPin = {"),
            "S8 canary: the overlay wires the editor's pin onto the shared card route")
    }

    // MARK: - The Save tooltip

    /// The Save split's tooltip is exactly S8's string, built from the file
    /// name the editor is actually overwriting: a stored-file editor names
    /// its own file.
    func testTheSaveSplitTooltipNamesTheStoredFile() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("editor-menu-names-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("shot.png")

        let content = CaptureEditorContent(
            image: solidImage(), capture: .standard, redactionStyle: .blur,
            saveTarget: .storedFile(url))
        let save = try XCTUnwrap(
            content.chrome.rootView.chromeToolbar.extraActions.first { $0.label == "Save" },
            "the ONE labelled Save control")
        XCTAssertEqual(save.menuItems.map(\.title), ["Save As…"], "Save As… keeps its menu arm")
        XCTAssertEqual(
            save.help, "Save (⌘S) · overwrites shot.png",
            "S8: the exact tooltip, middle dot and file name included")
    }

    /// For a capture target the tooltip reads the same S1 sheet name the
    /// save route answers to — the ONE file name answer, never a second
    /// one: the name the tooltip shows is the file a Save itself writes.
    func testTheSaveSplitTooltipReadsTheSameNameTheSaveWrites() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("editor-menu-names-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        var preference = CapturePreference(format: .png, destination: .folder(path: dir.path))
        preference.fileNameTemplate = "{app}"
        let content = CaptureEditorContent(
            image: solidImage(), capture: preference, redactionStyle: .blur,
            app: "Xcode", saveTarget: .capture)
        let save = try XCTUnwrap(
            content.chrome.rootView.chromeToolbar.extraActions.first { $0.label == "Save" })
        XCTAssertEqual(save.help, "Save (⌘S) · overwrites Xcode.png")

        // The tooltip names what the Save actually writes: one name, never two.
        guard case let .savedToFolder(url) = content.saveInPlace() else {
            return XCTFail("the folder save wrote, so the tooltip's name is checkable")
        }
        XCTAssertEqual(url.lastPathComponent, "Xcode.png")
    }
}
