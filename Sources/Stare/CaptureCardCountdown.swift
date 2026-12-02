import AppKit

/// How long a capture card has left, as a pure value: the card's timer and its
/// border both read it, so the line on screen and the moment the card closes
/// can never disagree. Times are on one monotonic clock the card injects.
///
/// The rule (card redesign S4): 5 s from the card appearing; the pointer over
/// the card freezes it; leaving carries on from where it froze, but never with
/// less than 1.5 s; the lock stops it and shows a full line, and releasing the
/// lock gives the card its whole duration again.
struct CaptureCardCountdown: Equatable {
    /// The time a card stays when nobody touches it.
    static let duration: TimeInterval = 5
    /// The least time a card gets back when the pointer leaves it.
    static let resumeFloor: TimeInterval = 1.5

    /// Time left at the last change of state.
    private var remaining: TimeInterval
    /// When the countdown last started running, or nil while it is stopped.
    private var runningSince: TimeInterval?
    private(set) var isFrozen = false
    private(set) var isKeptOpen = false

    init(startedAt now: TimeInterval) {
        remaining = Self.duration
        runningSince = now
    }

    /// Seconds until the card closes itself, or nil while nothing counts down
    /// (under the pointer, or kept open).
    func timeLeft(at now: TimeInterval) -> TimeInterval? {
        guard let runningSince else { return nil }
        return max(0, remaining - (now - runningSince))
    }

    /// How much of the border is drawn, from 1 (full) to 0.
    func fraction(at now: TimeInterval) -> CGFloat {
        if isKeptOpen { return 1 }
        let left = timeLeft(at: now) ?? remaining
        return CGFloat(min(max(left / Self.duration, 0), 1))
    }

    /// The pointer arrived: the countdown stops where it is.
    mutating func freeze(at now: TimeInterval) {
        settle(at: now)
        isFrozen = true
        runningSince = nil
    }

    /// The pointer left: the countdown carries on from where it froze, never
    /// with less than the floor.
    mutating func resume(at now: TimeInterval) {
        guard isFrozen else { return }
        isFrozen = false
        remaining = max(remaining, Self.resumeFloor)
        startIfFree(at: now)
    }

    /// The lock. Kept open stops the countdown; released, the card gets its
    /// whole duration back, still frozen if the pointer is over it.
    mutating func setKeptOpen(_ keptOpen: Bool, at now: TimeInterval) {
        guard keptOpen != isKeptOpen else { return }
        settle(at: now)
        isKeptOpen = keptOpen
        if keptOpen {
            runningSince = nil
        } else {
            remaining = Self.duration
            startIfFree(at: now)
        }
    }

    /// Folds the time run so far into `remaining`.
    private mutating func settle(at now: TimeInterval) {
        if let left = timeLeft(at: now) { remaining = left }
    }

    private mutating func startIfFree(at now: TimeInterval) {
        runningSince = (isFrozen || isKeptOpen) ? nil : now
    }
}

/// The card's border, drawn as the countdown: a line that runs clockwise from
/// the top-left corner and shortens back toward it as the time runs out. A
/// dark under-stroke keeps the blue line readable over any capture. It takes
/// no clicks.
final class CaptureCardCountdownRing: NSView {
    static let lineWidth: CGFloat = 1.5
    static let underWidth: CGFloat = 3
    static let frozenOpacity: Float = 0.45
    static let lineColor = NSColor(srgbRed: 0.35, green: 0.66, blue: 1, alpha: 1)
    static let underColor = NSColor(white: 0, alpha: 0.55)
    /// The card's own corner rounding, which the line follows.
    static let cornerRadius: CGFloat = 10

    private let under = CAShapeLayer()
    private let line = CAShapeLayer()

    /// What the ring shows, read by the tests since the drain animates.
    private(set) var shownFraction: CGFloat = 1
    private(set) var isDraining = false
    private(set) var isDimmed = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        for (shape, color, width) in [
            (under, Self.underColor, Self.underWidth),
            (line, Self.lineColor, Self.lineWidth)
        ] {
            shape.fillColor = nil
            shape.strokeColor = color.cgColor
            shape.lineWidth = width
            shape.lineCap = .butt
            layer?.addSublayer(shape)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("CaptureCardCountdownRing is created in code only")
    }

    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        let inset = Self.underWidth / 2
        let path = Self.path(in: bounds.insetBy(dx: inset, dy: inset), radius: Self.cornerRadius - inset)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for shape in [under, line] {
            shape.frame = bounds
            shape.path = path
        }
        CATransaction.commit()
    }

    /// Shows `fraction` of the line now, draining to nothing over `drain`
    /// seconds when it is given, and dimmed while frozen.
    func show(fraction: CGFloat, drainingOver drain: TimeInterval?, dimmed: Bool) {
        shownFraction = fraction
        isDraining = drain != nil
        isDimmed = dimmed
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for shape in [under, line] {
            shape.removeAnimation(forKey: "drain")
            shape.strokeEnd = fraction
        }
        line.opacity = dimmed ? Self.frozenOpacity : 1
        CATransaction.commit()
        guard let drain, drain > 0, fraction > 0 else { return }
        for shape in [under, line] {
            let animation = CABasicAnimation(keyPath: "strokeEnd")
            animation.fromValue = fraction
            animation.toValue = 0
            animation.duration = drain
            animation.timingFunction = CAMediaTimingFunction(name: .linear)
            shape.strokeEnd = 0
            shape.add(animation, forKey: "drain")
        }
    }

    /// The rounded rectangle as one stroke that starts just right of the
    /// top-left corner and runs clockwise (top edge first), in a top-down
    /// space. `strokeEnd` then shortens it back toward that corner.
    static func path(in rect: CGRect, radius: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let r = min(radius, rect.width / 2, rect.height / 2)
        path.move(to: CGPoint(x: rect.minX + r, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - r, y: rect.minY))
        path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.minY),
                    tangent2End: CGPoint(x: rect.maxX, y: rect.minY + r), radius: r)
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))
        path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.maxY),
                    tangent2End: CGPoint(x: rect.maxX - r, y: rect.maxY), radius: r)
        path.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.maxY),
                    tangent2End: CGPoint(x: rect.minX, y: rect.maxY - r), radius: r)
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r))
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.minY),
                    tangent2End: CGPoint(x: rect.minX + r, y: rect.minY), radius: r)
        return path
    }
}
