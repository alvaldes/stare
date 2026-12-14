import CoreGraphics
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

    // MARK: The shadow lives inside the frame

    /// The owner on build 37: "los elementos como la distancia la difucion y
    /// el angulo no solo cambian el shadow sino que reducen el tamanno de la
    /// captura en el editor y eso no debe pasar". The frame is the padding's
    /// alone; the shadow draws inside it.
    func testTheShadowDialsNeverResizeTheFrame() {
        let size = CGSize(width: 400, height: 250)
        var style = CaptureBackdropStyle(background: CaptureBackdropBackground(kind: .gradient, index: 3), padding: 40)
        style.shadowStrength = 0
        let bare = CaptureBackdrop.layout(for: size, style: style)
        for (distance, diffusion, angle) in [(6.0, 12.0, 180.0), (80, 20, 135), (120, 200, 90)] {
            style.shadowStrength = 1.5
            style.shadowDistance = distance
            style.shadowDiffusion = diffusion
            style.shadowAngle = angle
            XCTAssertEqual(CaptureBackdrop.layout(for: size, style: style), bare, "d \(distance) f \(diffusion)")
        }
    }

    /// With no padding there is no room for a shadow (the owner chose that
    /// None needs padding too): a shadow alone composes nothing.
    func testAShadowWithNoRoomComposesNothing() throws {
        var style = CaptureBackdropStyle()
        style.shadowStrength = 1
        XCTAssertFalse(style.isActive)
        XCTAssertNil(CaptureBackdrop.composed(try XCTUnwrap(Self.card()), style: style))
    }

    /// One look whatever the dials: "algo raro pasa hoy con el shadow parece
    /// que hay 2 tipos uno que es como un cuadrado del tamanno de la captura y
    /// otro que es solo el borde". A distance past the diffusion no longer
    /// grows a blocky plate sideways, and the halo touches the capture's edge
    /// instead of an erased ring around it.
    func testTheShadowIsOneSoftHaloAttachedToTheCapture() throws {
        let card = try XCTUnwrap(Self.card())
        func composed(distance: Double, diffusion: Double) throws -> (CGImage, CaptureBackdropLayout) {
            var style = CaptureBackdropStyle(background: CaptureBackdropBackground(token: "colour:#FFFFFF") ?? .none, padding: 120)
            style.shadowStrength = 1.5
            style.shadowAngle = 180
            style.shadowDistance = distance
            style.shadowDiffusion = diffusion
            let size = CGSize(width: card.width, height: card.height)
            return (try XCTUnwrap(CaptureBackdrop.composed(card, style: style)), CaptureBackdrop.layout(for: size, style: style))
        }
        // Past the diffusion: beside the capture, well beyond the blur's
        // reach, the background is untouched (the old spread grew a plate
        // there by distance − diffusion = 60 px).
        let (far, layout) = try composed(distance: 80, diffusion: 20)
        let sideX = layout.leftMargin - 40
        let midY = layout.topMargin + card.height / 2
        let side = CaptureBackdropBlurTests.pixel(far, x: sideX, y: midY)
        XCTAssertGreaterThan(Int(side.r), 245, "no plate beside the capture")
        // Under the diffusion: right below the capture's bottom edge the
        // halo is there, darkest next to the edge.
        let (near, nearLayout) = try composed(distance: 20, diffusion: 60)
        let edgeY = nearLayout.topMargin + card.height
        let x = nearLayout.leftMargin + card.width / 2
        let touching = CaptureBackdropBlurTests.pixel(near, x: x, y: edgeY + 2)
        let further = CaptureBackdropBlurTests.pixel(near, x: x, y: edgeY + 60)
        XCTAssertLessThan(Int(touching.r), 200, "the halo touches the edge")
        XCTAssertLessThan(Int(touching.r), Int(further.r), "and fades away from it")
    }

    static func card() -> CGImage? {
        let context = CGContext(
            data: nil, width: 200, height: 120, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        context?.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.9, alpha: 1))
        context?.fill(CGRect(x: 0, y: 0, width: 200, height: 120))
        return context?.makeImage()
    }

    /// A blob written before the shadow dials existed keeps the shipped
    /// geometry, and one written with them keeps its own numbers.
    /// A hard shadow (Diffusion 0) thrown diagonally must read as ONE shape:
    /// the sweep fills the whole band between the capture and where the
    /// offset throws it, never a staircase of copies with notches between.
    func testTheSweptSilhouetteFillsTheDiagonalBandWithoutSteps() {
        let shape = CGPath(rect: CGRect(x: 0, y: 0, width: 100, height: 60), transform: nil)
        let swept = CaptureBackdrop.sweptSilhouette(shape, by: CGSize(width: 60, height: -60))
        // Just inside the band's lower-left edge, from (0,0) to (60,-60):
        // the stepped copies at 1/3 and 2/3 of the way left it uncovered.
        XCTAssertTrue(swept.contains(CGPoint(x: 25, y: -24)))
        XCTAssertTrue(swept.contains(CGPoint(x: 130, y: 25)), "the far side of the band too")
        XCTAssertTrue(swept.contains(CGPoint(x: 150, y: -50)), "the thrown copy itself")
        XCTAssertTrue(swept.contains(CGPoint(x: 10, y: 50)), "the capture's own place")
        XCTAssertFalse(swept.contains(CGPoint(x: 5, y: -20)), "nothing outside the band")
        XCTAssertFalse(swept.contains(CGPoint(x: 150, y: 50)), "nothing outside the band")
    }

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
