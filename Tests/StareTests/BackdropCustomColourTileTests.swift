import AppKit
import StareCore
import XCTest

@testable import Stare

/// The bridge between the system colour panel and the backdrop's custom
/// colour (background-tool S4): what the panel reports is what the
/// background stores, in the sRGB the backdrop paints in.
@MainActor
final class BackdropCustomColourTileTests: XCTestCase {
    func testAnSRGBColourComesBackAsItsOwnComponents() throws {
        let rgb = try XCTUnwrap(BackdropColourPanel.rgb(from: NSColor(srgbRed: 1, green: 0.5, blue: 0, alpha: 1)))
        XCTAssertEqual(rgb.red, 1, accuracy: 0.001)
        XCTAssertEqual(rgb.green, 0.5, accuracy: 0.001)
        XCTAssertEqual(rgb.blue, 0, accuracy: 0.001)
    }

    func testAColourFromAnotherSpaceIsConvertedToSRGB() throws {
        let grey = try XCTUnwrap(BackdropColourPanel.rgb(from: NSColor(white: 1, alpha: 1)))
        XCTAssertEqual(grey.hex, "#FFFFFF")
    }

    func testTheRoundTripThroughNSColorKeepsTheHex() throws {
        let rgb = CaptureBackdropLibrary.RGB(red: 0.2, green: 0.4, blue: 0.6)
        let back = try XCTUnwrap(BackdropColourPanel.rgb(from: BackdropColourPanel.nsColor(rgb)))
        XCTAssertEqual(back.hex, rgb.hex)
    }
}
