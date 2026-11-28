import CoreGraphics

/// T4 (capture-hotkeys S3): which window the ⌃⇧2 app picker offers under the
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
