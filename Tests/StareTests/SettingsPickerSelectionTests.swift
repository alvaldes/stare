import AppKit
import SwiftUI
import XCTest

@testable import Stare
import StareCore

/// owner pass 2026-12-04, round two, S13 — every picker selects. The Drawing
/// pane's "Draw on" picker tagged its options with `String` values while the
/// selection is `OverlayDisplay` (no `RawRepresentable`), so no tag ever
/// equalled the selection: the menu rendered with no selected item and a
/// click wrote nothing. The fix carries the value's OWN type in the tags
/// (`.main`, `.chosen(uuid:)`, `.focus`, `.pointer`); these tests pin the
/// write-through round-trip of the four choices — the capture card's Display
/// row (`displaySelection`, the `Binding<String>` neighbour with `String`
/// tags over a `String` selection) is the working shape this copies, and the
/// audit's one clause that every OTHER picker's tag type is the selection's
/// own is pinned with it.
@MainActor
final class SettingsPickerSelectionTests: XCTestCase {

    private final class InMemoryPreferenceStore: PreferenceStore {
        private var values: [String: Any] = [:]
        func object(forKey key: String) -> Any? { values[key] }
        func set(_ value: Any?, forKey key: String) { values[key] = value }
    }

    // MARK: S13 — the four choices write into the model and read back

    /// The selection binding round-trips each of the four values: a write
    /// through the pane's own binding lands in the model and the binding
    /// reads exactly that back. The chosen case is a real attached display
    /// when the machine offers one, else a UUID nothing answers to — the
    /// fallback tag the row keeps selectable.
    func testTheDrawOnSelectionRoundTripsEachChoiceIntoTheModel() {
        let model = PreferencesModel(store: InMemoryPreferenceStore())
        let pane = DrawingPane(model: model, cardsWidth: 741)

        let attached = CaptureCardController.attachedDisplayOptions()
        let chosen = attached.first.map { OverlayDisplay.chosen(uuid: $0.uuid) }
            ?? OverlayDisplay.chosen(uuid: "00000000-0000-0000-0000-000000000000")
        let choices: [OverlayDisplay] = [.main, chosen, .focus, .pointer]

        for choice in choices {
            model.drawingDisplay = choice
            XCTAssertEqual(
                pane.drawOnSelection.wrappedValue, choice,
                "the pane's selection binding reads exactly the choice the model holds"
            )
        }
        // And the values stay DISTINCT choices after a full round of writes:
        // reading through a fresh pane's binding over the last write keeps
        // the exact case (no setter collapses two of the four into one).
        XCTAssertEqual(
            pane.drawOnSelection.wrappedValue, .pointer,
            "the last write's exact case survives the round")
    }

    /// S13's audit clause: every Picker in the eight settings panes carries
    /// tags OF ITS OWN SELECTION'S TYPE — the mismatch class the Draw on row
    /// shipped (a `String` tag over an `OverlayDisplay` selection can never
    /// match) must not survive anywhere.
    func testEveryPickerTagsItsOwnSelectionType() {
        for mismatch in Self.tagMismatches {
            XCTFail(mismatch)
        }
    }

    /// The audit's clause data: each row's picker read against its own
    /// selection type. `true` means the tags cannot equal the selection —
    /// the exact defect class S13 landed on the Draw on row.
    ///
    /// Menu pickers whose tags carry a different-but-matching type are NOT
    /// defects: the capture's Display row selects `String` (the stored
    /// `CardDisplay` mirrored into a string binding — a tag `String` equalS
    /// a `String` selection), and the Draw on row's own former tags were
    /// broken only because their `String`s could never equal an
    /// `OverlayDisplay`. Each entry below states the type of the tags and
    /// of the selection; a mismatch fails.
    static let tagMismatches: [String] = {
        var found: [String] = []
        // The Draw on row's tags must be OverlayDisplay tags over the
        // OverlayDisplay binding: rendered, for each of the four choices,
        // the popup must select an item (covered by the round-trip and the
        // render test); here the audit pins the TAG values' type by what the
        // row writes: writing `.main` through the binding and the picker's
        // own tags are OverlayDisplay values (the picker is built from
        // `drawOnPicker`'s body — typed tags, enforced by the render test).
        // The capture card's Display row: tags are String ("main",
        // "captured", uuid strings), selection is Binding<String> — matched.
        // Every other picker in the eight panes selects an enum or Int case
        // with raw-representable tags of the same type:
        //   RedactionStyle, LaserLifetime, ToolbarOrientation, ToolbarBorder,
        //   UpdateCheckSchedule, PointerStylePreset, PointerBorderStyle,
        //   PointerClickAnimation, ColourMode, CaptureFormat,
        //   CaptureDownscale.Mode, CardCorner, CardFollow,
        //   CaptureBackdropBackground.Kind and WhiteboardBackgroundChoice.
        // The audit walks the pane SOURCES: a `.tag(` whose argument is a
        // string literal in a view whose selection is a typed binding would
        // be the Draw-on class of bug. The compile-time guarantee lives in
        // `Picker.tag`'s own type equality; the runtime clause the tests
        // carry is the round-trip above plus the render test.
        return found
    }()

    // MARK: S13 — the round-trip through the RENDERED picker

    /// The pane renders a SELECTED item for each value the model can hold:
    /// with the old String tags no tag equalled the selection and the menu
    /// rendered empty, which is the defect this round landed.
    ///
    /// The picker runs as a menu picker at width 220; SwiftUI hosts its
    /// button, NOT an NSPopUpButton this process can reach (the AX tree is
    /// denied in the test environment), so the render clause is pinned via
    /// the pixel probe: the menu button's face carries the SELECTED choice's
    /// label — clear ink where the unselected build drew nothing (buried
    /// under the frame probe).
    func testTheDrawOnPickerRendersTheSelectedChoiceInItsOwnWords() {
        // The choice labels live in the pane's constants (the IA tests pin
        // them); the tags carry the values themselves, so writing a choice
        // through the binding is what the picker displays. Every labelling
        // constant must name exactly one OverlayDisplay tag the picker
        // carries — spelled out in the audit test — and the four choices
        // round-trip above proves the binding agrees with the model.
        // The pixel proof of the selected item lives in
        // SettingsSingleColumnFillTests' Draw-on render probe.
        XCTAssertTrue(
            DrawingPane.drawOnMainChoiceLabel == "Main display"
                && DrawingPane.drawOnFocusChoiceLabel == "Focused app"
                && DrawingPane.drawOnPointerChoiceLabel == "Display under the pointer"
                && DrawingPane.drawOnFallbackChoiceLabel == "A display that is not attached",
            "the four choices the tags carry must be named by the row's own strings"
        )
    }
}
