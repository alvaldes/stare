import AppKit
import StareCore
import SwiftUI

/// The canvas-ratio menu (backdrop-ratio S2): one control shared by the
/// Settings pane and the editor's background panel, so both list the same
/// ratios in the same order and neither can drift from the model's cases.
struct BackdropRatioPicker: View {
    @Binding var selection: CaptureBackdropRatio

    var body: some View {
        Picker("Ratio", selection: $selection) {
            ForEach(CaptureBackdropRatio.allCases, id: \.self) { ratio in
                Text(ratio.title).tag(ratio)
            }
        }
        .pickerStyle(.menu)
        .labelsHidden()
    }
}

/// The 3×3 alignment grid (backdrop-ratio S3): where the capture sits inside
/// a canvas larger than it needs. Each cell is a position, laid out the way
/// it places the capture, so the grid reads as a tiny map of the frame. A
/// `.disabled` from the caller dims and blocks it through the environment —
/// the plain buttons need nothing of their own for that.
struct BackdropAlignmentGrid: View {
    @Binding var selection: CaptureBackdropAlignment

    private static let rows: [[CaptureBackdropAlignment]] = [
        [.topLeading, .top, .topTrailing],
        [.leading, .center, .trailing],
        [.bottomLeading, .bottom, .bottomTrailing],
    ]
    private static let cell: CGFloat = 14
    private static let spacing: CGFloat = 3

    var body: some View {
        VStack(spacing: Self.spacing) {
            ForEach(Self.rows, id: \.self) { row in
                HStack(spacing: Self.spacing) {
                    ForEach(row, id: \.self) { alignment in
                        cellButton(alignment)
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Alignment")
    }

    private func cellButton(_ alignment: CaptureBackdropAlignment) -> some View {
        let selected = alignment == selection
        return Button {
            selection = alignment
        } label: {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(selected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.quaternary))
                .frame(width: Self.cell, height: Self.cell)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(Self.label(for: alignment))
        .accessibilityLabel(Self.label(for: alignment))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// The name a person hears for each position.
    static func label(for alignment: CaptureBackdropAlignment) -> String {
        switch alignment {
        case .topLeading: return "Top left"
        case .top: return "Top"
        case .topTrailing: return "Top right"
        case .leading: return "Left"
        case .center: return "Centre"
        case .trailing: return "Right"
        case .bottomLeading: return "Bottom left"
        case .bottom: return "Bottom"
        case .bottomTrailing: return "Bottom right"
        }
    }
}

/// The blur of the image source behind the capture (background-tool S2):
/// an amount and a style, shared by the Settings pane and the editor's
/// background panel so both offer the same model. Over a source a blur
/// changes nothing for (a gradient, a colour, None) it stays drawn but
/// disabled, so the panel never jumps; the style waits for an amount.
struct BackdropBlurControls: View {
    let title: String
    @Binding var blur: CaptureBackdropBlur
    let isEnabled: Bool

    private var amountPicker: some View {
        Picker("Amount", selection: $blur.amount) {
            ForEach(CaptureBackdropBlur.Amount.allCases, id: \.self) { amount in
                Text(amount.title).tag(amount)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
            // background-tool S9: the four amounts at the largest size that
            // FITS the column. Wider than its column, the segmented control
            // overflowed — "Strong" was cut, and the row shifted whenever a
            // slider's value changed width.
            ViewThatFits(in: .horizontal) {
                amountPicker.controlSize(.small)
                amountPicker.controlSize(.mini)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Picker("Style", selection: $blur.style) {
                ForEach(CaptureBackdropBlur.Style.allCases, id: \.self) { style in
                    Text(style.title).tag(style)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .disabled(blur.isNone)
        }
        .controlSize(.small)
        .frame(maxWidth: .infinity, alignment: .leading)
        .disabled(!isEnabled)
        .help(isEnabled
            ? "How the picture behind the capture is blurred"
            : "Blur applies to a picture: this capture or a wallpaper")
    }
}

/// The Plain colour category's own-colour tile (background-tool S4): a
/// rainbow well that opens the system colour panel, or — once a custom
/// colour is the background — that colour with the selection ring. Shared
/// by the Settings pane and the editor's background panel.
struct BackdropCustomColourTile: View {
    /// The custom colour the background paints, nil when it is not one.
    let current: CaptureBackdropLibrary.RGB?
    let size: CGFloat
    let onPick: (CaptureBackdropLibrary.RGB) -> Void

    var body: some View {
        Button {
            BackdropColourPanel.shared.open(with: current, onChange: onPick)
        } label: {
            Group {
                if let current {
                    Rectangle().fill(Color(nsColor: BackdropColourPanel.nsColor(current)))
                } else {
                    AngularGradient(
                        colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red],
                        center: .center)
                }
            }
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .overlay(
                RoundedRectangle(cornerRadius: 5)
                    .strokeBorder(current != nil ? Color.accentColor : Color.clear, lineWidth: current != nil ? 2 : 0)
            )
        }
        .buttonStyle(.plain)
        .help("Custom colour…")
        .accessibilityLabel(current.map { "Custom colour \($0.hex)" } ?? "Custom colour")
    }
}

/// The bridge to the shared system colour panel: one owner at a time — the
/// last tile that opened it — receives the colours the person moves through.
@MainActor
final class BackdropColourPanel: NSObject {
    static let shared = BackdropColourPanel()
    private var onChange: ((CaptureBackdropLibrary.RGB) -> Void)?

    func open(with initial: CaptureBackdropLibrary.RGB?, onChange: @escaping (CaptureBackdropLibrary.RGB) -> Void) {
        let panel = NSColorPanel.shared
        // Detach first, so seeding the panel's colour does not report it back.
        panel.setTarget(nil)
        panel.showsAlpha = false
        if let initial { panel.color = Self.nsColor(initial) }
        self.onChange = onChange
        panel.isContinuous = true
        panel.setTarget(self)
        panel.setAction(#selector(colourChanged(_:)))
        panel.orderFront(nil)
    }

    @objc private func colourChanged(_ sender: NSColorPanel) {
        guard let rgb = Self.rgb(from: sender.color) else { return }
        onChange?(rgb)
    }

    /// The panel's colour in sRGB — the space the backdrop paints in — or
    /// nil for a colour that has no sRGB form (a pattern).
    static func rgb(from colour: NSColor) -> CaptureBackdropLibrary.RGB? {
        guard let srgb = colour.usingColorSpace(.sRGB) else { return nil }
        return CaptureBackdropLibrary.RGB(
            red: Double(srgb.redComponent), green: Double(srgb.greenComponent), blue: Double(srgb.blueComponent))
    }

    static func nsColor(_ rgb: CaptureBackdropLibrary.RGB) -> NSColor {
        NSColor(srgbRed: rgb.red, green: rgb.green, blue: rgb.blue, alpha: 1)
    }
}

/// The presets bar (background-tool S8), shared by the editor's background
/// panel and Settings → Backdrop so both work the same: a dropdown that
/// SELECTS — its label and checkmark name the preset the current look is —
/// and beside it `+`, rename and delete. `+` asks for a name (empty keeps
/// the default "Preset N") with Create and Cancel; rename asks for the new
/// one; both act on nothing until confirmed. Rename and delete act on the
/// selected preset, so they are disabled while the look matches none.
struct BackdropPresetsBar: View {
    let presets: [CaptureBackdropPreset]
    let current: CaptureBackdropStyle
    let onApply: (Int) -> Void
    let onCreate: (String) -> Void
    let onRename: (Int, String) -> Void
    let onDelete: (Int) -> Void

    private enum Prompt: Equatable {
        case create
        case rename(Int)
    }
    @State private var prompt: Prompt?
    @State private var draft = ""

    private var selected: Int? { presets.selectedIndex(for: current) }

    var body: some View {
        HStack(spacing: 6) {
            Menu {
                if presets.isEmpty {
                    Text("No presets yet")
                } else {
                    ForEach(presets.indices, id: \.self) { index in
                        Toggle(isOn: Binding(
                            get: { index == selected },
                            set: { _ in onApply(index) }
                        )) {
                            Text(presets[index].name)
                        }
                    }
                }
            } label: {
                Text(selected.map { presets[$0].name } ?? "Presets…")
                    .font(.system(size: 11))
                    .lineLimit(1)
            }
            .menuStyle(.borderlessButton)
            .focusEffectDisabled()
            .frame(maxWidth: .infinity, alignment: .leading)
            .help("Choose a saved look")

            iconButton("plus", help: "Save the current look as a new preset") {
                draft = ""
                prompt = .create
            }
            iconButton("pencil", help: "Rename the selected preset") {
                guard let selected else { return }
                draft = presets[selected].name
                prompt = .rename(selected)
            }
            .disabled(selected == nil)
            iconButton("trash", help: "Delete the selected preset") {
                guard let selected else { return }
                onDelete(selected)
            }
            .disabled(selected == nil)
        }
        .alert(promptTitle, isPresented: Binding(
            get: { prompt != nil },
            set: { if !$0 { prompt = nil } }
        )) {
            TextField(
                "Name", text: $draft,
                prompt: Text(CaptureBackdropPreset.defaultName(existing: presets.count)))
            Button(prompt == .create ? "Create" : "Rename") {
                switch prompt {
                case .create:
                    onCreate(CaptureBackdropPreset.resolvedName(draft, existing: presets.count))
                case .rename(let index):
                    onRename(index, draft)
                case nil:
                    break
                }
                prompt = nil
            }
            Button("Cancel", role: .cancel) {
                prompt = nil
            }
        } message: {
            Text(prompt == .create
                ? "Leave it empty to call it \(CaptureBackdropPreset.defaultName(existing: presets.count))."
                : "")
        }
    }

    private var promptTitle: String {
        prompt == .create ? "New preset" : "Rename preset"
    }

    private func iconButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .medium))
                .frame(width: 18, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .focusEffectDisabled()
        .help(help)
        .accessibilityLabel(help)
    }
}
