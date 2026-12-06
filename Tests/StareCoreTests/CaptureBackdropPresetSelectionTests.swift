import XCTest

@testable import StareCore

/// The Presets dropdown selects (background-tool S8): it shows which preset
/// the current look is, and a new preset takes the name typed or the
/// default "Preset N".
final class CaptureBackdropPresetSelectionTests: XCTestCase {
    private let warm = CaptureBackdropStyle(
        background: CaptureBackdropBackground(kind: .gradient, index: 21), padding: 24, shadowStrength: 0.5)
    private let plain = CaptureBackdropStyle(padding: 8)

    func testTheSelectedPresetIsTheOneTheCurrentLookIs() {
        let presets = [
            CaptureBackdropPreset(name: "Plain", style: plain),
            CaptureBackdropPreset(name: "Warm", style: warm),
        ]
        XCTAssertEqual(presets.selectedIndex(for: warm), 1)
        XCTAssertEqual(presets.selectedIndex(for: plain), 0)
        var moved = warm
        moved.padding = 25
        XCTAssertNil(presets.selectedIndex(for: moved), "a dial moved off the preset: none is selected")
    }

    func testTheRetiredAutoBalanceFlagNeverHidesTheSelection() {
        var stored = warm
        stored.autoBalance = true
        XCTAssertEqual([CaptureBackdropPreset(name: "Warm", style: stored)].selectedIndex(for: warm), 0)
    }

    func testTwoPresetsOfOneLookSelectTheFirst() {
        let presets = [
            CaptureBackdropPreset(name: "A", style: warm),
            CaptureBackdropPreset(name: "B", style: warm),
        ]
        XCTAssertEqual(presets.selectedIndex(for: warm), 0)
    }

    func testANewPresetTakesTheTypedNameOrTheDefault() {
        XCTAssertEqual(CaptureBackdropPreset.defaultName(existing: 2), "Preset 3")
        XCTAssertEqual(CaptureBackdropPreset.resolvedName("  Warm frame ", existing: 2), "Warm frame")
        XCTAssertEqual(CaptureBackdropPreset.resolvedName("   ", existing: 2), "Preset 3")
    }
}
