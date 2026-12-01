import AppKit
import StareCore

/// A capture, shown as a card in the corner. At rest the card is the picture
/// and nothing else; with the pointer over it a dark layer brings up the
/// commands — one labelled primary action in the centre and four corner
/// controls: close, pin to screen, keep open and the secondary action. The
/// click on the picture opens the editor, and the capture can be dragged out
/// as a file promise (C3/S4).
final class CaptureCard: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    private let cardView: CaptureCardView

    /// S1, now the lock: a card kept open stops counting for the stack's cap
    /// and ignores its dismiss timer, so it stays until the user closes it.
    var isKeptOpen: Bool {
        get { cardView.isKeptOpen }
        set { cardView.isKeptOpen = newValue }
    }

    init(
        image: CGImage,
        onOpen: @escaping (CGImage) -> Void,
        onDismiss: @escaping () -> Void,
        onPinToScreen: @escaping (CGImage, NSScreen?) -> Void,
        onCopy: @escaping (CGImage) -> Void,
        onDownload: @escaping (CGImage) -> Void,
        delivery: CaptureCardDelivery = .clipboard,
        onShowInFinder: @escaping (URL) -> Void = { _ in }
    ) {
        let size = CaptureCardView.preferredSize(for: image)
        let view = CaptureCardView(
            image: image,
            onOpen: { onOpen(image) },
            onClose: {
                onDismiss()
            },
            onCopy: { onCopy(image) },
            onDownload: { onDownload(image) },
            delivery: delivery,
            onShowInFinder: onShowInFinder
        )
        // The lock only flips the card's own state: it never floats the image.
        // The image leaves the card only through Pin to screen, whose road
        // carries it and the card's own screen.
        cardView = view
        super.init(
            contentRect: CGRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        // The card TAKES the pointer's moves (B9): a non-activating panel does
        // not get them by default, so a move over a card was delivered to the
        // canvas underneath, which re-asserted its tool cursor. Dropping that
        // move from a monitor never won on the board, because the canvas also
        // re-asserts outside the monitored path. Taking the moves is the other
        // direction: the canvas never hears about a move over the card at all.
        acceptsMouseMovedEvents = true

        // Above the drawing layer and the palettes: a capture card is a result
        // the user asked for, so nothing Stare draws may cover it (S1).
        level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 2)
        collectionBehavior = [.fullScreenAuxiliary, .stationary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        becomesKeyOnlyIfNeeded = true

        contentView = view
        setContentSize(size)

        // Wired after `super.init`: the closure reads the card's own screen, so
        // it cannot exist before the panel does. Pin to screen hands the
        // picture to the shared coordinator — the screen is read here, before
        // the card goes — and then takes the card down. R13: a card kept open
        // does not go down until the user closes it, so it survives the press
        // while the image still floats.
        view.onPinToScreen = { [weak self] in
            guard let self else { return }
            onPinToScreen(image, self.screen)
            guard !cardView.isKeptOpen else { return }
            onDismiss()
        }
    }
}

/// What the card's labelled button and its secondary corner control offer.
/// One case per thing the user can ask for, so the title, the symbol and the
/// spoken label of an action can never drift apart between the two places.
enum CaptureCardAction: Equatable {
    case save
    case copy
    case copyAgain
    case showInFinder

    /// The words on the labelled button.
    var title: String {
        switch self {
        case .save: return "Save"
        case .copy: return "Copy"
        case .copyAgain: return "Copy again"
        case .showInFinder: return "Show in Finder"
        }
    }

    var symbol: String {
        switch self {
        case .save: return "square.and.arrow.down"
        case .copy, .copyAgain: return "doc.on.doc"
        case .showInFinder: return "folder"
        }
    }

    /// The tooltip and the accessibility label.
    var label: String {
        switch self {
        case .save: return "Save the capture to a file"
        case .copy: return "Copy the capture to the clipboard"
        case .copyAgain: return "Copy the capture to the clipboard again"
        case .showInFinder: return "Show the saved capture in Finder"
        }
    }
}

/// What a capture's delivery already did, read by the card so it offers what
/// is left: the labelled button names the step the capture has not taken yet,
/// and Show in Finder only exists where a file was written.
struct CaptureCardDelivery: Equatable {
    /// The delivery put the capture on the clipboard.
    var copied: Bool
    /// The file the delivery wrote, if it wrote one.
    var savedFile: URL?

    /// The clipboard destination's delivery: copied, nothing written.
    static let clipboard = CaptureCardDelivery(copied: true, savedFile: nil)

    /// Not saved: Save. Saved but not copied: Copy. Both done: the file leads.
    var primaryAction: CaptureCardAction {
        guard savedFile != nil else { return .save }
        return copied ? .showInFinder : .copy
    }

    /// The corner companion of the primary action.
    var secondaryAction: CaptureCardAction {
        guard savedFile != nil else { return copied ? .copyAgain : .copy }
        return copied ? .copyAgain : .showInFinder
    }
}

/// The card's surface: the picture, and over it the hover layer that carries
/// the commands. The whole card is a drag source for dragging into another
/// app as a file promise, and the click on the picture is the annotate entry.
final class CaptureCardView: NSView, NSDraggingSource {
    /// S1: the card shrank. It used to cap the thumbnail at 260×170 with an 8 pt
    /// backdrop, which made a small result look like a window; 190×126 keeps the
    /// capture readable and the card a card.
    static let thumbnailMaxSize = CGSize(width: 190, height: 126)
    /// Inset the corner controls keep from the card's edges, in points.
    static let plateInset: CGFloat = 5
    /// A small capture never makes the card narrower (or shorter) than this:
    /// the corner controls, the labelled button between them and the gaps
    /// around it still need their room.
    static let minimumContentWidth: CGFloat = 132
    static let minimumContentHeight: CGFloat = 82
    /// The least air the labelled button and the hint keep from the corner
    /// controls, so no two click areas ever touch.
    static let controlGap: CGFloat = 2
    /// What the hover layer says about the two gestures that have no button.
    static let hintText = "Click to edit · drag to share"
    /// How long the hover layer takes to come and go.
    static let hoverFadeDuration: TimeInterval = 0.16

    /// The card's commands, each with its own identifier. The primary and the
    /// secondary buttons keep their identifiers whatever action they carry.
    static let closeButtonIdentifier = "captureCard.close"
    static let pinToScreenButtonIdentifier = "captureCard.pinToScreen"
    static let keepButtonIdentifier = "captureCard.keep"
    static let primaryButtonIdentifier = "captureCard.primary"
    static let secondaryButtonIdentifier = "captureCard.secondary"
    static let hintIdentifier = "captureCard.hint"

    /// The tooltips the lock speaks in each of its states.
    static let keepOpenLabel = "Keep the card open"
    static let letCloseLabel = "Let the card close by itself"

    // The borders (C3/S4), where they were drawn: both strokes lived in
    // `draw(_:)` below. The card's un-pinned BLACK border was not a stroke at
    // all — it was the dark plate itself, `CGColor(gray: 0.08, alpha: 0.92)`
    // filling the card inset by 1 pt behind a thumbnail inset 6 pt further,
    // so the card read as a capture inside a black frame; it is gone with the
    // plate. The PINNED border was a 2 pt stroke of
    // `CGColor(red: 0.36, green: 0.66, blue: 1, alpha: 0.95)`; the owner asked
    // it subtler, so it is now 1 pt at alpha 0.45, same hue.
    static let pinBorderWidth: CGFloat = 1
    static let pinBorderColor = CGColor(red: 0.36, green: 0.66, blue: 1, alpha: 0.45)

    static let dismissDelay: TimeInterval = 5
    static let hoverDismissDelay: TimeInterval = 3

    private let image: CGImage
    /// The picture the card shows, read by the tests (S3): the promised file,
    /// the pasteboard write and the saved file all carry THESE pixels, not a
    /// rendition of them.
    var shownImage: CGImage { image }
    private let onOpen: () -> Void
    private let onClose: () -> Void
    private let onCopy: () -> Void
    private let onDownload: () -> Void
    private let onShowInFinder: (URL) -> Void
    /// The file the delivery wrote, which Show in Finder reveals; nil when
    /// the capture only went to the clipboard.
    let savedFile: URL?
    /// The card's drag payload, from the shared StareCore promise source
    /// (T13): the card and the history rows promise the same file through the
    /// one writer — the card's own tests still read the promise out of it.
    let dragSource: CaptureFileDragSource
    /// What the labelled button and the secondary corner control do.
    let primaryAction: CaptureCardAction
    let secondaryAction: CaptureCardAction
    private let hoverLayer = CaptureCardHoverLayer()
    private let closeButton: CaptureCardControlButton
    private let pinToScreenButton: CaptureCardControlButton
    private let keepButton: CaptureCardControlButton
    private let secondaryButton: CaptureCardControlButton
    private let primaryButton: CaptureCardPrimaryButton
    private let hintLabel: NSTextField
    private var dismissTimer: Timer?
    private var hasBeenHovered = false
    private var isHovered = false

    /// Whether the hover layer is up (or on its way up). Read by the tests,
    /// since the layer's alpha animates.
    private(set) var areControlsShown = false

    /// S1, now the lock: kept open means the timer never takes the card away
    /// and the cap never closes it. The lock's symbol and the border follow.
    var isKeptOpen = false {
        didSet {
            guard isKeptOpen != oldValue else { return }
            keepButton.isActive = isKeptOpen
            keepButton.show(
                symbol: isKeptOpen ? "lock.fill" : "lock.open",
                label: isKeptOpen ? Self.letCloseLabel : Self.keepOpenLabel
            )
            needsDisplay = true
            rescheduleDismiss()
            Diag.log("card keptOpen=\(isKeptOpen)")
        }
    }

    /// When the card may take itself away, and for how long: kept open never,
    /// hover never, and a card the pointer has left gets the shorter grace. A
    /// pure policy so the timer and its tests read the same rule.
    static func autoDismissDelay(
        isKeptOpen: Bool,
        isHovered: Bool,
        hasBeenHovered: Bool
    ) -> TimeInterval? {
        if isKeptOpen || isHovered { return nil }
        return hasBeenHovered ? hoverDismissDelay : dismissDelay
    }

    static func preferredSize(for image: CGImage) -> CGSize {
        let imageSize = CGSize(width: image.width, height: image.height)
        let scale = min(
            thumbnailMaxSize.width / imageSize.width,
            thumbnailMaxSize.height / imageSize.height,
            1
        )
        let thumbnail = CGSize(
            width: (imageSize.width * scale).rounded(),
            height: (imageSize.height * scale).rounded()
        )
        // The card IS the picture, so nothing is added around the thumbnail
        // any more: the plate is the thumbnail itself, widened only far enough
        // for the controls to keep their click areas (C3/S4).
        return CGSize(
            width: max(thumbnail.width, minimumContentWidth),
            height: max(thumbnail.height, minimumContentHeight)
        )
    }

    init(
        image: CGImage,
        onOpen: @escaping () -> Void,
        onClose: @escaping () -> Void,
        onCopy: @escaping () -> Void = {},
        onDownload: @escaping () -> Void = {},
        delivery: CaptureCardDelivery = .clipboard,
        onShowInFinder: @escaping (URL) -> Void = { _ in }
    ) {
        let dragSource = CaptureFileDragSource(image: image)
        self.image = image
        self.dragSource = dragSource
        self.onOpen = onOpen
        self.onClose = onClose
        self.onCopy = onCopy
        self.onDownload = onDownload
        self.onShowInFinder = onShowInFinder
        savedFile = delivery.savedFile
        primaryAction = delivery.primaryAction
        secondaryAction = delivery.secondaryAction
        closeButton = CaptureCardControlButton(
            symbol: "xmark",
            accessibilityLabel: "Close the card",
            identifier: Self.closeButtonIdentifier
        )
        pinToScreenButton = CaptureCardControlButton(
            symbol: "pin",
            accessibilityLabel: "Pin the capture to the screen",
            identifier: Self.pinToScreenButtonIdentifier
        )
        keepButton = CaptureCardControlButton(
            symbol: "lock.open",
            accessibilityLabel: Self.keepOpenLabel,
            identifier: Self.keepButtonIdentifier
        )
        secondaryButton = CaptureCardControlButton(
            symbol: secondaryAction.symbol,
            accessibilityLabel: secondaryAction.label,
            identifier: Self.secondaryButtonIdentifier
        )
        primaryButton = CaptureCardPrimaryButton(
            action: primaryAction,
            identifier: Self.primaryButtonIdentifier
        )
        hintLabel = NSTextField(labelWithString: Self.hintText)
        super.init(frame: CGRect(origin: .zero, size: Self.preferredSize(for: image)))
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.masksToBounds = true

        hintLabel.font = .systemFont(ofSize: 9, weight: .medium)
        hintLabel.textColor = NSColor(white: 1, alpha: 0.72)
        hintLabel.alignment = .center
        hintLabel.identifier = NSUserInterfaceItemIdentifier(Self.hintIdentifier)
        hoverLayer.addSubview(hintLabel)

        // Every command answers through the closure the card was created with —
        // the same path the app's own delivery answers — so each one still
        // arrives by its existing road: the pasteboard write, the capture-file
        // write, the shared pin coordinator and the one dismiss path.
        for (button, action) in [
            (closeButton, #selector(closeTapped)),
            (pinToScreenButton, #selector(pinToScreenTapped)),
            (keepButton, #selector(toggleKeep)),
            (secondaryButton, #selector(secondaryTapped)),
            (primaryButton, #selector(primaryTapped))
        ] as [(NSButton, Selector)] {
            button.target = self
            button.action = action
            hoverLayer.addSubview(button)
        }
        hoverLayer.alphaValue = 0
        addSubview(hoverLayer)

        // R19: the drag road production takes — a real dragging session. A
        // var set here, not a let, because the tests exchange it for a
        // witness: a live session begun in xctest claims the general
        // pasteboard for a promise nobody will ever request, and every later
        // read of that board waits for it (the measured poison noted on the
        // drag tests).
        dragSessionStarter = { [weak self] item, event in
            guard let self else { return nil }
            return self.beginDraggingSession(with: [item], event: event, source: self)
        }

        rescheduleDismiss()
        Diag.log("card shown \(image.width)x\(image.height)")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("CaptureCardView is created in code only")
    }

    override var isFlipped: Bool { true }

    // MARK: - Controls

    /// The corners hold the four small controls — close top-left, pin to screen
    /// top-right where the card's pin always sat, the lock bottom-left and the
    /// secondary action bottom-right — and the labelled primary action sits in
    /// the centre. The hint runs along the bottom between the two lower
    /// corners, and steps aside when a narrow card has no room for it.
    override func layout() {
        super.layout()
        hoverLayer.frame = bounds
        let side = CaptureCardControlButton.side
        let inset = Self.plateInset
        let gap = Self.controlGap
        let right = bounds.width - inset - side
        let bottom = bounds.height - inset - side

        closeButton.frame = CGRect(x: inset, y: inset, width: side, height: side)
        pinToScreenButton.frame = CGRect(x: right, y: inset, width: side, height: side)
        keepButton.frame = CGRect(x: inset, y: bottom, width: side, height: side)
        secondaryButton.frame = CGRect(x: right, y: bottom, width: side, height: side)

        let height = CaptureCardPrimaryButton.height
        let width = min(primaryButton.preferredWidth, bounds.width - 2 * inset)
        primaryButton.frame = CGRect(
            x: ((bounds.width - width) / 2).rounded(),
            y: ((bounds.height - height) / 2).rounded(),
            width: width,
            height: height
        )

        let hint = hintLabel.fittingSize
        let room = bounds.width - 2 * (inset + side + 2 * gap)
        hintLabel.isHidden = hint.width > room
        hintLabel.frame = CGRect(
            x: ((bounds.width - hint.width) / 2).rounded(),
            y: (bottom + (side - hint.height) / 2).rounded(),
            width: hint.width,
            height: hint.height
        )
    }

    /// Pin to screen's own road: the card hands the picture over and the panel
    /// takes the card away unless it is kept open.
    var onPinToScreen: (() -> Void)?

    @objc private func toggleKeep() {
        isKeptOpen.toggle()
    }

    @objc private func pinToScreenTapped() {
        dismissTimer?.invalidate()
        dismissTimer = nil
        onPinToScreen?()
    }

    @objc private func closeTapped() {
        dismissTimer?.invalidate()
        dismissTimer = nil
        onClose()
    }

    @objc private func primaryTapped() {
        perform(primaryAction)
    }

    @objc private func secondaryTapped() {
        perform(secondaryAction)
    }

    /// Each action hands the picture to the path the card was created with —
    /// the controller's pasteboard write or its file write. The card itself
    /// commits nothing: the capture was already delivered before the card
    /// existed.
    private func perform(_ action: CaptureCardAction) {
        dismissTimer?.invalidate()
        switch action {
        case .save:
            onDownload()
        case .copy, .copyAgain:
            onCopy()
        case .showInFinder:
            guard let savedFile else { return }
            onShowInFinder(savedFile)
        }
    }

    // MARK: - Hover

    /// The card is a result you click, not a canvas: the pointer over it is the
    /// arrow even while the overlay or the board holds a crosshair, which is a
    /// global `NSCursor.set()` the card's own tracking area has to answer.
    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .arrow)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner === self { removeTrackingArea(area) }
        addTrackingArea(
            NSTrackingArea(
                rect: bounds,
                options: [.cursorUpdate, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                owner: self,
                userInfo: nil
            )
        )
    }

    override func cursorUpdate(with event: NSEvent) {
        NSCursor.arrow.set()
    }

    /// The card answers the pointer's own moves too, now that it takes them
    /// (B9): the canvas re-asserts its tool cursor outside the cursor-rect path,
    /// and a card that only answers `cursorUpdate` lets the crosshair come back
    /// on the next move.
    override func mouseMoved(with event: NSEvent) {
        NSCursor.arrow.set()
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        hasBeenHovered = true
        showControls(true)
        rescheduleDismiss()
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        showControls(false)
        rescheduleDismiss()
    }

    /// Brings the hover layer up or takes it down, with a short fade unless
    /// the user asked the system to reduce motion.
    private func showControls(_ shown: Bool) {
        areControlsShown = shown
        let alpha: CGFloat = shown ? 1 : 0
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            hoverLayer.alphaValue = alpha
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.hoverFadeDuration
            hoverLayer.animator().alphaValue = alpha
        }
    }

    /// Arms the dismiss timer from `autoDismissDelay`, which owns the policy:
    /// kept-open and hovered cards get no timer at all.
    private func rescheduleDismiss() {
        dismissTimer?.invalidate()
        dismissTimer = nil
        guard let delay = Self.autoDismissDelay(
            isKeptOpen: isKeptOpen,
            isHovered: isHovered,
            hasBeenHovered: hasBeenHovered
        ) else { return }
        dismissTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            guard let self, !self.isHovered, !self.isKeptOpen else { return }
            self.onClose()
        }
    }
    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }

        // C3/S4: the black border is GONE — the dark plate fill this view
        // painted behind the 6 pt inset thumbnail was the black border the
        // owner asked out, so nothing is laid under the picture any more. The
        // card IS the capture, clipped to the plate's own rounding.
        let plate = CGPath(
            roundedRect: bounds,
            cornerWidth: 10,
            cornerHeight: 10,
            transform: nil
        )
        context.saveGState()
        context.addPath(plate)
        context.clip()
        // The image comes top-down; this view is flipped, so flip it back.
        context.translateBy(x: 0, y: bounds.midY)
        context.scaleBy(x: 1, y: -1)
        context.translateBy(x: 0, y: -bounds.midY)
        context.draw(image, in: bounds)
        context.restoreGState()

        // A card kept open says so on the card itself, not only on the lock —
        // and subtly (C3/S4): 1 pt at alpha 0.45. The stroke path is inset half
        // a width so the whole line sits inside the layer's own rounded clip.
        if isKeptOpen {
            let half = Self.pinBorderWidth / 2
            let border = CGPath(
                roundedRect: bounds.insetBy(dx: half, dy: half),
                cornerWidth: 10,
                cornerHeight: 10,
                transform: nil
            )
            context.setStrokeColor(Self.pinBorderColor)
            context.setLineWidth(Self.pinBorderWidth)
            context.addPath(border)
            context.strokePath()
        }
    }

    // MARK: - Actions

    /// Whether this press is still armed as the annotate entry. R19: the
    /// press ARMS the open and the release delivers it — the measured cause
    /// of the owner's report ("al copiar... se esta abiendo el editor por
    /// defecto pero eso no deberia pasar") was `mouseDown` running `onOpen`
    /// outright, before any movement existed to tell a click from the drag
    /// the SAME press begins — so the drag lands in `mouseDragged`, which
    /// disarms the entry and leaves as the file promise, while a plain
    /// press-and-release still opens exactly the editor the v0.7 contract
    /// pinned for the click on the picture.
    private var isAnnotateClickPending = false

    override func mouseDown(with event: NSEvent) {
        // The click on the picture IS the annotate entry (C3/S4). The press
        // does not speak yet: it arms the click (R19 above).
        dismissTimer?.invalidate()
        isAnnotateClickPending = true
    }

    override func mouseUp(with event: NSEvent) {
        guard isAnnotateClickPending else { return }
        isAnnotateClickPending = false
        onOpen()
    }

    /// Read by the tests (S3): the drag session the last drag-off began, so
    /// the payload the card PROMISES can be asserted without a receiver
    /// taking it, and the receiving app's contract is pinned in test conditions.
    private(set) var lastDragSession: NSDraggingSession?

    /// Read by the tests (S3), beside `lastDragSession`: the promise provider
    /// the last drag-out built — the card's own file promise — so the promised
    /// name and its bytes are asserted without a receiver taking them.
    private(set) var lastPromiseProvider: NSFilePromiseProvider?

    /// R19: the road the card's drag-out takes (see init for why it is a var
    /// the tests swap).
    var dragSessionStarter: (_ item: NSDraggingItem, _ event: NSEvent) -> NSDraggingSession? = { _, _ in nil }

    override func mouseDragged(with event: NSEvent) {
        // R19: the drag-out press and the annotate click are two different
        // gestures — the drag disarms the armed open and leaves as the card's
        // file promise: copying only, nothing opens.
        isAnnotateClickPending = false
        let item = dragItem()
        lastDragSession = dragSessionStarter(item, event)
        Diag.log("card dragged out as a file promise")
    }

    /// The drag item the card drags out (S3, now through the shared StareCore
    /// promise source of T13): a FILE promise of the capture in PNG — the
    /// file drag other apps accept — built by the one writer the history
    /// rows use too. The bytes stay unwritten until the receiver actually
    /// takes the promise; the promise's file name follows the app's own
    /// default naming idiom ("Stare-<date>-at-<time>.png").
    func dragItem() -> NSDraggingItem {
        let provider = dragSource.promiseProvider()
        lastPromiseProvider = provider
        let visual = NSImage(cgImage: image, size: bounds.size)
        let item = NSDraggingItem(pasteboardWriter: provider)
        item.setDraggingFrame(bounds, contents: visual)
        return item
    }

    func draggingSession(
        _ session: NSDraggingSession,
        sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation {
        .copy
    }
}

/// The dark layer the commands ride on. It answers no click of its own: a
/// press anywhere but on a button falls through to the card, so the click on
/// the picture still opens the editor and the drag still leaves from it.
final class CaptureCardHoverLayer: NSView {
    private let scrim = CAGradientLayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        scrim.colors = [
            NSColor(srgbRed: 0.03, green: 0.04, blue: 0.05, alpha: 0.55).cgColor,
            NSColor(srgbRed: 0.03, green: 0.04, blue: 0.05, alpha: 0.25).cgColor,
            NSColor(srgbRed: 0.03, green: 0.04, blue: 0.05, alpha: 0.6).cgColor
        ]
        scrim.locations = [0, 0.4, 1]
        layer?.addSublayer(scrim)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("CaptureCardHoverLayer is created in code only")
    }

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        scrim.frame = bounds
        CATransaction.commit()
    }

    /// Only the buttons take the pointer: the layer itself and the hint hand
    /// the press to the card underneath.
    override func hitTest(_ point: NSPoint) -> NSView? {
        var view = super.hitTest(point)
        while let current = view, current !== self {
            if current is NSButton { return current }
            view = current.superview
        }
        return nil
    }
}

/// One of the card's corner controls: a template symbol on a dark disc, so it
/// reads over any capture without a bezel that would make the card a window.
/// The lock shows its active state in the accent colour.
final class CaptureCardControlButton: NSButton {
    static let side: CGFloat = 20

    private static let restColor = NSColor(srgbRed: 0.12, green: 0.13, blue: 0.15, alpha: 0.8)
    private static let hoverColor = NSColor(srgbRed: 0.24, green: 0.25, blue: 0.29, alpha: 0.95)
    static let activeColor = NSColor(srgbRed: 0.35, green: 0.66, blue: 1, alpha: 1)
    private static let activeGlyph = NSColor(srgbRed: 0.04, green: 0.07, blue: 0.13, alpha: 1)

    /// The lock's on state: the disc takes the accent and the glyph goes dark.
    var isActive = false {
        didSet { refreshAppearance() }
    }

    private var isPointerInside = false

    init(
        symbol: String,
        accessibilityLabel: String,
        identifier: String
    ) {
        super.init(frame: CGRect(x: 0, y: 0, width: Self.side, height: Self.side))
        imagePosition = .imageOnly
        isBordered = false
        bezelStyle = .shadowlessSquare
        self.identifier = NSUserInterfaceItemIdentifier(identifier)
        wantsLayer = true
        layer?.cornerRadius = Self.side / 2
        layer?.borderWidth = 0.5
        layer?.borderColor = NSColor(white: 1, alpha: 0.2).cgColor
        show(symbol: symbol, label: accessibilityLabel)
        refreshAppearance()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("CaptureCardControlButton is created in code only")
    }

    /// Changes what the control shows and says, keeping its place and target.
    func show(symbol: String, label: String) {
        image = Self.symbol(symbol)
        toolTip = label
        setAccessibilityLabel(label)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner === self { removeTrackingArea(area) }
        addTrackingArea(
            NSTrackingArea(
                rect: bounds,
                options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                owner: self,
                userInfo: nil
            )
        )
    }

    override func mouseEntered(with event: NSEvent) {
        isPointerInside = true
        refreshAppearance()
    }

    override func mouseExited(with event: NSEvent) {
        isPointerInside = false
        refreshAppearance()
    }

    private func refreshAppearance() {
        let fill = isActive ? Self.activeColor : (isPointerInside ? Self.hoverColor : Self.restColor)
        layer?.backgroundColor = fill.cgColor
        contentTintColor = isActive ? Self.activeGlyph : .white
    }

    private static func symbol(_ name: String) -> NSImage? {
        let configuration = NSImage.SymbolConfiguration(pointSize: 9, weight: .bold)
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration)
    }
}

/// The card's labelled button: a light pill in the centre of the hover layer
/// that names the one thing the capture has not done yet.
final class CaptureCardPrimaryButton: NSButton {
    static let height: CGFloat = 24
    static let horizontalPadding: CGFloat = 10
    private static let font = NSFont.systemFont(ofSize: 11, weight: .semibold)
    private static let ink = NSColor(srgbRed: 0.07, green: 0.07, blue: 0.08, alpha: 1)

    init(action: CaptureCardAction, identifier: String) {
        super.init(frame: CGRect(x: 0, y: 0, width: 60, height: Self.height))
        isBordered = false
        bezelStyle = .shadowlessSquare
        imagePosition = .imageLeading
        imageHugsTitle = true
        contentTintColor = Self.ink
        (cell as? NSButtonCell)?.lineBreakMode = .byTruncatingTail
        self.identifier = NSUserInterfaceItemIdentifier(identifier)
        wantsLayer = true
        layer?.cornerRadius = Self.height / 2
        layer?.backgroundColor = NSColor(white: 1, alpha: 0.92).cgColor
        show(action)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("CaptureCardPrimaryButton is created in code only")
    }

    /// Puts an action's symbol, words and spoken label on the pill.
    func show(_ action: CaptureCardAction) {
        let configuration = NSImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
        image = NSImage(systemSymbolName: action.symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration)
        attributedTitle = NSAttributedString(
            string: action.title,
            attributes: [.font: Self.font, .foregroundColor: Self.ink]
        )
        toolTip = action.label
        setAccessibilityLabel(action.label)
        invalidateIntrinsicContentSize()
    }

    /// The pill's natural width: its symbol and words plus the padding on
    /// both sides. The card narrows it when it has less room than this.
    var preferredWidth: CGFloat {
        (intrinsicContentSize.width + 2 * Self.horizontalPadding).rounded(.up)
    }
}

/// Where the cards stand on a display: the pure part of the controller, so the
/// stacking rule is pinned without a window.
enum CaptureCardLayout {
    /// Gap the stack keeps from the visible frame's corner.
    static let margin: CGFloat = 20
    /// Gap between stacked cards.
    static let gap: CGFloat = 10

    /// The origin for a card of `cardSize` in the bottom-right corner of
    /// `visibleFrame`, above `stackedHeight` points of cards already stacked
    /// there. The stack is packed: cards kept open keep their slot in it (they only
    /// stop counting for the cap and never dismiss themselves), so a card that
    /// outlives the ones under it drops into the free slot instead of hanging
    /// where the stack had grown to (S1, owner's second pass).
    static func nextOrigin(
        visibleFrame: CGRect,
        cardSize: CGSize,
        stackedHeight: CGFloat
    ) -> CGPoint {
        CGPoint(
            x: (visibleFrame.maxX - cardSize.width - margin).rounded(),
            y: (visibleFrame.minY + margin + stackedHeight).rounded()
        )
    }
}

/// Keeps capture cards stacked in the corner of the display they came from, and
/// keeps every one kept open exactly where it is (S1).
final class CaptureCardController {
    var onOpen: ((CGImage) -> Void)?
    /// Pin to screen's path — the same image and the card's screen. It is the
    /// ONLY road from a card to a floating image: the lock keeps the card and
    /// never reaches the pin coordinator.
    var onPinToScreen: ((CGImage, NSScreen?) -> Void)?
    /// The card's copy and download (C3/S4, B5/S2), routing through the
    /// overlay: the pasteboard write and the file write the capture tail
    /// itself owns. The card never re-commits — these paths never touch the
    /// histories, whose entries were written when the capture was delivered.
    var onCopy: ((CGImage) -> Void)?
    var onDownload: ((CGImage) -> Void)?
    /// Show in Finder's road: reveals the file a delivery wrote.
    var onShowInFinder: ((URL) -> Void)?

    /// S1: the cap counts the cards that may still go away by themselves. A
    /// card kept open never counts and is never closed, so locking one is a way
    /// to keep a result on screen while more captures arrive.
    static let maximumUnpinnedCards = 4

    private(set) var cards: [CaptureCard] = []
    /// Read by tests, which close the cards they open.
    var openCards: [CaptureCard] { cards }

    /// The cards on screen, in screen coordinates: the overlay's cursor path
    /// consults them so a card keeps the arrow while the drawing layer holds a
    /// crosshair over the rest of the display (B9).
    var visibleCardFrames: [CGRect] { cards.filter(\.isVisible).map(\.frame) }

    /// Shows one capture's card. `delivery` says what the capture tail already
    /// did with it, which decides the card's primary and secondary actions.
    func show(_ image: CGImage, on screen: NSScreen?, delivery: CaptureCardDelivery = .clipboard) {
        var card: CaptureCard!
        card = CaptureCard(
            image: image,
            onOpen: { [weak self] image in self?.onOpen?(image) },
            onDismiss: { [weak self] in self?.dismiss(card) },
            onPinToScreen: { [weak self] image, screen in self?.onPinToScreen?(image, screen) },
            onCopy: { [weak self] image in self?.onCopy?(image) },
            onDownload: { [weak self] image in self?.onDownload?(image) },
            delivery: delivery,
            onShowInFinder: { [weak self] url in self?.onShowInFinder?(url) }
        )
        cards.append(card)
        evictOverflow()
        repack(preferredScreen: screen)
        card.orderFrontRegardless()
    }

    /// Takes a card off the stack: the card's own close button, its dismiss
    /// timer and the cap all land here, so the stack is repacked exactly once
    /// per disappearance and the remaining cards close the gap (S1).
    func dismiss(_ card: CaptureCard) {
        cards.removeAll { $0 === card }
        card.close()
        repack(preferredScreen: nil)
    }

    /// Closes the oldest unpinned cards past the cap. Pinned ones are skipped
    /// over, never closed, so the cap can only shrink the part of the stack that
    /// was going to disappear on its own anyway.
    private func evictOverflow() {
        var unpinned = cards.reduce(0) { $0 + ($1.isKeptOpen ? 0 : 1) }
        var index = 0
        while unpinned > Self.maximumUnpinnedCards, index < cards.count {
            let candidate = cards[index]
            guard !candidate.isKeptOpen else {
                index += 1
                continue
            }
            cards.remove(at: index)
            candidate.close()
            unpinned -= 1
        }
    }

    /// Lays the whole stack out again, oldest at the bottom: each display gets
    /// its own column, so a card on a second screen never counts for the stack
    /// on the first. `preferredScreen` only decides where a card that is not on
    /// a display yet belongs.
    private func repack(preferredScreen: NSScreen?) {
        var stackedHeight: [ObjectIdentifier: CGFloat] = [:]
        for card in cards {
            let screen = card.screen ?? preferredScreen ?? NSScreen.main
            guard let screen else { continue }
            let key = ObjectIdentifier(screen)
            let height = stackedHeight[key] ?? 0
            card.setFrameOrigin(
                CaptureCardLayout.nextOrigin(
                    visibleFrame: screen.visibleFrame,
                    cardSize: card.frame.size,
                    stackedHeight: height
                )
            )
            stackedHeight[key] = height + card.frame.size.height + CaptureCardLayout.gap
        }
    }
}
