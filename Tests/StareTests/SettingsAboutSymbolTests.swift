import AppKit
import XCTest

@testable import Stare

/// Finding S6 (round three): "en settings el about tiene un icono que no
/// tiene nada" — a card header once drew an empty rounded square where its
/// symbol belongs.
///
/// The recorded cause, re-derived on this machine's system list
/// (`CoreGlyphs.bundle/symbol_order.plist`): "app" IS a valid SF Symbol —
/// `NSImage(systemSymbolName:)` answers a real image for it — but the glyph
/// named "app" is ITSELF an empty rounded app-icon tile: its ink is only the
/// tile's outline, with nothing inside. Drawn inside the card's own 24×24
/// control-background tile under its own separator stroke, it read as a
/// blank rounded square with nothing on it — the screenshot the owner sent.
/// So the rule "no card may carry a name that does not resolve" would go
/// green on exactly this defect; the rule this file pins therefore runs in
/// both directions:
///
/// 1. every `symbol:` argument the Settings sources hand a `SettingsCard`
///    — literal or constant — resolves to a real glyph at the card's own
///    rendering configuration (the walking pin the round asked for: a
///    non-symbol name, which renders nothing at all, can never ship);
/// 2. a card may carry the symbol its sidebar row shows, derived from the
///    pane object, so the card and the row never drift apart.
///    (T2/S2 removed the About pane the pin once guarded in that shape; the
///    resolution walk stays the guarantee.)
final class SettingsAboutSymbolTests: XCTestCase {

    /// `Sources/Stare/` in the repository, walked from the test file's
    /// location: `Tests/StareTests/<this file>`.
    private static let settingsSources: URL = {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<3 { url.deleteLastPathComponent() }
        return url.appendingPathComponent("Sources").appendingPathComponent("Stare")
    }()

    /// The files whose `SettingsCard` call sites the walk scans.
    private static let cardFiles = [
        "SettingsView.swift",
        "SettingsComponents.swift",
        "SettingsHistoryPane.swift",
    ]

    /// One card symbol found by the walk: the expression handed to
    /// `SettingsCard(symbol:)`, with the file and line it was read from.
    private struct CardSymbol {
        let file: String
        let line: Int
        /// The whole call-site line the symbol was read from, so a pin can
        /// find one card by its title without re-reading the file.
        let callSite: String
        var expression: String

        /// The symbol name the expression stands for. A literal speaks for
        /// itself; `Self.poolCardSymbol` is the bar's own overflow glyph, kept
        /// one constant from the bar control so the card and the bar cannot
        /// drift — the walk resolves it here instead of re-propagating the
        /// string. Anything else is an expression the walk does not know how
        /// to follow, and the walk must say so: a symbol that reaches a card
        /// through a seam the walk cannot see is exactly the hole this test
        /// exists to close.
        var resolvedName: String? {
            if expression == "Self.poolCardSymbol" { return ToolbarPane.poolCardSymbol }
            if expression.hasPrefix("\""), expression.hasSuffix("\"") {
                return String(expression.dropFirst().dropLast())
            }
            return nil
        }
    }

    /// Every `symbol:` argument in the card call sites of the Settings
    /// sources, found the way the compiler reads them: line by line, comment
    /// lines not examples of use. The walk FAILS the test when a
    /// `SettingsCard(` call yields no symbol it could read, so a future card
    /// cannot slip past the resolution pin by writing its symbol in an
    /// unusual shape.
    private static func cardSymbols() throws -> [CardSymbol] {
        var symbols: [CardSymbol] = []
        for file in cardFiles {
            let text = try String(
                contentsOf: settingsSources.appendingPathComponent(file), encoding: .utf8
            )
            let lines = text.components(separatedBy: "\n")
            for (index, line) in lines.enumerated() {
                if line.trimmingCharacters(in: .whitespaces).hasPrefix("//") { continue }
                if line.contains("SettingsCard("), let range = line.range(of: "symbol:") {
                    let expression = line[range.upperBound...]
                        .trimmingCharacters(in: .whitespaces)
                        .split(separator: ")")
                        .first.map(String.init) ?? ""
                    symbols.append(
                        CardSymbol(file: file, line: index + 1, callSite: line, expression: expression)
                    )
                }
            }
        }
        return symbols
    }

    /// The count of `SettingsCard(` call sites in the same files, so the walk
    /// can prove it saw every card: a call whose symbol the walk missed would
    /// make the counts disagree.
    private static func cardCallCount() throws -> Int {
        var count = 0
        for file in cardFiles {
            let text = try String(
                contentsOf: settingsSources.appendingPathComponent(file), encoding: .utf8
            )
            let lines = text.components(separatedBy: "\n")
            for line in lines {
                if line.trimmingCharacters(in: .whitespaces).hasPrefix("//") { continue }
                count += line.components(separatedBy: "SettingsCard(").count - 1
            }
        }
        return count
    }

    func testEverySymbolASettingsCardIsBuiltWithResolvesToARealGlyph() throws {
        let symbols = try Self.cardSymbols()
        let calls = try Self.cardCallCount()
        XCTAssertEqual(
            symbols.count, calls,
            "the walk missed a SettingsCard call site, so a card can be built with a symbol it never verified"
        )
        XCTAssertGreaterThan(
            symbols.count, 0,
            "the walk found no cards at all — the scan is broken, not the symbols"
        )
        for symbol in symbols {
            let name = try XCTUnwrap(
                symbol.resolvedName,
                "\(symbol.file):\(symbol.line) hands a card \(symbol.expression), an expression the walk cannot resolve"
            )
            let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
            XCTAssertNotNil(
                image,
                "\(symbol.file):\(symbol.line) hands a card «\(name)», a name no SF Symbol answers — the header draws nothing there"
            )
            // The card renders at 12 pt semibold; the resolution must survive
            // the exact configuration it is drawn with, and a glyph of no
            // area draws nothing at all.
            let configured = image?.withSymbolConfiguration(
                NSImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
            )
            XCTAssertNotNil(configured, "\(symbol.file):\(symbol.line) «\(name)» has no 12 pt semibold variant")
            XCTAssertGreaterThan(
                configured?.size.width ?? -1, 0,
                "\(symbol.file):\(symbol.line) «\(name)» resolves to a glyph with no width, which draws nothing"
            )
        }
    }
}
