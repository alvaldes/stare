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
/// display captures immediately with no UI at all, several displays offer one
/// thumbnail card each, none captures — is one tested function.
public enum DisplayPickerRoute: Equatable {
    /// Exactly one display: capture it immediately, no picker, no window.
    case capture(PickerDisplay)
    /// Several displays: show the picker over these (in the layout's order).
    case choose([PickerDisplay])
    /// No attached display at all: the press is a logged refusal.
    case refused
}

/// The pure decisions behind the ⌘⇧1 display picker (T3/S2 — capture-hotkeys):
/// whether the press shows a picker at all, and if it does, the picker's own
/// geometry. Pure CoreGraphics — the app side reads the real screens and
/// windows; nothing here touches AppKit.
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
    /// - two or more → `choose`, one card per display.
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

    /// One card frame per display, in `ordered(_:)` order: cards laid out in
    /// rows (as many per row as fit), none overlapping, each card keeping its
    /// own display's aspect ratio, and the whole block centred inside the
    /// visible frame of the screen the picker opens on. Cards shrink — by
    /// wrapping into more rows, then by scaling the block down — rather than
    /// ever leaving `visibleFrame`, so a large desktop never loses a card out
    /// of reach. One frame per input display, same count, same order.
    public static func cardFrames(
        for displays: [PickerDisplay],
        in visibleFrame: CGRect
    ) -> [CGRect] {
        let displays = ordered(displays)
        guard !displays.isEmpty, visibleFrame.width > 0, visibleFrame.height > 0 else {
            return displays.map { _ in visibleFrame }
        }

        let inset = min(visibleFrame.width, visibleFrame.height) * 0.08
        let gap = min(visibleFrame.width, visibleFrame.height) * 0.03
        let availableWidth = visibleFrame.width - inset * 2
        let availableHeight = visibleFrame.height - inset * 2
        let aspects = displays.map { aspect(of: $0.frame) }

        // Try every rows/columns configuration, widest first, and keep the one
        // showing the largest card: wrap more displays per row as long as the
        // whole block still fits the available height.
        var best: Layout? = nil
        for columns in stride(from: displays.count, through: 1, by: -1) {
            let layout = layoutForColumns(
                columns, aspects: aspects,
                availableWidth: availableWidth,
                availableHeight: availableHeight, gap: gap)
            if best == nil || layout.maxCardHeight > best!.maxCardHeight {
                best = layout
            }
        }
        guard let chosen = best else { return displays.map { _ in visibleFrame } }

        // Place: rows stacked and centred vertically, cards centred per row.
        var frames: [CGRect] = []
        var y = visibleFrame.midY - chosen.totalHeight / 2
        var cardIndex = 0
        for row in chosen.rows {
            var x = visibleFrame.midX - row.width / 2
            for _ in row.cardIndices {
                let frame = CGRect(
                    x: x, y: y,
                    width: row.height * aspects[cardIndex],
                    height: row.height)
                frames.append(frame)
                x += row.height * aspects[cardIndex] + gap
                cardIndex += 1
            }
            y += row.height + gap
        }
        return frames
    }

    // MARK: - Card geometry internals

    private struct Row {
        let cardIndices: [Int]
        let height: CGFloat
        let width: CGFloat
    }

    private struct Layout {
        let rows: [Row]
        let totalHeight: CGFloat
        var maxCardHeight: CGFloat { rows.map(\.height).max() ?? 0 }
    }

    /// One candidate arrangement: cards chunked into rows of `columns`, each
    /// row's height capped by the width budget (Σ aspect × height must fit the
    /// row) and the whole block then scaled down to fit the height budget.
    private static func layoutForColumns(
        _ columns: Int,
        aspects: [CGFloat],
        availableWidth: CGFloat,
        availableHeight: CGFloat,
        gap: CGFloat
    ) -> Layout {
        // Chunk the displays into rows of `columns` cards.
        var chunks: [[(aspect: CGFloat, index: Int)]] = []
        for (index, aspect) in aspects.enumerated() {
            if index % columns == 0 { chunks.append([]) }
            chunks[chunks.count - 1].append((aspect, index))
        }

        // Per row: the largest height with Σ(aspect × height) within the width.
        var rows: [Row] = []
        for chunk in chunks {
            let aspectSum = chunk.map(\.aspect).reduce(0, +)
            // The gaps between the row's cards are plain points; the cards
            // themselves share the rest of the width budget in proportion to
            // their aspects.
            let rowGap = gap * CGFloat(chunk.count - 1)
            let height = (availableWidth - rowGap) / max(aspectSum, 1)
            rows.append(Row(
                cardIndices: chunk.map(\.index),
                height: height,
                width: aspectSum * height + rowGap))
        }

        // Scale the whole block down to the height budget: aspect ratios are
        // kept because heights and widths scale together.
        let totalHeight = rows.map(\.height).reduce(0, +) + gap * CGFloat(max(rows.count - 1, 0))
        if totalHeight > availableHeight {
            let scale = availableHeight / totalHeight
            rows = rows.map { row in
                Row(cardIndices: row.cardIndices, height: row.height * scale, width: row.width * scale)
            }
        }
        return Layout(rows: rows, totalHeight: min(totalHeight, availableHeight))
    }

    /// A display frame's width/height ratio; a degenerate frame never crashes
    /// the layout, it reads as square.
    private static func aspect(of frame: CGRect) -> CGFloat {
        guard frame.width > 0, frame.height > 0 else { return 1 }
        return frame.width / frame.height
    }

    // MARK: - Card titles

    /// The card title for each display, in `ordered(_:)` order. A display the
    /// system named nothing reads as "Display N" (N its one-based position in
    /// the picker); displays sharing one exact name keep the name on the first
    /// card and read "Name (2)", "Name (3)"… on the later ones, so every card
    /// presents a title the user can tell from the others by reading alone.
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
