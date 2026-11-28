import AppKit

import StareCore

/// One attached display joined to the id the picker's cards answer to.
/// `PickerDisplay` is the pure StareCore value the S2 decisions test with; the
/// app side reads `NSScreen.screens` and carries the pair, so a chosen card
/// names the exact `CGDirectDisplayID` `OverlayController.captureFullDisplay`
/// captures.
struct AttachedDisplay: Equatable {
    let displayID: CGDirectDisplayID
    let display: PickerDisplay
}

/// T3/S2 (capture-hotkeys): the multi-display capture picker. A borderless,
/// NON-ACTIVATING panel — the configuration Spotlight's HUD uses, which can
/// become key without activating Stare — so the app the user was in keeps its
/// focus and the capture never changes what the user is about to shoot beyond
/// what the drawing overlay already does. One `DisplayPickerCardView` per
/// display, one click on a card captures that display, `Esc` cancels with
/// nothing captured, nothing written, no history entry and no card.
///
/// THUMBNAIL DECISION: the delivered image is a FRESH full-resolution capture
/// taken at click time — never the bigger capture whose downscaled preview
/// the user saw. Reason: the preview is a photograph of a moment that is
/// already over. Between the panel opening and the user's click an unbounded
/// time passes in which windows move and content updates; a user who saw one
/// thing on a card must get the pixels that were on that display when they
/// clicked, not when the card was drawn — the preview is only the chooser's
/// map. The card's thumbnail is captured once at open, downscaled for
/// drawing, then thrown away. On click the picker closes FIRST — so it is
/// never in the captured pixels even if the own-window exclusion
/// (`ScreenContent.excludesOwnWindow`, which stays in force for every
/// capture) were out of the picture — and
/// `OverlayController.captureFullDisplay(displayID:)`, the one capture entry,
/// delivers that display at full resolution.
final class DisplayPickerWindow: NSPanel {
    init(contentFrame: NSRect) {
        super.init(
            // Absolute screen coordinates (bottom-left origin), as
            // NSWindow.init(contentRect:) takes them.
            contentRect: contentFrame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        level = .screenSaver
        collectionBehavior = [.fullScreenAuxiliary, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        animationBehavior = .none
        ignoresMouseEvents = false
    }

    override var canBecomeKey: Bool { true }

    /// Esc is the whole keyboard contract of this picker: nothing captured,
    /// nothing in history, the picker gone. `keyDown` routes it the same place
    /// every other route reaches — the controller's `cancel` — which is also
    /// the method the tests drive, because xctest cannot exercise a real
    /// window's responder chain (see the picker controller tests' note).
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            (contentView as? DisplayPickerContentView)?.controller.cancel()
        } else {
            super.keyDown(with: event)
        }
    }
}

/// The picker's content: one card per display over a translucent backdrop.
/// Card frames arrive absolute (host-screen coordinates); the content lives
/// on the panel's backing union of them.
final class DisplayPickerContentView: NSView {
    let controller: DisplayPickerController

    init(controller: DisplayPickerController, frame: NSRect) {
        self.controller = controller
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.25).cgColor
        layer?.cornerRadius = 14
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}

/// One card: the thumbnail of its display with the display's name on a strip
/// at its base. The card keeps the display's own aspect ratio, so the
/// captured full image fills it exactly; a failed thumbnail renders as a dim
/// fill, and the card still captures when clicked.
final class DisplayPickerCardView: NSView {
    private let controller: DisplayPickerController
    private let displayID: CGDirectDisplayID
    private var isHovering = false {
        didSet { needsDisplay = true }
    }

    init(
        frame: NSRect, displayID: CGDirectDisplayID, title: String,
        thumbnail: CGImage?, controller: DisplayPickerController
    ) {
        self.displayID = displayID
        self.controller = controller
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 10

        if let thumbnail {
            let imageView = NSImageView(frame: bounds)
            imageView.autoresizingMask = [.width, .height]
            imageView.image = NSImage(
                cgImage: thumbnail,
                size: NSSize(width: thumbnail.width, height: thumbnail.height))
            imageView.imageScaling = .scaleProportionallyUpOrDown
            imageView.wantsLayer = true
            imageView.layer?.cornerRadius = 9
            imageView.layer?.masksToBounds = true
            addSubview(imageView)
        }

        let label = NSTextField(labelWithString: title)
        label.frame = CGRect(x: 6, y: 6, width: bounds.width - 12, height: 20)
        label.font = .systemFont(ofSize: 12, weight: .medium)
        label.alignment = .center
        label.textColor = .white
        label.wantsLayer = true
        label.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.65).cgColor
        label.layer?.cornerRadius = 4
        addSubview(label)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func mouseEntered(with event: NSEvent) { isHovering = true }
    override func mouseExited(with event: NSEvent) { isHovering = false }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeInKeyWindow],
            owner: self))
    }

    override func draw(_ dirtyRect: NSRect) {
        // Base fill so a nil thumbnail is still a card the user can aim at;
        // the ring marks the card the click will take.
        NSColor.black.withAlphaComponent(isHovering ? 0.85 : 0.55).setFill()
        dirtyRect.fill()
        if isHovering {
            NSColor.controlAccentColor.setStroke()
            let ring = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 9, yRadius: 9)
            ring.lineWidth = 2
            ring.stroke()
        }
    }

    /// The card's one job: the click routes to the controller's choose path —
    /// the SAME method the tests drive — which closes the picker before the
    /// capture entry runs.
    override func mouseDown(with event: NSEvent) {
        controller.choose(displayID: displayID)
    }
}

/// T3/S2 (see `DisplayPickerWindow` for the thumbnail decision and the
/// closing-before-delivery rule). The controller owns the panel and its
/// cards; the OverlayController installs the two outcomes at open time, so
/// this class knows nothing about delivery: `choose` closes and hands the
/// display id back, `cancel` closes and hands an empty result back.
final class DisplayPickerController {
    private let panel: DisplayPickerWindow
    private var contentView: DisplayPickerContentView!
    private var cards: [CGDirectDisplayID: DisplayPickerCardView] = [:]

    var onSelect: (CGDirectDisplayID) -> Void
    var onCancel: () -> Void

    private(set) var isShowing = false
    private(set) var isClosed = false

    /// The panels' backing frame, for the window-clipping probe the tests make.
    private(set) var contentFrame: NSRect
    private(set) var cardFrames: [CGRect]
    private let titles: [String]
    private let thumbnails: [CGImage?]
    private let displayIDs: [CGDirectDisplayID]

    init(
        cardFrames: [CGRect],
        displayIDs: [CGDirectDisplayID],
        titles: [String],
        thumbnails: [CGImage?],
        onSelect: @escaping (CGDirectDisplayID) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.cardFrames = cardFrames
        self.displayIDs = displayIDs
        self.titles = titles
        self.thumbnails = thumbnails
        self.onSelect = onSelect
        self.onCancel = onCancel

        // The panel backs the cards plus a soft padding margin; card frames
        // arrive absolute, so the content view lives at the panel's origin
        // and every card converts into the panel's own coordinates at show.
        let union = cardFrames.reduce(CGRect.null) { $0.union($1) }
        let padding: CGFloat = 20
        contentFrame = union.insetBy(dx: -padding, dy: -padding)
        panel = DisplayPickerWindow(contentFrame: contentFrame)
        contentView = DisplayPickerContentView(
            controller: self,
            frame: NSRect(origin: .zero, size: contentFrame.size))
    }

    func show() {
        guard contentView.superview == nil else { return }
        for (index, frame) in cardFrames.enumerated() {
            let card = DisplayPickerCardView(
                frame: frame.offsetBy(dx: -contentFrame.origin.x, dy: -contentFrame.origin.y),
                displayID: displayIDs[index],
                title: titles[index],
                thumbnail: thumbnails[index],
                controller: self)
            contentView.addSubview(card)
            cards[displayIDs[index]] = card
        }
        panel.contentView = contentView
        isShowing = true
        isClosed = false
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(contentView)
    }

    /// The click path — and the test path. Closes the picker FIRST, so the
    /// fresh capture the selection runs never sees this picker, then hands
    /// the display id to the capture seam. The same closing rule holds when
    /// the capture is later refused by the "already showing" rule (R3-001):
    /// the click said what it wanted, the refusal is surfaced, and no picker
    /// is ever left floating over a live surface — its controller reference
    /// was dropped with the close, so no stale pointer survives either.
    func choose(displayID: CGDirectDisplayID) {
        guard !isClosed else { return }
        close()
        onSelect(displayID)
    }

    /// The `Esc` path — and the test path. A clean cancel: nothing captured,
    /// no clipboard touch, no history entry, no card; the picker is gone.
    func cancel() {
        guard !isClosed else { return }
        close()
        onCancel()
    }

    func close() {
        isShowing = false
        isClosed = true
        panel.orderOut(nil)
    }

    /// Test surface: the card a user would click through.
    func card(for displayID: CGDirectDisplayID) -> DisplayPickerCardView? {
        cards[displayID]
    }
}
