import XCTest

@testable import StareCore

/// The shadow's look (backlog "The shadow looks poor — study CleanShot's"):
/// the four dials stay, a fresh style starts on a large soft drop shadow
/// like CleanShot's, and the dials reach far enough to draw one. A look
/// saved before keeps its own geometry.
final class CaptureBackdropShadowLookTests: XCTestCase {

    func testAFreshStyleStartsOnTheSoftDropShadow() {
        let style = CaptureBackdropStyle()
        XCTAssertEqual(style.shadowAngle, 180)
        XCTAssertEqual(style.shadowDistance, CaptureBackdrop.defaultShadowDistance)
        XCTAssertEqual(style.shadowDiffusion, CaptureBackdrop.defaultShadowDiffusion)
        XCTAssertEqual(CaptureBackdrop.defaultShadowDistance, 40)
        XCTAssertEqual(CaptureBackdrop.defaultShadowDiffusion, 100)
    }

    func testAFreshPreferenceStartsOnTheSoftDropShadow() {
        let preference = CapturePreference()
        XCTAssertEqual(preference.backdropShadowAngle, 180)
        XCTAssertEqual(preference.backdropShadowDistance, 40)
        XCTAssertEqual(preference.backdropShadowDiffusion, 100)
    }

    func testTheDialsReachACleanShotSizedShadow() {
        XCTAssertEqual(CaptureBackdrop.clampedShadowDistance(120), 120)
        XCTAssertEqual(CaptureBackdrop.clampedShadowDistance(500), 120)
        XCTAssertEqual(CaptureBackdrop.clampedShadowDiffusion(200), 200)
        XCTAssertEqual(CaptureBackdrop.clampedShadowDiffusion(900), 200)
        XCTAssertEqual(CaptureBackdrop.shadowDistanceSteps.range, 0...120)
        XCTAssertEqual(CaptureBackdrop.shadowDiffusionSteps.range, 0...200)
    }

    /// A blob written before the shadow dials existed keeps the shipped
    /// geometry, and one written with them keeps its own numbers.
    func testASavedLookKeepsItsGeometry() throws {
        let old = try JSONDecoder().decode(
            CaptureBackdropStyle.self,
            from: JSONSerialization.data(withJSONObject: ["background": "gradient:2", "shadowStrength": 1]))
        XCTAssertEqual(old.shadowDistance, 6)
        XCTAssertEqual(old.shadowDiffusion, 12)

        var saved = CaptureBackdropStyle(background: CaptureBackdropBackground(kind: .gradient, index: 2), padding: 16)
        saved.shadowStrength = 1
        saved.shadowDistance = 6
        saved.shadowDiffusion = 12
        let decoded = try JSONDecoder().decode(CaptureBackdropStyle.self, from: JSONEncoder().encode(saved))
        XCTAssertEqual(decoded, saved)

        var preference = try XCTUnwrap(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(CapturePreference())) as? [String: Any])
        preference.removeValue(forKey: "backdropShadowDistance")
        preference.removeValue(forKey: "backdropShadowDiffusion")
        let decodedPreference = try JSONDecoder().decode(
            CapturePreference.self, from: JSONSerialization.data(withJSONObject: preference))
        XCTAssertEqual(decodedPreference.backdropShadowDistance, 6)
        XCTAssertEqual(decodedPreference.backdropShadowDiffusion, 12)
    }
}

/// The geometry an older blob decodes to (180 / 6 / 12): tests that compare
/// an old blob's decode with a freshly built value state it on the fresh one.
extension CaptureBackdropStyle {
    var withShippedShadowGeometry: CaptureBackdropStyle {
        var style = self
        style.shadowAngle = CaptureBackdrop.shippedShadowAngle
        style.shadowDistance = CaptureBackdrop.shippedShadowDistance
        style.shadowDiffusion = CaptureBackdrop.shippedShadowDiffusion
        return style
    }
}

extension CapturePreference {
    var withShippedShadowGeometry: CapturePreference {
        var preference = self
        preference.backdropShadowAngle = CaptureBackdrop.shippedShadowAngle
        preference.backdropShadowDistance = CaptureBackdrop.shippedShadowDistance
        preference.backdropShadowDiffusion = CaptureBackdrop.shippedShadowDiffusion
        return preference
    }
}
