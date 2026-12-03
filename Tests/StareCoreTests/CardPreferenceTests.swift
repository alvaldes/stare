import Foundation
import XCTest
@testable import StareCore

/// S1/S2/S3/S7: the card placement preference as pure data — the corner the
/// stack hangs from, the display it appears on (chosen by UUID, shown by
/// name, falling back to the Mac's own display), the optional follow rules
/// — and the tolerant decoding every blob field answers to: an unknown or
/// missing value falls back, never fails the whole document.
final class CardPreferenceTests: XCTestCase {
    // MARK: - The corner math (S1, S7)

    /// The stack hangs bottom-right by default, as today: a card from the
    /// frame's right edge, above `stackedHeight` points of cards already
    /// stacked there.
    func testBottomRightCornerMatchesToday() {
        let visible = CGRect(x: 0, y: 0, width: 1512, height: 944)
        let card = CGSize(width: 202, height: 135)

        XCTAssertEqual(
            CaptureCardLayout.nextOrigin(visibleFrame: visible, cardSize: card, stackedHeight: 0, corner: .bottomRight),
            CGPoint(x: 1512 - 202 - CaptureCardLayout.margin, y: CaptureCardLayout.margin)
        )
        XCTAssertEqual(
            CaptureCardLayout.nextOrigin(
                visibleFrame: visible, cardSize: card, stackedHeight: 135 + CaptureCardLayout.gap, corner: .bottomRight
            ),
            CGPoint(x: 1512 - 202 - CaptureCardLayout.margin, y: CaptureCardLayout.margin + 135 + CaptureCardLayout.gap),
            "the second card sits above the first, `gap` apart"
        )
    }

    /// The other edge: the card grows from the bottom-left corner instead,
    /// mirrored in x, identical in y — the corner is one parameter, never a
    /// second layout rule.
    func testBottomLeftCornerMirrorsTheXOnly() {
        let visible = CGRect(x: 40, y: 10, width: 1512, height: 944)
        let card = CGSize(width: 202, height: 135)

        XCTAssertEqual(
            CaptureCardLayout.nextOrigin(visibleFrame: visible, cardSize: card, stackedHeight: 0, corner: .bottomLeft),
            CGPoint(x: visible.minX + CaptureCardLayout.margin, y: 10 + CaptureCardLayout.margin),
            "the card grows from the frame's left edge"
        )
        // The y is the rule the right corner already had, so both corners
        // answer exactly the same heights.
        XCTAssertEqual(
            CaptureCardLayout.nextOrigin(visibleFrame: visible, cardSize: card, stackedHeight: 0, corner: .bottomRight).y,
            CaptureCardLayout.nextOrigin(visibleFrame: visible, cardSize: card, stackedHeight: 0, corner: .bottomLeft).y
        )
    }

    /// S7: the stack order from either edge — the first card at the margin,
    /// each next one above it `gap` apart, all sharing the corner's x.
    func testTheWholeColumnKeepsItsOrderFromEitherEdge() {
        let visible = CGRect(x: 0, y: 0, width: 1200, height: 900)
        let sizes = [CGSize(width: 190, height: 126), CGSize(width: 170, height: 110), CGSize(width: 140, height: 90)]

        for corner in CardCorner.allCases {
            let origins = CaptureCardLayout.origins(sizes: sizes, visibleFrame: visible, corner: corner)
            XCTAssertEqual(origins.count, sizes.count)

            let expectedX: CGFloat =
                corner == .bottomRight
                ? visible.maxX - sizes[0].width - CaptureCardLayout.margin
                : visible.minX + CaptureCardLayout.margin
            // Every card shares the edge's x for its own width.
            for (origin, size) in zip(origins, sizes) {
                let expectedXForSize: CGFloat =
                    corner == .bottomRight
                    ? visible.maxX - size.width - CaptureCardLayout.margin
                    : visible.minX + CaptureCardLayout.margin
                XCTAssertEqual(origin.x, expectedXForSize, accuracy: 0.5, "\(corner)")
                if corner == .bottomLeft { XCTAssertEqual(origin.x, expectedX, "left edge: every card is at the same x") }
            }

            // Oldest at the bottom, newest above it, gap apart.
            XCTAssertEqual(origins[0].y, visible.minY + CaptureCardLayout.margin, accuracy: 0.5, "\(corner)")
            XCTAssertEqual(
                origins[1].y, origins[0].y + sizes[0].height + CaptureCardLayout.gap, accuracy: 0.5, "\(corner)"
            )
            XCTAssertEqual(
                origins[2].y, origins[1].y + sizes[1].height + CaptureCardLayout.gap, accuracy: 0.5, "\(corner)"
            )
        }
    }

    // MARK: - Tolerant decoding (S7)

    /// A document without the field at all reads as today's behaviour
    /// (bottom-right, main display, no follow).
    func testEmptyDocumentDecodesToStandard() throws {
        let decoded = try JSONDecoder().decode(CardPreference.self, from: Data("{}".utf8))
        XCTAssertEqual(decoded, .standard)
        XCTAssertEqual(CardPreference.standard.corner, .bottomRight)
        XCTAssertEqual(CardPreference.standard.display, .main)
        XCTAssertEqual(CardPreference.standard.follow, .none)
    }

    /// Every field the blob persists round-trips through its own keys,
    /// including a chosen display stored BY ITS UUID.
    func testRoundTripsEveryFieldIncludingChosenUUID() throws {
        var preference = CardPreference.standard
        preference.corner = .bottomLeft
        preference.display = .chosen(uuid: "6C0B3F5E-1111-2222-3333-444455556666")
        preference.follow = .pointer

        let data = try JSONEncoder().encode(preference)
        let decoded = try JSONDecoder().decode(CardPreference.self, from: data)
        XCTAssertEqual(decoded, preference, "the UUID survives the round trip — the name never enters the blob")
    }

    /// Unknown raw values for corner, follow and display fall back to the
    /// shipped defaults instead of failing the whole document.
    func testUnknownValuesFallBackWithoutFailingTheDocument() throws {
        let data = Data(
            #"{"corner":"north-east","display":{"kind":"a cloud"},"follow":"the moon"}"#.utf8
        )
        let decoded = try JSONDecoder().decode(CardPreference.self, from: data)
        XCTAssertEqual(decoded.corner, .bottomRight)
        XCTAssertEqual(decoded.display, .main)
        XCTAssertEqual(decoded.follow, .none)
    }

    /// A chosen display a stored document carries without its UUID, or an
    /// empty one, is not a choice this build can honour: it decodes back to
    /// the main display instead of a `.chosen("")` that could never match.
    func testChosenDisplayWithoutAUUIDDecodesAsTheMainDisplay() throws {
        let data = Data(#"{"display":{"kind":"chosen"}}"#.utf8)
        let decoded = try JSONDecoder().decode(CardPreference.self, from: data)
        XCTAssertEqual(decoded.display, .main)
    }

    /// One field's garbage does not sink the neighbours: a known corner and
    /// follow beside an unknown display still load.
    func testOneUnknownFieldKeepsTheKnownNeighbours() throws {
        let data = Data(
            #"{"corner":"bottom-left","display":{"kind":"in the cloud","uuid":""},"follow":"focus"}"#
                .utf8
        )
        let decoded = try JSONDecoder().decode(CardPreference.self, from: data)
        XCTAssertEqual(decoded.corner, .bottomLeft, "the known corner survives")
        XCTAssertEqual(decoded.follow, .focus, "the known follow survives")
        XCTAssertEqual(decoded.display, .main, "an unknown display kind falls back to the main display")
    }

    // MARK: - The Settings row state (S3, T4)

    func testRowStateNamesTheAttachedDisplayAndFallsBackWhenItIsGone() {
        let attached = [
            CardDisplayOption(uuid: "UUID-MAIN", name: "Built-in Retina Display"),
            CardDisplayOption(uuid: "UUID-EXT", name: "Cinema Display"),
        ]

        XCTAssertEqual(CardDisplay.main.rowState(in: attached), .main)
        XCTAssertEqual(CardDisplay.captured.rowState(in: attached), .captured)
        XCTAssertEqual(
            CardDisplay.chosen(uuid: "UUID-EXT").rowState(in: attached),
            .attached(name: "Cinema Display"),
            "a chosen attached display is shown by its NAME"
        )
        // S3: the display that left is a fallback, never an error — the row
        // says it falls back to the Mac's own display.
        XCTAssertEqual(
            CardDisplay.chosen(uuid: "UUID-GONE").rowState(in: attached),
            .missing(fallbackName: "Built-in Retina Display")
        )
        XCTAssertEqual(
            CardDisplay.chosen(uuid: "UUID-GONE").rowState(in: []),
            .missing(fallbackName: ""),
            "no display attached at all is still a fallback state, not a crash"
        )
    }
}
