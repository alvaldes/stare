import AppKit
import StareCore

/// Menu bar entry point. Stare has no Dock icon and no main window, so the menu
/// carries only the actions that are not preferences; everything configurable
/// lives in Settings.
final class StatusBarController: NSObject, NSMenuDelegate {
    private let statusItem: NSStatusItem
    private let onDraw: () -> Void
    private let onClear: () -> Void
    private let onPointerToggle: () -> Void
    private let onBoardToggle: () -> Void
    private let onOpenSettings: () -> Void
    /// The three captures that need no mode (capture-hotkeys S1–S6): the same
    /// routes the ⌘⇧1 / ⌘⇧2 / ⌘⇧4 hotkeys run, reached from the menu.
    private let onCaptureFullDisplay: () -> Void
    private let onCaptureApp: () -> Void
    private let onCaptureArea: () -> Void
    /// The fixed ⌘⇧0 gesture (T5/S7): drag an area, recognise its text and
    /// QR payload on device, copy the result. No Settings pane, like the
    /// pinned image's fixed shortcuts.
    private let onRecognizeText: () -> Void
    /// The binding each command answers to right now. The menu shows it as a
    /// key equivalent, and it is re-read on every open, so a shortcut rebound
    /// in Settings reaches the menu without a relaunch.
    private let hotkeyBinding: (HotkeyAction) -> HotkeyBinding
    /// The one fixed global registration of the OCR/QR gesture (T5/S7):
    /// ⌘⇧0 opens its own selection surface, never the drawing overlay.
    private var recognitionHotkey: GlobalHotkey?
    /// The menu's rows mapped onto AppKit items: one lookup by command, built
    /// once from `StatusBarMenuSpec`, which owns the order, the titles and the
    /// shortcuts.
    private var items: [StatusBarMenuItem.Command: NSMenuItem] = [:]

    init(
        onDraw: @escaping () -> Void,
        onClear: @escaping () -> Void,
        onPointerToggle: @escaping () -> Void,
        onBoardToggle: @escaping () -> Void,
        onOpenSettings: @escaping () -> Void,
        onRecognizeText: @escaping () -> Void = {},
        onCaptureFullDisplay: @escaping () -> Void = {},
        onCaptureApp: @escaping () -> Void = {},
        onCaptureArea: @escaping () -> Void = {},
        hotkeyBinding: @escaping (HotkeyAction) -> HotkeyBinding = { $0.defaultBinding }
    ) {
        self.onDraw = onDraw
        self.onClear = onClear
        self.onPointerToggle = onPointerToggle
        self.onBoardToggle = onBoardToggle
        self.onOpenSettings = onOpenSettings
        self.onRecognizeText = onRecognizeText
        self.onCaptureFullDisplay = onCaptureFullDisplay
        self.onCaptureApp = onCaptureApp
        self.onCaptureArea = onCaptureArea
        self.hotkeyBinding = hotkeyBinding
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        if let button = statusItem.button {
            button.image = Self.menuBarGlyph()
            button.image?.isTemplate = true
        }

        let menu = buildMenu()
        menu.delegate = self
        statusItem.menu = menu

        registerRecognitionHotkey()

        // T4 closing fix: a pin action that cannot act says so, the same
        // way the capture paths already do with their hint pill. The
        // coordinator only reports; the pill's placement is UI, so it is
        // decided here — on the display the pointer is on.
        PinnedImageCoordinator.shared.onFeedback = { [weak self] feedback in
            self?.showPinnedImageFeedback(feedback)
        }
    }

    /// The pinned-image action's visible refusal (T4 closing fix): the same
    /// dark pill the OCR gesture reports through, centred on the display the
    /// pointer is on. It closes itself after three and a half seconds, exactly
    /// like that gesture's.
    private func showPinnedImageFeedback(_ feedback: PinnedImageFeedback) {
        // The action arrives on the main queue (`DispatchQueue.main.async`
        // in `GlobalHotkey`) and the menu path is main by construction, so the
        // hint window creation is main-thread by both routes.
        MainActor.assumeIsolated {
            let frame = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }?.frame
                ?? NSScreen.main?.frame
            guard let frame else { return }
            let hint = TextRecognitionHintWindow(screenFrame: frame, message: feedback.title)
            hint.orderFrontRegardless()
            Diag.log("pin image feedback shown \(feedback.title)")
        }
    }

    /// Registers the OCR/QR gesture's one fixed shortcut (T5/S7). It sits
    /// outside the remappable four-action map by decision — no new Settings
    /// pane — registering directly through `GlobalHotkey`, exactly the way
    /// the pinned image's fixed shortcut does. ⌘⇧0 was reserved for this
    /// feature by contract and is pinned free
    /// against every other shortcut in the collision test. A refused
    /// registration is logged and leaves the app without that shortcut
    /// instead of failing anything else.
    private func registerRecognitionHotkey() {
        recognitionHotkey = GlobalHotkey(binding: TextRecognitionHotkeyDefaults.binding) { [weak self] in
            self?.onRecognizeText()
        }
        Diag.log("text recognition hotkey armed count=\(recognitionHotkey == nil ? 0 : 1)")
    }

    /// The shortcuts are re-read when the menu opens: they are rebindable, and a
    /// menu that showed the launch-time binding would lie after a rebind.
    func menuWillOpen(_ menu: NSMenu) {
        refreshShortcuts()
    }

    /// Maps `StatusBarMenuSpec`'s rows onto the menu: one item per row, one
    /// selector per command, and every shortcut a real key equivalent so
    /// AppKit draws it right-aligned the way `Delete Page`'s `⌘⌫` reads.
    private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        for row in StatusBarMenuSpec.rows(hotkeys: hotkeyBinding) {
            switch row {
            case .separator:
                menu.addItem(.separator())
            case .item(let spec):
                let item = NSMenuItem(
                    title: spec.title,
                    action: Self.selector(for: spec.command),
                    keyEquivalent: spec.keyEquivalent
                )
                item.keyEquivalentModifierMask = spec.modifiers
                item.target = self
                items[spec.command] = item
                menu.addItem(item)
            }
        }
        return menu
    }

    /// Re-applies the current rows to the items already on screen, so the
    /// shortcut a row draws is the one that is live.
    private func refreshShortcuts() {
        for row in StatusBarMenuSpec.rows(hotkeys: hotkeyBinding) {
            guard case .item(let spec) = row, let item = items[spec.command] else { continue }
            item.title = spec.title
            item.keyEquivalent = spec.keyEquivalent
            item.keyEquivalentModifierMask = spec.modifiers
        }
    }

    /// The selector each command is wired to, always with this controller as
    /// the target.
    private static func selector(for command: StatusBarMenuItem.Command) -> Selector {
        switch command {
        case .draw: #selector(StatusBarController.draw)
        case .pointerHighlight: #selector(StatusBarController.togglePointer)
        case .whiteboard: #selector(StatusBarController.toggleBoard)
        case .captureDisplay: #selector(StatusBarController.captureFullDisplay)
        case .captureApp: #selector(StatusBarController.captureApp)
        case .captureArea: #selector(StatusBarController.captureArea)
        case .recogniseText: #selector(StatusBarController.recogniseText)
        case .clearDrawing: #selector(StatusBarController.clear)
        case .settings: #selector(StatusBarController.openSettings)
        case .quit: #selector(StatusBarController.quit)
        }
    }

    /// The status item's canvas side, in points — one of the two named constants
    /// that govern the glyph's size, with `nibInkCoverage` below. Sized UP to 22
    /// for the system band (S1, batch A) and then DOWN ONE STEP to 20 on the
    /// owner's re-read (S5, batch B: "bajale un tilin al tamanno"); the ink that
    /// lands at 0.80 coverage is measured in `StatusBarGlyphTests` (11.0 × 16.0 pt
    /// at 22; ~10.0 × 14.6 at 20). Probed headlessly: images of 18/20/22 pt all
    /// keep `NSStatusBar`'s button at its default 22 pt height (a taller image
    /// grows the button), so 20 still sits at the system's own control height.
    static let menuBarGlyphSidePoints: CGFloat = 20

    /// Stare's logo: the open nib the app icon and the landing carry, drawn as a
    /// path instead of shipped as a bitmap so it stays sharp at any scale and
    /// needs no bundle resource. It stays a template image, so the menu bar paints
    /// it black or white for the current appearance.
    ///
    /// A PDF from the SVG artwork was the first attempt and does not work: librsvg
    /// drops the mask the holes are cut with, AppKit gets an empty `NSPDFImageRep`
    /// and the status item draws nothing.
    static func menuBarGlyph() -> NSImage {
        NSImage(size: NSSize(width: menuBarGlyphSidePoints, height: menuBarGlyphSidePoints), flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            let scale = min(rect.width, rect.height) / nibDesignSize
            context.scaleBy(x: scale, y: scale)
            // The slit runs past the tip so the tines stay apart, and even-odd fill
            // alone would fill that overshoot as a spike. Clipping to the outline
            // first keeps the outside of the nib empty.
            context.saveGState()
            context.addPath(nibOutline)
            context.clip()
            context.addPath(nibOutline)
            context.addPath(nibHoles)
            context.setFillColor(NSColor.black.cgColor)
            context.fillPath(using: .evenOdd)
            context.restoreGState()
            return true
        }
    }

    private static let nibDesignSize: CGFloat = 64

    /// How much of the design box the rotated nib's ink must span. The original
    /// fixed 87 % inset was measured against the flat box, but the rotated nib
    /// only covers it partially, so the painted ink landed nowhere near that;
    /// fitting the rotated shape instead puts the ink at the system weight.
    private static let nibInkCoverage: CGFloat = 0.80

    /// The nib's tilt, expressed in the SVG source of truth's y-down design
    /// box (`Resources/app-icon.svg` rotates the nib 32° about its centre).
    /// Measured for S5 in the app's own artwork pixels: the white nib mask's
    /// principal axis inside the decoded icns leans 32.0° from vertical with
    /// the tip toward the bottom-left. The SAME probe pins the drawn glyph to
    /// that artwork direction (`StatusBarGlyphTests`), so the glyph's lean can
    /// only disagree with the logo by keying a different angle here.
    private static let nibTiltDegrees: CGFloat = 32

    /// The nib in the same 64-unit design box as `Resources/app-icon.svg`, whose
    /// y axis points down like the SVG. The 32° lean is what keeps it reading
    /// as a nib instead of a leaf; the rotated shape is then fitted and centred
    /// by `place`, not inset by a fixed fraction of the box.
    private static let nibOutline: CGPath = place(makeOutlineInDesignBox())

    /// Breather hole plus a slit wide enough to split the tip into two tines at 16pt.
    private static let nibHoles: CGPath = place({
        let path = CGMutablePath()
        path.addEllipse(in: CGRect(x: 28.8, y: 23.8, width: 6.4, height: 6.4))
        path.addRect(CGRect(x: 30.2, y: 28.5, width: 3.6, height: 31))
        return path
    }())

    /// The nib outline, untouched, in the 64-unit y-down design box of
    /// `Resources/app-icon.svg`. The placement lives in `nibPlacement`, so
    /// this is exactly the approved shape.
    private static func makeOutlineInDesignBox() -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 32, y: 4))
        path.addCurve(
            to: CGPoint(x: 42, y: 32.5),
            control1: CGPoint(x: 39.5, y: 10.5),
            control2: CGPoint(x: 44, y: 19.5)
        )
        path.addLine(to: CGPoint(x: 32, y: 58))
        path.addLine(to: CGPoint(x: 22, y: 32.5))
        path.addCurve(
            to: CGPoint(x: 32, y: 4),
            control1: CGPoint(x: 20, y: 19.5),
            control2: CGPoint(x: 24.5, y: 10.5)
        )
        path.closeSubpath()
        return path
    }

    /// Takes a path from the SVG's y-down design box into AppKit's y-up space:
    /// the shape rotates about its own centre by the same 32° as before, then
    /// the rotated outline's bounds are scaled to `nibInkCoverage` of the
    /// design box and centred, and finally the box is flipped. One transform
    /// for outline and holes, so they cannot drift apart.
    private static func place(_ path: CGPath) -> CGPath {
        var placement = nibPlacement
        return path.copy(using: &placement) ?? path
    }

    /// The single placement transform, derived from the rotated outline so the
    /// fit follows the real shape instead of a hand-tuned offset. The composite
    /// runs in the SVG's own y-down design space — rotate by the artwork's lean
    /// (measured, see below), fit and centre the rotated shape's bounds, and
    /// flip into AppKit's y-up drawing space LAST. CG's row-vector concat order
    /// makes the components serve left to right, so every step acts on the
    /// design-box shape: the earlier order (flip first, rotate last) applied the
    /// rotation in y-up space where its positive sense is mirrored, and the
    /// glyph leaned opposite to the logo (S5; the drawn glyph measured
    /// bottom-right while the artwork's nib measures bottom-left, tip at 32°
    /// from vertical). One transform for outline and holes, so they cannot
    /// drift apart.
    private static let nibPlacement: CGAffineTransform = {
        let rotate = CGAffineTransform(translationX: nibDesignSize / 2, y: nibDesignSize / 2)
            .rotated(by: nibTiltDegrees * .pi / 180)
            .translatedBy(x: -nibDesignSize / 2, y: -nibDesignSize / 2)
        var rotation = rotate
        let rotatedOutline = makeOutlineInDesignBox().copy(using: &rotation)
            ?? makeOutlineInDesignBox()
        let bounds = rotatedOutline.boundingBoxOfPath
        let fit = min(
            (nibDesignSize * nibInkCoverage) / bounds.width,
            (nibDesignSize * nibInkCoverage) / bounds.height
        )
        let scaled = CGAffineTransform(
            translationX: nibDesignSize / 2 - fit * bounds.midX,
            y: nibDesignSize / 2 - fit * bounds.midY
        ).scaledBy(x: fit, y: fit)
        let flip = CGAffineTransform(translationX: 0, y: nibDesignSize).scaledBy(x: 1, y: -1)
        return rotate.concatenating(scaled.concatenating(flip))
    }()

    @objc private func draw() { onDraw() }
    @objc private func clear() { onClear() }
    @objc private func togglePointer() { onPointerToggle() }
    @objc private func captureFullDisplay() { onCaptureFullDisplay() }
    @objc private func captureApp() { onCaptureApp() }
    @objc private func captureArea() { onCaptureArea() }

    /// T5/S7: the menu entry runs the same gesture the ⌘⇧0 hotkey does.
    @objc private func recogniseText() {
        onRecognizeText()
    }
    @objc private func toggleBoard() { onBoardToggle() }
    @objc private func openSettings() { onOpenSettings() }
    @objc private func quit() { NSApp.terminate(nil) }
}
