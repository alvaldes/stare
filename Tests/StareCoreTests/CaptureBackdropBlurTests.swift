import CoreGraphics
import XCTest

@testable import StareCore

/// The background tool's blur (background-tool S1-S3): the source (the
/// capture itself, a wallpaper, a gradient, a colour) and the blur (a style
/// and an amount) are two separate choices, and everything saved before the
/// split keeps its look byte for byte.
final class CaptureBackdropBlurTests: XCTestCase {

    // MARK: The model

    func testTheAmountsAreTodaysThreeFactorsPlusNone() {
        XCTAssertEqual(CaptureBackdropBlur.Amount.allCases, [.none, .light, .medium, .strong])
        XCTAssertEqual(CaptureBackdropBlur.Amount.allCases.map(\.factor), [0, 12, 24, 48])
        XCTAssertEqual(CaptureBackdropBlur.Style.allCases, [.box, .smooth])
    }

    func testAFreshStyleHasNoBlur() {
        XCTAssertEqual(CaptureBackdropStyle().blur, .none)
        XCTAssertTrue(CaptureBackdropBlur.none.isNone)
    }

    func testTheCaptureIsASourceWithItsOwnToken() {
        let capture = CaptureBackdropBackground(kind: .capture)
        XCTAssertEqual(capture.token, "capture")
        XCTAssertEqual(CaptureBackdropBackground(token: "capture"), capture)
        XCTAssertEqual(capture.displayName, "This capture")
    }

    /// The blur applies to an image source only (S2): a gradient, a colour
    /// and None have nothing a blur changes.
    func testOnlyAnImageSourceTakesABlur() {
        XCTAssertTrue(CaptureBackdropBackground(kind: .capture).takesBlur)
        XCTAssertTrue(CaptureBackdropBackground(kind: .wallpaper, path: "/a.png").takesBlur)
        XCTAssertFalse(CaptureBackdropBackground(kind: .gradient, index: 2).takesBlur)
        XCTAssertFalse(CaptureBackdropBackground(kind: .plainColour, index: 2).takesBlur)
        XCTAssertFalse(CaptureBackdropBackground.none.takesBlur)
    }

    // MARK: Migration (S3)

    func testAStoredBlurredSampleReadsAsTheCaptureWithBoxAtItsAmount() throws {
        let amounts: [CaptureBackdropBlur.Amount] = [.light, .medium, .strong]
        for (index, amount) in amounts.enumerated() {
            let decoded = try decodeStyle(["background": "blurred:\(index)", "padding": 16])
            XCTAssertEqual(decoded.background, CaptureBackdropBackground(kind: .capture), "blurred:\(index)")
            XCTAssertEqual(decoded.blur, CaptureBackdropBlur(style: .box, amount: amount), "blurred:\(index)")
        }
    }

    func testTheOldSwitchOverAWallpaperReadsAsBoxStrong() throws {
        let decoded = try decodeStyle(["background": "wallpaper:/a/b.png", "backgroundBlur": true])
        XCTAssertEqual(decoded.background, CaptureBackdropBackground(kind: .wallpaper, path: "/a/b.png"))
        XCTAssertEqual(decoded.blur, CaptureBackdropBlur(style: .box, amount: .strong))
    }

    func testTheOldSwitchOverAGradientReadsAsNoBlurBecauseItChangedNothing() throws {
        let decoded = try decodeStyle(["background": "gradient:3", "backgroundBlur": true])
        XCTAssertEqual(decoded.blur, .none)
    }

    func testANewBlobKeepsItsBlurAndIgnoresNothing() throws {
        var style = CaptureBackdropStyle(background: CaptureBackdropBackground(kind: .capture), padding: 8)
        style.blur = CaptureBackdropBlur(style: .smooth, amount: .light)
        let decoded = try JSONDecoder().decode(CaptureBackdropStyle.self, from: JSONEncoder().encode(style))
        XCTAssertEqual(decoded, style)
    }

    func testABlurFromANewerBuildDecodesFieldByField() throws {
        let decoded = try decodeStyle([
            "background": "capture", "blur": ["style": "frosted", "amount": "medium"],
        ])
        XCTAssertEqual(decoded.blur, CaptureBackdropBlur(style: .box, amount: .medium),
            "an unknown style falls back to Box, the amount survives")
    }

    func testAnInMemoryBlurredStyleComposesTheSameBytesAsItsMigratedForm() throws {
        let capture = try XCTUnwrap(Self.halves(width: 64, height: 40))
        for index in 0..<3 {
            let legacy = CaptureBackdropStyle(
                background: CaptureBackdropBackground(kind: .blurred, index: index), padding: 12)
            let migrated = legacy.clamped
            XCTAssertEqual(migrated.background.kind, .capture)
            let old = try XCTUnwrap(CaptureBackdrop.composed(capture, style: legacy))
            let new = try XCTUnwrap(CaptureBackdrop.composed(capture, style: migrated))
            XCTAssertEqual(Self.bytes(old), Self.bytes(new), "blurred:\(index) keeps its pixels")
        }
    }

    func testAPreferenceWithTheOldFieldsMigratesTheSameWay() throws {
        var object = try preferenceObject()
        object["backdropBackground"] = "blurred:0"
        object.removeValue(forKey: "backdropBlur")
        var decoded = try decodePreference(object)
        XCTAssertEqual(decoded.backdropBackground, CaptureBackdropBackground(kind: .capture))
        XCTAssertEqual(decoded.backdropBlur, CaptureBackdropBlur(style: .box, amount: .light))

        object["backdropBackground"] = "wallpaper:/w.png"
        object["backdropBackgroundBlur"] = true
        decoded = try decodePreference(object)
        XCTAssertEqual(decoded.backdropBlur, CaptureBackdropBlur(style: .box, amount: .strong))
        XCTAssertEqual(decoded.backdropStyle.blur, decoded.backdropBlur, "the computed style carries it")
    }

    func testAPreferenceRoundTripKeepsItsBlur() throws {
        var preference = CapturePreference()
        preference.backdropBackground = CaptureBackdropBackground(kind: .capture)
        preference.backdropBlur = CaptureBackdropBlur(style: .smooth, amount: .strong)
        let decoded = try JSONDecoder().decode(
            CapturePreference.self, from: JSONEncoder().encode(preference))
        XCTAssertEqual(decoded.backdropBlur, preference.backdropBlur)
        XCTAssertEqual(decoded.backdropBackground, preference.backdropBackground)
    }

    // MARK: Painting

    func testTheCaptureUnblurredFillsTheFrameWithItsOwnPixels() throws {
        let capture = try XCTUnwrap(Self.halves(width: 64, height: 40))
        let style = CaptureBackdropStyle(background: CaptureBackdropBackground(kind: .capture), padding: 12)
        let composed = try XCTUnwrap(CaptureBackdrop.composed(capture, style: style))
        let corner = Self.pixel(composed, x: 1, y: 1)
        XCTAssertEqual(corner.a, 255, "the capture covers the frame")
        XCTAssertGreaterThan(corner.r, 200, "the top-left corner is the capture's red half, sharp")
        XCTAssertLessThan(corner.b, 30)
    }

    func testSmoothAndBoxAreTwoDifferentLooks() throws {
        let capture = try XCTUnwrap(Self.halves(width: 96, height: 64))
        var style = CaptureBackdropStyle(background: CaptureBackdropBackground(kind: .capture), padding: 16)
        style.blur = CaptureBackdropBlur(style: .box, amount: .medium)
        let box = try XCTUnwrap(CaptureBackdrop.composed(capture, style: style))
        style.blur = CaptureBackdropBlur(style: .smooth, amount: .medium)
        let smooth = try XCTUnwrap(CaptureBackdrop.composed(capture, style: style))
        XCTAssertNotEqual(Self.bytes(box), Self.bytes(smooth))
        let corner = Self.pixel(smooth, x: 0, y: 0)
        XCTAssertEqual(corner.a, 255, "a smooth blur still covers the frame edge to edge")
    }

    func testAStrongerSmoothBlurMixesTheHalvesMore() throws {
        let capture = try XCTUnwrap(Self.halves(width: 96, height: 64))
        func centreSpread(_ amount: CaptureBackdropBlur.Amount) throws -> Int {
            var style = CaptureBackdropStyle(background: CaptureBackdropBackground(kind: .capture), padding: 16)
            style.blur = CaptureBackdropBlur(style: .smooth, amount: amount)
            let image = try XCTUnwrap(CaptureBackdrop.composed(capture, style: style))
            // The frame's top margin, left of and right of the centre line:
            // the sharper the blur, the further apart red and blue stay.
            let left = Self.pixel(image, x: image.width / 2 - 20, y: 2)
            let right = Self.pixel(image, x: image.width / 2 + 20, y: 2)
            return abs(Int(left.r) - Int(right.r))
        }
        XCTAssertGreaterThan(try centreSpread(.light), try centreSpread(.strong))
    }

    func testABlurOverAGradientPaintsTheGradientUntouched() throws {
        let capture = try XCTUnwrap(Self.halves(width: 48, height: 32))
        var style = CaptureBackdropStyle(background: CaptureBackdropBackground(kind: .gradient, index: 4), padding: 8)
        let plain = try XCTUnwrap(CaptureBackdrop.composed(capture, style: style))
        style.blur = CaptureBackdropBlur(style: .smooth, amount: .strong)
        let blurred = try XCTUnwrap(CaptureBackdrop.composed(capture, style: style))
        XCTAssertEqual(Self.bytes(plain), Self.bytes(blurred))
    }

    func testABlurAloneComposesNothing() throws {
        let capture = try XCTUnwrap(Self.halves(width: 48, height: 32))
        var style = CaptureBackdropStyle()
        style.blur = CaptureBackdropBlur(style: .box, amount: .strong)
        XCTAssertFalse(style.isActive, "no source and no margin: nothing to blur")
        XCTAssertNil(CaptureBackdrop.composed(capture, style: style))
    }

    // MARK: Helpers

    private func decodeStyle(_ object: [String: Any]) throws -> CaptureBackdropStyle {
        try JSONDecoder().decode(
            CaptureBackdropStyle.self, from: JSONSerialization.data(withJSONObject: object))
    }

    private func preferenceObject() throws -> [String: Any] {
        try XCTUnwrap(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(CapturePreference())) as? [String: Any])
    }

    private func decodePreference(_ object: [String: Any]) throws -> CapturePreference {
        try JSONDecoder().decode(
            CapturePreference.self, from: JSONSerialization.data(withJSONObject: object))
    }

    /// Red on the left half, blue on the right: a blur shows as the two
    /// mixing across the centre line.
    static func halves(width: Int, height: Int) -> CGImage? {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        context?.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context?.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
        context?.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1))
        context?.fill(CGRect(x: width / 2, y: 0, width: width - width / 2, height: height))
        return context?.makeImage()
    }

    static func bytes(_ image: CGImage) -> [UInt8] {
        var buffer = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = CGContext(
            data: &buffer, width: image.width, height: image.height, bitsPerComponent: 8,
            bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        context?.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return buffer
    }

    /// The pixel at (x, y) counted from the image's visual top-left.
    static func pixel(_ image: CGImage, x: Int, y: Int) -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8) {
        let buffer = bytes(image)
        let offset = (y * image.width + x) * 4
        return (buffer[offset], buffer[offset + 1], buffer[offset + 2], buffer[offset + 3])
    }
}
