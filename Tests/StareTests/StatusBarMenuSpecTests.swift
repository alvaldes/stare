import AppKit
import XCTest
import StareCore
@testable import Stare

/// The menu bar menu, pinned at the one place its order, titles and shortcuts
/// are decided.
///
/// The owner's asks: "limpieza de lo que aparece en el menu de la mac", "los
/// shortcuts que se pongan deben aparecer como el de delete pages" — one
/// convention, the real key equivalent AppKit draws right-aligned, never a
/// glyph pasted into the title with a second space after it — and a capture
/// section beside `Recognise Text` for the three captures that need no mode.
final class StatusBarMenuSpecTests: XCTestCase {
    private static func rows(
        hotkeys: (HotkeyAction) -> HotkeyBinding = { $0.defaultBinding }
    ) -> [StatusBarMenuRow] {
        StatusBarMenuSpec.rows(hotkeys: hotkeys)
    }

    private func items(_ rows: [StatusBarMenuRow]) -> [StatusBarMenuItem] {
        rows.compactMap { row in
            guard case .item(let item) = row else { return nil }
            return item
        }
    }

    private func item(
        _ command: StatusBarMenuItem.Command,
        in rows: [StatusBarMenuRow]? = nil
    ) throws -> StatusBarMenuItem {
        try XCTUnwrap(
            items(rows ?? Self.rows()).first { $0.command == command },
            "the menu has no \(command) row"
        )
    }

    /// The rows between the separators around `command` — one drawn section.
    private func section(
        containing command: StatusBarMenuItem.Command,
        in rows: [StatusBarMenuRow]
    ) throws -> [StatusBarMenuItem] {
        let index = try XCTUnwrap(
            rows.firstIndex { row in
                guard case .item(let item) = row else { return false }
                return item.command == command
            },
            "the menu has no \(command) row"
        )
        var start = index
        while start > 0, case .item = rows[start - 1] { start -= 1 }
        var end = index
        while end + 1 < rows.count, case .item = rows[end + 1] { end += 1 }
        return items(Array(rows[start...end]))
    }

    // MARK: - Cleanup

    /// The setup guide is a first-run thing: it opens itself on the first
    /// launch and Settings reopens it, so a permanent menu row is clutter.
    func testTheMenuCarriesNoSetupGuideRow() {
        let titles = items(Self.rows()).map(\.title)
        XCTAssertFalse(
            titles.contains { $0.localizedCaseInsensitiveContains("guide") },
            "the menu still offers a setup guide: \(titles)"
        )
    }

    /// The drawing pin, the pinned image and the whiteboard page actions have
    /// their own surfaces — the pin's shortcut and the toolbar's pin button,
    /// the capture card's pin, the board's own keys and its toolbar — so a
    /// permanent row apiece only cluttered the menu. Neither the drawing pin
    /// nor `Pin Image` was named in that vocabulary, so no later row can
    /// quietly bring one back.
    func testTheDrawingPinThePinnedImageAndTheBoardPageActionsLeftTheMenu() {
        let titles = items(Self.rows()).map(\.title)
        for gone in [
            "Pin Drawing", "Pin Image", "Delete Page", "Move Page Left", "Move Page Right", "Reset Pan",
        ] {
            XCTAssertFalse(titles.contains(gone), "the menu still carries \(gone): \(titles)")
        }
    }

    /// One shortcut convention for the whole menu, and it is the one `Delete
    /// Page` used to set: a key equivalent AppKit draws, never glyphs inside
    /// the title.
    func testNoRowPastesShortcutGlyphsIntoItsTitle() {
        for item in items(Self.rows()) {
            for glyph in ["⌘", "⌥", "⇧", "⌃"] {
                XCTAssertFalse(
                    item.title.contains(glyph),
                    "\(item.title) carries \(glyph) in its title instead of a key equivalent"
                )
            }
            XCTAssertFalse(
                item.title.contains("  "),
                "\(item.title) pads its title for a shortcut it should carry as a key equivalent"
            )
        }
    }

    /// Every row that names a command reaches it once; no row is a duplicate.
    func testEveryCommandAppearsOnce() {
        let commands = items(Self.rows()).map(\.command)
        XCTAssertEqual(Set(commands).count, commands.count, "a command is listed twice: \(commands)")
    }

    /// Owner: "quiero quitar el clear drowing del menu bar".
    func testClearDrawingLeftTheMenu() {
        XCTAssertFalse(items(Self.rows()).map(\.title).contains("Clear Drawing"))
    }

    /// Owner: "falta por poner el del historial con su keybind" — the capture
    /// history is a destination like the board, so it sits in their section,
    /// and its row draws the live binding.
    func testTheCaptureHistoryRowSitsWithTheDestinationsAndShowsItsBinding() throws {
        let history = try item(.captureHistory)
        XCTAssertEqual(history.title, "Capture History")
        XCTAssertEqual(history.keyEquivalent, "i")
        XCTAssertEqual(history.modifiers, [.option, .shift])
        XCTAssertEqual(
            try section(containing: .captureHistory, in: Self.rows()).map(\.command),
            [.draw, .pointerHighlight, .whiteboard, .captureHistory])

        let rebound = Self.rows { action in
            action == .captureHistory ? HotkeyBinding(key: .h, modifiers: [.control, .command]) : action.defaultBinding
        }
        let live = try item(.captureHistory, in: rebound)
        XCTAssertEqual(live.keyEquivalent, "h")
        XCTAssertEqual(live.modifiers, [.control, .command])
    }

    /// The three captures that need no mode sit with `Recognise Text`, in one
    /// section: they are the actions that work from anywhere, on whatever is on
    /// screen.
    func testTheCapturesAndRecognitionShareOneSection() throws {
        let section = try section(containing: .recogniseText, in: Self.rows())
        XCTAssertEqual(
            section.map(\.command),
            [.captureDisplay, .captureApp, .captureArea, .recogniseText],
            "the capture section is \(section.map(\.title))"
        )
    }

    // MARK: - The shortcuts the menu shows

    /// The drawing shortcuts follow the bindings that are live, not a string
    /// frozen at launch: rebind one in Settings and the menu shows it.
    func testDrawingRowsShowTheLiveBindings() throws {
        var custom = HotkeyBindings.standard
        guard case .success = custom.assigning(
            HotkeyBinding(key: .k, modifiers: [.control, .option]),
            to: .drawOverlay
        ) else {
            return XCTFail("the test's own rebind was refused")
        }

        let draw = try item(.draw, in: Self.rows(hotkeys: { custom[$0] }))
        XCTAssertEqual(draw.title, "Draw Over Screen")
        XCTAssertEqual(draw.keyEquivalent, "k")
        XCTAssertEqual(draw.modifiers, [.control, .option])
    }

    /// The captures are rebindable too, and the menu follows them the same way.
    func testCaptureRowsShowTheLiveBindings() throws {
        var custom = HotkeyBindings.standard
        guard case .success = custom.assigning(
            HotkeyBinding(key: .nine, modifiers: [.control, .shift]),
            to: .captureApp
        ) else {
            return XCTFail("the test's own rebind was refused")
        }

        let captured = try item(.captureApp, in: Self.rows(hotkeys: { custom[$0] }))
        XCTAssertEqual(captured.title, "Capture App")
        XCTAssertEqual(captured.keyEquivalent, "9")
        XCTAssertEqual(captured.modifiers, [.control, .shift])
    }

    /// S7: Recognise Text has joined the map, so its row reads the live
    /// binding exactly like every other row — a rebind shows in the menu on
    /// the next open, never the constant frozen at launch.
    func testRecognitionRowShowsTheLiveBinding() throws {
        var custom = HotkeyBindings.standard
        guard case .success = custom.assigning(
            HotkeyBinding(key: .seven, modifiers: [.control, .option]),
            to: .recognizeText
        ) else {
            return XCTFail("the test's own rebind was refused")
        }

        let row = try item(.recogniseText, in: Self.rows(hotkeys: { custom[$0] }))
        XCTAssertEqual(row.title, "Recognise Text")
        XCTAssertEqual(row.keyEquivalent, "7")
        XCTAssertEqual(row.modifiers, [.control, .option])
    }

    /// The shipped bindings, read the same way — the `⌥⇧` mode shortcuts and
    /// the four `⌘⇧` ones, the OCR gesture included in the digit group.
    func testTheShippedShortcutsReachTheMenu() throws {
        XCTAssertEqual(try item(.draw).keyEquivalent, "a")
        XCTAssertEqual(try item(.draw).modifiers, [.option, .shift])
        XCTAssertEqual(try item(.pointerHighlight).keyEquivalent, "m")
        XCTAssertEqual(try item(.pointerHighlight).modifiers, [.option, .shift])
        XCTAssertEqual(try item(.whiteboard).keyEquivalent, "w")
        XCTAssertEqual(try item(.whiteboard).modifiers, [.option, .shift])
        XCTAssertEqual(try item(.recogniseText).keyEquivalent, "0")
        XCTAssertEqual(try item(.recogniseText).modifiers, [.command, .shift])

        XCTAssertEqual(try item(.captureDisplay).keyEquivalent, "1")
        XCTAssertEqual(try item(.captureDisplay).modifiers, [.command, .shift])
        XCTAssertEqual(try item(.captureApp).keyEquivalent, "2")
        XCTAssertEqual(try item(.captureApp).modifiers, [.command, .shift])
        XCTAssertEqual(try item(.captureArea).keyEquivalent, "4")
        XCTAssertEqual(try item(.captureArea).modifiers, [.command, .shift])
    }

    /// The two rows that always had a fixed shortcut keep theirs.
    func testRowsWithoutShortcutsStayWithoutShortcuts() throws {
        let settings = try item(.settings)
        XCTAssertEqual(settings.title, "Settings…")
        XCTAssertEqual(settings.keyEquivalent, ",")
        XCTAssertEqual(settings.modifiers, .command)

        let quit = try item(.quit)
        XCTAssertEqual(quit.title, "Quit Stare")
        XCTAssertEqual(quit.keyEquivalent, "q")
        XCTAssertEqual(quit.modifiers, .command)
    }
}
