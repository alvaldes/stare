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

    /// The armed tool's choices; empty when it has no style. The strip is
    /// only on screen while `visibleStyleStripTool` says so; the choices
    /// stay readable during its exit animation.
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
            // L8: on the strip, it stays open.
            .onHover { hovering in state.setStyleStripHovered(hovering) }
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

    /// The frame beside the bar, centred on `anchor` (the armed tool's cell)
    /// along the bar's axis, clamped into the visible frame.
    func frame(beside barFrame: CGRect, border: ToolbarBorder, screen: NSScreen, anchor: CGPoint?) -> CGRect {
        hosting.layoutSubtreeIfNeeded()
        return ToolbarOverflowPlacement.panelFrame(
            panelSize: hosting.fittingSize,
            barFrame: barFrame,
            border: border,
            visibleFrame: screen.visibleFrame,
            anchor: anchor
        )
    }

    // MARK: Entrance and exit (L8)

    static let showDuration: TimeInterval = 0.18
    static let hideDuration: TimeInterval = 0.14
    /// How far the strip travels from the bar as it comes in.
    static let travel: CGFloat = 6

    /// Whether the strip is shown or on its way in; false once it starts
    /// leaving.
    private(set) var isPresented = false
    private var generation = 0

    /// The frame shifted `travel` points toward the bar: where the strip
    /// comes from and goes back to.
    static func tuckedFrame(_ frame: CGRect, toward barFrame: CGRect, reduceMotion: Bool) -> CGRect {
        guard !reduceMotion else { return frame }
        let dx = barFrame.midX - frame.midX
        let dy = barFrame.midY - frame.midY
        if abs(dx) > abs(dy) {
            return frame.offsetBy(dx: dx > 0 ? travel : -travel, dy: 0)
        }
        return frame.offsetBy(dx: 0, dy: dy > 0 ? travel : -travel)
    }

    /// Shows the strip at `target`: sliding out from the bar and fading in
    /// when it was not on screen, simply moving there when it already was.
    func present(at target: CGRect, barFrame: CGRect, reduceMotion: Bool) {
        generation += 1
        if isPresented, isVisible {
            setFrame(target, display: true)
            return
        }
        isPresented = true
        if !isVisible {
            setFrame(Self.tuckedFrame(target, toward: barFrame, reduceMotion: reduceMotion), display: false)
            alphaValue = 0
        }
        orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.showDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            animator().setFrame(target, display: true)
            animator().alphaValue = 1
        }
    }

    /// Takes the strip away: fading and tucking back toward the bar, then
    /// off screen. `then` runs once it is gone (not when a show interrupts).
    func dismiss(barFrame: CGRect, reduceMotion: Bool, animated: Bool, then: @escaping () -> Void) {
        guard isPresented || isVisible else { return }
        isPresented = false
        generation += 1
        let mine = generation
        guard animated, isVisible else {
            alphaValue = 0
            orderOut(nil)
            then()
            return
        }
        let tucked = Self.tuckedFrame(frame, toward: barFrame, reduceMotion: reduceMotion)
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = Self.hideDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            animator().setFrame(tucked, display: true)
            animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.generation == mine else { return }
                self.orderOut(nil)
                then()
            }
        })
    }
}
