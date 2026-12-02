import XCTest
@testable import Stare
import StareCore

/// T1/S1 (E9): every control of the capture editor has a readable
/// accessibility label, and the key lives in the hint, never in the label.
///
/// The wording is pinned through `EditorAccessibility` — a plain value the
/// views build from — the way `BackgroundPanelTests` pins the background panel
/// through `EditorBackgroundPanelSpec`. That keeps this test on strings a
/// person can read in a failure message, instead of on a rendering.
final class EditorAccessibilityLabelsTests: XCTestCase {

    // MARK: S1: the tools

    func testAToolIsLabelledByNameAndItsKeyRidesTheHint() {
        XCTAssertEqual(
            EditorAccessibility.toolLabel(.arrow), "Arrow",
            "S1: the tool's label is its name, readably — not the SF Symbol's")
        XCTAssertEqual(
            EditorAccessibility.toolHint(for: .arrow, shortcuts: .standard), "Key A.",
            "S1: the key lives in the hint")
        XCTAssertEqual(
            EditorAccessibility.toolHint(for: .arrow, shortcuts: Self.rebound("w", to: .arrow)),
            "Key W.",
            "S1: the hint names the USER's key (editor-redesign S5), not the shipped one")
    }

    func testTheLabelNeverCarriesTheKey() {
        for tool in Tool.captureEditorTools {
            let label = EditorAccessibility.toolLabel(tool)
            XCTAssertFalse(
                label.contains("(") || label.contains("Key"),
                "S1: the key goes in the hint, not the label — \(tool.displayName) reads \"\(label)\"")
        }
        for ink in Ink.allCases {
            let label = EditorAccessibility.inkLabel(ink)
            XCTAssertFalse(
                label.contains("(") || label.contains("Key"),
                "S1: the key goes in the hint, not the label — the ink reads \"\(label)\"")
        }
    }

    func testAToolWithAStyleMenuSaysTheChevronOpensIt() {
        XCTAssertEqual(
            EditorAccessibility.toolHint(for: .rectangle, shortcuts: .standard, hasStyleMenu: true),
            "Key R. Has a style menu: Open head.",
            "S1: a tool with a style menu appends where the menu opens")
        XCTAssertEqual(
            EditorAccessibility.toolHint(for: .rectangle, shortcuts: .standard, hasStyleMenu: false),
            "Key R.",
            "S1: without a style menu the hint is only the key")
    }

    // MARK: S1: the colours

    func testAColourIsLabelledColourAndItsNumberRidesTheHint() {
        XCTAssertEqual(EditorAccessibility.inkLabel(.red), "Red colour", "S1: \"Red colour\"")
        XCTAssertEqual(EditorAccessibility.inkHint(.red), "Key 1.", "S1: \"Key 1.\" — the ink's own number")
    }

    // MARK: S1: the actions

    func testTheBackgroundAndCopyActionsSayWhatTheyDoAndTheirKey() {
        XCTAssertEqual(EditorAccessibility.backgroundLabel, "Background")
        XCTAssertEqual(
            EditorAccessibility.backgroundHint, "Key G. Opens the background panel.",
            "S1: \"Background\" (hint \"Key G. Opens the background panel.\")")
        XCTAssertEqual(EditorAccessibility.copyLabel, "Copy")
        XCTAssertEqual(
            EditorAccessibility.copyHint, "Command C. Copies the edited image.",
            "S1: \"Copy\" (hint \"Command C. Copies the edited image.\")")
        XCTAssertEqual(EditorAccessibility.pinToScreenLabel, "Pin to screen", "S1: \"Pin to screen\"")
        XCTAssertEqual(EditorAccessibility.saveLabel, "Save", "S1: \"Save\"")
    }

    func testTheHistoryButtonsNameTheStepTheyWouldReverse() {
        XCTAssertEqual(
            EditorAccessibility.undoLabel(step: "Arrow"), "Undo Arrow",
            "S1: \"Undo Arrow\" — the step's name, from editor-redesign S3")
        XCTAssertEqual(
            EditorAccessibility.undoLabel(step: nil), "Undo",
            "S1: with no step named the label is the command alone")
        XCTAssertEqual(EditorAccessibility.undoHint, "Command Z.")
        XCTAssertEqual(
            EditorAccessibility.redoLabel(step: "Clear All"), "Redo Clear All",
            "S1: \"Redo …\" with the step's name")
        XCTAssertEqual(EditorAccessibility.redoHint, "Shift Command Z.")
        XCTAssertEqual(EditorAccessibility.clearLabel, "Clear all marks", "S1: \"Clear all marks\"")
    }

    // MARK: S1: the controls E1–E8 brought

    func testTheStyleChevronAndTheZoomControlAreNamedNotDrawnInSilence() {
        XCTAssertEqual(
            EditorAccessibility.styleLabel(for: .rectangle), "Rectangle style",
            "S1: the style chevron reads \"Rectangle style\"")
        XCTAssertEqual(EditorAccessibility.zoomOutLabel, "Zoom out", "S1: \"Zoom out\"")
        XCTAssertEqual(EditorAccessibility.zoomInLabel, "Zoom in", "S1: \"Zoom in\"")
        XCTAssertEqual(
            EditorAccessibility.zoomReadoutLabel(for: "Fit"), "Zoom, Fit",
            "S1: the reading is \"Zoom, Fit\"")
        XCTAssertEqual(
            EditorAccessibility.zoomReadoutLabel(for: "250%"), "Zoom, 250%",
            "S1: and \"Zoom, 250%\" away from the fit")
        XCTAssertEqual(
            EditorAccessibility.zoomReadoutHint, "Activates to fit the capture again.",
            "S1: the reading carries the action of going back to fit")
    }

    // MARK: S1: the background panel

    func testASwatchNamesItsKindInTheSingularAndItsPlaceInTheTotal() {
        XCTAssertEqual(
            EditorAccessibility.swatchLabel(kind: .gradient, index: 2, total: 20), "Gradient 3 of 20",
            "S1: \"Gradient 3 of 12\" — the singular of the kind, then its place of the total")
        XCTAssertEqual(
            EditorAccessibility.swatchLabel(kind: .plainColour, index: 0, total: 20), "Plain colour 1 of 20",
            "S1: the same shape for every kind")
        XCTAssertEqual(
            EditorAccessibility.swatchLabel(kind: .blurred, index: 2, total: 3), "Blurred 3 of 3",
            "S1: the total is the category's own count, not a fixed number")
    }

    func testShowLessIsAWordAndTheChevronIsAnImage() {
        XCTAssertEqual(
            EditorAccessibility.foldLabel(folded: false), "Show less",
            "S1: \"Show less ^\" passes to \"Show less\" with a chevron as an image")
        XCTAssertEqual(
            EditorAccessibility.foldLabel(folded: true), "Show more",
            "S1: the unfolded state keeps its word")
        for folded in [true, false] {
            XCTAssertFalse(
                EditorAccessibility.foldLabel(folded: folded).contains("^"),
                "S1: no caret in the text — the chevron is an image")
        }
    }

    // MARK: helpers

    private static func rebound(_ key: Character, to tool: Tool) -> ToolShortcutMap {
        var map = ToolShortcutMap.standard
        map.assigning(key, to: tool)
        return map
    }
}
