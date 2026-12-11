import AppKit
import SwiftUI

// The keycap is the recorder (T6/S9): every shortcut row and every feature
// pane's header chip shows its binding inside the cap, and CLICKING THE CAP
// starts a recording — the next keystroke replaces the binding, esc cancels.
// The 21 Record buttons the panes carried are this click; the validation is
// never the cap's, it stays in the map's own `assigning` paths.

/// The keycap a shortcut row or a chip draws: the binding's display title
/// inside a key face. While it records, the face says so and the caption
/// beside it names the exit; while another recording holds the capture — or
/// the row is read-only, like the Recognise Text row — the cap is inert.
struct SettingsKeycap: View {
    /// The recording face's word (the old Record button's "Recording…").
    static let recordingTitle = "Recording…"

    /// The caption shown beside a recording cap: what to type and how to
    /// stop — the recording instructions the old pane's caption carried,
    /// now with the cap that takes them.
    static let recordingHint = "Press the new key — esc cancels"

    /// The binding's display title, read live by the caller.
    let title: String
    /// This cap is the one recording.
    var recording: Bool = false
    /// Another recording holds the capture: no tap. (The Recognise Text row
    /// used to set this for its read-only cap; the gesture joined the map in
    /// S7, so nothing is read-only any more.)
    var inactive: Bool = false
    /// Starts the recording; the pane behind it owns the validation.
    var start: () -> Void

    var body: some View {
        Button(action: start) {
            if recording {
                // The caption sits beside the cap where the row has room and
                // drops under it where it does not, always on one line, so a
                // narrow column never squeezes either of them.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 5) { face; hint }
                    VStack(alignment: .trailing, spacing: 3) { face; hint }
                }
            } else {
                face
            }
        }
        .buttonStyle(.plain)
        .disabled(inactive)
        .help(Text(verbatim: inactive ? title : "Click, then press the new combination — esc cancels"))
        .accessibilityLabel(Text(verbatim: recording ? "\(title) recording" : "Shortcut \(title), click to record"))
    }

    /// The key face on its rim, carrying the binding or the recording word.
    private var face: some View {
        Text(verbatim: recording ? Self.recordingTitle : title)
            .font(.system(size: 12, weight: .medium).monospacedDigit())
            // The face never gives up width: squeezed in a narrow column it
            // wrapped one letter per line into a tall box.
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            // The rim is the same shape offset a step down, so the cap reads
            // as pressable without a soft shadow anywhere.
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color(nsColor: .separatorColor).opacity(0.55))
                        .offset(y: 1.5)
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color(nsColor: .controlBackgroundColor))
                }
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(
                        recording ? Color(nsColor: .controlAccentColor) : Color(nsColor: .separatorColor),
                        lineWidth: recording ? 2 : 1
                    )
            )
    }

    /// What to type and how to stop, shown while this cap records.
    private var hint: some View {
        Text(Self.recordingHint)
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .fixedSize()
    }
}

/// The header chip a feature pane draws: the keycap (the recorder) beside
/// the shortcut's word, reading the live binding the Shortcuts pane edits.
struct ShortcutChip: View {
    let label: String
    let title: String
    var recording: Bool = false
    var inactive: Bool = false
    var start: () -> Void

    var body: some View {
        HStack(spacing: 5) {
            SettingsKeycap(
                title: title,
                recording: recording,
                inactive: inactive,
                start: start
            )
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: "\(label) shortcut \(title)\(recording ? ", recording" : "")"))
    }
}
