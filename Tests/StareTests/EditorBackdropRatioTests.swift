import Foundation
import XCTest

@testable import Stare
import StareCore

/// backdrop-ratio T2 (S4, S8): the canvas' ratio and the capture's alignment
/// travel with the editor's per-capture style the way every dial does — into
/// the style the renderer takes, out of a preset or the stored default, and
/// into a preset saved from the panel. Every test here drives `EditorState`
/// alone, so none of them puts a window on the screen.
@MainActor
final class EditorBackdropRatioTests: XCTestCase {

    /// The style the canvas, copy and save compose from is built from the
    /// state, so a ratio or alignment the panel set must be in it — or the
    /// live canvas would keep the capture's shape whatever the picker says.
    func testTheBuiltStyleCarriesTheStatesRatioAndAlignment() {
        let state = EditorState()
        state.backdropRatio = .sixteenNine
        state.backdropAlignment = .bottomTrailing

        XCTAssertEqual(state.backdropStyle.ratio, .sixteenNine, "S4: the style carries the ratio")
        XCTAssertEqual(state.backdropStyle.alignment, .bottomTrailing, "S4: and the alignment")
    }

    /// Applying a preset writes every dial it stored, and the ratio and the
    /// alignment are part of the look it was saved from.
    func testApplyingAPresetSetsTheRatioAndAlignment() {
        let state = EditorState()
        let preset = CaptureBackdropPreset(
            name: "Wide",
            style: CaptureBackdropStyle(
                background: CaptureBackdropBackground(kind: .gradient, index: 2),
                padding: 32,
                ratio: .fourThree,
                alignment: .top
            )
        )

        state.applyBackdropPreset(preset)

        XCTAssertEqual(state.backdropRatio, .fourThree, "S4: the preset's ratio comes back")
        XCTAssertEqual(state.backdropAlignment, .top, "S4: and its alignment")
    }

    /// The editor opens on the stored default, ratio and alignment included.
    func testSeedingFromTheStoredDefaultSetsTheRatioAndAlignment() {
        var preference = CapturePreference()
        preference.backdropRatio = .nineSixteen
        preference.backdropAlignment = .leading
        let state = EditorState()

        state.seedBackdrop(from: preference)

        XCTAssertEqual(state.backdropRatio, .nineSixteen, "S4: the stored ratio seeds the editor")
        XCTAssertEqual(state.backdropAlignment, .leading, "S4: and the stored alignment")
    }

    /// `+` on the panel saves what is on screen, so the preset's style holds
    /// the ratio and alignment the person picked.
    func testSavingAPresetStoresTheRatioAndAlignment() {
        let state = EditorState()
        state.backdropRatio = .square
        state.backdropAlignment = .topLeading

        let saved = state.saveBackdropPreset()

        XCTAssertEqual(saved.style.ratio, .square, "S4: the saved preset keeps the ratio")
        XCTAssertEqual(saved.style.alignment, .topLeading, "S4: and the alignment")
    }

    /// The editor's only write-back to the stored preference is the preset
    /// seam (the dials are per capture by design and never persisted back):
    /// what reaches the store through it carries the ratio and alignment.
    func testThePresetSeamCarriesTheRatioAndAlignmentToTheStore() throws {
        let state = EditorState()
        var stored: [CaptureBackdropPreset] = []
        state.backdropPersist = { stored = $0 }
        state.backdropRatio = .threeTwo
        state.backdropAlignment = .bottom

        state.saveBackdropPreset()

        let preset = try XCTUnwrap(stored.last, "the seam received the new list")
        XCTAssertEqual(preset.style.ratio, .threeTwo, "S4: the stored preset keeps the ratio")
        XCTAssertEqual(preset.style.alignment, .bottom, "S4: and the alignment")
    }

    /// Previous behaviour: a default or a preset written before ratios
    /// existed decodes as Auto + centre, so the editor opens on — and a
    /// preset puts back — the capture's own shape, centred.
    func testAStyleWrittenBeforeRatiosLeavesAutoAndCentre() throws {
        var preference = CapturePreference()
        preference.backdropPadding = 40
        let oldPreference = try decodeWithoutRatio(CapturePreference.self, from: preference)
        let seeded = EditorState()
        seeded.seedBackdrop(from: oldPreference)
        XCTAssertEqual(seeded.backdropPadding, 40, "the old blob still seeds its dials")
        XCTAssertEqual(seeded.backdropRatio, .auto, "an old default opens on Auto")
        XCTAssertEqual(seeded.backdropAlignment, .center, "centred")

        let preset = CaptureBackdropPreset(
            name: "Old", style: CaptureBackdropStyle(padding: 24, ratio: .square, alignment: .top))
        let oldPreset = try decodeWithoutRatio(CaptureBackdropPreset.self, from: preset)
        let applied = EditorState()
        applied.backdropRatio = .sixteenNine
        applied.backdropAlignment = .bottomTrailing
        applied.applyBackdropPreset(oldPreset)
        XCTAssertEqual(applied.backdropPadding, 24, "the old preset still applies its dials")
        XCTAssertEqual(applied.backdropRatio, .auto, "an old preset puts back Auto")
        XCTAssertEqual(applied.backdropAlignment, .center, "and centre")
    }

    // MARK: Helpers

    /// Encodes the value, strips every ratio and alignment key at any depth
    /// — the shape a blob written before them has — and decodes it again.
    private func decodeWithoutRatio<T: Codable>(_ type: T.Type, from value: T) throws -> T {
        let data = try JSONEncoder().encode(value)
        let object = try JSONSerialization.jsonObject(with: data)
        let stripped = strip(object)
        return try JSONDecoder().decode(type, from: JSONSerialization.data(withJSONObject: stripped))
    }

    private func strip(_ object: Any) -> Any {
        let keys: Set<String> = ["ratio", "alignment", "backdropRatio", "backdropAlignment"]
        if let dictionary = object as? [String: Any] {
            var copy: [String: Any] = [:]
            for (key, value) in dictionary where !keys.contains(key) {
                copy[key] = strip(value)
            }
            return copy
        }
        if let array = object as? [Any] {
            return array.map(strip)
        }
        return object
    }
}
