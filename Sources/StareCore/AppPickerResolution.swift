import CoreGraphics
import Foundation

/// T4 (capture-hotkeys S3): which window the ⌘⇧2 app picker offers under the
/// pointer. Pure CoreGraphics over the window list's own coordinate space —
/// the same global, top-left-origin space `WindowCandidate.bounds` is
/// reported in — so the decision is testable headless while the real list
/// is read by the app side.
///
/// Eligibility is deliberately NOT restated: the chosen candidate funnels
/// through `FrontWindowSelection.frontmost`, the ONE place the
/// another-app / layer 0 / alpha > 0 / on-screen / minimum-size rules live
/// (so Stare's own windows — S6 — and anything invisible, floating or
/// undersized are skipped there). This type adds only the new question the
/// picker asks: which of those windows CONTAINS the point.
public enum AppPickerResolution {
    /// The topmost eligible window that contains `point`, or nil when no
    /// eligible window does — the picker's highlight then clears.
    ///
    /// `candidates` must be in the window list's front-to-back order, and
    /// `frontmost` preserves it: the FIRST candidate that both contains the
    /// point and qualifies wins, so the topmost window at the point wins —
    /// not the biggest and not the largest-area match. Nothing is returned
    /// for an empty list or a point outside every window.
    public static func windowAt(
        _ point: CGPoint,
        in candidates: [WindowCandidate],
        excluding ownPID: Int32
    ) -> WindowCandidate? {
        FrontWindowSelection.frontmost(
            in: candidates.filter { $0.bounds.contains(point) },
            excluding: ownPID
        )
    }
}

/// R3-005 (review-3ff0ece8607a6998): whether one tick of the app picker's
/// pointer poll must re-enumerate the live window list. The poll used to
/// re-enumerate at 60 Hz for the whole time the picker was up; now a tick
/// re-enumerates only when the answer it holds can actually have changed:
/// the pointer moved past the highlight's own resolution, left where the
/// last enumeration answered, or the idle staleness tick came due (windows
/// move, stack and vanish without the pointer ever moving — the idle tick
/// bounds how old a settled answer can get, so the highlight still feels
/// live).
///
/// Every argument speaks the window list's own top-left space, exactly as
/// `WindowCandidate.bounds` and the resolved pointer both arrive — the
/// highlighted rect needs no conversion at all. Pure, so the decision is
/// one tested function (`AppPickerPointerPollTests`).
public enum AppPickerPointerPoll {
    /// The idle interval: a settled pointer's answer is re-read at most this
    /// often, so a window stacking change under a still pointer does not
    /// wait for a move to show.
    public static let idleReenumerationInterval: TimeInterval = 0.5

    /// The resolution the highlight itself answers to: a pointer drift
    /// smaller than this cannot change the resolution's answer.
    public static let movementResolution: CGFloat = 2

    /// Whether this tick must re-enumerate the live window list.
    public static func shouldEnumerate(
        pointer: CGPoint,
        highlightedRect: CGRect?,
        lastEnumeratedPoint: CGPoint?,
        secondsSinceLastEnumeration: TimeInterval?
    ) -> Bool {
        guard let last = lastEnumeratedPoint, let seconds = secondsSinceLastEnumeration else {
            return true
        }
        if seconds >= idleReenumerationInterval { return true }
        let moved = distance(pointer, last) > movementResolution
        // A highlight that no longer holds the pointer is stale even before
        // the pointer has moved past the resolution — the rect only changes
        // when an enumeration runs.
        if let highlight = highlightedRect, !highlight.contains(pointer) { return true }
        return moved
    }

    private static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        hypot(a.x - b.x, a.y - b.y)
    }
}
