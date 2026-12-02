import AppKit
import XCTest

@testable import Stare
import StareCore

/// C3/S4: the capture card's four corner COMMANDS — copy, save, pin, discard —
/// one control per corner, where the action row used to carry five. The
/// annotate entry is the click on the picture itself, and the drag-out out of
/// the card's body is unchanged. These tests drive the real controls and the
/// real mouse-drag path, and where a command writes somewhere (clipboard,
/// folder, promise file), the write is compared against the existing delivery
/// path's write instead of re-deriving what the bytes should look like.
@MainActor
final class CaptureCardActionsTests: XCTestCase {
    /// The card's five command voices after the redesign: tooltip AND
    /// accessibility label, per identifier. The primary and the secondary are
    /// the clipboard delivery's pair — Save, and Copy again.
    private let cardVoices: [(identifier: String, label: String)] = [
        (CaptureCardView.closeButtonIdentifier, "Close the card"),
        (CaptureCardView.pinToScreenButtonIdentifier, "Pin the capture to the screen"),
        (CaptureCardView.keepButtonIdentifier, "Keep the card open"),
        (CaptureCardView.primaryButtonIdentifier, "Save the capture to a file"),
        (CaptureCardView.secondaryButtonIdentifier, "Copy the capture to the clipboard again"),
    ]

    /// In-memory store double, so persistence is tested without touching real
    /// `UserDefaults` (the same double the other preference tests keep).
    private final class InMemoryPreferenceStore: PreferenceStore {
        private var storage: [String: Any] = [:]

        func object(forKey key: String) -> Any? { storage[key] }

        func set(_ value: Any?, forKey key: String) {
            storage[key] = value
        }
    }

    // MARK: - Fixtures

    private func solid(_ width: Int = 200, _ height: Int = 120) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(srgbRed: 0.1, green: 0.5, blue: 0.9, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    private func view(
        image: CGImage? = nil,
        onOpen: @escaping () -> Void = {},
        onClose: @escaping () -> Void = {},
        onCopy: @escaping () -> Void = {},
        onDownload: @escaping () -> Void = {},
        onFloat: @escaping () -> Void = {}
    ) -> CaptureCardView {
        let card = CaptureCardView(
            image: image ?? solid(),
            onOpen: onOpen,
            onClose: onClose,
            onCopy: onCopy,
            onDownload: onDownload
        )
        card.onPinToScreen = onFloat
        return card
    }

    private func button(_ identifier: String, in view: NSView) -> NSButton? {
        if let button = view as? NSButton, button.identifier?.rawValue == identifier { return button }
        for subview in view.subviews {
            if let found = button(identifier, in: subview) { return found }
        }
        return nil
    }

    private func mouseEvent(
        _ type: NSEvent.EventType,
        at location: NSPoint,
        windowNumber: Int = 0
    ) -> NSEvent {
        NSEvent.mouseEvent(
            with: type,
            location: location,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: windowNumber,
            context: nil,
            eventNumber: 1,
            clickCount: 1,
            pressure: type == .leftMouseDown || type == .leftMouseDragged ? 1 : 0
        )!
    }

    private func cardView(of card: CaptureCard) throws -> CaptureCardView {
        func find(_ view: NSView) -> CaptureCardView? {
            if let cardView = view as? CaptureCardView { return cardView }
            for child in view.subviews {
                if let found = find(child) { return found }
            }
            return nil
        }
        return try XCTUnwrap(card.contentView.flatMap(find))
    }

    /// A folder in the system temp directory; each test cleans up after itself.
    private func tempFolder(_ name: String) -> URL {
        let unique = ProcessInfo.processInfo.globallyUniqueString
        let url = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("\(name)-\(unique)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    // MARK: - The four corner commands and their voices

    func testTheCardCarriesItsFiveCommands() throws {
        let card = view()
        card.layoutSubtreeIfNeeded()
        for item in cardVoices {
            let button = try XCTUnwrap(
                self.button(item.identifier, in: card),
                "the card must carry \(item.identifier)"
            )
            // The system tooltip opens below the card's window level, where
            // nobody sees it (S6): the name is said inside the card instead.
            XCTAssertNil(button.toolTip, "\(item.identifier) carries no tooltip that would hide under the card")
            XCTAssertEqual(
                button.accessibilityLabel(),
                item.label,
                "\(item.identifier)'s accessibility label is the card's own voice"
            )
        }
        let close = try XCTUnwrap(button(CaptureCardView.closeButtonIdentifier, in: card))
        let pinToScreen = try XCTUnwrap(button(CaptureCardView.pinToScreenButtonIdentifier, in: card))
        let keep = try XCTUnwrap(button(CaptureCardView.keepButtonIdentifier, in: card))
        let secondary = try XCTUnwrap(button(CaptureCardView.secondaryButtonIdentifier, in: card))
        let primary = try XCTUnwrap(button(CaptureCardView.primaryButtonIdentifier, in: card))
        let midX = card.bounds.midX
        let midY = card.bounds.midY
        // One small control per corner — close top-left, Pin to screen
        // top-right where the card's pin always sat, the lock bottom-left and
        // the secondary action bottom-right — and the labelled primary action
        // in the centre.
        XCTAssertLessThan(close.frame.maxX, midX)
        XCTAssertLessThan(close.frame.maxY, midY, "close rides the top-left corner")
        XCTAssertGreaterThan(pinToScreen.frame.minX, midX)
        XCTAssertLessThan(pinToScreen.frame.maxY, midY, "Pin to screen keeps the top-right corner")
        XCTAssertLessThan(keep.frame.maxX, midX)
        XCTAssertGreaterThan(keep.frame.minY, midY, "the lock rides the bottom-left corner")
        XCTAssertGreaterThan(secondary.frame.minX, midX)
        XCTAssertGreaterThan(secondary.frame.minY, midY, "the secondary action rides the bottom-right corner")
        XCTAssertEqual(primary.frame.midX, midX, accuracy: 1, "the primary action is centred across")
        XCTAssertEqual(primary.frame.midY, midY, accuracy: 1, "and down")
        XCTAssertEqual(primary.title, "Save", "the clipboard delivery's primary action says Save")
        // The edit button is gone: the click on the picture is the one way in.
        XCTAssertNil(button("captureCard.edit", in: card), "the card carries no edit button any more")
        // No control touches another.
        let controls = [close, pinToScreen, keep, secondary, primary]
        for outer in controls {
            for inner in controls where outer !== inner {
                XCTAssertFalse(
                    outer.frame.intersects(inner.frame),
                    "\(inner.identifier?.rawValue ?? "") must not touch \(outer.identifier?.rawValue ?? "")"
                )
            }
        }
    }

    /// A short panorama capture gets the same card as any other (S7), so every
    /// control keeps its place apart from the others and the hint keeps its
    /// room between the lower corners.
    func testAShortCaptureStillFitsAllFiveCommandsWithoutOverlap() throws {
        let card = view(image: solid(120, 20))
        card.layoutSubtreeIfNeeded()

        let controls = try cardVoices.map { item in
            try XCTUnwrap(self.button(item.identifier, in: card), "the card must carry \(item.identifier)")
        }
        for control in controls {
            XCTAssertTrue(card.bounds.contains(control.frame), "\(control.identifier?.rawValue ?? "") stays on the card")
        }
        for outer in controls {
            for inner in controls where outer !== inner {
                XCTAssertFalse(
                    outer.frame.intersects(inner.frame),
                    "\(inner.identifier?.rawValue ?? "") must not touch \(outer.identifier?.rawValue ?? "")"
                )
            }
        }
        let hint = try XCTUnwrap(textField(CaptureCardView.hintIdentifier, in: card))
        XCTAssertEqual(card.bounds.size, CaptureCardView.cardSize, "the panorama gets the uniform card")
        XCTAssertFalse(hint.isHidden, "the uniform card always has room for the hint")
    }

    /// The hover layer: nothing shows at rest, the pointer brings the commands
    /// and the hint up, and leaving takes them away again.
    func testTheCommandsShowOnlyWhileThePointerIsOverTheCard() throws {
        let card = view()
        card.layoutSubtreeIfNeeded()
        XCTAssertFalse(card.areControlsShown, "at rest the card is the picture alone")

        card.mouseEntered(with: enterExitEvent(.mouseEntered))
        XCTAssertTrue(card.areControlsShown, "the pointer brings the commands up")
        let hint = try XCTUnwrap(textField(CaptureCardView.hintIdentifier, in: card))
        XCTAssertEqual(hint.stringValue, "Click to edit · drag to share")
        XCTAssertFalse(hint.isHidden, "a full-size card has room for the hint")

        card.mouseExited(with: enterExitEvent(.mouseExited))
        XCTAssertFalse(card.areControlsShown, "leaving takes them away again")
    }

    /// The hover layer covers the whole card, but it must not eat the click
    /// that opens the editor or the press a drag leaves from: away from the
    /// buttons, and over the hint, the hit lands on the card itself.
    func testTheHoverLayerHandsEveryPressButTheButtonsToTheCard() throws {
        let card = view()
        card.layoutSubtreeIfNeeded()
        let hint = try XCTUnwrap(textField(CaptureCardView.hintIdentifier, in: card))
        let primary = try XCTUnwrap(button(CaptureCardView.primaryButtonIdentifier, in: card))

        let open = CGPoint(x: card.bounds.midX, y: primary.frame.minY - 6)
        XCTAssertTrue(card.hitTest(open) === card, "an empty spot of the layer hands the press to the card")
        let overHint = CGPoint(x: hint.frame.midX, y: hint.frame.midY)
        XCTAssertTrue(card.hitTest(overHint) === card, "the hint is words, not a target")
        let overPrimary = CGPoint(x: primary.frame.midX, y: primary.frame.midY)
        XCTAssertTrue(card.hitTest(overPrimary) === primary, "a button still takes its own click")
    }

    /// "hay tooltips al hacer hover sobre los botones pero salen por debajo de
    /// la card y no se ve" — the pointer over a corner control names it in the
    /// card's own hint line, and leaving the control brings the hint back.
    func testThePointerOverAControlNamesItInsideTheCard() throws {
        let card = view()
        card.layoutSubtreeIfNeeded()
        let hint = try XCTUnwrap(textField(CaptureCardView.hintIdentifier, in: card))
        let names: [(String, String)] = [
            (CaptureCardView.closeButtonIdentifier, "Close"),
            (CaptureCardView.pinToScreenButtonIdentifier, "Pin to screen"),
            (CaptureCardView.keepButtonIdentifier, "Keep open"),
            (CaptureCardView.secondaryButtonIdentifier, "Copy again"),
        ]
        for (identifier, name) in names {
            let control = try XCTUnwrap(button(identifier, in: card))
            control.mouseEntered(with: enterExitEvent(.mouseEntered))
            card.layoutSubtreeIfNeeded()
            XCTAssertEqual(hint.stringValue, name, "the card names \(identifier)")
            XCTAssertFalse(hint.isHidden, "and the name is visible")
            control.mouseExited(with: enterExitEvent(.mouseExited))
            card.layoutSubtreeIfNeeded()
            XCTAssertEqual(hint.stringValue, CaptureCardView.hintText, "leaving the control brings the hint back")
        }

        let keep = try XCTUnwrap(button(CaptureCardView.keepButtonIdentifier, in: card))
        keep.performClick(nil)
        keep.mouseEntered(with: enterExitEvent(.mouseEntered))
        XCTAssertEqual(hint.stringValue, "Let it close", "the lock names what a press would do now")
    }

    private func enterExitEvent(_ type: NSEvent.EventType) -> NSEvent {
        NSEvent.enterExitEvent(
            with: type, location: .zero, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0,
            context: nil, eventNumber: 0, trackingNumber: 0, userData: nil
        )!
    }

    private func textField(_ identifier: String, in view: NSView) -> NSTextField? {
        if let field = view as? NSTextField, field.identifier?.rawValue == identifier { return field }
        for subview in view.subviews {
            if let found = textField(identifier, in: subview) { return found }
        }
        return nil
    }

    /// Pin to screen is its OWN control, not the lock: it opens the capture as
    /// a floating image and takes the card away (the lock keeps the card).
    func testPinToScreenFloatsTheCaptureAndClosesTheCard() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "no screen: a card needs one")
        let cards = CaptureCardController()
        var floated: [(image: CGImage, screen: NSScreen?)] = []
        cards.onPinToScreen = { image, screen in floated.append((image, screen)) }
        let image = solid(120, 90)
        cards.show(image, on: try XCTUnwrap(NSScreen.screens.first))
        let card = try XCTUnwrap(cards.openCards.first)
        let cardView = try cardView(of: card)

        let float = try XCTUnwrap(button(CaptureCardView.pinToScreenButtonIdentifier, in: cardView))
        float.performClick(nil)

        XCTAssertEqual(floated.count, 1, "the float opens the pinned image through its own path")
        XCTAssertTrue(floated[0].image === image, "the float carries the card's own capture")
        XCTAssertEqual(cards.openCards.count, 0, "floating closes the card")
        cards.dismiss(card)
    }

    // R13: "si la card esta pineada y el usuario presiona float no deberia
    // cerrarse. pinear significa no se cierra hazta que se despin (se cierra con
    // el tiempo normal) o se cierre con la 'x'". The float keeps its own effect
    // — the image floats on the coordinator's road — but a PINNED card stays:
    // only its ✕ or its unpinned state's timer closes it.
    func testPinToScreenCannotTakeACardKeptOpenDown() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "no screen: a card needs one")
        let cards = CaptureCardController()
        var floated: [(image: CGImage, screen: NSScreen?)] = []
        cards.onPinToScreen = { image, screen in floated.append((image, screen)) }
        let image = solid(120, 90)
        cards.show(image, on: try XCTUnwrap(NSScreen.screens.first))
        let card = try XCTUnwrap(cards.openCards.first)
        let cardView = try cardView(of: card)
        defer { cards.dismiss(card) }

        let pin = try XCTUnwrap(button(CaptureCardView.keepButtonIdentifier, in: cardView))
        pin.performClick(nil)
        XCTAssertTrue(cardView.isKeptOpen, "the card is pinned before the float press")

        let float = try XCTUnwrap(button(CaptureCardView.pinToScreenButtonIdentifier, in: cardView))
        float.performClick(nil)

        XCTAssertEqual(floated.count, 1, "the float still floats the capture")
        XCTAssertTrue(floated[0].image === image, "the float carries the card's own capture")
        XCTAssertEqual(cards.openCards.count, 1, "a pinned card survives the float press")
        XCTAssertTrue(cards.openCards.contains { $0 === card }, "the surviving card is this one")
        XCTAssertTrue(cardView.isKeptOpen, "the float does not unpin the card either")
    }

    // MARK: - Copy: the capture tail's own pasteboard write

    /// The copy control and the delivery path's clipboard branch call the same
    /// writer for the same image, so the pasteboard the copy leaves carries
    /// exactly the bytes a delivery leaves there — PNG and TIFF.
    func testCopyAgainLeavesThePasteboardTheDeliveryPathWouldLeave() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "no screen: a card needs one")
        // A board of this test's own. A live `NSDraggingSession` from another
        // test keeps the GENERAL pasteboard claimed, and reading it then
        // waits: measured 94 s with the drag
        // test ahead of this one, 932 s inside the full bundle, against 0.2 s
        // alone. Both writers below go through the controller's one pasteboard
        // seam, so this still compares the two production paths — it just does
        // it on a board no drag owns.
        let board = NSPasteboard(name: .init("stare.tests.card.copy"))
        let controller = OverlayController(
            captureService: CaptureService(),
            history: CaptureHistory(capacity: 2),
            editorHandoff: { _, _ in }
        )
        controller.pasteboard = board
        let image = solid()
        let cards = controller.captureCardsForTesting
        cards.show(image, on: try XCTUnwrap(NSScreen.screens.first))
        let card = try XCTUnwrap(cards.openCards.first)
        defer { cards.dismiss(card) }
        let cardView = try cardView(of: card)

        // The existing delivery path's write first: the same writer the
        // capture tail uses whenever a capture lands on the clipboard.
        controller.deliverHistoryPick(image)
        let delivered = try XCTUnwrap(board.data(forType: .png))
        XCTAssertNotNil(board.data(forType: .tiff), "the delivery path writes PNG and TIFF")

        let copyControl = try XCTUnwrap(button(CaptureCardView.secondaryButtonIdentifier, in: cardView))
        copyControl.performClick(nil)

        XCTAssertEqual(
            board.data(forType: .png), delivered,
            "the copy control writes the delivery path's exact bytes"
        )
        XCTAssertNotNil(board.data(forType: .tiff), "and the same both-format rule")
    }

    // MARK: - Save: the capture file writer's own path

    func testThePrimarySaveWritesThroughTheCaptureFileWriterToTheDestination() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "no screen: a card needs one")
        let folder = tempFolder("stare-card-save")
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = PreferencesModel(store: InMemoryPreferenceStore())
        model.capture.destination = .folder(path: folder.path)
        let controller = OverlayController(
            captureService: CaptureService(),
            preferences: model,
            history: CaptureHistory(capacity: 2),
            editorHandoff: { _, _ in }
        )
        let image = solid()
        let cards = controller.captureCardsForTesting
        cards.show(image, on: try XCTUnwrap(NSScreen.screens.first))
        let card = try XCTUnwrap(cards.openCards.first)
        defer { cards.dismiss(card) }
        let cardView = try cardView(of: card)

        let saveControl = try XCTUnwrap(button(CaptureCardView.primaryButtonIdentifier, in: cardView))
        saveControl.performClick(nil)

        let contents = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        let files = try XCTUnwrap(contents, "the save must reach the capture destination's folder")
        XCTAssertEqual(files.count, 1)
        let written = try XCTUnwrap(files.first)
        XCTAssertTrue(written.lastPathComponent.hasPrefix("Stare-"), "the name follows the app's own prefix")
        XCTAssertEqual(written.pathExtension, "png", "written in the preference's format")
        let imageOnDisk = try XCTUnwrap(
            NSImage(data: try Data(contentsOf: written))?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        )
        XCTAssertEqual(imageOnDisk.width, image.width, "the file carries the capture, not a rendition of it")
        XCTAssertEqual(imageOnDisk.height, image.height)
        // The save's encode IS the capture file path's own encode: one call,
        // byte for byte.
        let expected = try XCTUnwrap(CaptureFile.data(for: image, format: model.capture.format))
        XCTAssertEqual(try Data(contentsOf: written), expected)
    }

    /// A clipboard destination cannot take the file write: the save then rides
    /// the delivery path's own rule — the capture lands on the clipboard
    /// instead of being lost, exactly what `deliver` does for that destination.
    func testThePrimarySaveOnAClipboardDestinationRidesTheDeliveryFailureFallback() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "no screen: a card needs one")
        let controller = OverlayController(
            captureService: CaptureService(),
            history: CaptureHistory(capacity: 2),
            editorHandoff: { _, _ in }
        )
        let image = solid()
        let cards = controller.captureCardsForTesting
        cards.show(image, on: try XCTUnwrap(NSScreen.screens.first))
        let card = try XCTUnwrap(cards.openCards.first)
        defer { cards.dismiss(card) }
        let cardView = try cardView(of: card)

        // The delivery path's clipboard write as the comparison pin.
        controller.deliverHistoryPick(image)
        let delivered = try XCTUnwrap(NSPasteboard.general.data(forType: .png))

        let saveControl = try XCTUnwrap(button(CaptureCardView.primaryButtonIdentifier, in: cardView))
        saveControl.performClick(nil)

        XCTAssertEqual(
            NSPasteboard.general.data(forType: .png), delivered,
            "the fallback copy is the delivery path's clipboard write"
        )
    }

    // MARK: - Annotate: the click on the picture

    /// The annotate entry moved off the row and onto the picture: the click on
    /// the card's body opens the editor, exactly the way the annotate button
    /// used to, through the ONE editor handoff the history pane's reopen shares.
    /// Every test here starts with the general pasteboard released. A live
    /// `NSDraggingSession` begun by a drag test keeps it claimed forever, and
    /// any later read of that board waits for it —
    /// that is the fifteen-minute stall this class used to cause, measured at
    /// 94 s for one neighbour and 932 s for the whole bundle.
    override func setUp() {
        super.setUp()
        NSPasteboard.general.clearContents()
    }

    /// R19: the same click either way — but a click is now a press and its
    /// release with no drag between, since the drag leaves from the same press.
    func testAPlainClickOnThePictureStillOpensTheEditor() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "no screen: a card needs one")
        var handed: [(image: CGImage, capture: CapturePreference)] = []
        let controller = OverlayController(
            captureService: CaptureService(),
            history: CaptureHistory(capacity: 2),
            editorHandoff: { image, capture in handed.append((image, capture)) }
        )
        let image = solid()
        let cards = controller.captureCardsForTesting
        cards.show(image, on: try XCTUnwrap(NSScreen.screens.first))
        let card = try XCTUnwrap(cards.openCards.first)
        defer { cards.dismiss(card) }
        let cardView = try cardView(of: card)

        cardView.mouseDown(with: mouseEvent(.leftMouseDown, at: CGPoint(x: 20, y: 20)))
        XCTAssertEqual(handed.count, 0, "the press only arms the entry; the release is the annotate click")
        cardView.mouseUp(with: mouseEvent(.leftMouseUp, at: CGPoint(x: 20, y: 20)))
        XCTAssertEqual(handed.count, 1, "the click hands the capture to the editor")
        XCTAssertTrue(handed[0].image === image, "the click carries the card's own capture")
        XCTAssertEqual(handed[0].capture, .standard)
    }

    // MARK: - Pin: the corner pin's own path

    // R3: "el pin de la capture card es independite del de float por eso se
    // pusieron los 2 btnes, cuando se presione pin no debe sacar tambien float
    // solo pinerar..." The pin keeps doing what it always did to the card —
    // fix and free it — and nothing else: no floating image from its press,
    // because the card's two right-column buttons are two different actions.
    func testTheLockKeepsAndFreesTheCardAndNeverFloatsIt() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "no screen: a card needs one")
        let cards = CaptureCardController()
        var floated = 0
        cards.onPinToScreen = { _, _ in floated += 1 }
        let image = solid(120, 90)
        cards.show(image, on: try XCTUnwrap(NSScreen.screens.first))
        let card = try XCTUnwrap(cards.openCards.first)
        defer { cards.dismiss(card) }
        let cardView = try cardView(of: card)

        let pin = try XCTUnwrap(button(CaptureCardView.keepButtonIdentifier, in: cardView))
        XCTAssertEqual(cardView.isKeptOpen, false)

        pin.performClick(nil)
        XCTAssertTrue(cardView.isKeptOpen, "the pin fixes the card")
        XCTAssertEqual(cards.openCards.count, 1, "the card stays exactly where it was")
        XCTAssertEqual(floated, 0, "the pin never floats: that is the float button's press")

        pin.performClick(nil)
        XCTAssertFalse(cardView.isKeptOpen, "the pin releases the card again")
        XCTAssertEqual(floated, 0, "still no float from a pin press")
    }

    // MARK: - Discard: the close's own path

    func testTheCloseControlTakesTheCardOffTheStack() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "no screen: a card needs one")
        let controller = CaptureCardController()
        controller.show(solid(), on: try XCTUnwrap(NSScreen.screens.first))
        let card = try XCTUnwrap(controller.openCards.first)
        let cardView = try cardView(of: card)

        let discard = try XCTUnwrap(button(CaptureCardView.closeButtonIdentifier, in: cardView))
        discard.performClick(nil)

        XCTAssertEqual(controller.openCards.count, 0, "the discard takes the card off the stack")
        XCTAssertFalse(controller.cards.contains { $0 === card })
    }

    // MARK: - Drag-out: the capture's PNG payload

    /// The drag session itself: the off-the-card drag BEGINS (a real session,
    /// from the card's own press-and-drag). What it carries is pinned in the
    /// test beside this one, which reads the same payload off an AppKit
    /// pasteboard without a live session — the session machinery is the one
    /// piece xctest's teardown has shown it cannot hold onto. The card keeps
    /// the real path in the app: `mouseDragged` still begins the session.
    // A test that began a real `NSDraggingSession` used to live here. It proved
    // that mouse-drag starts a session — and poisoned the whole process doing it:
    // the session never ends in xctest, so it keeps the GENERAL pasteboard claimed
    // by a drag session nobody ends, and every later read of that board waits
    // for it. Measured: 0.2 s alone, 94 s for the next test, 932 s inside the full
    // bundle. The behaviour that matters — the card offers its capture's PNG bytes
    // and a real file, named in the app's idiom, written through its own encoder —
    // is proven by testTheDragOutCarriesImageDataAndAFileAnyAppCanTake below, which
    // starts no session and therefore costs nobody anything.

    /// The drag test's window, held past its test's lifetime on purpose — see
    /// the canary note inside the drag test.
    private static var dragTestWindowHold: NSWindow?

    /// The owner: "el drag de la card no funciona en todas las app porque
    /// por ejemplo probando en arrastrar la imagen desde la card hacia una web
    /// no hace nada". A file promise is what Finder and Mail read; a web page,
    /// or any app that only takes image data or a file, reads neither the
    /// promise nor anything else — so the drop landed as nothing. The card's
    /// drag item therefore carries the capture's own PNG bytes and a real file
    /// the receiver can open, both in the app's naming idiom.
    func testTheDragOutCarriesImageDataAndAFileAnyAppCanTake() throws {
        let card = view()
        _ = card.dragItem()
        let payload = try XCTUnwrap(
            card.lastDragPayload,
            "the card's drag item carries the shared payload"
        )

        let pasteboard = NSPasteboard(name: NSPasteboard.Name("stare-card-drag-data-test"))
        pasteboard.releaseGlobally()
        pasteboard.clearContents()
        pasteboard.writeObjects([payload])

        let expected = try XCTUnwrap(CaptureFile.data(for: card.shownImage, format: .png))
        XCTAssertEqual(
            pasteboard.data(forType: .png),
            expected,
            "the drag carries the capture's PNG bytes: what a browser or an image drop zone takes"
        )

        let dragged = try draggedFileURL(from: pasteboard)
        defer { try? FileManager.default.removeItem(at: dragged) }
        XCTAssertTrue(
            FileManager.default.fileExists(atPath: dragged.path),
            "the drag carries a real file, existing when the receiver takes it"
        )
        XCTAssertEqual(
            try Data(contentsOf: dragged),
            expected,
            "the dragged file is the app's own PNG encode of the capture"
        )
        XCTAssertEqual(dragged.pathExtension, "png")
        XCTAssertTrue(
            dragged.lastPathComponent.hasPrefix("Stare-"),
            "the dragged file names itself like the app's captures"
        )
    }

    /// A test that builds a drag item writes the drag's real file; the file
    /// goes away with the test instead of living out its hour in the scratch
    /// folder.
    private func removeDragFile(of payload: NSPasteboardItem?) {
        guard let string = payload?.string(forType: .fileURL),
            let url = URL(string: string)
        else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// The file URL a dragging pasteboard offers, in whichever shape AppKit
    /// stored it (the plist form of `public.file-url` is a URL string).
    private func draggedFileURL(from pasteboard: NSPasteboard) throws -> URL {
        let plist = try XCTUnwrap(pasteboard.propertyList(forType: .fileURL), "the drag carries a file URL")
        if let url = plist as? URL { return url }
        if let string = plist as? String {
            return try XCTUnwrap(URL(string: string), "the dragged file URL reads back as a URL")
        }
        return try XCTUnwrap(plist as? NSURL as URL?, "the dragged file URL reads back as a URL")
    }

    /// R19: the owner dragged a capture from the card into another app and
    /// "se esta abiendo el editor por defecto pero eso no deberia pasar, deberia
    /// hacer solo la accion de copiar". Measured cause (L-baseline): the press
    /// itself opened the editor — `mouseDown` ran `onOpen` before any movement
    /// existed to tell a click from a drag — and the drag began from the SAME
    /// press in `mouseDragged`. So the annotate click moves to the press's
    /// RELEASE: the press arms the open, a drag leaves with the PNG payload
    /// and cancels it, a plain press-and-release still opens exactly the same
    /// editor the v0.7 contract pinned. No real dragging session is begun here
    /// (the suite's measured poison: a live session claims the general
    /// pasteboard and stalls later reads); the
    /// starter seam is observed instead, the card's own drag item bound to it.
    func testADragOutOfTheCardCopiesAndNeverOpensTheEditor() throws {
        var opened = 0
        var dragBegan = 0
        let card = view(onOpen: { opened += 1 })
        let payloadBeforeThePress = card.lastDragPayload
        var starterSawAnItem = false
        card.dragSessionStarter = { item, _ in
            starterSawAnItem = item !== nil
            dragBegan += 1
            return nil
        }

        card.mouseDown(with: mouseEvent(.leftMouseDown, at: CGPoint(x: 20, y: 20)))
        card.mouseDragged(with: mouseEvent(.leftMouseDragged, at: CGPoint(x: 60, y: 60)))

        XCTAssertTrue(starterSawAnItem, "the drag from the same press leaves with the card's own drag item")
        XCTAssertEqual(dragBegan, 1, "the drag from the same press leaves as the card's PNG payload")
        let payloadAfterThePress = try XCTUnwrap(
            card.lastDragPayload,
            "the drag-out press built the card's payload — what the receiver gets"
        )
        XCTAssertTrue(
            payloadAfterThePress !== payloadBeforeThePress,
            "the payload carried out is the one the drag built"
        )
        XCTAssertEqual(opened, 0, "a drag-out press copies only: it must not open the editor")
        removeDragFile(of: payloadAfterThePress)
    }

    // MARK: - The cursor over the controls

    func testThePointerOverAControlStillReadsAsAnArrow() throws {
        let card = view()
        let copy = try XCTUnwrap(button(CaptureCardView.secondaryButtonIdentifier, in: card))
        XCTAssertTrue(
            card.bounds.contains(copy.frame),
            "the control lies inside the card's own tracking area, which owns the pointer there"
        )

        NSCursor.crosshair.set()
        card.cursorUpdate(with: NSEvent())
        XCTAssertEqual(NSCursor.current, NSCursor.arrow, "a cursor update over a control answers the arrow")
        card.mouseMoved(with: mouseEvent(
            .mouseMoved,
            at: CGPoint(x: copy.frame.midX, y: copy.frame.midY)
        ))
        XCTAssertEqual(NSCursor.current, NSCursor.arrow, "a move over a control answers the arrow")
        NSCursor.arrow.set()
    }
}
