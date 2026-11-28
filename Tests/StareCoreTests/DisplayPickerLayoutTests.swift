import CoreGraphics
import XCTest

@testable import StareCore

/// T3/T9 (capture-hotkeys S2, S9): the pure display-picker decisions. No
/// AppKit screen is attached anywhere here — the displays are plain values —
/// so the whole rule is pinned headless: exactly one display never needs a
/// picker, several displays come as one border frame per display — the
/// display's OWN frame (S9 superseded the thumbnail cards; the border is
/// drawn around the display itself) — and names the system never charged
/// (empty or duplicated) always present distinct titles.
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

    // MARK: (b) Border geometry: one frame per display — the display itself
    //      (S9: borders, not thumbnails)

    func testBorderFramesAreTheDisplaysOwnFramesOneToOneInOrder() {
        let visible = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let displays = [
            display("Built-in", width: 1440, height: 900, primary: true),
            display("Left", x: -1920, primary: false),
            display("Right", x: 1920, primary: false),
        ]

        let frames = DisplayPickerLayout.cardFrames(for: displays, in: visible)

        XCTAssertEqual(frames.count, displays.count, "one border frame per display")
        XCTAssertEqual(
            frames, DisplayPickerLayout.ordered(displays).map(\.frame),
            "S9: the border geometry is each display's own frame — the border is \n             drawn around the display itself, never a arranged card")
        for i in 0..<frames.count {
            for j in (i + 1)..<frames.count {
                XCTAssertFalse(frames[i].intersects(frames[j]),
                               "displays never overlap, so their borders never do (pair \(i)/\(j))")
            }
        }
    }

    func testBorderFramesDependOnNothingButTheDisplays() {
        // The host screen used to arrange and scale cards inside its visible
        // frame; S9 removed that: the borders are the displays themselves, so
        // the host screen changes nothing at all.
        let tinyHost = CGRect(x: 100, y: 50, width: 10, height: 10)
        let displays = [
            display("Built-in", primary: true),
            display("External", x: -1920, primary: false),
            display("Second", x: 1920, primary: false),
        ]
        let frames = DisplayPickerLayout.cardFrames(for: displays, in: tinyHost)

        XCTAssertEqual(frames, DisplayPickerLayout.ordered(displays).map(\.frame),
                       "a host screen too small for anything changes no border frame")
    }

    func testFiveDisplaysCarryOneBorderEachWithoutAnyWrapping() {
        // The card layout used to wrap wide stacks into rows; with borders
        // every display simply keeps its own frame, however many there are.
        let visible = CGRect(x: 0, y: 0, width: 1600, height: 1000)
        let displays = (0..<5).map { index in
            display("Display \(index)", x: CGFloat(index) * 1920, primary: index == 0)
        }

        let frames = DisplayPickerLayout.cardFrames(for: displays, in: visible)

        XCTAssertEqual(frames, displays.map(\.frame),
                       "S9: one border per display, in the picker's order, no wrap ever")
        XCTAssertEqual(frames.count, displays.count, "wrap never dropped a card; borders never drop a display")
    }

    func testPortraitAndWideDisplaysEachKeepTheirOwnFrame() {
        // Mixed aspects in one desktop: every display's border is its own
        // frame, aspect untouched (a display is never squeezed into a card).
        let visible = CGRect(x: 0, y: 0, width: 2000, height: 1000)
        let displays = [
            display("Portrait", width: 1080, height: 1920, primary: true),
            display("Wide", x: 1920, width: 3440, height: 1440, primary: false),
        ]

        let frames = DisplayPickerLayout.cardFrames(for: displays, in: visible)

        XCTAssertEqual(frames, displays.map(\.frame))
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
