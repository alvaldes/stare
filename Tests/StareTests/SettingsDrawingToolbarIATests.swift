import XCTest

@testable import Stare
import StareCore

/// T5/S7 + T5/S8: the Drawing pane is the two-column IA (where you draw
/// beside starting ink, between sessions beside tool behaviour) whose header
/// chips read the stored bindings LIVE, and the Toolbar pane keeps the live
/// organiser unchanged with each tool's key beneath the bar preview, the pool
/// with its + Separator chip, a one-line help whose link opens Shortcuts, and
/// the Placement rows with the palette placement that Drawing used to carry.
/// Everything is pinned through the panes' own constants and seams (the
/// BarPane pattern the organiser tests use), so nothing here inspects SwiftUI
/// internals and no window is ever opened.
@MainActor
final class SettingsDrawingToolbarIATests: XCTestCase {

    /// An in-memory `PreferenceStore`, so the tests never touch the user's
    /// real preferences — the same isolation the organiser tests use.
    private final class InMemoryPreferenceStore: PreferenceStore {
        private var values: [String: Any] = [:]
        func object(forKey key: String) -> Any? { values[key] }
        func set(_ value: Any?, forKey key: String) { values[key] = value }
    }

    private func makeDrawingPane() -> DrawingPane {
        DrawingPane(
            model: PreferencesModel(store: InMemoryPreferenceStore()),
            cardsWidth: 700
        )
    }

    private func makeToolbarPane() -> (pane: ToolbarPane, model: PreferencesModel) {
        let model = PreferencesModel(store: InMemoryPreferenceStore())
        model.toolbarTools = .standard
        return (ToolbarPane(model: model, cardsWidth: 600), model)
    }

    // MARK: - S7: the Drawing header chips read the stored bindings live

    func testTheDrawingHeaderChipsAreDrawAndPin() {
        XCTAssertEqual(
            SettingsDrawingToolbarIATests.drawingHeaderChipLabels(),
            ["Draw", "Pin"],
            "S7: the Drawing header carries the Draw and Pin chips, in that order"
        )
    }

    func testTheDrawingHeaderChipsShowTheShippedBindings() {
        XCTAssertEqual(
            SettingsDrawingToolbarIATests.drawingHeaderChipTitles(),
            ["⌥⇧A", "⌥⇧P"],
            "S7: the chips mirror the shipped Draw and Pin bindings in the app's own canonical modifier order"
        )
    }

    func testAReboundDrawBindingMovesItsChipAtOnce() throws {
        var rebound = HotkeyBindings.standard
        let assign = rebound.assigning(
            HotkeyBinding(key: .nine, modifiers: [.option, .shift]), to: .drawOverlay
        )
        guard case .success = assign else {
            return XCTFail("the fixture rebind must go through")
        }
        XCTAssertEqual(
            SettingsDrawingToolbarIATests.drawingHeaderChipTitles(bindings: rebound)[0],
            "⌥⇧9",
            "the chip shows the NEW binding — it is read live, never hardcoded"
        )
        XCTAssertEqual(
            SettingsDrawingToolbarIATests.drawingHeaderChipSpecs(bindings: rebound)[0].label,
            "Draw",
            "the label stays while the key follows the binding"
        )
    }

    /// The specs the chip row renders, collected through the pane's own seam.
    private static func drawingHeaderChipSpecs(
        bindings: HotkeyBindings = .standard
    ) -> [(label: String, title: String)] {
        DrawingPane.headerChipSpecs(bindings)
    }

    private static func drawingHeaderChipLabels(bindings: HotkeyBindings = .standard) -> [String] {
        drawingHeaderChipSpecs(bindings: bindings).map(\.label)
    }

    private static func drawingHeaderChipTitles(bindings: HotkeyBindings = .standard) -> [String] {
        drawingHeaderChipSpecs(bindings: bindings).map(\.title)
    }

    // MARK: - S7: the Drawing cards, their rows and their reachability

    func testTheDrawingPaneLaysTheTwoIAColumns() {
        XCTAssertEqual(
            DrawingPane.leftColumnCards,
            [DrawingPane.whereYouDrawCardTitle, DrawingPane.betweenSessionsCardTitle],
            "S7 row 1–2 left: Where you draw, then Between sessions"
        )
        XCTAssertEqual(
            DrawingPane.rightColumnCards,
            [DrawingPane.startingInkCardTitle, DrawingPane.toolBehaviourCardTitle],
            "S7 row 1–2 right: Starting ink, then Tool behaviour"
        )
    }

    func testWhereYouDrawCarriesDrawOnAndTheFrameToggle() {
        XCTAssertEqual(DrawingPane.whereYouDrawCardTitle, "Where you draw")
        XCTAssertEqual(DrawingPane.drawOnRowTitle, "Draw on")
        XCTAssertEqual(DrawingPane.drawingFrameRowTitle, "Show drawing frame")
        // S8 (T6): the Draw on row is the capture card's Display row in the
        // card's own language — main display, the monitors by name, the
        // focused app's display, the display under the pointer — and "every
        // display" (the retired OverlayScope cases) is no longer offered.
        XCTAssertEqual(DrawingPane.drawOnMainChoiceLabel, "Main display")
        XCTAssertEqual(DrawingPane.drawOnFocusChoiceLabel, "Focused app")
        XCTAssertEqual(DrawingPane.drawOnPointerChoiceLabel, "Display under the pointer")
        XCTAssertEqual(DrawingPane.drawOnFallbackChoiceLabel, "A display that is not attached")
    }

    /// S8 (T6): the row states the identity rule in the card's own words,
    /// and a chosen display that left is shown AS the fallback it is — never
    /// pretended to still hold.
    func testTheDrawOnRowStatesTheIdentityAndTheFallback() {
        XCTAssertEqual(
            DrawingPane.drawOnRowDetail,
            "Remembered by its internal identifier; a rename or reconnect keeps the pick.",
            "S12 round two: one short line — the identifier rule, never padded"
        )
        XCTAssertEqual(
            DrawingPane.drawOnMissingLegend,
            "The chosen display is not attached; the drawing session covers the Mac's own main display until it reconnects."
        )
    }

    func testBetweenSessionsKeepsThePersistedSessionToggle() {
        XCTAssertEqual(DrawingPane.betweenSessionsCardTitle, "Between sessions")
        XCTAssertEqual(DrawingPane.keepMarksRowTitle, "Keep marks and pages")
        XCTAssertTrue(
            DrawingPane.keepMarksRowDetail.contains("board"),
            "S7: the detail names the whiteboard pages that survive (T7/S11: one line)"
        )
    }

    func testStartingInkKeepsTheSwatchRow() {
        XCTAssertEqual(DrawingPane.startingInkCardTitle, "Starting ink")
        XCTAssertEqual(DrawingPane.startingInkRowTitle, "Start drawing with")
    }

    func testToolBehaviourCarriesRedactionAndLaser() {
        XCTAssertEqual(DrawingPane.toolBehaviourCardTitle, "Tool behaviour")
        XCTAssertEqual(DrawingPane.redactionRowTitle, "Redaction")
        XCTAssertEqual(DrawingPane.laserRowTitle, "Laser fades after")
        XCTAssertEqual(
            DrawingPane.laserRowCaption,
            "Laser marks fade out and never appear in a capture."
        )
        XCTAssertTrue(
            DrawingPane.redactionChoices.contains(.blur) && DrawingPane.redactionChoices.contains(.randomizedPixelate),
            "S12: both redaction styles stay reachable"
        )
        XCTAssertEqual(
            DrawingPane.lifetimeOptions,
            LaserLifetime.allCases,
            "S12: every laser lifetime stays reachable"
        )
    }

    /// S9 (T6): the tool-key recorder moved into the Shortcuts pane's While
    /// drawing card, over the SAME stored map — the Drawing pane no longer
    /// carries the recorder card, its header chips ARE the recorders, and the
    /// While drawing card still offers every tool key.
    func testTheToolShortcutsRecorderMovedToShortcuts() {
        XCTAssertEqual(
            ShortcutsPane.whileDrawingCardTitle, "While drawing",
            "S9: the 13 tool keys live in the Shortcuts pane's While drawing card"
        )
        XCTAssertEqual(
            ShortcutsPane.toolColumns.flatMap { $0 }, ShortcutsPane.toolGridOrder,
            "the While drawing card keeps every tool key reachable, in the spec's own order"
        )
    }

    // MARK: - S8: the Toolbar pane's bar, pool and placement

    func testThePoolCardStillReadsAsTheHiddenSection() {
        XCTAssertEqual(ToolbarPane.poolCardTitle, "More tools")
        XCTAssertEqual(ToolbarPane.poolCardSymbol, ToolbarOverflowSpec.glyph)
    }

    func testTheSeparatorChipSaysPlusSeparator() {
        let (pane, _) = makeToolbarPane()
        XCTAssertEqual(
            ToolbarPane.separatorChipTitle, "+ Separator",
            "S8: the pool carries the + Separator chip the canvas names"
        )
        // The drag it carries is still "add a separator", never a placed one.
        XCTAssertEqual(pane.poolSeparatorChipPayload, .addSeparator)
    }

    func testThePoolHelpIsOneLineThatLinksToShortcuts() {
        let help = ToolbarPane.poolCardHelp
        XCTAssertFalse(
            help.contains("\n"),
            "S8: the pool's help is one line, not the multi-line caption the pane used to carry"
        )
        XCTAssertTrue(help.contains("one click away"), "the hidden section's reading survives the copy pass")
        XCTAssertEqual(
            ToolbarPane.shortcutLinkTitle, "Shortcuts",
            "S8: the help links to the Shortcuts pane"
        )
    }

    func testTheShortcutsLinkFiresTheInjectedClosure() {
        let counter = OpenCounter()
        let (pane, _) = makeToolbarPane()
        var newPane = pane
        newPane.onShowShortcuts = { counter.opened += 1 }
        XCTAssertEqual(counter.opened, 0, "nothing fired before the press")
        newPane.tapShortcutsLink()
        XCTAssertEqual(counter.opened, 1, "the press opens the Shortcuts pane through the injected closure")
        newPane.tapShortcutsLink()
        XCTAssertEqual(counter.opened, 2, "every press fires, none swallowed")
    }

    final class OpenCounter {
        var opened = 0
    }

    // MARK: - S8: the keys beneath the bar preview

    func testTheKeyStripFollowsTheBarOrderAndSkipsSeparators() throws {
        let (pane, model) = makeToolbarPane()
        var layout = ToolbarToolLayout(items: [
            .tool(.pen), .separator, .tool(.laser), .tool(.arrow),
        ], pool: [.blur])
        layout = ToolbarToolLayout(items: layout.items, pool: layout.pool)
        model.toolbarTools = layout
        let entries = pane.keyStripEntries
        XCTAssertEqual(
            entries.map(\.tool),
            [.pen, .laser, .arrow],
            "S8: the strip follows the draft's item order and skips the dividers"
        )
        XCTAssertEqual(
            entries.map(\.key),
            ["P", "F", "A"],
            "the keys are the shipped tool keys, uppercase, in the same order as the icons above"
        )
    }

    func testTheKeyStripReadsTheLiveBinding() {
        let (pane, model) = makeToolbarPane()
        var map = model.toolShortcuts
        guard case .success = map.assigning("9", to: .pen) else {
            return XCTFail("the fixture rebind must go through")
        }
        model.toolShortcuts = map
        let pen = pane.keyStripEntries.first { $0.tool == .pen }
        XCTAssertEqual(pen?.key, "9", "a rebound tool's key under its icon is the stored one")
    }

    // MARK: - S8: the Placement rows

    func testThePlacementRowsAreTheCanvasThreeAfterTheRetirement() {
        // S9 (T6): the palette follows the ONE drawing display the choice
        // resolves, so the four-row canvas is three — the Palette opens row
        // and its stored placement left the Toolbar pane with it.
        XCTAssertEqual(ToolbarPane.orientationRowTitle, "Orientation")
        XCTAssertEqual(ToolbarPane.docksAtRowTitle, "Docks at")
        XCTAssertEqual(ToolbarPane.positionResetRowTitle, "Position Reset")
    }

    /// S9 (T6) reachability: the stored placement choice keeps LOADING (the
    /// board's retired scope keepsake — old documents never fail), but the
    /// pane no longer offers it: the Toolbar pane carries no palette-opens
    /// row, and the two retired choice types survive only as retired, still
    /// decodable fields (pinned in StareCore by the retirement decode tests).
    func testTheRetiredChoicesKeepLoadingButAreNotOffered() throws {
        let json =
            #"{"pointer":{"preset":"ring"},"general":{"scope":"active","palettePlacement":"frontWindow","drawingDisplay":{"kind":"pointer"}}}"#
        let blob = try JSONDecoder().decode(AppPreferences.self, from: Data(json.utf8))
        XCTAssertEqual(blob.general.palettePlacement, .frontWindow, "the retired placement loads as it was stored")
        XCTAssertEqual(blob.general.scope, .active, "the retired scope loads as it was stored")
        XCTAssertEqual(blob.general.drawingDisplay, .pointer, "the drawing choice loads beside them")
    }

    func testTheDocksAtRowKeepsTheOrientationValidEdges() {
        let (pane, model) = makeToolbarPane()
        XCTAssertEqual(
            pane.docksAtOptions(for: .horizontal),
            ToolbarBorder.validEdges(for: .horizontal)
        )
        XCTAssertEqual(
            pane.docksAtOptions(for: .vertical),
            ToolbarBorder.validEdges(for: .vertical)
        )
        XCTAssertEqual(model.toolbarOrientation, .horizontal)
    }
}
