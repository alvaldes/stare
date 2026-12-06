import AppKit
import XCTest

@testable import Stare
import StareCore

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

    /// The dials, in the order the panel draws them: the spec is the one
    /// place their names are decided, so a missing or renamed dial shows up
    /// here before anything on screen. B4/R1 adds the shadow's three
    /// geometry dials to the strength dial that was already there.
    func testThePanelCarriesTheDialsTheRequestNames() {
        XCTAssertEqual(
            EditorBackgroundPanelSpec.dials.map(\.title),
            ["Padding", "Inset", "Shadow", "Angle", "Distance", "Diffusion", "Corners"],
            "R24 + R1: the panel's dials are Padding, Inset, Shadow, Angle, Distance, Diffusion and Corners, in the order the reference draws them"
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
        // The state before any dial moves: the per-step checks below compare
        // against it. R3-B (from the review): one re-read at the end could not
        // tell a cross-write from the value a LATER dial sets anyway — that
        // dial would overwrite the contaminated field before anyone looked. So
        // every step checks the other three the moment they should still be
        // where they were.
        let untouched = (
            padding: state.backdropPadding,
            inset: state.backdropInset,
            corners: state.backdropCornerRadius,
            shadow: state.backdropShadowStrength,
            angle: state.backdropShadowAngle,
            distance: state.backdropShadowDistance,
            diffusion: state.backdropShadowDiffusion
        )

        try dial("Padding").binding(into: state).wrappedValue = 7
        XCTAssertEqual(
            state.backdropPadding, 7,
            "R24: the Padding dial edits EditorState.backdropPadding and nothing else")
        XCTAssertEqual(state.backdropInset, untouched.inset, "moving Padding never rewrote Inset")
        XCTAssertEqual(state.backdropCornerRadius, untouched.corners, "moving Padding never rewrote Corners")
        XCTAssertEqual(
            state.backdropShadowStrength, untouched.shadow, accuracy: 0.0001,
            "moving Padding never rewrote Shadow")

        try dial("Inset").binding(into: state).wrappedValue = 9
        XCTAssertEqual(
            state.backdropInset, 9,
            "R24: the Inset dial edits EditorState.backdropInset and nothing else")
        XCTAssertEqual(state.backdropPadding, 7, "moving Inset never rewrote Padding")
        XCTAssertEqual(state.backdropCornerRadius, untouched.corners, "moving Inset never rewrote Corners")
        XCTAssertEqual(
            state.backdropShadowStrength, untouched.shadow, accuracy: 0.0001,
            "moving Inset never rewrote Shadow")

        try dial("Corners").binding(into: state).wrappedValue = 11
        XCTAssertEqual(
            state.backdropCornerRadius, 11,
            "R24: the Corners dial edits EditorState.backdropCornerRadius and nothing else")
        XCTAssertEqual(state.backdropPadding, 7, "moving Corners never rewrote Padding")
        XCTAssertEqual(state.backdropInset, 9, "moving Corners never rewrote Inset")
        XCTAssertEqual(
            state.backdropShadowStrength, untouched.shadow, accuracy: 0.0001,
            "moving Corners never rewrote Shadow")

        try dial("Shadow").binding(into: state).wrappedValue = 0.25
        XCTAssertEqual(
            state.backdropShadowStrength, 0.25, accuracy: 0.0001,
            "R24: the Shadow dial edits EditorState.backdropShadowStrength and nothing else")
        XCTAssertEqual(state.backdropPadding, 7, "moving Shadow never rewrote Padding")
        XCTAssertEqual(state.backdropInset, 9, "moving Shadow never rewrote Inset")
        XCTAssertEqual(state.backdropCornerRadius, 11, "moving Shadow never rewrote Corners")
        XCTAssertEqual(
            state.backdropShadowAngle, untouched.angle, accuracy: 0.0001,
            "moving Shadow never rewrote Angle")
        XCTAssertEqual(
            state.backdropShadowDistance, untouched.distance, accuracy: 0.0001,
            "moving Shadow never rewrote Distance")
        XCTAssertEqual(
            state.backdropShadowDiffusion, untouched.diffusion, accuracy: 0.0001,
            "moving Shadow never rewrote Diffusion")

        try dial("Angle").binding(into: state).wrappedValue = 210
        XCTAssertEqual(
            state.backdropShadowAngle, 210, accuracy: 0.0001,
            "R1: the Angle dial edits EditorState.backdropShadowAngle and nothing else")
        XCTAssertEqual(state.backdropPadding, 7, "moving Angle never rewrote Padding")
        XCTAssertEqual(state.backdropInset, 9, "moving Angle never rewrote Inset")
        XCTAssertEqual(state.backdropCornerRadius, 11, "moving Angle never rewrote Corners")
        XCTAssertEqual(
            state.backdropShadowStrength, 0.25, accuracy: 0.0001,
            "moving Angle never rewrote Shadow")

        try dial("Distance").binding(into: state).wrappedValue = 14
        XCTAssertEqual(
            state.backdropShadowDistance, 14, accuracy: 0.0001,
            "R1: the Distance dial edits EditorState.backdropShadowDistance and nothing else")
        XCTAssertEqual(state.backdropPadding, 7, "moving Distance never rewrote Padding")
        XCTAssertEqual(state.backdropCornerRadius, 11, "moving Distance never rewrote Corners")
        XCTAssertEqual(
            state.backdropShadowAngle, 210, accuracy: 0.0001,
            "moving Distance never rewrote Angle")

        try dial("Diffusion").binding(into: state).wrappedValue = 8
        XCTAssertEqual(
            state.backdropShadowDiffusion, 8, accuracy: 0.0001,
            "R1: the Diffusion dial edits EditorState.backdropShadowDiffusion and nothing else")
        XCTAssertEqual(state.backdropPadding, 7, "moving Diffusion never rewrote Padding")
        XCTAssertEqual(state.backdropCornerRadius, 11, "moving Diffusion never rewrote Corners")
        XCTAssertEqual(
            state.backdropShadowDistance, 14, accuracy: 0.0001,
            "moving Diffusion never rewrote Distance")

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
            "R24: no Auto-balance row is drawn on the panel — the dials are Padding, Inset, Shadow, Angle, Distance, Diffusion and Corners"
        )
    }

    // MARK: The background-blur switch (B5/R4)

    /// The switch is a declared control of the spec like every dial: a
    /// switch the panel appears to draw but the spec does not carry binds
    /// nothing, and a spec entry the view stops building never reaches the
    /// state. The test drives the binding the view's Toggle drives, and the
    /// typed state read-back is what proves what it edits.
    func testThePanelCarriesTheBackgroundBlurSwitch() throws {
        XCTAssertEqual(
            EditorBackgroundPanelSpec.backgroundBlurSwitch.title, "Blur background",
            "the panel's own word for the whole-background blur")
        XCTAssertEqual(
            EditorBackgroundPanelSpec.backgroundBlurSwitch.field,
            \.backdropBackgroundBlur,
            "and it edits the per-capture switch, not the stored document or a dial it is not")

        let state = EditorState()
        let padding = state.backdropPadding
        let corners = state.backdropCornerRadius
        let shadow = state.backdropShadowStrength
        let background = state.backdropBackground
        EditorBackgroundPanelSpec.backgroundBlurSwitch.binding(into: state).wrappedValue = true

        XCTAssertTrue(state.backdropBackgroundBlur, "the binding edits the switch")
        XCTAssertTrue(state.backdropStyle.backgroundBlur, "and the style the renderer takes follows it")
        XCTAssertEqual(state.backdropPadding, padding, "moving the switch never rewrote Padding")
        XCTAssertEqual(state.backdropCornerRadius, corners, "nor Corners")
        XCTAssertEqual(
            state.backdropShadowStrength, shadow, accuracy: 0.0001, "nor the Shadow")
        XCTAssertEqual(state.backdropBackground, background, "nor the chosen background")
    }

    /// The switch ABOVE the Blurred row is not shown (L13): that category's
    /// chosen sample already IS a blur of the capture, and a second blur on
    /// top of it is not what the owner chose the switch to do. It belongs to
    /// the categories whose sample a blur has an effect on: a wallpaper, and
    /// the shades the blur leaves untouched (a blurred colour is the colour,
    /// a blurred gradient the gradient). One call, one place — the view's
    /// Toggle is drawn from this answer, so a kind the panel shows or hides
    /// shows or hides through the spec the test reads.
    func testThePanelDrawsTheBlurSwitchOnlyOutsideTheBlurredRow() {
        XCTAssertFalse(
            EditorBackgroundPanelSpec.drawsBlurSwitch(for: .blurred),
            "L13: with Blurred chosen the switch is not drawn — that row already is a blur")
        for kind in [
            CaptureBackdropBackground.Kind.gradient,
            .wallpaper,
            .plainColour,
        ] {
            XCTAssertTrue(
                EditorBackgroundPanelSpec.drawsBlurSwitch(for: kind),
                "L13: the switch belongs to \(kind.rawValue) — the owner listed gradient, wallpaper and colours")
        }
    }

    // MARK: backdrop-ratio S8 — the Layout row

    /// The panel offers the canvas' ratio and the alignment grid (S8), and
    /// the row's bindings edit the per-capture fields the style is built
    /// from — so a pick on the panel reaches the composed canvas (S4).
    func testThePanelCarriesTheLayoutRowBindingRatioAndAlignment() {
        let row = EditorBackgroundPanelSpec.layoutRow
        XCTAssertEqual(row.title, "Layout", "S8: the row's own word")
        XCTAssertEqual(row.ratioField, \.backdropRatio, "S8: it edits the per-capture ratio")
        XCTAssertEqual(row.alignmentField, \.backdropAlignment, "S8: and the per-capture alignment")

        let state = EditorState()
        let padding = state.backdropPadding
        row.ratioBinding(into: state).wrappedValue = .sixteenTen
        row.alignmentBinding(into: state).wrappedValue = .trailing

        XCTAssertEqual(state.backdropStyle.ratio, .sixteenTen, "the style the renderer takes follows the ratio")
        XCTAssertEqual(state.backdropStyle.alignment, .trailing, "and the alignment")
        XCTAssertEqual(state.backdropPadding, padding, "moving the row never rewrote Padding")
    }

    // MARK: B4/R1 — the shadow's geometry dials sit inside their ranges

    /// The sliders' ranges are the dials' clamped ranges, so a drag can be
    /// pushed past what composes: geometry dials keep the style's budgets.
    func testTheShadowGeometryDialsOfferTheClampedRanges() {
        func dial(_ title: String) throws -> EditorBackgroundPanelSpec.Dial {
            try XCTUnwrap(
                EditorBackgroundPanelSpec.dials.first { $0.title == title },
                "the panel must still draw a '\(title)' dial")
        }
        XCTAssertEqual(try dial("Angle").limits, 0...360, "degrees around the capture")
        XCTAssertEqual(
            try dial("Distance").limits,
            0...Double(CaptureBackdrop.maxShadowDistance), "pixels from the capture")
        XCTAssertEqual(
            try dial("Diffusion").limits,
            0...Double(CaptureBackdrop.maxShadowDiffusion), "the blur's range")
    }
}
