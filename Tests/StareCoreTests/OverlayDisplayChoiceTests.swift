import Foundation
import XCTest

@testable import StareCore

/// T6/S8: the one drawing display the owner picks — the capture card's
/// display rule in the card's own language (`CardDisplay`): main, an
/// attached display stored BY ITS UUID and shown by name, the focused
/// app's display, or the display under the pointer. Pin the lenient
/// decoding (an old document or an unknown value never fails the blob) and
/// the row's fallback state, without a window.
final class OverlayDisplayChoiceTests: XCTestCase {

    // MARK: - The shipped default (S8)

    func testStandardKeepsThePointerDisplayTheOldScopeShipped() {
        XCTAssertEqual(OverlayDisplay.standard, .pointer)
        XCTAssertEqual(GeneralPreferences.standard.drawingDisplay, .pointer)
    }

    // MARK: - Lenient decoding

    func testEveryRawValueDecodesBackToItsCase() throws {
        let data = try JSONEncoder().encode(GeneralPreferences(drawingDisplay: .chosen(uuid: "ABC-1")))
        let decoded = try JSONDecoder().decode(GeneralPreferences.self, from: data)
        XCTAssertEqual(decoded.drawingDisplay, .chosen(uuid: "ABC-1"))
    }

    /// A document written before this build carried the retired `scope`
    /// field and no `drawingDisplay` at all: it must still load (the board's
    /// retired scope rule), with the draw choice at the shipped default.
    func testABlobWithoutTheChoiceKeepsLoadingAtTheShippedDefault() throws {
        let json = #"{"showArmedFrame":false,"scope":"active","palettePlacement":"fixed","laserLifetime":3}"#
        let general = try JSONDecoder().decode(
            GeneralPreferences.self, from: Data(json.utf8))
        XCTAssertEqual(general.drawingDisplay, .pointer)
        // The retired fields stay exactly as the old document carried them.
        XCTAssertEqual(general.scope, .active)
        XCTAssertEqual(general.palettePlacement, .fixed)
    }

    func testAnUnknownKindFallsBackToTheDefaultInsteadOfFailingTheBlob() throws {
        let json = #"{"drawingDisplay":{"kind":"galaxy"}}"#
        let general = try JSONDecoder().decode(
            GeneralPreferences.self, from: Data(json.utf8))
        XCTAssertEqual(general.drawingDisplay, .pointer)
    }

    func testAChosenWithoutItsUUIDFallsBackToTheDefault() throws {
        let json = #"{"drawingDisplay":{"kind":"chosen"}}"#
        let general = try JSONDecoder().decode(
            GeneralPreferences.self, from: Data(json.utf8))
        XCTAssertEqual(general.drawingDisplay, .pointer)
    }

    // MARK: - The retirement keeps the document decodable

    /// The retired `scope` and `palettePlacement` fields still round trip:
    /// this build re-encodes them byte-for-byte so a document this build
    /// wrote still loads in an older one.
    func testTheRetiredFieldsStillRoundTripThroughASave() throws {
        var general = GeneralPreferences.standard
        general.scope = .all
        general.palettePlacement = .frontWindow
        general.drawingDisplay = .focus

        let data = try JSONEncoder().encode(general)
        let decoded = try JSONDecoder().decode(GeneralPreferences.self, from: data)
        XCTAssertEqual(decoded, general)
        XCTAssertEqual(decoded.scope, .all)
        XCTAssertEqual(decoded.palettePlacement, .frontWindow)
        XCTAssertEqual(decoded.drawingDisplay, .focus)
    }

    // MARK: - The row's state (the card's S3 rule)

    func testTheSelfResolvingChoicesNameThemselves() {
        XCTAssertEqual(OverlayDisplay.main.rowState(in: []), .main)
        XCTAssertEqual(OverlayDisplay.focus.rowState(in: []), .focus)
        XCTAssertEqual(OverlayDisplay.pointer.rowState(in: []), .pointer)
    }

    func testAChosenDisplayThatIsAttachedShowsItsName() {
        let options = [CardDisplayOption(uuid: "ABC-1", name: "Studio Display")]
        XCTAssertEqual(
            OverlayDisplay.chosen(uuid: "ABC-1").rowState(in: options),
            .attached(name: "Studio Display")
        )
    }

    func testAChosenDisplayThatLeftSaysItFallsBackToTheMainDisplay() {
        let options = [
            CardDisplayOption(uuid: "MAIN-1", name: "Main display"),
            CardDisplayOption(uuid: "OTHER-1", name: "Sidecar"),
        ]
        XCTAssertEqual(
            OverlayDisplay.chosen(uuid: "GONE-1").rowState(in: options),
            .missing(fallbackName: "Main display"),
            "the row says the fallback, never pretending the choice still holds (S3 of the card, mirrored)"
        )
    }
}
