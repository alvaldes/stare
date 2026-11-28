import Foundation
import XCTest

@testable import StareCore

/// Covers capture-hotkeys L15 / S1: a stored copy of a replaced shipped default
/// follows the current default once, through the document the app really reads
/// (`AppPreferences`), and nothing else is rewritten.

fileprivate extension Result {
    /// True when the result is a success.
    var isOk: Bool { if case .success = self { return true }; return false }
}

final class HotkeyBindingsMigrationTests: XCTestCase {
    private let controlShift: HotkeyModifiers = [.control, .shift]
    private let commandShift: HotkeyModifiers = [.command, .shift]

    private func decode(_ json: String) throws -> HotkeyBindings {
        try JSONDecoder().decode(HotkeyBindings.self, from: Data(json.utf8))
    }

    private func json(_ bindings: HotkeyBindings) throws -> String {
        String(data: try JSONEncoder().encode(bindings), encoding: .utf8)!
    }

    /// The seam that matters: the migration must reach the owner's install
    /// through the preferences document the app decodes at launch, not only
    /// through a bare `HotkeyBindings` blob.
    func testTheReplacedDefaultsMigrateThroughAppPreferences() throws {
        let doc = """
        {"hotkeys": {"drawOverlay": {"key": "a", "modifiers": 10},
         "captureFullDisplay": {"key": "1", "modifiers": 12},
         "captureApp": {"key": "2", "modifiers": 12},
         "captureArea": {"key": "3", "modifiers": 12}}}
        """
        let preferences = try JSONDecoder().decode(AppPreferences.self, from: Data(doc.utf8))

        XCTAssertEqual(preferences.hotkeys[.captureFullDisplay], HotkeyBinding(key: .one, modifiers: commandShift))
        XCTAssertEqual(preferences.hotkeys[.captureApp], HotkeyBinding(key: .two, modifiers: commandShift))
        XCTAssertEqual(preferences.hotkeys[.captureArea], HotkeyBinding(key: .four, modifiers: commandShift))
        XCTAssertEqual(preferences.hotkeys[.drawOverlay], HotkeyBinding(key: .a, modifiers: [.option, .shift]))
    }

    /// The rewrite is stable: re-reading the migrated map, and re-reading the
    /// original document, both yield the same map — no oscillation on a launch
    /// that never saves.
    func testTheRewriteIsStableAndCarriesTheVersion() throws {
        let versionOne = """
        {"captureFullDisplay": {"key": "1", "modifiers": 12},
         "captureApp": {"key": "2", "modifiers": 12},
         "captureArea": {"key": "3", "modifiers": 12}}
        """
        var current = try decode(versionOne)
        let encoded = try JSONSerialization.jsonObject(with: Data(try json(current).utf8)) as! [String: Any]
        XCTAssertEqual(encoded["defaultsVersion"] as? Int, 2)
        for _ in 0..<5 {
            let next = try decode(try json(current))
            XCTAssertEqual(next, current, "a migrated map must not move again")
            current = next
        }
        XCTAssertEqual(try decode(versionOne), current, "re-reading the old blob yields the same map")

        // The version travels inside `hotkeys`, never at the document's top level.
        var preferences = AppPreferences()
        preferences.hotkeys = current
        let document = try JSONSerialization.jsonObject(with: try JSONEncoder().encode(preferences)) as! [String: Any]
        XCTAssertEqual((document["hotkeys"] as! [String: Any])["defaultsVersion"] as? Int, 2)
        XCTAssertNil(document["defaultsVersion"])
    }

    /// The version key alone decides whether the migration runs: anything
    /// older, corrupt or wrong-typed counts as an old document, and a document
    /// written by this build keeps whatever it holds.
    func testTheVersionKeyDecidesWhetherTheMigrationRuns() throws {
        func document(_ version: String) -> String {
            """
            {"captureFullDisplay": {"key": "1", "modifiers": 12}, "defaultsVersion": \(version)}
            """
        }
        let old = HotkeyBinding(key: .one, modifiers: controlShift)
        let shipped = HotkeyAction.captureFullDisplay.defaultBinding

        XCTAssertEqual(try decode(document("1"))[.captureFullDisplay], shipped)
        XCTAssertEqual(try decode(document("0"))[.captureFullDisplay], shipped)
        XCTAssertEqual(try decode(document("-5"))[.captureFullDisplay], shipped)
        XCTAssertEqual(try decode(document("\"abc\""))[.captureFullDisplay], shipped)
        XCTAssertEqual(try decode(document("2"))[.captureFullDisplay], old, "a deliberate rebind survives")
        XCTAssertEqual(try decode(document("3"))[.captureFullDisplay], old)

        var map = HotkeyBindings.standard
        XCTAssertTrue(map.assigning(old, to: .captureFullDisplay).isOk)
        XCTAssertEqual(try decode(try json(map))[.captureFullDisplay], old)
    }

    /// Only the three combinations this app actually shipped are replaced.
    func testOnlyTheThreeSupersededCombinationsAreReplaced() throws {
        let decoded = try decode("""
        {"drawOverlay": {"key": "1", "modifiers": 12},
         "captureArea": {"key": "3", "modifiers": 12}}
        """)
        XCTAssertEqual(decoded[.drawOverlay], HotkeyBinding(key: .one, modifiers: controlShift), "⌃⇧1 belongs to no capture default here")
        XCTAssertEqual(decoded[.captureArea], HotkeyAction.captureArea.defaultBinding)

        let kept = try decode("""
        {"captureFullDisplay": {"key": "2", "modifiers": 12},
         "captureApp": {"key": "5", "modifiers": 12}}
        """)
        XCTAssertEqual(kept[.captureFullDisplay], HotkeyBinding(key: .two, modifiers: controlShift))
        XCTAssertEqual(kept[.captureApp], HotkeyBinding(key: .five, modifiers: controlShift))
    }

    /// The version is bookkeeping: no two live maps can differ by it alone.
    func testEquatableStillReducesToTheBindings() throws {
        XCTAssertEqual(try decode("{}"), HotkeyBindings.standard)
        XCTAssertEqual(try decode(try json(.standard)), HotkeyBindings.standard)
        XCTAssertEqual(HotkeyBindings.standard, HotkeyBindings())
    }
}
