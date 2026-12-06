import CoreGraphics
import XCTest

@testable import StareCore

/// The Plain colour category's own colour (background-tool S4): any sRGB
/// colour the person picks, stored in the background's one token.
final class CaptureBackdropCustomColourTests: XCTestCase {
    func testACustomColourIsAPlainColourWithItsHexInTheToken() {
        let orange = CaptureBackdropLibrary.RGB(red: 1, green: 128.0 / 255, blue: 0)
        let background = CaptureBackdropBackground.customColour(orange)
        XCTAssertEqual(background.kind, .plainColour)
        XCTAssertEqual(background.token, "colour:#FF8000")
        XCTAssertEqual(background.customColour, orange)
        XCTAssertEqual(background.displayName, "Colour #FF8000")
        XCTAssertEqual(CaptureBackdropBackground(token: "colour:#FF8000"), background, "the token round-trips")
        XCTAssertEqual(CaptureBackdropBackground(token: "colour:#ff8000"), background, "lower case reads too")
    }

    func testALibraryColourIsNotACustomOne() {
        let library = CaptureBackdropBackground(kind: .plainColour, index: 3)
        XCTAssertNil(library.customColour)
        XCTAssertEqual(library.token, "colour:3", "the library token is unchanged")
    }

    func testAMalformedHexReadsAsNone() {
        XCTAssertEqual(CaptureBackdropBackground(token: "colour:#12"), .none)
        XCTAssertEqual(CaptureBackdropBackground(token: "colour:#GGGGGG"), .none)
    }

    func testTheComponentsRoundToTheHexTheyStore() {
        let background = CaptureBackdropBackground.customColour(
            CaptureBackdropLibrary.RGB(red: 1.4, green: -0.2, blue: 0.5))
        XCTAssertEqual(background.token, "colour:#FF0080", "clamped into 0...1, rounded to a byte")
    }

    func testACustomColourPaintsTheFrameExactly() throws {
        let image = try XCTUnwrap(Self.solid(width: 40, height: 30))
        let style = CaptureBackdropStyle(
            background: .customColour(CaptureBackdropLibrary.RGB(red: 1, green: 128.0 / 255, blue: 0)),
            padding: 10)
        let composed = try XCTUnwrap(CaptureBackdrop.composed(image, style: style))
        let corner = CaptureBackdropBlurTests.pixel(composed, x: 0, y: 0)
        XCTAssertEqual(corner.r, 255)
        XCTAssertEqual(corner.g, 128)
        XCTAssertEqual(corner.b, 0)
        XCTAssertEqual(corner.a, 255)
    }

    func testACustomColourSurvivesAPreferenceRoundTrip() throws {
        var preference = CapturePreference()
        preference.backdropBackground = .customColour(CaptureBackdropLibrary.RGB(red: 0.2, green: 0.4, blue: 0.6))
        let decoded = try JSONDecoder().decode(
            CapturePreference.self, from: JSONEncoder().encode(preference))
        XCTAssertEqual(decoded.backdropBackground, preference.backdropBackground)
    }

    private static func solid(width: Int, height: Int) -> CGImage? {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        context?.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1))
        context?.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context?.makeImage()
    }
}
