import AppKit
import Foundation
import StareCore
import SwiftUI

/// S1 (E9): every control of the capture editor answers with a readable
/// accessibility label, and the key it answers to rides the *hint* — never the
/// label, where VoiceOver would read "Arrow (A)" as the control's own name.
///
/// One value builds both strings, so the bar, the background panel and the
/// drawn zoom control cannot drift apart, and a test pins the wording without
/// rendering SwiftUI — the shape `EditorBackgroundPanelSpec` and
/// `StatusBarMenuSpec` already use in this codebase for their content.
enum EditorAccessibility {

    // MARK: - The tools

    /// S1: the tool's own readable name, not its SF Symbol.
    static func toolLabel(_ tool: Tool) -> String { tool.displayName }

    /// S1: "Key A." — the USER's key (editor-redesign S5), plus where the
    /// style menu opens when this bar draws the tool's chevron.
    static func toolHint(
        for tool: Tool,
        shortcuts: ToolShortcutMap,
        hasStyleMenu: Bool = false
    ) -> String {
        let key = "Key \(shortcuts[tool])."
        return hasStyleMenu ? "\(key) \(styleMenuHint)" : key
    }

    static let styleMenuHint = "Has a style menu: Open head."

    /// S1: the style chevron reads "<tool> style".
    static func styleLabel(for tool: Tool) -> String { "\(tool.displayName) style" }

    /// S1: the style chevron IS the tool's own cell (it draws inside the 28×26
    /// footprint), so it carries both halves of the spec: the cell's name says
    /// what the cell is, and the hint says the key AND where the menu opens —
    /// the place the chevron lives is exactly the place that clause must speak.
    static func styleHint(for tool: Tool, shortcuts: ToolShortcutMap) -> String {
        "\(toolHint(for: tool, shortcuts: shortcuts, hasStyleMenu: true)) Chevron or right-click shows the styles."
    }

    /// S1: the spotlight's own cell keeps its shape clause in the hint.
    static func spotlightHint(for tool: Tool, shortcuts: ToolShortcutMap, shape: String) -> String {
        "\(toolHint(for: tool, shortcuts: shortcuts)) Right-click shows the shape: \(shape)."
    }

    // MARK: - The colours

    /// S1: "Red colour"; the number is the key, and keys live in hints.
    static func inkLabel(_ ink: Ink) -> String { "\(ink.displayName) colour" }

    static func inkHint(_ ink: Ink) -> String { "Key \(ink.number)." }

    // MARK: - The actions

    static let backgroundLabel = "Background"
    static let backgroundHint = "Key G. Opens the background panel."
    static let copyLabel = "Copy"
    static let copyHint = "Command C. Copies the edited image."
    static let pinToScreenLabel = "Pin to screen"
    static let saveLabel = "Save"
    static let doneLabel = "Done"
    static let doneHint = "Escape."
    static let clearLabel = "Clear all marks"

    static let undoHint = "Command Z."
    static let redoHint = "Shift Command Z."

    /// S1: "Undo Arrow" — the step's name from editor-redesign S3; with no
    /// step named the label is the command alone.
    static func undoLabel(step: String?) -> String { step.map { "Undo \($0)" } ?? "Undo" }

    static func redoLabel(step: String?) -> String { step.map { "Redo \($0)" } ?? "Redo" }

    // MARK: - The zoom control (E7)

    static let zoomOutLabel = "Zoom out"
    static let zoomInLabel = "Zoom in"
    static let zoomOutHint = "Shows more of the capture."
    static let zoomInHint = "Shows the capture closer."
    static let zoomReadoutHint = "Activates to fit the capture again."

    /// S1: the reading speaks as one name with its value — "Zoom, Fit",
    /// "Zoom, 250%" — never a bare percentage next to two unnamed glyphs.
    static func zoomReadoutLabel(for readout: String) -> String { "Zoom, \(readout)" }

    // MARK: - The canvas's content (T2/S2)

    /// S2: the two actions every mark and pasted layer answers with — Select
    /// (the cursor pick's effect) and Delete (the ⌴⌥ route). The names ride
    /// here so the canvas's custom actions and this pin cannot drift apart.
    static let selectActionName = "Select"
    static let deleteActionName = "Delete"

    /// S2: the empty canvas announces the capture itself — "Capture, 512×384",
    /// the capture's own pixel size.
    static func captureLabel(width: Int, height: Int) -> String {
        "Capture, \(width)×\(height)"
    }

    /// S2: "<type>, <colour>[, filled], N of M" — e.g. "Rectangle, red, filled,
    /// 2 of 3" or "Numbered step 1, blue, 3 of 3". One place for the shape, so
    /// the canvas's elements and this pinned wording cannot drift apart.
    static func markLabel(
        _ tool: Tool,
        ink: Ink,
        filled: Bool,
        stepNumber: Int?,
        index: Int,
        total: Int
    ) -> String {
        var parts: [String] = []
        if let stepNumber {
            parts.append("\(tool.displayName) \(stepNumber)")
        } else {
            parts.append(tool.displayName)
        }
        parts.append(ink.displayName.lowercased())
        if filled {
            parts.append("filled")
        }
        parts.append("\(index + 1) of \(total)")
        return parts.joined(separator: ", ")
    }

    /// S2: a pasted image layer speaks "Pasted image, 1 of 1", its place of its
    /// own total, and carries the same two actions a mark carries.
    static func pastedImageLabel(index: Int, total: Int) -> String {
        "\(pastedImageSingular), \(index + 1) of \(total)"
    }

    static let pastedImageSingular = "Pasted image"

    // MARK: - Reduce Motion (T3/S3)

    /// S3: the ONE probe the editor's presentations consult, instead of
    /// nobody consulting the OS setting at all — the state the capture
    /// editor shipped in. The app's other surfaces already read the truth:
    /// the capture card's hover fade reads
    /// `NSWorkspace.shared.accessibilityDisplayShouldReduceMotion` directly
    /// (CaptureCard.showControls), the history cells take
    /// `@Environment(\.accessibilityReduceMotion)` (CaptureHistoryPanel's
    /// state). The editor honours the SAME truth through this value, which
    /// a test hands fixed so no live OS setting has to flip.
    struct ReduceMotion: Equatable {
        let isOn: Bool

        /// The production default: the live OS setting, read at every
        /// consult — the same direct read the card's hover fade makes.
        static var system: ReduceMotion {
            ReduceMotion(isOn: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        }

        /// A fixed truth for a test to pin with, without touching the
        /// user's own Reduce Motion setting.
        static func fixed(_ isOn: Bool) -> ReduceMotion {
            ReduceMotion(isOn: isOn)
        }
    }

    /// S3: the background panel's pop — the ONE panel presentation the
    /// editor drives itself — slides only when Reduce Motion is off. With
    /// it on, the popover's `animates` goes to `false`, so the panel comes
    /// up in place: nothing between the anchor and the showing. The OFF
    /// half is the system's own pop, unchanged — the appearance the panel
    /// has always shown (S6).
    ///
    /// The bar's style and save menus ride macOS's own `NSMenu`, whose
    /// appearance carries no animation the app created — and their surface,
    /// `ToolbarView`, is shared with the floating overlay bar whose
    /// behaviour S6 keeps untouched.
    static func backgroundPanelAnimates(with motion: ReduceMotion) -> Bool {
        !motion.isOn
    }

    // MARK: - The background panel

    /// S1: "Gradient 3 of 12" — the kind's singular, then its place of the
    /// category's own total (20 gradients, 3 blurs), never a fixed number.
    static func swatchLabel(
        kind: CaptureBackdropBackground.Kind,
        index: Int,
        total: Int
    ) -> String {
        "\(kindSingular(kind)) \(index + 1) of \(total)"
    }

    static func kindSingular(_ kind: CaptureBackdropBackground.Kind) -> String {
        switch kind {
        case .none: return "None"
        case .gradient: return "Gradient"
        case .wallpaper: return "Wallpaper"
        case .blurred: return "Blurred"
        case .plainColour: return "Plain colour"
        case .capture: return "This capture"
        }
    }

    /// S1: "Show less" is words; the chevron beside it is an image, so no
    /// caret ever reaches the reading.
    static func foldLabel(folded: Bool) -> String { folded ? "Show more" : "Show less" }
}

extension View {
    /// S1 applied to ONE control at a time: the label and the hint are attached
    /// only when the caller names them, so a cell nobody renamed keeps exactly
    /// the accessibility it shipped with — the overlay's and the board's cells
    /// included (S6). An empty hint is never attached.
    @ViewBuilder
    func explicitAccessibility(label: String?, hint: String?) -> some View {
        if let label {
            self.accessibilityLabel(Text(verbatim: label))
                .accessibilityHint(Text(verbatim: hint ?? ""))
        } else {
            self
        }
    }
}
