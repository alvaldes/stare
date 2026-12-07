import AppKit
import StareCore
import SwiftUI

/// The style strip (toolbar-style-strip S1): a slim row of the armed tool's
/// style choices, one click each. It shows only for a tool that has a style
/// (Blur, Arrow, Rectangle, Ellipse) and draws nothing for the others. The
/// overlay and the board host it in `ToolStylePanel`, beside the bar; the
/// capture editor floats it over the canvas under its bar.
struct ToolStyleStripView: View {
    @ObservedObject var state: EditorState
    /// A vertical bar stacks the choices in a column beside it.
    let vertical: Bool

    /// The armed tool's choices; empty when it has no style.
    var choices: [ToolStyleChoice] {
        state.styleStripTool.map(ToolStyleStrip.choices(for:)) ?? []
    }

    /// Whether `choice` is the armed one.
    func isChosen(_ choice: ToolStyleChoice) -> Bool {
        guard let tool = state.styleStripTool else { return false }
        return ToolStyleStrip.chosen(for: tool, in: state.toolStyles) == choice
    }

    /// A button's action: arms the choice (and its tool).
    func pick(_ choice: ToolStyleChoice) {
        guard let tool = state.styleStripTool else { return }
        state.chooseStyle(choice, for: tool)
    }

    var body: some View {
        if choices.isEmpty {
            EmptyView()
        } else {
            Group {
                if vertical {
                    VStack(spacing: 2) { buttons }
                } else {
                    HStack(spacing: 2) { buttons }
                }
            }
            .padding(4)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
            )
        }
    }

    @ViewBuilder
    private var buttons: some View {
        ForEach(choices, id: \.self) { choice in
            let chosen = isChosen(choice)
            Button { pick(choice) } label: {
                VStack(spacing: 3) {
                    ToolCellGlyph(glyph: ToolbarView.choiceGlyph(choice), marked: chosen)
                        .frame(width: 28, height: 20)
                    Text(verbatim: choice.title)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(chosen ? Color.white : Color.secondary)
                        .lineLimit(1)
                        .fixedSize()
                }
                .frame(minWidth: 58)
                .padding(.vertical, 4)
                .padding(.horizontal, 4)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(chosen ? Color.accentColor.opacity(0.55) : Color.clear)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(Text(verbatim: choice.help))
            .accessibilityLabel(Text(verbatim: choice.help))
            .accessibilityAddTraits(chosen ? [.isSelected] : [])
        }
    }
}

/// The strip's window on the overlay and the board: a small non-activating
/// panel beside the bar, a child of it, so a dragged bar takes it along. It
/// is placed by `ToolbarOverflowPlacement` — toward the middle of the screen,
/// never off the edge the bar is docked to — so the bar itself never changes
/// size or moves when the strip comes and goes.
final class ToolStylePanel: NSPanel {
    private let hosting: NSHostingView<ToolStyleStripView>
    private let state: EditorState

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(state: EditorState, vertical: Bool) {
        self.state = state
        hosting = NSHostingView(rootView: ToolStyleStripView(state: state, vertical: vertical))
        hosting.sizingOptions = [.intrinsicContentSize]
        super.init(
            contentRect: CGRect(origin: .zero, size: hosting.fittingSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        level = ToolbarOverflowPanel.panelLevel
        collectionBehavior = [.fullScreenAuxiliary, .stationary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        becomesKeyOnlyIfNeeded = true
        contentView = hosting
    }

    /// The strip view the panel hosts; the tests read its choices.
    var strip: ToolStyleStripView { hosting.rootView }

    /// Lays the choices along the bar's axis.
    func setVertical(_ vertical: Bool) {
        guard hosting.rootView.vertical != vertical else { return }
        hosting.rootView = ToolStyleStripView(state: state, vertical: vertical)
    }

    /// Puts the panel beside the bar, centred on `anchor` (the armed tool's
    /// cell) along the bar's axis, clamped into the visible frame.
    func place(beside barFrame: CGRect, border: ToolbarBorder, screen: NSScreen, anchor: CGPoint?) {
        hosting.layoutSubtreeIfNeeded()
        let rect = ToolbarOverflowPlacement.panelFrame(
            panelSize: hosting.fittingSize,
            barFrame: barFrame,
            border: border,
            visibleFrame: screen.visibleFrame,
            anchor: anchor
        )
        setFrame(rect, display: true)
    }
}
