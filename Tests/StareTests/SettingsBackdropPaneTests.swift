import AppKit
import SwiftUI
import XCTest

@testable import Stare
import StareCore

/// The Backdrop pane's contract (T4/S6). The pane becomes a pinned live
/// preview of the production backdrop renderer with the saved looks (presets)
/// as chips beside it, a Background card on a segmented control of the five
/// kinds with a swatch grid of that kind's samples, and a Frame card of px
/// sliders with ONE Shadow slider where 0 means off.
///
/// The class renders no windows: every assertion drives the pane's own seams
/// and the stored model, the way the Capture pane's seams are driven, so it
/// stays in the headless suite. The render-half pins (the two equal-height
/// columns, the sliders' shared disabled condition) live in
/// `SettingsCapturePaneDisabledStateTests`, which already owns the on-screen
/// pipeline for this pane.
@MainActor
final class SettingsBackdropPaneTests: XCTestCase {

    private final class InMemoryPreferenceStore: PreferenceStore {
        private var values: [String: Any] = [:]
        func object(forKey key: String) -> Any? { values[key] }
        func set(_ value: Any?, forKey key: String) { values[key] = value }
    }

    private func makeModel(_ preference: CapturePreference = CapturePreference()) -> PreferencesModel {
        let model = PreferencesModel(store: InMemoryPreferenceStore())
        model.capture = preference
        return model
    }

    private func makePane(_ preference: CapturePreference = CapturePreference()) -> BackdropPane {
        BackdropPane(model: makeModel(preference), cardsWidth: 720)
    }

    // MARK: S6 — the note, verbatim

    /// The spec's own sentence, pinned character for character (S6): the
    /// backdrop reaches saved files, and the capture copy is the plain capture
    /// (`OverlayController.deliver` copies the delivered image, never the
    /// backdrop rendition — the backdrop composes inside `CaptureFile.write`).
    func testThePaneCarriesTheVerbatimSaveNote() {
        XCTAssertEqual(
            BackdropPane.savesNote,
            "Applies to saved files and to the background the editor starts with. A copy to the clipboard stays the plain capture."
        )
    }

    // MARK: S6 — the Background card: five kinds, that kind's samples

    /// The segmented control's four kinds in the editor panel's order: the
    /// Blurred segment is gone (background-tool S1) — the capture is the
    /// Wallpaper grid's first tile, and a stored capture or retired Blurred
    /// value shows under that segment.
    func testTheKindSegmentsAreTheFourKindsWithTheirLabels() {
        XCTAssertEqual(
            BackdropPane.backgroundKinds,
            [.none, .gradient, .wallpaper, .plainColour]
        )
        XCTAssertEqual(
            BackdropPane.backgroundKinds.map { BackdropPane.kindTitle(for: $0) },
            ["None", "Gradient", "Wallpaper", "Colour"]
        )
        XCTAssertEqual(BackdropPane.segment(for: .capture), .wallpaper)
        XCTAssertEqual(BackdropPane.segment(for: .blurred), .wallpaper)
        XCTAssertEqual(BackdropPane.segment(for: .gradient), .gradient)
    }

    /// The swatch grid draws THAT kind's samples from `CaptureBackdropLibrary`
    /// — 20 gradients, 20 colours — never the flat 44-item list the
    /// old picker read. `none` and `wallpaper` have no library of their own:
    /// the wallpapers come from the person's own list.
    func testEachKindOffersItsOwnSamplesFromTheSharedLibrary() {
        XCTAssertEqual(BackdropPane.samples(for: .gradient), CaptureBackdropLibrary.gradients)
        XCTAssertEqual(BackdropPane.samples(for: .plainColour), CaptureBackdropLibrary.plainColours)
        XCTAssertEqual(BackdropPane.samples(for: .gradient).count, 35)
        XCTAssertEqual(BackdropPane.samples(for: .plainColour).count, 20)
        XCTAssertEqual(BackdropPane.samples(for: .none), [])
        XCTAssertEqual(BackdropPane.samples(for: .wallpaper), [])
    }

    // MARK: S6 — the ONE Shadow slider (0 means off)

    /// Today's shadow carried a switch AND a strength slider; the pane folds
    /// them into one slider. The read half: a stored shadow switch shows its
    /// strength; a stored shadow with the switch off reads as 0 — off.
    func testTheShadowSliderReadsTheStoredSwitchAndStrength() {
        var off = CapturePreference()
        off.backdropShadowStrength = 1
        // The switch gates the dial: off means the slider reads 0, never the
        // stored strength nobody turned on.
        XCTAssertEqual(makePane(off).shadowBinding.wrappedValue, 0)

        var on = CapturePreference()
        on.backdropShadow = true
        on.backdropShadowStrength = 0.75
        XCTAssertEqual(makePane(on).shadowBinding.wrappedValue, 0.75)
    }

    /// The write half: moving the slider above the shadow's off turns the
    /// stored switch on and stores the strength; sliding it back to 0 turns
    /// the shadow off. One slider answers for both controls it replaced.
    func testDrivingTheShadowSliderTurnsTheShadowOnAndOff() {
        var preference = CapturePreference()
        preference.backdropShadow = false
        preference.backdropShadowStrength = 1
        let pane = makePane(preference)
        let binding = pane.shadowBinding
        binding.wrappedValue = 0.4
        XCTAssertTrue(pane.model.capture.backdropShadow, "0.4 turns the shadow on")
        XCTAssertEqual(pane.model.capture.backdropShadowStrength, 0.4, accuracy: 1e-9)
        binding.wrappedValue = 0
        XCTAssertFalse(pane.model.capture.backdropShadow, "0 turns the shadow off")
    }

    // MARK: S6 — the preset chips beside the preview

    /// A chip applies the look it was saved from: EVERY dial of the style
    /// reaches the stored default, because a preset that moved only some of
    /// them would not be the look it names — the same whole-style apply the
    /// editor's panel runs.
    func testApplyingAPresetWritesEveryDialOfTheStoredDefault() {
        var style = CaptureBackdropStyle(
            background: CaptureBackdropBackground(kind: .gradient, index: 2),
            padding: 24,
            inset: 8,
            cornerRadius: 12,
            shadowStrength: 0.5,
            shadowAngle: 135,
            shadowDistance: 20,
            shadowDiffusion: 30,
            blur: CaptureBackdropBlur(style: .smooth, amount: .medium)
        )
        style = style.clamped
        let pane = makePane()
        pane.apply(CaptureBackdropPreset(name: "Warm frame", style: style))

        let stored = pane.model.capture
        XCTAssertEqual(stored.backdropBackground, style.background, "the background goes there whole")
        XCTAssertEqual(stored.backdropPadding, style.padding)
        XCTAssertEqual(stored.backdropInset, style.inset)
        XCTAssertEqual(stored.backdropCornerRadius, style.cornerRadius)
        XCTAssertTrue(stored.backdropShadow, "a strength over the off line turns the shadow switch on")
        XCTAssertEqual(stored.backdropShadowStrength, style.shadowStrength, accuracy: 1e-9)
        XCTAssertEqual(stored.backdropShadowAngle, style.shadowAngle, accuracy: 1e-9)
        XCTAssertEqual(stored.backdropShadowDistance, style.shadowDistance, accuracy: 1e-9)
        XCTAssertEqual(stored.backdropShadowDiffusion, style.shadowDiffusion, accuracy: 1e-9)
        XCTAssertEqual(stored.backdropBlur, style.blur)
    }

    /// A preset whose shadow strength is the off line turns the stored switch
    /// OFF — not down to nothing: the look it restores is the look it saved.
    func testApplyingAShadowlessPresetLeavesTheShadowOff() {
        let pane = makePane()
        pane.model.capture.backdropShadow = true
        pane.model.capture.backdropShadowStrength = 1
        pane.apply(CaptureBackdropPreset(name: "Plain", style: CaptureBackdropStyle(padding: 12)))
        XCTAssertFalse(pane.model.capture.backdropShadow, "the preset's 0 strength IS its off")
        XCTAssertEqual(pane.model.capture.backdropShadowStrength, 0, accuracy: 1e-9)
    }

    /// Removing a chip goes through the ONE stored list — the same mutation
    /// the editor's save seam settles into — so the editor's next opening
    /// stops offering it.
    func testRemovingAPresetDropsItFromTheStoredList() {
        let pane = makePane()
        pane.model.capture.backdropPresets = [
            CaptureBackdropPreset(name: "Stored", style: CaptureBackdropStyle(padding: 24)),
            CaptureBackdropPreset(name: "Other", style: CaptureBackdropStyle(padding: 8)),
        ]
        pane.removePreset(at: 0)
        XCTAssertEqual(pane.model.capture.backdropPresets.map(\.name), ["Other"])
    }

    /// background-tool S8: Settings' presets work like the editor's — a new
    /// one takes the typed name or "Preset N", and applying one makes it
    /// the selected one.
    func testSettingsPresetsCreateWithANameAndShowTheSelection() {
        let pane = makePane()
        pane.model.capture.backdropPadding = 24
        pane.saveCurrentPreset(named: "Roomy")
        pane.model.capture.backdropPadding = 4
        pane.saveCurrentPreset(named: " ")
        XCTAssertEqual(pane.model.capture.backdropPresets.map(\.name), ["Roomy", "Preset 2"])
        let presets = pane.model.capture.backdropPresets
        XCTAssertEqual(presets.selectedIndex(for: pane.model.capture.backdropStyle), 1)
        pane.apply(presets[0])
        XCTAssertEqual(presets.selectedIndex(for: pane.model.capture.backdropStyle), 0)
    }

    // MARK: S6 — the wallpaper grid

    /// Removing a wallpaper thumbnail goes through the stored list too — the
    /// same list the editor's tool seeds from.
    func testRemovingAWallpaperDropsItFromTheStoredList() {
        let pane = makePane()
        pane.model.capture.backdropWallpapers = ["/pictures/one.png", "/pictures/two.png"]
        pane.removeWallpaper("/pictures/one.png")
        XCTAssertEqual(pane.model.capture.backdropWallpapers, ["/pictures/two.png"])
    }

    // MARK: S6 — the preview is the production renderer

    /// The stage composes with `CaptureBackdrop.composed` — the renderer the
    /// save path rides (`CaptureFile.write` composes the same way, with the
    /// wallpaper resolved by the caller) — never a look-alike. A style with
    /// nothing composes nothing: the stage then shows the capture as it is,
    /// which is exactly what a save writes without a backdrop.
    func testThePreviewComposesNothingWhenTheStyleIsInactive() {
        XCTAssertEqual(
            BackdropPane.previewImage(for: CapturePreference(), capture: BackdropPane.sampleCapture),
            nil,
            "a default style composes nothing — the pane then shows the plain capture"
        )
    }

    /// With a look active the preview is the production composition: its
    /// pixel dimensions are the layout the renderer computes for the style
    /// (capture plus its padding, inset and shadow margin on every side).
    func testThePreviewTakesTheProductionLayout() throws {
        var preference = CapturePreference()
        preference.backdropBackground = CaptureBackdropBackground(kind: .gradient, index: 2)
        preference.backdropPadding = 24
        preference.backdropInset = 8
        preference.backdropCornerRadius = 12
        preference.backdropShadow = true
        preference.backdropShadowStrength = 0.5

        let composed = try XCTUnwrap(
            BackdropPane.previewImage(for: preference, capture: BackdropPane.sampleCapture),
            "an active look composes a preview"
        )
        let sample = CGSize(
            width: CGFloat(BackdropPane.sampleCapture.width),
            height: CGFloat(BackdropPane.sampleCapture.height)
        )
        let canvas = CaptureBackdrop.layout(for: sample, style: preference.backdropStyle).canvas
        XCTAssertEqual(composed.width, Int(canvas.width.rounded(.up)))
        XCTAssertEqual(composed.height, Int(canvas.height.rounded(.up)))
    }

    /// A wallpaper the file no longer holds paints no background — the
    /// renderer keeps the honest margin — but the pane still composes the
    /// frame, exactly as a save does.
    func testAMissingWallpaperStillComposesTheFrame() throws {
        var preference = CapturePreference()
        preference.backdropBackground = CaptureBackdropBackground(kind: .wallpaper, path: "~/nowhere/stare-missing.png")
        preference.backdropPadding = 12
        XCTAssertNil(
            CaptureBackdropImage.load(path: preference.backdropBackground.path),
            "fixture: the wallpaper must be unreadable for this test to say what it says"
        )
        XCTAssertNotNil(
            BackdropPane.previewImage(for: preference, capture: BackdropPane.sampleCapture),
            "an unreadable wallpaper paints no background, never no frame"
        )
    }

    /// The preview needs a stand-in capture — the pane has no capture of its
    /// own — and it must be a real image the renderer and the swatch blurs
    /// can read.
    func testThePreviewCarriesARealSampleCapture() throws {
        let sample = try XCTUnwrap(BackdropPane.sampleCapture)
        XCTAssertGreaterThan(sample.width, 0)
        XCTAssertGreaterThan(sample.height, 0)
    }
}
