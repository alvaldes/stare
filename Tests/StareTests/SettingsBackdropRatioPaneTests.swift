import AppKit
import SwiftUI
import XCTest

@testable import Stare
import StareCore

/// The Backdrop pane's ratio pass (backdrop-ratio T3: S4's write-back, S5's
/// fixed preview and its right column, S6's preset authoring). Like
/// `SettingsBackdropPaneTests`, the class renders no windows: every
/// assertion drives the pane's own seams and the stored model, so it stays
/// in the headless suite.
@MainActor
final class SettingsBackdropRatioPaneTests: XCTestCase {

    private final class InMemoryPreferenceStore: PreferenceStore {
        private var values: [String: Any] = [:]
        func object(forKey key: String) -> Any? { values[key] }
        func set(_ value: Any?, forKey key: String) { values[key] = value }
    }

    private func makePane(_ preference: CapturePreference = CapturePreference()) -> BackdropPane {
        let model = PreferencesModel(store: InMemoryPreferenceStore())
        model.capture = preference
        return BackdropPane(model: model, cardsWidth: 720)
    }

    private var sampleSize: CGSize {
        CGSize(
            width: CGFloat(BackdropPane.sampleCapture.width),
            height: CGFloat(BackdropPane.sampleCapture.height)
        )
    }

    // MARK: S4 — a preset carries its ratio and alignment into the default

    /// A chip restores the WHOLE look, and the ratio and alignment are part
    /// of it now: a preset saved at 9:16 bottom-right must not apply as Auto
    /// centre.
    func testApplyingAPresetWritesItsRatioAndAlignment() {
        let pane = makePane()
        let style = CaptureBackdropStyle(
            background: CaptureBackdropBackground(kind: .gradient, index: 1),
            padding: 24,
            ratio: .nineSixteen,
            alignment: .bottomTrailing
        )
        pane.apply(CaptureBackdropPreset(name: "Tall", style: style))
        XCTAssertEqual(pane.model.capture.backdropRatio, .nineSixteen)
        XCTAssertEqual(pane.model.capture.backdropAlignment, .bottomTrailing)
    }

    // MARK: S6 — presets authored from the pane

    /// "Save current" appends the stored look under the editor's own naming
    /// rule, ratio and alignment included.
    func testSavingTheCurrentLookAppendsANumberedPresetOfTheStoredStyle() {
        var preference = CapturePreference()
        preference.backdropBackground = CaptureBackdropBackground(kind: .gradient, index: 3)
        preference.backdropPadding = 40
        preference.backdropRatio = .sixteenNine
        preference.backdropAlignment = .top
        preference.backdropPresets = [
            CaptureBackdropPreset(name: "Existing", style: CaptureBackdropStyle(padding: 8)),
        ]
        let pane = makePane(preference)
        pane.saveCurrentPreset()

        let presets = pane.model.capture.backdropPresets
        XCTAssertEqual(presets.map(\.name), ["Existing", "Preset 2"])
        XCTAssertEqual(presets.last?.style, pane.model.capture.backdropStyle)
        XCTAssertEqual(presets.last?.style.ratio, .sixteenNine)
        XCTAssertEqual(presets.last?.style.alignment, .top)
    }

    /// Rename stores the new name; an empty or whitespace-only name is
    /// refused and the old name stays.
    func testRenamingAPresetSetsTheNameAndRefusesABlankOne() {
        var preference = CapturePreference()
        preference.backdropPresets = [
            CaptureBackdropPreset(name: "Preset 1", style: CaptureBackdropStyle(padding: 8)),
        ]
        let pane = makePane(preference)

        pane.renamePreset(at: 0, to: "Warm frame")
        XCTAssertEqual(pane.model.capture.backdropPresets.map(\.name), ["Warm frame"])

        pane.renamePreset(at: 0, to: "")
        XCTAssertEqual(pane.model.capture.backdropPresets.map(\.name), ["Warm frame"], "empty is refused")

        pane.renamePreset(at: 0, to: "   \n ")
        XCTAssertEqual(pane.model.capture.backdropPresets.map(\.name), ["Warm frame"], "whitespace is refused")
    }

    // MARK: S5 — the fixed preview box

    /// The box answers the ratio only: padding never changes its size, so the
    /// stage does not jump while a dial moves.
    func testThePreviewBoxIgnoresPadding() {
        var thin = CapturePreference()
        thin.backdropBackground = CaptureBackdropBackground(kind: .gradient, index: 0)
        thin.backdropRatio = .fourThree
        thin.backdropPadding = 0
        var wide = thin
        wide.backdropPadding = 64
        wide.backdropInset = 32

        XCTAssertEqual(
            BackdropPane.previewBoxSize(for: thin, capture: BackdropPane.sampleCapture),
            BackdropPane.previewBoxSize(for: wide, capture: BackdropPane.sampleCapture)
        )
    }

    /// The box has the ratio's shape (Auto: the sample's own, held in the
    /// model's limit), and no ratio draws it past the height cap.
    func testThePreviewBoxTakesTheRatioShapeWithinTheCaps() {
        for ratio in CaptureBackdropRatio.allCases {
            var preference = CapturePreference()
            preference.backdropRatio = ratio
            let box = BackdropPane.previewBoxSize(for: preference, capture: BackdropPane.sampleCapture)
            XCTAssertEqual(
                box.width / box.height, ratio.aspect(for: sampleSize), accuracy: 0.01,
                "\(ratio.title): the box keeps the ratio's shape"
            )
            XCTAssertLessThanOrEqual(box.height, BackdropPane.previewMaxHeight + 0.001, "\(ratio.title)")
            XCTAssertLessThanOrEqual(box.width, BackdropPane.previewMaxWidth + 0.001, "\(ratio.title)")
            XCTAssertLessThanOrEqual(BackdropPane.previewMaxHeight, SettingsMetrics.stageMaxPreviewHeight)
        }
        var tall = CapturePreference()
        tall.backdropRatio = .nineSixteen
        let box = BackdropPane.previewBoxSize(for: tall, capture: BackdropPane.sampleCapture)
        XCTAssertEqual(box.height, BackdropPane.previewMaxHeight, accuracy: 0.001, "a tall ratio narrows, never grows taller")
    }

    // MARK: S5 — the right column's controls

    /// The Ratio and Alignment controls on the stage write the stored
    /// default the save path composes from.
    func testTheRatioAndAlignmentBindingsWriteThePreference() {
        let pane = makePane()
        pane.ratioBinding.wrappedValue = .threeFour
        pane.alignmentBinding.wrappedValue = .leading
        XCTAssertEqual(pane.model.capture.backdropRatio, .threeFour)
        XCTAssertEqual(pane.model.capture.backdropAlignment, .leading)
    }
}
