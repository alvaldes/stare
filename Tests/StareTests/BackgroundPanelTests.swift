import AppKit
import XCTest

@testable import Stare

/// T21/R24: the background panel has a test of its own.
///
/// The Auto-balance row was removed from `EditorBackgroundControl`, and until
/// now the only proofs were indirect: the Settings card's field counts and
/// the layout test that the stored flag is ignored. No test could note the
/// row's absence on the panel itself. The panel stays un-instantiated — the
/// project's way of pinning UI like this (`StatusBarMenuSpec`, `ToolbarAction`)
/// is a plain value type the view builds from and the test reads in full, so
/// `EditorBackgroundPanelSpec` names every dial the panel draws, with title
/// and the `EditorState` field it binds, and these tests read them.
final class BackgroundPanelTests: XCTestCase {

    // MARK: The dials the request names

    /// The four dials, in the order the panel draws them: the spec is the one
    /// place their names are decided, so a missing or renamed dial shows up
    /// here before anything on screen.
    func testThePanelCarriesTheFourDialsTheRequestNames() {
        XCTAssertEqual(
            EditorBackgroundPanelSpec.dials.map(\.title),
            ["Padding", "Inset", "Shadow", "Corners"],
            "R24: the panel's dials are exactly Padding, Inset, Shadow and Corners, in the order the reference draws them"
        )
    }

    /// The names alone are not the binding: this drives each dial's OWN
    /// binding and reads the state back through its typed key path, so what a
    /// dial edits is proved by what moves, not by comparing opaque key paths.
    /// That is what the review asked for (R3-2): a dial whose field changed
    /// shape, or whose binding writes somewhere else, fails here naming the
    /// field it was supposed to edit — and every expectation is a typed key
    /// path, so a shape change is a compile error before it is a green test.
    /// The fixture is also read in both directions: a dial the panel stops
    /// drawing fails by its own name instead of being skipped through a
    /// lookup that silently finds nothing.
    func testEachDialBindsItsOwnPerCaptureField() throws {
        func dial(_ title: String) throws -> EditorBackgroundPanelSpec.Dial {
            try XCTUnwrap(
                EditorBackgroundPanelSpec.dials.first { $0.title == title },
                "R24: the panel must still draw a '\(title)' dial — the fixture below names the field it has to edit")
        }
        let state = EditorState()

        // Distinct values, set one dial at a time.
        try dial("Padding").binding(into: state).wrappedValue = 7
        XCTAssertEqual(
            state.backdropPadding, 7,
            "R24: the Padding dial edits EditorState.backdropPadding and nothing else")

        try dial("Inset").binding(into: state).wrappedValue = 9
        XCTAssertEqual(
            state.backdropInset, 9,
            "R24: the Inset dial edits EditorState.backdropInset and nothing else")

        try dial("Corners").binding(into: state).wrappedValue = 11
        XCTAssertEqual(
            state.backdropCornerRadius, 11,
            "R24: the Corners dial edits EditorState.backdropCornerRadius and nothing else")

        try dial("Shadow").binding(into: state).wrappedValue = 0.25
        XCTAssertEqual(
            state.backdropShadowStrength, 0.25, accuracy: 0.0001,
            "R24: the Shadow dial edits EditorState.backdropShadowStrength and nothing else")

        // One dial, one field: after all four moved, each still holds its own
        // value and the retired flag is untouched — no dial feeds another.
        XCTAssertEqual(state.backdropPadding, 7, "moving the other dials never rewrote Padding")
        XCTAssertEqual(state.backdropInset, 9, "moving the other dials never rewrote Inset")
        XCTAssertEqual(state.backdropCornerRadius, 11, "moving the other dials never rewrote Corners")
        XCTAssertEqual(
            state.backdropShadowStrength, 0.25, accuracy: 0.0001,
            "moving the other dials never rewrote Shadow")
        XCTAssertFalse(
            state.backdropAutoBalance,
            "R24: no dial of the panel touches the retired backdropAutoBalance, not even as a side effect")
    }

    // MARK: Auto-balance is gone, and stays gone

    /// The Auto-balance row was removed from the panel (R21): its stored
    /// field still decodes, but the layout deliberately ignores it, so a
    /// dial bound to it again would let a slider edit a value nothing
    /// composes. Assertion at field level, not only the name: a future row
    /// could return under another title while quietly binding the same
    /// dead value.
    func testNoDialOfThePanelBindsTheRetiredBackdropAutoBalance() {
        let autoBalance: AnyKeyPath = \EditorState.backdropAutoBalance
        XCTAssertFalse(
            EditorBackgroundPanelSpec.dials.contains { $0.field == autoBalance },
            "R24: no control of the background panel may bind backdropAutoBalance — the layout ignores it by design (R21), so binding it would edit a value nothing composes. If the panel legitimately regains an Auto-balance control, revisit that R21 decision on the record; do not add the binding silently."
        )
        XCTAssertFalse(
            EditorBackgroundPanelSpec.dials.map(\.title).contains {
                $0.localizedCaseInsensitiveContains("auto")
                    || $0.localizedCaseInsensitiveContains("balance")
            },
            "R24: no Auto-balance row is drawn on the panel — the dials are Padding, Inset, Shadow and Corners"
        )
    }
}
