import AppKit
import XCTest

@testable import Stare

/// S9/S10 (capture-hotkeys, log L20): the hover both capture pickers carry —
/// one text, one pill grammar, read the same way on the display picker (S9)
/// and the app picker (S10). The pill's own geometry is pure, so this file
/// pins it headless; the hover's two live wirings are pinned where their
/// pickers are: `DisplayPickerCaptureRouteTests` (S9) and
/// `AppPickerCaptureRouteTests` (S10).
@MainActor
final class PickerHoverTests: XCTestCase {
    // MARK: (a) The one text

    func testTheHoverTextIsTheOwnersCaptureText() {
        XCTAssertEqual(
            PickerHoverView.text, "Click to capture",
            "the owner's own words: 'un hove con un texto como click to capture o algo asi'")
    }

    // MARK: (b) S11: the pill's metrics are the exact advance of the text

    /// S11 (L25: "el texto 'click to capture' no esta centrado") — the pill's
    /// measure source is the string's ADVANCE under the pill's one font, so
    /// the width it claims is the width the text occupies. A designer-font
    /// layout bound (the line fragment height's line spacing) must never
    /// appear in the advance: the pill's height rule stays with `pillHeight`.
    func testTheHoverTextMetricsAreTheStringsAdvanceUnderThePillFont() {
        let metrics = PickerHoverView.hoverTextMetrics(for: PickerHoverView.text)

        let advance = (PickerHoverView.text as NSString).size(
            withAttributes: [.font: PickerHoverView.font])
        XCTAssertEqual(
            metrics.width, advance.width, accuracy: 0.5,
            "the pill's width is the text's own advance — the pillnever claims a width the text does not occupy")
        XCTAssertGreaterThan(
            metrics.width, 0,
            "the pill is measured from real text, never a default zero")
    }

    /// The metrics are font-parameterised and deterministic: the same font
    /// object (the pill's one constant) twice gives the same answer.
    func testTheHoverTextMetricsAreStableAcrossMeasurements() {
        let first = PickerHoverView.hoverTextMetrics(for: PickerHoverView.text)
        let second = PickerHoverView.hoverTextMetrics(for: PickerHoverView.text)

        XCTAssertEqual(first, second, "one string, one font, one answer")
        XCTAssertEqual(
            PickerHoverView.hoverTextMetrics(for: "").width, 0, accuracy: 0.5,
            "an empty string occupies nothing")
    }

    // MARK: (c) The pill grammar

    func testTheHoverPillCentersInsideItsRegionAndWrapsItsText() {
        let rect = NSRect(x: 0, y: 0, width: 300, height: 200)
        let textSize = CGSize(width: 100, height: 16)

        let pill = PickerHoverView.pillFrame(forTextSize: textSize, in: rect)

        XCTAssertEqual(pill.midX, rect.midX, accuracy: 0.01, "the pill is centred")
        XCTAssertEqual(pill.midY, rect.midY, accuracy: 0.01, "the pill is centred")
        XCTAssertTrue(rect.contains(pill), "the pill never leaves the region it describes")
        XCTAssertEqual(
            pill.width, textSize.width + PickerHoverView.pillPadding * 2, accuracy: 0.01,
            "the pill wraps its text at the refusal pill's own padding")
        XCTAssertEqual(pill.height, PickerHoverView.pillHeight, accuracy: 0.01,
                       "the pill keeps the refusal pill's own height")
    }

    func testTheHoverPillShrinksInsideARegionSmallerThanTheText() {
        // A tiny window can be no wider than the text: the pill clamps into
        // its region instead of spilling out of it.
        let tiny = NSRect(x: 0, y: 0, width: 40, height: 20)

        let pill = PickerHoverView.pillFrame(
            forTextSize: CGSize(width: 200, height: 50), in: tiny)

        XCTAssertTrue(tiny.contains(pill))
        XCTAssertEqual(pill.width, tiny.width, accuracy: 0.01)
        XCTAssertEqual(pill.height, tiny.height, accuracy: 0.01)
    }

    // MARK: (d) The view carries the shared text through

    func testTheHoverViewCarriesTheSharedTextAndStartsHidden() {
        let hover = PickerHoverView()

        XCTAssertEqual(hover.hoverText, PickerHoverView.text,
                       "both pickers read the one constant through their hover views")
        XCTAssertTrue(hover.isHidden, "a hover shows only while something is hovered")
    }

    func testFitPlacesThePillInsideItsRegionAndShowsTheHover() {
        let hover = PickerHoverView()
        let rect = NSRect(x: 10, y: 10, width: 300, height: 200)

        hover.fit(inside: rect)

        XCTAssertFalse(hover.isHidden, "the hover shows itself when it is placed")
        XCTAssertTrue(rect.contains(hover.frame))
        XCTAssertEqual(hover.frame.midX, rect.midX, accuracy: 0.01)

        hover.fit(inside: .null)

        XCTAssertTrue(hover.isHidden, "a nil region hides the hover")
    }
}
