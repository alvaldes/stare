import CoreGraphics
import XCTest

@testable import StareCore

/// T3 (capture-hotkeys S2): the pure display-picker decisions. No AppKit
/// screen is attached anywhere here — the displays are plain values — so the
/// whole S2 rule is pinned headless: exactly one display never needs a picker,
/// several displays offer one non-overlapping aspect-true card each inside the
/// host screen, and names the system never charged (empty or duplicated)
/// always present distinct cards.
final class DisplayPickerLayoutTests: XCTestCase {
    private func display(
        _ name: String, x: CGFloat = 0, y: CGFloat = 0,
        width: CGFloat = 1920, height: CGFloat = 1080, primary: Bool = false
    ) -> PickerDisplay {
        PickerDisplay(
            name: name,
            frame: CGRect(x: x, y: y, width: width, height: height),
            isPrimary: primary)
    }

    // MARK: (a) The S2 route

    func testOneDisplayCapturesImmediatelyWithNoPicker() {
        let route = DisplayPickerLayout.route(for: [display("Built-in", primary: true)])

        XCTAssertEqual(route, .capture(display("Built-in", primary: true)),
                       "exactly one display: the capture happens immediately — never a picker")
    }

    func testTwoDisplaysOfferThePicker() {
        let route = DisplayPickerLayout.route(for: [
            display("Built-in", primary: true),
            display("External", x: -1920, primary: false),
        ])

        XCTAssertEqual(route.count, 2, "several displays: the user chooses")
        XCTAssertEqual(route.displays, [
            display("Built-in", primary: true),
            display("External", x: -1920, primary: false),
        ], "in the picker's order")
    }

    func testNoDisplayRefusesThePress() {
        XCTAssertEqual(DisplayPickerLayout.route(for: []), .refused,
                       "no attached display is a logged refusal, never a crash")
    }

    func testOrderTakesPrimaryFirstThenReadsTheDeskLeftToRight() {
        let route = DisplayPickerLayout.route(for: [
            display("Right", x: 1920, primary: false),
            display("Built-in", primary: true),
            display("Left", x: -1920, primary: false),
        ])

        XCTAssertEqual(route.displays.map(\.name), ["Built-in", "Left", "Right"])
    }

    // MARK: (a2) The picker reads the desk the way the user sees it (R3-006)

    func testOrderReadsTheDeskTopToBottomThenLeftToRight() {
        // NSScreen's origin is bottom-left, so the display ABOVE another
        // carries the LARGER y. The vertical read must therefore be
        // DESCENDING — the top of the desk first, the way the user sees the
        // desks arranged — never the bottom of the desk upwards.
        let route = DisplayPickerLayout.route(for: [
            display("Lower", y: -1080),
            display("Upper", y: 0),
            display("Built-in", y: 0, primary: true),
        ])

        XCTAssertEqual(
            route.displays.map(\.name), ["Built-in", "Upper", "Lower"],
            "the top of the desk presents first")
    }

    // MARK: (b) Card geometry

    func testCardsMatchDisplaysOneToOneInOrderWithoutOverlapping() {
        let visible = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let displays = [
            display("Built-in", width: 1440, height: 900, primary: true),
            display("Left", x: -1920, primary: false),
            display("Right", x: 1920, primary: false),
        ]

        let frames = DisplayPickerLayout.cardFrames(for: displays, in: visible)

        XCTAssertEqual(frames.count, displays.count, "one card per display")
        for (card, display) in zip(frames, DisplayPickerLayout.ordered(displays)) {
            let aspect = card.width / card.height
            let displayAspect = display.frame.width / display.frame.height
            XCTAssertEqual(
                aspect, displayAspect, accuracy: 0.01,
                "\(display.name)'s card keeps its display's aspect ratio")
        }
        for i in 0..<frames.count {
            for j in (i + 1)..<frames.count {
                XCTAssertFalse(frames[i].intersects(frames[j]),
                               "cards never overlap (pair \(i)/\(j))")
            }
        }
    }

    func testCardsStayInsideTheHostScreen() {
        // A stack the picker did not plan for: three very wide displays picked
        // over a small host screen — wrapping then downscaling must keep every
        // card fully inside it.
        let visible = CGRect(x: 100, y: 50, width: 1200, height: 700)
        let displays = [
            display("Built-in", primary: true),
            display("External", x: -1920, primary: false),
            display("Second", x: 1920, primary: false),
        ]

        let frames = DisplayPickerLayout.cardFrames(for: displays, in: visible)

        XCTAssertFalse(frames.isEmpty)
        for frame in frames {
            XCTAssertTrue(
                visible.contains(frame),
                "card \(frame) must sit entirely inside the host's visible frame \(visible)")
        }
    }

    func testWideDisplaysWrapIntoRowsInsteadOfOverlapping() {
        let visible = CGRect(x: 0, y: 0, width: 1600, height: 1000)
        let displays = [
            display("Built-in", primary: true),
            display("Second", x: 1920, primary: false),
            display("Third", x: 3840, primary: false),
            display("Fourth", x: 5760, primary: false),
            display("Fifth", x: 7680, primary: false),
        ]

        let frames = DisplayPickerLayout.cardFrames(for: displays, in: visible)

        XCTAssertEqual(frames.count, displays.count, "wrap never drops a card")
        for i in 0..<frames.count {
            for j in (i + 1)..<frames.count {
                XCTAssertFalse(frames[i].intersects(frames[j]))
            }
        }
    }

    func testCardMatchesItsDisplayWithinARow() {
        // Mixed aspects in one row: each card keeps its own display's ratio.
        let visible = CGRect(x: 0, y: 0, width: 2000, height: 1000)
        let displays = [
            display("Portrait", width: 1080, height: 1920, primary: true),
            display("Wide", x: 1920, width: 3440, height: 1440, primary: false),
        ]

        let frames = DisplayPickerLayout.cardFrames(for: displays, in: visible)

        for (frame, display) in zip(frames, DisplayPickerLayout.ordered(displays)) {
            XCTAssertEqual(
                frame.width / frame.height,
                display.frame.width / display.frame.height,
                accuracy: 0.01)
        }
    }

    // MARK: (c) Card titles the user can tell apart

    func testEmptyNamesPresentAsDisplayN() {
        let titles = DisplayPickerLayout.cardTitles(for: [
            display("", primary: true),
            display("", x: 1920, primary: false),
        ])

        XCTAssertEqual(titles, ["Display 1", "Display 2"])
    }

    func testDuplicatedNamesPresentDistinctCards() {
        let titles = DisplayPickerLayout.cardTitles(for: [
            display("LG UltraFine", primary: true),
            display("LG UltraFine", x: 1920, primary: false),
            display("LG UltraFine", x: 3840, primary: false),
        ])

        XCTAssertEqual(
            titles, ["LG UltraFine", "LG UltraFine (2)", "LG UltraFine (3)"],
            "a duplicated system name never leaves two cards reading the same")
    }

    func testBlankNamesCountAsEmpty() {
        let titles = DisplayPickerLayout.cardTitles(for: [display("   ", primary: false)])

        XCTAssertEqual(titles, ["Display 1"])
    }
}

// Small helpers so the route assertions above read like the rule itself.
extension DisplayPickerRoute {
    var count: Int {
        if case let .choose(displays) = self { return displays.count }
        if case .capture = self { return 1 }
        return 0
    }

    var displays: [PickerDisplay] {
        if case let .choose(displays) = self { return displays }
        if case let .capture(display) = self { return [display] }
        return []
    }
}
