import CoreGraphics
import Foundation

/// The pure decisions behind pinning the captured image (T4/S6): the window's
/// initial size and placement, how scroll resizes it, how opacity steps, and
/// where the one control sits. The AppKit window is thin glue over this file —
/// every determinable behaviour is decided here so it can be tested without a
/// screen.
public enum PinnedImageGeometry {
    /// The largest size a pinned image opens at. A capture is display-sized
    /// pixels; floating it at one point per pixel would cover the screen.
    public static let maxInitialSize = CGSize(width: 560, height: 420)

    /// The width below which shrinking stops: a pinned image that cannot be
    /// read is a pin that was resized away by accident.
    public static let minWidth: CGFloat = 100

    /// Each scroll notch scales the image by this factor.
    public static let resizeStep: Double = 1.1

    /// Opacity steps and limits for ⌥-scroll.
    public static let minimumOpacity: CGFloat = 0.2
    public static let opacityStep: CGFloat = 0.1

    /// The initial window size: the size the human last chose when there is one
    /// (B8 — "different sizes as need it"), otherwise the image at its own point
    /// size (one pixel per point) when that fits both the initial cap and
    /// `bounds`, else scaled down to fit inside the cap — which itself never
    /// exceeds `bounds` — aspect preserved, never upscaled. A remembered size
    /// wins over the opening cap (it is the human's own choice) and is still
    /// clamped to the floor and to the screen it opens on.
    public static func initialSize(
        imageSize: CGSize, bounds: CGSize, remembered: CGSize? = nil
    ) -> CGSize {
        let image = CGSize(width: max(imageSize.width, 1), height: max(imageSize.height, 1))
        if let remembered, remembered.width > 0 {
            var width = max(minWidth, min(remembered.width, bounds.width))
            var height = width * image.height / image.width
            if height > bounds.height {
                height = bounds.height
                width = max(min(minWidth, bounds.width), height * image.width / image.height)
            }
            return CGSize(width: width.rounded(), height: height.rounded())
        }
        let cap = CGSize(
            width: min(maxInitialSize.width, bounds.width),
            height: min(maxInitialSize.height, bounds.height)
        )
        let scale = min(1, cap.width / image.width, cap.height / image.height)
        return CGSize(
            width: (image.width * scale).rounded(),
            height: (image.height * scale).rounded()
        )
    }

    /// The corner the capture card occupies, mirrored from the app target
    /// (this core file cannot import it): `CaptureCardController.position`
    /// insets the card by this much from the screen's edges, and
    /// `CaptureCardView.thumbnailMaxSize` (260 × 170) plus the plate's 16pt
    /// padding bounds the card's widest, tallest footprint. A pin offset by
    /// the slot never covers the card, no matter how many cards are stacked.
    public static let cardCornerInset: CGFloat = 20
    public static let cardSlotWidth: CGFloat = 260 + 16
    public static let cardSlotHeight: CGFloat = 170 + 16

    /// The gap kept between a pin and the card's slot — the same gap the card
    /// controller stacks its own cards with.
    public static let pinCardGap: CGFloat = 10

    /// The initial origin: against the capture card's corner — the same
    /// bottom-right corner the card appears in, offset to the left of the
    /// card's slot (the slot plus the gap) so the card and the pin are both
    /// readable — clamped so the whole window stays there even when the
    /// bounds cannot fit both. A pin is never centred on the display; it only
    /// reaches the middle if the user drags it there.
    public static func initialOrigin(size: CGSize, in bounds: CGRect) -> CGPoint {
        var x = bounds.maxX - cardCornerInset - cardSlotWidth - pinCardGap - size.width
        var y = bounds.minY + cardCornerInset
        x = max(bounds.minX, min(x, bounds.maxX - size.width))
        y = max(bounds.minY, min(y, bounds.maxY - size.height))
        return CGPoint(x: x.rounded(), y: y.rounded())
    }

    /// One resize step: the width grows or shrinks by the step factor per
    /// unit of `steps`, the height follows the frame's own aspect, both are
    /// clamped to the screen (`bounds`) and the minimum width, and the window
    /// stays centred on where it was, clamped inside the screen. Steps are
    /// signed: positive grows.
    public static func resizedFrame(_ frame: CGRect, steps: CGFloat, in bounds: CGRect) -> CGRect {
        guard frame.width > 0, frame.height > 0, bounds.width > 0, bounds.height > 0 else {
            return frame
        }
        var width = frame.width * CGFloat(pow(resizeStep, Double(steps)))
        width = max(minWidth, min(width, bounds.width))
        var height = width * frame.height / frame.width
        if height > bounds.height {
            // A tall image fits the screen height first; the width follows the
            // aspect and still respects the floor.
            height = bounds.height
            width = max(min(minWidth, bounds.width), height * frame.width / frame.height)
        }
        let centerX = max(
            bounds.minX + width / 2,
            min(frame.midX, bounds.maxX - width / 2)
        )
        let centerY = max(
            bounds.minY + height / 2,
            min(frame.midY, bounds.maxY - height / 2)
        )
        return CGRect(
            x: (centerX - width / 2).rounded(),
            y: (centerY - height / 2).rounded(),
            width: width.rounded(),
            height: height.rounded()
        )
    }

    /// One opacity step in `direction` (positive brighter), clamped between
    /// the floor and fully opaque, always a clean tenth.
    public static func steppedOpacity(_ current: CGFloat, direction: CGFloat) -> CGFloat {
        let sign = direction >= 0 ? 1.0 : -1.0
        let stepped = current + sign * opacityStep
        return (max(minimumOpacity, min(1, stepped)) * 100).rounded() / 100
    }
}

/// Resizing a pinned image by hand (B8: "float pin image should be able to
/// resize it by the user, so can have diferent sizes as need it"). The surface
/// is a borderless panel, so AppKit gives no resize frame: the view finds the
/// band the press landed in and this file decides the frame the drag produces.
/// Two coordinate spaces meet here — `edge(at:in:)` speaks the view's own
/// flipped, top-down space (the same one `PinnedImageControls.rect` speaks),
/// while `frame(from:edge:drag:in:)` speaks AppKit screen coordinates, where y
/// grows upward, so `drag` is the pointer's screen-space delta.
public enum PinnedImageResize {
    /// How thick the resize band along each edge is.
    public static let band: CGFloat = 8

    public enum Edge: Equatable, Sendable {
        case left
        case right
        case top
        case bottom
        case topLeft
        case topRight
        case bottomLeft
        case bottomRight

        /// The edge the drag holds still: the one opposite the one being pulled.
        var isLeftSide: Bool { self == .left || self == .topLeft || self == .bottomLeft }
        var isTopSide: Bool { self == .top || self == .topLeft || self == .topRight }
        var isCorner: Bool {
            self == .topLeft || self == .topRight || self == .bottomLeft || self == .bottomRight
        }
    }

    /// Which band `point` falls in, in the view's flipped top-down space, or
    /// `nil` for the body — the part that drags the window. A view too small to
    /// hold two bands is all body.
    public static func edge(at point: CGPoint, in bounds: CGRect, band: CGFloat = band) -> Edge? {
        guard bounds.width > 2 * band, bounds.height > 2 * band else { return nil }
        let onLeft = point.x <= bounds.minX + band
        let onRight = point.x >= bounds.maxX - band
        let onTop = point.y <= bounds.minY + band
        let onBottom = point.y >= bounds.maxY - band
        switch (onTop, onBottom, onLeft, onRight) {
        case (true, _, true, _): return .topLeft
        case (true, _, _, true): return .topRight
        case (_, true, true, _): return .bottomLeft
        case (_, true, _, true): return .bottomRight
        case (true, _, _, _): return .top
        case (_, true, _, _): return .bottom
        case (_, _, true, _): return .left
        case (_, _, _, true): return .right
        default: return nil
        }
    }

    /// The frame one drag produces: the pulled edge follows the pointer, the
    /// opposite edge stays put, the image keeps its own aspect (a squashed pin
    /// shows a lie), the width never drops below `minWidth`, and the result
    /// never leaves `screen`. An edge uses its own axis; a corner uses the
    /// larger of the two drags, so a mostly vertical pull on a corner still
    /// resizes instead of doing nothing.
    public static func frame(
        from start: CGRect, edge: Edge, drag: CGSize, in screen: CGRect
    ) -> CGRect {
        guard start.width > 0, start.height > 0, screen.width > 0, screen.height > 0 else { return start }
        let aspect = start.width / start.height
        let usesHeight = edge.isCorner
            ? abs(drag.height) > abs(drag.width)
            : (edge == .top || edge == .bottom)

        var width: CGFloat
        var height: CGFloat
        if usesHeight {
            height = edge.isTopSide ? start.height + drag.height : start.height - drag.height
            width = height * aspect
        } else {
            width = edge.isLeftSide ? start.width - drag.width : start.width + drag.width
            height = width / aspect
        }
        width = max(PinnedImageGeometry.minWidth, min(width, screen.width))
        height = width / aspect
        if height > screen.height {
            height = screen.height
            width = height * aspect
        }

        var x: CGFloat
        if edge.isLeftSide {
            x = start.maxX - width
        } else if edge.isCorner || edge == .right {
            x = start.minX
        } else {
            x = start.midX - width / 2
        }
        var y: CGFloat
        if edge.isTopSide {
            y = start.minY
        } else if edge.isCorner || edge == .bottom {
            y = start.maxY - height
        } else {
            y = start.midY - height / 2
        }
        x = max(screen.minX, min(x, screen.maxX - width))
        y = max(screen.minY, min(y, screen.maxY - height))
        return CGRect(
            x: x.rounded(), y: y.rounded(),
            width: width.rounded(), height: height.rounded())
    }
}

/// The pin's appearance and disappearance (B6: "float pin image needs a better
/// fade step, now just have 2 steps and it is not smooth"). Two steps is what
/// the window did — `orderFrontRegardless` and `close` with no animation at all,
/// so the pin blinked into existence over whatever the human was reading and
/// blinked out of it. The window crossfades instead, through this curve, so the
/// change of state has no visible start or stop.
public enum PinnedImageFade {
    /// How long one fade takes: long enough to read as a fade, short enough that
    /// the pin still feels immediate.
    public static let duration: TimeInterval = 0.16

    /// The eased curve the window animates its alpha through, `progress` in
    /// 0...1 out of the same range: smoothstep, so the slope at both ends is
    /// zero and the fade neither starts nor stops with a jump.
    public static func alpha(atProgress progress: Double) -> Double {
        let clamped = min(max(progress, 0), 1)
        return clamped * clamped * (3 - 2 * clamped)
    }
}

/// The click-through lock of one pinned image was removed with B7: the pin has
/// one control, the close one, so there is nothing left to lock. The pin also
/// no longer passes clicks through to the app underneath — that was the lock's
/// behaviour, not the pin's.

/// Where the pinned image's close control sits, in top-down view coordinates
/// (the pinned view is flipped). One control and no more (B7: "float pin image
/// just need 1 btn and it is the close one"): the badge that announced the pin
/// and the lock beside it are gone, so the surface is the capture plus the way
/// out. Drawn always, never only on hover (T4 pin fix): a pin that hides its
/// way out until the pointer arrives reads as uncloseable. Also used for the
/// view's mouse-down, so the visible button and the clickable area are one
/// truth.
public enum PinnedImageControls {
    public enum Kind: String, CaseIterable {
        case close
    }

    /// The round control's side and its inset from the corner.
    public static let controlSize: CGFloat = 16
    public static let cornerInset: CGFloat = 5

    /// The rect of `kind` inside `bounds`. There is one control, so it always
    /// takes the rightmost slot of the top row — the place the ✕ has occupied
    /// since the pin existed, which is where a hand reaches for it.
    public static func rect(for kind: Kind, in bounds: CGRect) -> CGRect {
        let rowY = cornerInset
        let indexFromRight: CGFloat
        switch kind {
        case .close: indexFromRight = 0
        }
        return CGRect(
            x: bounds.maxX - cornerInset - indexFromRight * (controlSize + cornerInset) - controlSize,
            y: rowY,
            width: controlSize,
            height: controlSize
        )
    }

    /// The controls' rects, the complete clickable area of the surface: one
    /// rect, and every other point on the image is drag surface.
    public static func rects(in bounds: CGRect) -> [CGRect] {
        Kind.allCases.map { rect(for: $0, in: bounds) }
    }
}

/// What the menu's Pin Image action does on a press (T4 closing fix): pressing
/// it twice must never hold a stack nobody can take down. The rule is one
/// action, one pin lifecycle — the first press pins the session's latest
/// capture, the next takes the frontmost pinned image down, exactly the
/// open/close pairing every other surface of this app has (⌥⇧A opens, Esc
/// closes; ⌥⇧P toggles). Deliberately keeping two pins is still one click
/// away, on the capture card's pin button. The global ⌥⇧I this used to own now
/// opens the capture history, so the menu and the card are the whole path. The
/// bindings that were retired with it, and why, are recorded in
/// odd/tasks/capture-history-and-polish.md (L14).
public enum PinnedImagePinAction: Equatable, Sendable {
    case pin
    case dismissTopmost
    case nothingToPin
}

public enum PinnedImagePinRule {
    /// The keyboard decision: pins on screen win (dismiss the frontmost,
    /// locked or not — the keyboard reaches a click-through window where the
    /// pointer cannot); a clear screen pins the latest capture; nothing
    /// captured yet is a reportable no-op instead of a silent one.
    public static func keyboardPin(hasPinnedImages: Bool, hasCaptures: Bool) -> PinnedImagePinAction {
        if hasPinnedImages { return .dismissTopmost }
        return hasCaptures ? .pin : .nothingToPin
    }
}

/// What a pinned-image shortcut says when it cannot act (T4 closing fix):
/// the same one-line pill vocabulary the capture and OCR paths already use.
/// Nothing here opens a window — the coordinator reports, the app layer
/// decides where the pill shows.
public enum PinnedImageFeedback: Equatable, Sendable {
    case nothingCapturedYet

    public var title: String {
        switch self {
        case .nothingCapturedYet:
            "Nothing captured yet"
        }
    }
}
