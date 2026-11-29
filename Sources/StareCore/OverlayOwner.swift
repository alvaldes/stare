import Foundation

/// Which of the app's screen-holding modes owns the overlay when more than one
/// is up at once (B3/S1). A capture running over an open board is the normal
/// case now, and the two decisions that used to read `isBoardActive` on their
/// own have to answer "the capture" while the capture runs.
///
/// The rule lives here, in ONE value, so the two consumers cannot drift: a
/// palette that says "board" while the keyboard says "capture" is exactly how a
/// bin that deletes a board page ends up under a user's cursor mid-capture.
///
/// Two questions are asked of this value, and they are NOT the same question
/// even though they share the same answer today. They are named separately
/// below so that a future divergence has a place to happen instead of a silent
/// copy of the condition.
public enum OverlayOwner: Equatable, Sendable {
    /// The drawing mode, which is also what a running capture is.
    case drawing
    /// The board, when it is the mode and nothing is capturing over it.
    case board
    /// Neither: no overlay surface is up.
    case none

    /// The rule. The capture wins: `isActive` is the drawing mode running — the
    /// capture's own picker, palette and keyboard — and the board behind it
    /// keeps its pages, its marks and its place on screen without any of the
    /// three.
    public static func owner(isActive: Bool, isBoardActive: Bool) -> OverlayOwner {
        if isActive { return .drawing }
        if isBoardActive { return .board }
        return .none
    }

    /// QUESTION ONE — which palette to draw. `showToolbar()` asks this. The
    /// board's palette carries the page controls, a Done that closes the board
    /// and a bin that deletes the page under it with no undo, so it belongs to
    /// the board only when the board owns the overlay; the capture draws the
    /// drawing bar.
    public var showsBoardPalette: Bool { self == .board }

    /// QUESTION TWO — which surface takes the keyboard. `assertActivation()`
    /// asks this, and it decides where Escape, ⌘Z and typing land. It answers
    /// the same today; it is a different question, and the answer that matters
    /// here is that the board's own Escape handler closes the board, so the
    /// board only takes the keyboard when the board owns the overlay.
    public var keyGoesToBoard: Bool { self == .board }
}
