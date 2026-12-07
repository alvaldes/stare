import SwiftUI
import StareCore

// The recording plumbing T6 moved with the keycaps (S9/S10): the tool-key
// capture path the While drawing card runs — the SAME order the old Drawing
// pane's `record` ran, with the SAME refusal wording — and the recorder-
// enabled chip row the feature panes share, which edits the SAME stored
// binding the Shortcuts pane's row edits. The validation itself never lives
// here: the tool map's `assigning` and `ShortcutRecording`'s own state
// machine answer every keystroke, exactly as they answer the keys the
// router and the registration path rely on.

/// The outcome of one captured keystroke for a tool key: the map as it
/// stands after the attempt (unchanged by any refusal) and the notice the
/// pane shows — nil when the key was accepted.
struct ToolShortcutOutcome: Equatable {
    let map: ToolShortcutMap
    let notice: String?
}

/// The tool-key capture path, extracted from the Drawing pane's own
/// `record` so the Shortcuts pane's While drawing card and any later surface
/// run ONE capture for the ONE stored map. Every rule and word below is the
/// rule and word that code had: a taken key names the tool that holds it, an
/// unsupported character explains why, and a refusal leaves the map exactly
/// as it was.
enum ToolShortcutRecording {
    /// An unmappable keystroke (the recorder could not name a key).
    static let unmappableNotice = "That key can't be a tool shortcut."

    /// An unsupported character — letters and digits only, the rule the map
    /// itself enforces.
    static let unsupportedNotice = "Only letters and numbers can be tool shortcuts."

    /// A taken key: the tool holding it is named.
    static func conflictNotice(_ character: Character, holder: Tool) -> String {
        "“\(character)” is already assigned to \(holder.displayName); the map is unchanged."
    }

    /// Runs the captured keystroke through the map's own assignment. The map
    /// argument is never mutated; the outcome carries the new map on
    /// success, the given one on any refusal.
    static func assigning(
        _ binding: HotkeyBinding?,
        to tool: Tool,
        in map: ToolShortcutMap
    ) -> ToolShortcutOutcome {
        guard let binding else {
            return ToolShortcutOutcome(map: map, notice: unmappableNotice)
        }
        var candidate = map
        switch candidate.assigning(binding.key.character, to: tool) {
        case .success:
            return ToolShortcutOutcome(map: candidate, notice: nil)
        case .failure(.conflict(let holder)):
            return ToolShortcutOutcome(
                map: map,
                notice: conflictNotice(binding.key.character, holder: holder)
            )
        case .failure(.unsupportedCharacter):
            return ToolShortcutOutcome(map: map, notice: unsupportedNotice)
        }
    }
}

/// One chip's spec, Identifiable so the row can ForEach over the panes' own
/// `(label, action)` orders without touching them.
struct ShortcutChipSpec: Identifiable {
    let label: String
    let action: HotkeyAction

    var id: HotkeyAction { action }
}

/// The tool-key recording state one pane holds while a keycap is capturing:
/// which tool is waiting and the refusal its last attempt left. A class
/// owning published state on purpose — a `@State` write made outside a
/// render tree is lost (the Capture pane's refusal box records the same
/// finding), while a write into an observed object's published field lands
/// wherever the object lives, rendered or not — and the tests inject their
/// own instance.
@MainActor
final class ToolKeyRecording: ObservableObject {
    /// The tool whose keycap is capturing, if any.
    @Published var tool: Tool?
    /// The last capture's notice, shown instead of a silent no-op.
    @Published var notice: String?
}

/// The editor Save row's recording (toolbar-style-strip S4): whether its
/// keycap is capturing, and the last refusal.
@MainActor
final class EditorSaveRecording: ObservableObject {
    @Published var isRecording = false
    @Published var notice: String?

    /// The line a refused capture shows: what holds the key, and that Save
    /// kept the one it had.
    static func notice(for error: EditorSaveShortcutError?, binding: HotkeyBinding?, kept: HotkeyBinding) -> String {
        let keptText = "Save kept \(kept.displayTitle)."
        guard let binding else { return "That key can't be Save's shortcut; \(keptText)" }
        switch error {
        case .needsCommand, nil: return "Save needs ⌘; \(keptText)"
        case .takenByMenu(let title): return "\(binding.displayTitle) is \(title)'s key; \(keptText)"
        case .takenByHotkey(let action): return "\(binding.displayTitle) is \(action.title)'s shortcut; \(keptText)"
        }
    }
}

/// The recorder-enabled chip row the feature panes share under their headers
/// (S5/S10): the live keycaps of the pane's shortcuts, each one a recorder
/// over the SAME stored binding the Shortcuts pane's row edits, with the
/// pane's own recording session, its hidden capture field and the refusal
/// lines underneath. The row owns the whole recording lifecycle, so a pane
/// that renders it gets recording without carrying any state itself.
@MainActor
struct ShortcutChipRow: View {
    @ObservedObject var model: PreferencesModel
    /// The chips in display order, exactly the panes' own `headerChipOrder`
    /// tuples (the Specification the tests read through `headerChipSpecs`).
    let chips: [(label: String, action: HotkeyAction)]

    @StateObject private var recorder: ShortcutRecording

    init(
        model: PreferencesModel,
        chips: [(label: String, action: HotkeyAction)],
        recorder recorderOverride: ShortcutRecording? = nil
    ) {
        self.model = model
        self.chips = chips
        // The recording state is injectable on purpose: SwiftUI only
        // materialises a `@StateObject` inside a view hierarchy, so the
        // tests hand their own instance in and drive the very capture the
        // chip's keycap runs.
        _recorder = StateObject(wrappedValue: recorderOverride ?? ShortcutRecording(model: model))
    }

    /// The action this row is recording, for the panes' seams and tests.
    var recording: HotkeyAction? {
        recorder.recording
    }

    /// The capture the recorder's last attempt left — a refusal keeps the
    /// pane's words, an accepted binding macOS also answers carries the
    /// untick-it reminder (the Shortcuts pane's own wording, never a second
    /// spelling of it).
    var notice: String? {
        recorder.notice
    }

    /// Starts the recording for one of the row's actions (the keycap's tap).
    func start(_ action: HotkeyAction) {
        recorder.start(action)
    }

    /// The captured keystroke, routed into the recorder — the same state
    /// machine the Shortcuts pane's rows run.
    func capture(_ binding: HotkeyBinding?) {
        recorder.captured(binding)
    }

    /// Ends the recording without touching the map (esc, or the pane going
    /// away) — and lets the probe's temporary registrations go with it.
    func cancel() {
        recorder.cancel()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 14) {
                ForEach(chips.map(ShortcutChipSpec.init)) { spec in
                    ShortcutChip(
                        label: spec.label,
                        title: model.hotkeys[spec.action].displayTitle,
                        recording: recorder.recording == spec.action,
                        inactive: recorder.recording != nil && recorder.recording != spec.action,
                        start: { recorder.start(spec.action) }
                    )
                }
                Spacer(minLength: 0)
            }
            // The same refusal lines the Shortcuts pane shows: a system
            // rejection of the registration (which reverts the model and
            // keeps the previous binding armed) and the recorder's own
            // notice — never a second spelling of either.
            if let rejection = model.hotkeyRejection {
                RefusalNote(text: ShortcutsPane.rejectionText(rejection, model: model))
            }
            if let notice = recorder.notice {
                RefusalNote(text: notice)
            }
        }
        .background(
            KeyCaptureField(
                includesModifiers: true,
                active: recorder.recording != nil,
                onCapture: { recorder.captured($0) },
                onCancel: { recorder.cancel() }
            )
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
        )
        // Leaving the pane (or closing Settings) ends any recording, so the
        // probe's temporary registrations never linger — the rule the
        // Shortcuts pane has always kept.
        .onDisappear { recorder.cancel() }
    }
}
