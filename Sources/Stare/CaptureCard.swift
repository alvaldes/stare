import AppKit
import StareCore

/// A capture, shown as a card in the corner. At rest the card is the picture
/// and nothing else; with the pointer over it a dark layer brings up the
/// commands — one labelled primary action in the centre and four corner
/// controls: close, pin to screen, keep open and the secondary action. The
/// click on the picture opens the editor, and the capture can be dragged out
/// as a PNG file and image (C3/S4).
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
        historyFileName: String? = nil,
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
            historyFileName: historyFileName,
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
        level = SurfaceLevel.captureCard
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

        // R6b: the capture press's own hold and restore of every visible
        // card live on this type — the routes below.
    }

    /// The card leaves the shot for the capture's duration (R6b): ordered
    /// out with its countdown paused — the same hold the pointer keeps, so
    /// a card hidden for a capture can neither be photographed nor expire
    /// behind the gesture's back. The frame is untouched, so the restore
    /// puts the card back where it was, kept-open state included.
    func hideForCapture() {
        cardView.pauseCountdownForCapture()
        orderOut(nil)
    }

    /// The capture is over (R6b): the card comes back where it was, with
    /// the countdown resumed at the card's own pointer-left floor. Kept-open
    /// cards keep their standing rule: the hold never started their
    /// countdown and the release never refills it.
    func restoreAfterCapture() {
        orderFrontRegardless()
        cardView.resumeCountdownForCapture()
    }

    /// Read by the tests (R6b): whether the card's countdown is held.
    var isCountdownHeldForCapture: Bool { cardView.isCountdownHeldForCapture }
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
/// app as a PNG file and image, and the click on the picture is the annotate entry.
final class CaptureCardView: NSView, NSDraggingSource {
    /// S1: the card shrank from the old 260×170 plate. S7 ("las card deben
    /// tener un tamaño uniforme"): every card is exactly this size, whatever
    /// the capture's shape — the capture is fitted inside it, never stretched.
    static let cardSize = CGSize(width: 190, height: 126)
    /// Inset the corner controls keep from the card's edges, in points.
    static let plateInset: CGFloat = 5
    /// How much the softened backdrop behind a fitted capture is darkened.
    static let backdropDimming: CGFloat = 0.35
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
    /// The lock's short names, said in the hint line (S6).
    static let keepOpenName = "Keep open"
    static let letCloseName = "Let it close"

    // The borders (C3/S4): the card's old BLACK border was the dark plate
    // `draw(_:)` filled behind an inset thumbnail, and it is gone with the
    // plate. The old pinned stroke `draw(_:)` painted is gone too (card
    // redesign S4): the countdown ring is now the card's only border, and a
    // card kept open shows it full.

    private let image: CGImage
    /// The softened copy drawn behind a capture that does not fill the card.
    private let backdrop: CGImage?
    /// The picture the card shows, read by the tests (S3): the dragged file,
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
    /// The card's drag payload, from the shared StareCore source (T13): the
    /// card and the history rows drag the same PNG file through the one
    /// writer.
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
    private var isHovered = false
    /// The card's monotonic clock, injectable so the tests drive time.
    private let clock: () -> TimeInterval
    /// How long the card has left (card redesign S4): the dismiss timer and
    /// the border both read it.
    private(set) var countdown: CaptureCardCountdown
    /// The border that draws the countdown.
    let countdownRing = CaptureCardCountdownRing()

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
                name: isKeptOpen ? Self.letCloseName : Self.keepOpenName,
                label: isKeptOpen ? Self.letCloseLabel : Self.keepOpenLabel
            )
            countdown.setKeptOpen(isKeptOpen, at: clock())
            syncCountdown()
            Diag.log("card keptOpen=\(isKeptOpen)")
        }
    }

    /// Whether the card's countdown is held (R6b): the capture's pause and
    /// the pointer's freeze share the one hold state.
    var isCountdownHeldForCapture: Bool { countdown.isFrozen }

    /// R6b: the capture hides the card — the countdown pauses where it is
    /// (the same hold the pointer keeps), so the card cannot expire behind
    /// the gesture's back while it is out of the shot. Already held (the
    /// pointer was over the card when the capture fired) stays held.
    func pauseCountdownForCapture() {
        guard !countdown.isFrozen else { return }
        countdown.freeze(at: clock())
        syncCountdown()
    }

    /// R6b: the capture restored the card — the countdown carries on from
    /// where it froze, at the card's own pointer-left floor; a hold anybody
    /// else owns (the pointer over a restored card) is never taken away by
    /// the capture's release.
    func resumeCountdownForCapture() {
        countdown.resume(at: clock())
        syncCountdown()
    }

    /// S7: one size for every card, so a stack of captures lines up and a
    /// very wide or very tall capture no longer bends the card around it.
    static func preferredSize(for image: CGImage) -> CGSize {
        cardSize
    }

    /// Where the capture is drawn inside the card (S7): whole, with its own
    /// proportions, centred — scaled down to fit, never up, so a capture
    /// smaller than the card keeps its pixels as they are.
    static func imageRect(imageSize: CGSize, in bounds: CGRect) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0 else { return bounds }
        let scale = min(bounds.width / imageSize.width, bounds.height / imageSize.height, 1)
        let size = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        // A capture of the card's own shape fills it exactly, without a hairline
        // of backdrop left by rounding.
        if abs(size.width - bounds.width) < 0.01, abs(size.height - bounds.height) < 0.01 {
            return bounds
        }
        return CGRect(
            x: bounds.midX - size.width / 2,
            y: bounds.midY - size.height / 2,
            width: size.width,
            height: size.height
        )
    }

    /// The rect that covers the whole card with the capture's proportions —
    /// where the softened backdrop is drawn.
    static func coverRect(imageSize: CGSize, in bounds: CGRect) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0 else { return bounds }
        let scale = max(bounds.width / imageSize.width, bounds.height / imageSize.height)
        let size = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        return CGRect(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2,
                      width: size.width, height: size.height)
    }

    /// A tiny copy of the capture: drawn up to the card's size with smooth
    /// interpolation it reads as a soft blur of the same picture.
    private static func softenedCopy(of image: CGImage) -> CGImage? {
        let longest: CGFloat = 16
        let scale = longest / CGFloat(max(image.width, image.height))
        let width = max(1, Int((CGFloat(image.width) * scale).rounded()))
        let height = max(1, Int((CGFloat(image.height) * scale).rounded()))
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    init(
        image: CGImage,
        onOpen: @escaping () -> Void,
        onClose: @escaping () -> Void,
        onCopy: @escaping () -> Void = {},
        onDownload: @escaping () -> Void = {},
        delivery: CaptureCardDelivery = .clipboard,
        historyFileName: String? = nil,
        onShowInFinder: @escaping (URL) -> Void = { _ in },
        clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    ) {
        // The card's drag carries the capture's durable identity (board
        // persistence S5): the file name the capture's own history entry was
        // written under, so a drag off the card onto the board puts it back
        // where the page had it after a quit — not just for the session.
        let dragSource = CaptureFileDragSource(image: image, captureHistoryFileName: historyFileName)
        self.clock = clock
        countdown = CaptureCardCountdown(startedAt: clock())
        self.image = image
        backdrop = Self.imageRect(
            imageSize: CGSize(width: image.width, height: image.height),
            in: CGRect(origin: .zero, size: Self.cardSize)
        ).size == Self.cardSize ? nil : Self.softenedCopy(of: image)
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
            name: "Close",
            accessibilityLabel: "Close the card",
            identifier: Self.closeButtonIdentifier
        )
        pinToScreenButton = CaptureCardControlButton(
            symbol: "pin",
            name: "Pin to screen",
            accessibilityLabel: "Pin the capture to the screen",
            identifier: Self.pinToScreenButtonIdentifier
        )
        keepButton = CaptureCardControlButton(
            symbol: "lock.open",
            name: Self.keepOpenName,
            accessibilityLabel: Self.keepOpenLabel,
            identifier: Self.keepButtonIdentifier
        )
        secondaryButton = CaptureCardControlButton(
            symbol: secondaryAction.symbol,
            name: secondaryAction.title,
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
        // S6: each corner control names itself in the hint line while the
        // pointer is on it, since the system tooltip opens under the card.
        for control in [closeButton, pinToScreenButton, keepButton, secondaryButton] {
            control.onPointerInside = { [weak self, weak control] inside in
                self?.sayInHint(inside ? control?.name : nil)
            }
        }
        hoverLayer.alphaValue = 0
        addSubview(hoverLayer)
        // Above the hover layer, so the frozen line still reads while the
        // commands are up; it takes no clicks.
        addSubview(countdownRing)

        // R19: the drag road production takes — a real dragging session. A
        // var set here, not a let, because the tests exchange it for a
        // witness: a live session begun in xctest claims the general
        // pasteboard, and every read of that board waits for a session nobody
        // will ever end (the measured poison noted on the drag tests).
        dragSessionStarter = { [weak self] item, event in
            guard let self else { return nil }
            return self.beginDraggingSession(with: [item], event: event, source: self)
        }

        syncCountdown()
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
        countdownRing.frame = bounds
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

    /// Puts a control's name in the hint line, or the hint itself back.
    private func sayInHint(_ name: String?) {
        hintLabel.stringValue = name ?? Self.hintText
        needsLayout = true
    }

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
        countdown.freeze(at: clock())
        showControls(true)
        syncCountdown()
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        countdown.resume(at: clock())
        showControls(false)
        syncCountdown()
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

    /// Brings the dismiss timer and the border in line with the countdown,
    /// which owns the rule: while it runs, the timer fires when it reaches
    /// zero and the border drains over the same time; while it is frozen or
    /// kept open there is no timer and the border holds still.
    private func syncCountdown() {
        dismissTimer?.invalidate()
        dismissTimer = nil
        let now = clock()
        let left = countdown.timeLeft(at: now)
        countdownRing.show(
            fraction: countdown.fraction(at: now),
            drainingOver: left,
            dimmed: countdown.isFrozen && !countdown.isKeptOpen
        )
        guard let left else { return }
        dismissTimer = Timer.scheduledTimer(withTimeInterval: left, repeats: false) { [weak self] _ in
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
        let imageSize = CGSize(width: image.width, height: image.height)
        let fitted = Self.imageRect(imageSize: imageSize, in: bounds)
        // S7: where the fitted capture leaves room, the capture itself fills
        // it — softened and darkened — so the card is never transparent and
        // the picture is never stretched to reach the edges.
        if fitted != bounds {
            if let backdrop {
                context.interpolationQuality = .high
                context.draw(backdrop, in: Self.coverRect(imageSize: imageSize, in: bounds))
            }
            context.setFillColor(CGColor(gray: 0, alpha: Self.backdropDimming))
            context.fill(bounds)
            context.interpolationQuality = .default
        }
        let drawn = CGRect(x: fitted.minX, y: bounds.height - fitted.maxY, width: fitted.width, height: fitted.height)
        context.draw(image, in: drawn)
        context.restoreGState()
    }

    // MARK: - Actions

    /// Whether this press is still armed as the annotate entry. R19: the
    /// press ARMS the open and the release delivers it — the measured cause
    /// of the owner's report ("al copiar... se esta abiendo el editor por
    /// defecto pero eso no deberia pasar") was `mouseDown` running `onOpen`
    /// outright, before any movement existed to tell a click from the drag
    /// the SAME press begins — so the drag lands in `mouseDragged`, which
    /// disarms the entry and leaves as the PNG payload, while a plain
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
    /// the payload the card HANDS OUT can be asserted without a receiver
    /// taking it, and the receiving app's contract is pinned in test conditions.
    private(set) var lastDragSession: NSDraggingSession?

    /// Read by the tests (S3), beside `lastDragSession`: the payload the last
    /// drag-out built — the card's own PNG bytes and file — so what a receiver
    /// gets is asserted without a receiver taking it.
    private(set) var lastDragPayload: NSPasteboardItem?

    /// R19: the road the card's drag-out takes (see init for why it is a var
    /// the tests swap).
    var dragSessionStarter: (_ item: NSDraggingItem, _ event: NSEvent) -> NSDraggingSession? = { _, _ in nil }

    override func mouseDragged(with event: NSEvent) {
        // R19: the drag-out press and the annotate click are two different
        // gestures — the drag disarms the armed open and leaves as the card's
        // payload: copying only, nothing opens.
        isAnnotateClickPending = false
        let item = dragItem()
        lastDragSession = dragSessionStarter(item, event)
        Diag.log("card dragged out as a PNG payload")
    }

    /// The drag item the card drags out (S3, now through the shared StareCore
    /// source of T13): the capture's PNG bytes and the real file that carries
    /// them, built by the one writer the history rows use too — the payload a
    /// web page, Finder, Mail or an editor each take (a promise alone
    /// left the promise-blind receivers with a dead drop). The file follows
    /// the app's own naming idiom ("Stare-<date>-at-<time>.png").
    func dragItem() -> NSDraggingItem {
        let payload = dragSource.pasteboardItem(log: { Diag.log($0) })
        lastDragPayload = payload
        let frame = Self.imageRect(imageSize: CGSize(width: image.width, height: image.height), in: bounds)
        let visual = NSImage(cgImage: image, size: frame.size)
        let item = NSDraggingItem(pasteboardWriter: payload)
        item.setDraggingFrame(frame, contents: visual)
        return item
    }

    func draggingSession(
        _ session: NSDraggingSession,
        sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation {
        .copy
    }

    func draggingSession(
        _ session: NSDraggingSession,
        endedAt screenPoint: NSPoint,
        operation: NSDragOperation
    ) {
        dragEnded(operation: operation)
    }

    /// After a drop another app took, the card has done its job and closes,
    /// as CleanShot's does — unless it is locked ("solo si no esta lock").
    /// A drag nobody took leaves it where it is.
    func dragEnded(operation: NSDragOperation) {
        guard !operation.isEmpty, !isKeptOpen else { return }
        Diag.log("card closed after a drop")
        closeTapped()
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

    /// The short name the card says in its hint line while the pointer is on
    /// this control (S6) — the system tooltip would open under the card.
    private(set) var name: String = ""

    /// Told when the pointer arrives on the control and leaves it.
    var onPointerInside: ((Bool) -> Void)?

    init(
        symbol: String,
        name: String,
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
        show(symbol: symbol, name: name, label: accessibilityLabel)
        refreshAppearance()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("CaptureCardControlButton is created in code only")
    }

    /// Changes what the control shows and says, keeping its place and target.
    func show(symbol: String, name: String, label: String) {
        image = Self.symbol(symbol)
        self.name = name
        toolTip = nil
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
        onPointerInside?(true)
    }

    override func mouseExited(with event: NSEvent) {
        isPointerInside = false
        refreshAppearance()
        onPointerInside?(false)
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
        toolTip = nil
        setAccessibilityLabel(action.label)
        invalidateIntrinsicContentSize()
    }

    /// The pill's natural width: its symbol and words plus the padding on
    /// both sides. The card narrows it when it has less room than this.
    var preferredWidth: CGFloat {
        (intrinsicContentSize.width + 2 * Self.horizontalPadding).rounded(.up)
    }
}

// `CaptureCardLayout` and the whole card placement it serves have moved to
// `StareCore/CardPreference.swift` (S1/S2): the corner is a parameter of the
// layout rule and the display is stored as a UUID-choice.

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

    /// T2/S2: the placement the stack answers to — the corner (S1), the
    /// display (resolved by UUID here, in ONE place, never at each call
    /// site) and the follow rule (S4/S5). Settings writes it through
    /// `apply(preference:)`; the follow observers answer through
    /// `reposition(preference:)`.
    private(set) var placement = CardPreference.standard

    /// T2/S2: the display every card was captured on, remembered per card so
    /// the `.captured` choice keeps each card on the screen its capture came
    /// from (today's behaviour, still offered). Dropped with the card.
    private var capturedScreens: [ObjectIdentifier: NSScreen] = [:]

    /// T3/S5: the display the follow rule resolves to right now, read as a
    /// seam so the tests can drive a follow without moving a pointer or
    /// activating an app. Nil keeps the production answer.
    var followTargetForTesting: ((CardFollow) -> NSScreen?)?

    /// R6b: the cards hidden for the capture's duration, remembered so the
    /// restore brings back exactly the ones that were visible — never a card
    /// the user had already closed, and never one that left the stack while
    /// it was hidden (its own dismissal, a later capture's cap eviction).
    /// Empty whenever no capture gesture is holding the stack.
    private(set) var cardsHiddenForCapture: [CaptureCard] = []

    /// R6b: takes the visible cards out of the shot for the capture's
    /// duration — one `orderOut` per card through the card's own route, the
    /// countdown paused, the frame untouched — and remembers them. A second
    /// call while one gesture holds the stack (a route arriving twice, e.g.
    /// the picker press and then its click's capture seam) adds nothing.
    /// Returns the cards it hid, so the caller can read the window server's
    /// acknowledgement of the hide.
    @discardableResult
    func hideForCapture() -> [CaptureCard] {
        guard cardsHiddenForCapture.isEmpty else { return [] }
        cardsHiddenForCapture = cards.filter(\.isVisible)
        guard !cardsHiddenForCapture.isEmpty else { return [] }
        for card in cardsHiddenForCapture {
            card.hideForCapture()
        }
        return cardsHiddenForCapture
    }

    /// R6b: the capture is over — the remembered cards come back where they
    /// were, kept-open state included, laid out again by the stack's own
    /// layout rule (so a card that went while others stayed keeps the slots
    /// coherent), with their countdowns resumed. A card that left the stack
    /// while it was hidden stays gone: the restore never resurrects one.
    func restoreAfterCapture() {
        guard !cardsHiddenForCapture.isEmpty else { return }
        let remembered = cardsHiddenForCapture
        cardsHiddenForCapture = []
        for card in remembered where cards.contains(where: { $0 === card }) {
            card.restoreAfterCapture()
        }
        repack(preferredScreen: nil)
    }

    /// The cards on screen, in screen coordinates: the overlay's cursor path
    /// consults them so a card keeps the arrow while the drawing layer holds a
    /// crosshair over the rest of the display (B9).
    var visibleCardFrames: [CGRect] { cards.filter(\.isVisible).map(\.frame) }

    /// Shows one capture's card. `delivery` says what the capture tail already
    /// did with it, which decides the card's primary and secondary actions.
    /// `historyFileName` is the capture's durable identity (board persistence
    /// S5): the history file name the capture was written under, carried by
    /// the card's own drag payload.
    func show(
        _ image: CGImage, on screen: NSScreen?, delivery: CaptureCardDelivery = .clipboard,
        historyFileName: String? = nil
    ) {
        var card: CaptureCard!
        card = CaptureCard(
            image: image,
            onOpen: { [weak self] image in self?.onOpen?(image) },
            onDismiss: { [weak self] in self?.dismiss(card) },
            onPinToScreen: { [weak self] image, screen in self?.onPinToScreen?(image, screen) },
            onCopy: { [weak self] image in self?.onCopy?(image) },
            onDownload: { [weak self] image in self?.onDownload?(image) },
            delivery: delivery,
            historyFileName: historyFileName,
            onShowInFinder: { [weak self] url in self?.onShowInFinder?(url) }
        )
        cards.append(card)
        // T2/S2: the `.captured` choice needs each card's captured display.
        capturedScreens[ObjectIdentifier(card)] = screen
        evictOverflow()
        updatePointerFollow()
        repack(preferredScreen: screen)
        card.orderFrontRegardless()
    }

    /// Takes a card off the stack: the card's own close button, its dismiss
    /// timer and the cap all land here, so the stack is repacked exactly once
    /// per disappearance and the remaining cards close the gap (S1).
    func dismiss(_ card: CaptureCard) {
        cards.removeAll { $0 === card }
        capturedScreens[ObjectIdentifier(card)] = nil
        card.close()
        updatePointerFollow()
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
            capturedScreens[ObjectIdentifier(candidate)] = nil
            candidate.close()
            unpinned -= 1
        }
    }

    /// T3/S5: the pointer rule's own clock. A local event monitor cannot serve
    /// it: the overlay installs one only while it is up, and a capture puts the
    /// card on screen and then deactivates, so the monitor that used to feed the
    /// pointer rule was gone exactly when a card exists. This timer belongs to
    /// the STACK, runs only while a card is up under the `.pointer` rule, reads
    /// the pointer without any permission, and asks `pointerMoved` at human
    /// speed — a crossing between displays is answered once.
    private var pointerFollowTimer: Timer?

    /// Starts or stops the pointer clock to match the stack's state: a card up
    /// and the `.pointer` rule on. Every membership change and every settings
    /// change lands here, so the timer's life is the rule's life.
    private func updatePointerFollow() {
        let wanted = placement.follow == .pointer && !cards.isEmpty
        if wanted, pointerFollowTimer == nil {
            let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.pointerMoved(to: NSEvent.mouseLocation)
                }
            }
            // `.common` so a drag or a resize does not freeze it.
            RunLoop.main.add(timer, forMode: .common)
            pointerFollowTimer = timer
        } else if !wanted {
            pointerFollowTimer?.invalidate()
            pointerFollowTimer = nil
        }
    }

    /// Stops the clock for good — the controller's own teardown path, so a card
    /// stack the owner never sees again cannot keep a timer alive.
    func stopPointerFollow() {
        pointerFollowTimer?.invalidate()
        pointerFollowTimer = nil
    }

    /// T2/S2: a settings change (the Capture pane's rows) — the whole stack
    /// answers with one repack: same cards, order and follow rule kept, the
    /// chosen corner and display taking effect at once.
    func apply(preference: CardPreference) {
        placement = preference
        updatePointerFollow()
        repack(preferredScreen: nil)
    }

    /// T3/S4/S5: the follow observer's road. Resolves the display the follow
    /// rule names right now — focus: the moving app's window; pointer: the
    /// display under the pointer — and moves the whole stack onto it by ONE
    /// repack: same cards, order and corner kept, never re-created (L5).
    /// A rule that resolves to the screen the stack already stands on does
    /// nothing — no Origin churn, no flicker. Called by the overlay's
    /// observers while cards are up; a `.none` rule answers the same nothing.
    func reposition(preference: CardPreference) {
        placement = preference
        guard !cards.isEmpty, preference.follow != .none else { return }
        guard let target = (followTargetForTesting ?? Self.followTarget)(preference.follow) else { return }
        // S4: the whole stack travels. The guard refuses only the case where
        // EVERY card already stands on the target — one card that happens to be
        // there before the rest are not is exactly the straddling stack the
        // owner asked to move.
        guard !cards.allSatisfy({ $0.screen == target }) else { return }
        repack(preferredScreen: nil, forced: target)
    }

    /// T3/S5: the pointer rule's own road, so it does not depend on a monitor
    /// that only lives while the overlay is up. The stack answers a move that
    /// crosses onto another display with ONE repack; a move inside the display
    /// the stack already stands on, and a rule that is not `.pointer`, do
    /// nothing.
    func pointerMoved(to point: CGPoint) {
        guard !cards.isEmpty, placement.follow == .pointer else { return }
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) else { return }
        guard !cards.allSatisfy({ $0.screen == screen }) else { return }
        repack(preferredScreen: nil, forced: screen)
    }

    /// T3/S5: where a follow rule points right now in production. Focus
    /// reads the active application's own on-screen window through the
    /// permission-free window list (the same answer the capture target and
    /// the focused-window capture read); pointer reads the display the
    /// pointer is over. An unresolvable rule means "nothing to answer".
    static func followTarget(for follow: CardFollow) -> NSScreen? {
        switch follow {
        case .none:
            return nil
        case .focus:
            guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
            return FrontWindowLocator.frontmostWindowScreen(ownerPID: app.processIdentifier)
        case .pointer:
            let location = NSEvent.mouseLocation
            return NSScreen.screens.first { $0.frame.contains(location) }
        }
    }

    /// T2/S7: the display resolution order as data, so the tests pin it
    /// without a window: a chosen display when attached → the display the
    /// capture came from for `.captured` → the Mac's own main display as
    /// every fallback (S3).
    static func resolve(choice: CardDisplay, attached: [NSScreen], captured: NSScreen?) -> NSScreen? {
        switch choice {
        case .main:
            return attached.first
        case .captured:
            return captured ?? attached.first
        case .chosen(let stored):
            return attached.first { uuid(of: $0) == stored } ?? attached.first
        }
    }

    /// S2/S3: a display is identified by its UUID (`CGDisplayCreateUUIDFrom
    /// DisplayID`), never by name or index — the identity survives
    /// reconnection, rearrangement and a rename.
    static func uuid(of screen: NSScreen) -> String {
        guard let displayID = DisplayCanvas.displayID(of: screen),
            let cfuuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue()
        else { return "" }
        return CFUUIDCreateString(nil, cfuuid) as String
    }

    /// T4/S2: the attached displays as the Settings list shows them: the
    /// UUID the blob stores and the `localizedName` it shows.
    static func attachedDisplayOptions() -> [CardDisplayOption] {
        NSScreen.screens.map { CardDisplayOption(uuid: uuid(of: $0), name: $0.localizedName) }
    }

    /// Lays the whole stack out again, oldest at the bottom. Column by
    /// column: each display (and its corner, S1) gets its own stack, so a
    /// card on a second screen never counts for the stack on the first.
    /// `preferredScreen` only decides where a card whose display resolution
    /// needs it belongs; `forced` is the follow rule's target (T3), which
    /// overrides every per-card resolution the whole stack moves with it.
    private func repack(preferredScreen: NSScreen?, forced: NSScreen? = nil) {
        var columns: [ObjectIdentifier: (screen: NSScreen, cards: [CaptureCard])] = [:]
        for card in cards {
            let screen = forced ?? targetScreen(for: card, preferredScreen: preferredScreen)
            guard let screen else { continue }
            let key = ObjectIdentifier(screen)
            if columns[key] == nil { columns[key] = (screen, []) }
            columns[key]!.cards.append(card)
        }
        for (_, column) in columns {
            let origins = CaptureCardLayout.origins(
                sizes: column.cards.map(\.frame.size),
                visibleFrame: column.screen.visibleFrame,
                corner: placement.corner
            )
            for (card, origin) in zip(column.cards, origins) {
                card.setFrameOrigin(origin)
            }
        }
    }

    /// T2/T3: the display one card belongs to, resolved in ONE place from the
    /// placement — never in each call site. An active follow rule (S4/S5)
    /// governs the whole stack first, so a card's dismissal or a settings
    /// change never snaps it back to the display choice; when the rule
    /// cannot resolve right now (no pointer display, app with no window) or
    /// is `.none`, the display choice settles it: the chosen display, the
    /// display the card was captured on, or the Mac's own main display (S3).
    private func targetScreen(for card: CaptureCard, preferredScreen: NSScreen?) -> NSScreen? {
        if let follow = (followTargetForTesting ?? Self.followTarget)(placement.follow) {
            return follow
        }
        // S4: a follow rule that cannot answer right now (an app with no
        // on-screen window, a pointer between displays) leaves the stack where
        // it is. Falling through to the display choice here would yank a followed
        // stack back to the main display on every dismissal and back again when
        // the rule resolved — the snap the owner would see as a flicker.
        if placement.follow != .none, let here = card.screen ?? cards.first?.screen {
            return here
        }
        return Self.resolve(
            choice: placement.display,
            attached: NSScreen.screens,
            captured: capturedScreens[ObjectIdentifier(card)] ?? preferredScreen
        )
    }
}
