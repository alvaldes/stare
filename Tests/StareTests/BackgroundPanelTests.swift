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

    /// The names alone are not the binding: the seam carries each dial's
    /// state path, so this pins what every dial edits, not just what it is
    /// called.
    func testEachDialBindsItsOwnPerCaptureField() throws {
        let expected: [String: AnyKeyPath] = [
            "Padding": \EditorState.backdropPadding,
            "Inset": \EditorState.backdropInset,
            "Shadow": \EditorState.backdropShadowStrength,
            "Corners": \EditorState.backdropCornerRadius,
        ]
        for dial in EditorBackgroundPanelSpec.dials {
            let wanted = try XCTUnwrap(
                expected[dial.title],
                "the fixture above must name the field of every dial the spec carries")
            XCTAssertEqual(
                dial.field, wanted,
                "the \(dial.title) dial must bind the per-capture field the panel has always edited through it")
        }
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
