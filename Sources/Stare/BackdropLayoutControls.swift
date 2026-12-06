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

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
            Picker("Amount", selection: $blur.amount) {
                ForEach(CaptureBackdropBlur.Amount.allCases, id: \.self) { amount in
                    Text(amount.title).tag(amount)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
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
        .disabled(!isEnabled)
        .help(isEnabled
            ? "How the picture behind the capture is blurred"
            : "Blur applies to a picture: this capture or a wallpaper")
    }
}
