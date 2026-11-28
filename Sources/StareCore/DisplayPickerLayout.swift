import CoreGraphics

/// One attached display, as the display-picker decisions see it: plain values
/// (name, frame, primary flag) so every decision here is testable with no
/// AppKit screen attached at all (T3/S2 — capture-hotkeys).
public struct PickerDisplay: Equatable {
    public let name: String
    public let frame: CGRect
    public let isPrimary: Bool

    public init(name: String, frame: CGRect, isPrimary: Bool) {
        self.name = name
        self.frame = frame
        self.isPrimary = isPrimary
    }
}

/// What the ⌘⇧1 press should do. Kept pure so the S2 rule — exactly one
/// display captures immediately with no UI at all, several displays offer
/// one border each (S9), none captures — is one tested function.
public enum DisplayPickerRoute: Equatable {
    /// Exactly one display: capture it immediately, no picker, no window.
    case capture(PickerDisplay)
    /// Several displays: show the picker over these (in the layout's order).
    case choose([PickerDisplay])
    /// No attached display at all: the press is a logged refusal.
    case refused
}

/// The pure decisions behind the ⌘⇧1 display picker (T3/T9 — capture-hotkeys
/// S2, S9): whether the press shows a picker at all, and if it does, the
/// picker's own geometry. Pure CoreGraphics — the app side reads the real
/// screens and windows; nothing here touches AppKit.
public enum DisplayPickerLayout {
    /// The stable picker order, read the way the desk is seen: the primary
    /// display first, then top-to-bottom, left-to-right — the user's top
    /// row is the higher y in the coordinate system `frame` arrives in
    /// (NSScreen's bottom-left origins), so the sort is on DESCENDING y, not
    /// ascending (R3-006, review-3ff0ece8607a6998: the picker used to list
    /// bottom-to-top while calling it top-to-bottom). One-to-one sorted
    /// input round-trips, so a single display input is unchanged.
    public static func ordered(_ displays: [PickerDisplay]) -> [PickerDisplay] {
        displays.enumerated().sorted { lhs, rhs in
            let (l, li) = (lhs.element, lhs.offset)
            let (r, ri) = (rhs.element, rhs.offset)
            if l.isPrimary != r.isPrimary { return l.isPrimary }
            if l.frame.origin.y != r.frame.origin.y { return l.frame.origin.y > r.frame.origin.y }
            if l.frame.origin.x != r.frame.origin.x { return l.frame.origin.x < r.frame.origin.x }
            return li < ri
        }.map(\.element)
    }

    /// The S2 route for one ⌘⇧1 press given the attached displays:
    /// - exactly one display → `capture` — never a picker, never a window;
    /// - zero displays → `refused`;
    /// - two or more → `choose`, one border per display (S9).
    public static func route(for displays: [PickerDisplay]) -> DisplayPickerRoute {
        switch ordered(displays).count {
        case 0:
            return .refused
        case 1:
            return .capture(ordered(displays)[0])
        default:
            return .choose(ordered(displays))
        }
    }

    /// One border frame per display, in `ordered(_:)` order: the display's
    /// OWN frame, absolute (NSScreen coordinates). S9 (capture-hotkeys, log
    /// L20) superseded the thumbnail cards the T3 picker once arranged along
    /// this geometry: the picker now draws a blue border around each display
    /// itself — the real screen behind the transparent panel is the
    /// chooser's map — so the geometry the border needs is exactly what the
    /// desktop already shows, and nothing is arranged, wrapped or scaled any
    /// more. The `visibleFrame` argument stays in the signature because the
    /// call site has always passed it; a border never depends on the host
    /// screen. One frame per input display, same count, same order.
    public static func cardFrames(
        for displays: [PickerDisplay],
        in visibleFrame: CGRect
    ) -> [CGRect] {
        ordered(displays).map(\.frame)
    }

    // MARK: - Card titles

    /// The card title for each display, in `ordered(_:)` order. A display the
    /// system named nothing reads as "Display N" (N its one-based position in
    /// the picker); displays sharing one exact name keep the name on the first
    /// card and read "Name (2)", "Name (3)"… on the later ones, so every card
    /// presents a title the user can tell from the others by reading alone.
    ///
    /// S9 removed the picker's on-screen titles along with the thumbnails
    /// (the hover's one text is "Click to capture"); the call site still
    /// passes titles down, so the decision stays here, tested.
    public static func cardTitles(for displays: [PickerDisplay]) -> [String] {
        let displays = ordered(displays)
        var seen: [String: Int] = [:]
        return displays.enumerated().map { index, display in
            let name = display.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return "Display \(index + 1)" }
            let count = (seen[name] ?? 0) + 1
            seen[name] = count
            return count == 1 ? name : "\(name) (\(count))"
        }
    }
}
