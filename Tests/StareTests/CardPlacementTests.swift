import AppKit
import StareCore
import XCTest

@testable import Stare

/// S2/S3/S7: the card's display resolution — the chosen display when it is
/// attached, the Mac's own main display when it is not (a display that left
/// is a fallback, never an error) — plus the UUID identity the settings
/// list shows by name. No window is opened here: the controller's
/// resolution and the display list are pure reads over the host's screens.
@MainActor
final class CardPlacementTests: XCTestCase {
    // MARK: - The resolution order (S3, S7)

    /// Main is the Mac's own display: the first attached screen, the one
    /// with the menu bar — never `NSScreen.main`, which follows the key
    /// window and can flip between displays.
    func testMainResolvesToTheHostsFirstScreen() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "needs an attached display")
        XCTAssertEqual(CaptureCardController.resolve(choice: .main, attached: NSScreen.screens, captured: nil), NSScreen.screens.first)
    }

    /// The display the capture came from — today's behaviour, still offered.
    func testCapturedResolvesToTheScreenTheCaptureCameFrom() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "needs an attached display")
        let captured = try XCTUnwrap(NSScreen.screens.first)
        XCTAssertEqual(
            CaptureCardController.resolve(choice: .captured, attached: NSScreen.screens, captured: captured),
            captured
        )
        // A capture with no screen resolves like main does: the main display.
        XCTAssertEqual(
            CaptureCardController.resolve(choice: .captured, attached: NSScreen.screens, captured: nil),
            NSScreen.screens.first
        )
    }

    /// S7: chosen → attached → main. A chosen display that IS attached
    /// resolves to itself, and one whose UUID is gone escapes to the main
    /// display (S3).
    func testChosenResolvesByUUIDAndEscapesToMainWhenTheUUIDIsGone() throws {
        try XCTSkipIf(NSScreen.screens.count < 2, "needs a second display for the chosen case")
        let second = try XCTUnwrap(NSScreen.screens.last)
        let secondUUID = try XCTUnwrap(CaptureCardController.uuid(of: second))

        XCTAssertEqual(
            CaptureCardController.resolve(choice: .chosen(uuid: secondUUID), attached: NSScreen.screens, captured: nil),
            second,
            "the display is identified by its UUID, never by name or index"
        )
        // A UUID nobody carries means the display is not attached anymore.
        XCTAssertEqual(
            CaptureCardController.resolve(choice: .chosen(uuid: "00000000-0000-0000-0000-000000000000"), attached: NSScreen.screens, captured: nil),
            NSScreen.screens.first,
            "S3: a display that left falls back to the Mac's own main display"
        )
    }

    // MARK: - The Settings display list (T4)

    /// The list the settings row shows: one entry per attached display,
    /// each carrying the UUID the blob stores and the name it shows.
    func testAttachedDisplayOptionsCarryUUIDAndName() throws {
        let options = CaptureCardController.attachedDisplayOptions()
        try XCTSkipIf(options.isEmpty, "needs an attached display")
        XCTAssertEqual(options.count, NSScreen.screens.count)
        for (option, screen) in zip(options, NSScreen.screens) {
            XCTAssertFalse(option.uuid.isEmpty, "the UUID is the stored identity")
            XCTAssertEqual(option.name, screen.localizedName, "the name is what the list shows")
        }
        let uuids = Set(options.map(\.uuid))
        XCTAssertEqual(uuids.count, options.count, "UUIDs are distinct per display")
    }

    // MARK: - S4: the follow rule moves the WHOLE stack

    private func pixel() -> CGImage {
        let context = CGContext(
            data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 32,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.9, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        return context.makeImage()!
    }

    /// A stack that straddles two displays — one capture per display — must
    /// move as one when the focus goes to the display one card already sits
    /// on. The guard this pins refuses only a stack already ENTIRELY on the
    /// target: one card being there is not the whole stack being there.
    func testFollowMovesTheWholeStackEvenWhenOneCardIsAlreadyThere() throws {
        let screens = NSScreen.screens
        try XCTSkipIf(screens.count < 2, "two displays: the straddling stack needs them")
        let controller = CaptureCardController()
        controller.apply(preference: CardPreference(display: .captured))
        controller.show(pixel(), on: screens[0])
        controller.show(pixel(), on: screens[1])
        let cards = controller.openCards
        XCTAssertEqual(cards.count, 2)
        XCTAssertEqual(Set(cards.map { ObjectIdentifier($0.screen ?? screens[0]) }).count, 2, "the stack straddles")

        controller.followTargetForTesting = { _ in screens[1] }
        controller.reposition(preference: CardPreference(display: .captured, follow: .focus))

        XCTAssertEqual(cards[0].screen, screens[1], "S4: the whole stack moves, even when a card is already there")
        XCTAssertEqual(cards[1].screen, screens[1])
        for card in controller.openCards { controller.dismiss(card) }
        controller.stopPointerFollow()
    }

    /// A dismissal is a membership change, not a reason to abandon the follow
    /// rule: a rule that cannot answer this instant (the focused app has no
    /// on-screen window) leaves the stack where it is instead of snapping it
    /// back to the display choice and back again.
    func testADismissalDoesNotSnapTheStackToTheDisplayChoice() throws {
        let screens = NSScreen.screens
        try XCTSkipIf(screens.count < 2, "two displays: the snap needs them")
        let controller = CaptureCardController()
        controller.apply(preference: CardPreference(display: .main, follow: .focus))
        controller.followTargetForTesting = { _ in screens[1] }
        controller.show(pixel(), on: screens[0])
        controller.show(pixel(), on: screens[0])
        let cards = controller.openCards
        XCTAssertEqual(cards[0].screen, screens[1], "the rule settled the stack")

        controller.followTargetForTesting = { _ in nil }  // an app with no on-screen window
        controller.dismiss(cards[1])

        XCTAssertEqual(cards[0].screen, screens[1], "S4: a dismissal never snaps a followed stack back")
        controller.dismiss(cards[0])
    }

    // MARK: - S5: the pointer rule answers a crossing on its own

    /// The pointer rule cannot depend on the overlay's local monitor: a
    /// capture puts the card up and then deactivates, so the monitor that
    /// would feed it is gone. The stack answers the crossing itself.
    func testThePointerRuleMovesTheStackAcrossDisplays() throws {
        let screens = NSScreen.screens
        try XCTSkipIf(screens.count < 2, "two displays: a crossing needs them")
        let controller = CaptureCardController()
        controller.apply(preference: CardPreference(display: .main, follow: .pointer))
        controller.show(pixel(), on: screens[0])
        let card = try XCTUnwrap(controller.openCards.first)
        // Where it lands first is the pointer's display, which the rest of the
        // suite moves at will: the rule under test is the CROSSING, so the
        // assertion starts from whatever display it landed on.
        let target = screens[1]
        controller.pointerMoved(to: CGPoint(x: target.frame.midX, y: target.frame.midY))

        XCTAssertEqual(card.screen, target, "S5: the pointer crossing moved the stack, with the overlay down")
        // ...and a move inside the display it already stands on does nothing.
        controller.pointerMoved(to: CGPoint(x: target.frame.midX + 1, y: target.frame.midY + 1))
        XCTAssertEqual(card.screen, target)
        controller.dismiss(card)
        controller.stopPointerFollow()
    }

}
