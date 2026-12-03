import AppKit
import SwiftUI
import StareCore
import UniformTypeIdentifiers

/// The organiser's drag wire payload: a placed draft item, or the pool's
/// Separator source chip. Only the drag's wire format is internal — nothing
/// here is persisted; the stored format (`ToolbarLayoutItem`, the layout
/// draft, UserDefaults) keeps naming placed separators exactly as it always
/// did. The distinction exists because the pool's Separator chip and a
/// placed separator used to share `ToolbarLayoutItem.separator.identifier`,
/// so a pool target could not tell "add a separator" from "take the placed
/// one off the bar" — and a source-chip drop onto the pool deleted the
/// placed one (the verifier's regression).
enum ToolbarDragPayload: Equatable {
    /// A drag of a draft item: a placed bar item, or a pool tool.
    case item(ToolbarLayoutItem)
    /// The pool's Separator chip: "add a separator to the bar". The chip is
    /// a source, never a drag of a placed separator.
    case addSeparator

    /// The token the source chip drags. Deliberately not decodable as any
    /// `ToolbarLayoutItem` (no `tool:` prefix, not the `separator` token):
    /// the pool's targets must be able to tell the source chip apart from a
    /// drag of a placed separator, and no stored document can ever mistake
    /// the token for an item.
    static let addSeparatorToken = "add-separator"

    /// The wire string the drag carries: the item's stable identifier
    /// (`ToolbarLayoutItem.identifier`) or the source chip's token.
    var wire: String {
        switch self {
        case .item(let item): item.identifier
        case .addSeparator: Self.addSeparatorToken
        }
    }

    /// The payload a wire string names; anything unrecognised drops.
    init?(wire: String) {
        if wire == Self.addSeparatorToken {
            self = .addSeparator
        } else if let item = ToolbarLayoutItem(identifier: wire) {
            self = .item(item)
        } else {
            return nil
        }
    }

    /// The provider a drag of this payload carries: plain text, the format
    /// both the drag source and every drop target read without a custom
    /// UTType.
    var provider: NSItemProvider { NSItemProvider(object: wire as NSString) }
}

/// An action that lives in the palette itself, so the editor needs no second bar.
/// `isSelected` marks it as the palette's one armed item (S6), in the same
/// accent style the tool buttons mark theirs — the crop uses this, copy and
/// save stay plain.
///
/// The save control (editor-save-in-place, the owner's second report)
/// extends the struct with a labelled split shape: an action with `label`
/// is drawn as ONE labelled control whose click arm carries the action's
/// own words and whose attached menu carries the secondary commands, each
/// under its own visible label.
struct ToolbarAction: Identifiable {
    let id = UUID()
    /// The SF Symbol the plain glyph cell draws; empty when a `label` names
    /// the click arm in words instead.
    let symbolName: String
    let help: String
    /// S1 (E9): the control's accessible name and hint. The surface that
    /// builds the action knows its own words ("Background", "Key G. Opens the
    /// background panel."); the bar draws them and never invents them. nil
    /// falls back to the tooltip, which is the shipped `help` for every action
    /// that carries no key.
    var accessibilityLabel: String? = nil
    var accessibilityHint: String? = nil
    var isSelected: Bool = false
    let handler: () -> Void
    /// The click arm's own words (editor-save-in-place, the control
    /// decision). When present the bar draws one labelled split control
    /// instead of a glyph cell: the words say what the click does — no
    /// tooltip asked, no glyph guessed — and `menuItems` becomes the
    /// control's menu. nil keeps the plain glyph cell.
    var label: String? = nil
    /// The split control's menu: the secondary commands, each its own
    /// visible label ("Save As…"). Empty keeps a plain button with no menu
    /// arm.
    var menuItems: [MenuItem] = []
    /// E11/S5: the ONE cell a popover the surface presents is allowed to
    /// anchor to, reported to the surface's own hook. Surface-neutral: today
    /// only the capture editor's chrome sets it — on its Background action,
    /// whose panel pops over the chrome with its arrow pointing at the
    /// button instead of at the whole bar — and the bar itself stays
    /// neutral, reporting that cell's frame when the surface asks for it,
    /// the way the `⁞` reports its own frame (`onOverflowFrame`). Off
    /// (the default) every other action stays exactly what it drew.
    var anchorsPop: Bool = false

    struct MenuItem: Identifiable {
        let title: String
        let handler: () -> Void
        var id: String { title }
    }

    init(
        symbolName: String = "",
        help: String,
        accessibilityLabel: String? = nil,
        accessibilityHint: String? = nil,
        isSelected: Bool = false,
        handler: @escaping () -> Void,
        label: String? = nil,
        menuItems: [MenuItem] = [],
        anchorsPop: Bool = false
    ) {
        self.symbolName = symbolName
        self.help = help
        self.accessibilityLabel = accessibilityLabel
        self.accessibilityHint = accessibilityHint
        self.isSelected = isSelected
        self.handler = handler
        self.label = label
        self.menuItems = menuItems
        self.anchorsPop = anchorsPop
    }

    /// Whether the bar draws the AppKit-backed labelled split control
    /// (exposed so the tests pin the shape decision without AppKit
    /// internals).
    var isLabelledSplit: Bool { label != nil }
}

/// The `⠇⠇` grab handle after the close button (T3/S4). An AppKit view
/// because both actions it owns are window-level: dragging calls the window's
/// own `performDrag` — the same move path the bar's background already has —
/// and right-clicking resets the palette to the anchor the app persists, the
/// path `ToolbarPanel.requestPositionReset()` provides (S12 ties that default
/// to the orientation/border settings later).
private struct ToolbarGripper: NSViewRepresentable {
    func makeNSView(context: Context) -> ToolbarGripperView { ToolbarGripperView() }
    func updateNSView(_ nsView: ToolbarGripperView, context: Context) {}
}

/// The dots the gripper shows (T5/S5), drawn by SwiftUI with the same
/// `Color.secondary` the bar's other items use. The dots used to be drawn by
/// the AppKit view itself with `NSColor.secondaryLabelColor`: measured over
/// the bar's material the AppKit fill stayed near-constant across system
/// appearances (≈128/255 in light, ≈124/255 in dark) while the SwiftUI glyphs
/// tracked the appearance (≈120 light, ≈151 dark) — the hosted NSView's draw
/// does not receive the vibrancy treatment the material gives the SwiftUI
/// content, so in light the dots washed out on the white bar and in dark they
/// went dim. Drawing them in SwiftUI puts them in the same colour resolution
/// path as every glyph, which the render test pins in both appearances.
private struct ToolbarGripperDots: View {
    var body: some View {
        GeometryReader { geo in
            // Centred 2×3 grid: the same origin math the view's old `draw`
            // used, expressed as offsets from the centre of the hit area.
            let pitchX: CGFloat = 6
            let pitchY: CGFloat = 5
            let dot: CGFloat = 3
            let gridWidth = CGFloat(ToolbarGripperSpec.dotColumns - 1) * pitchX + dot
            let gridHeight = CGFloat(ToolbarGripperSpec.dotRows - 1) * pitchY + dot
            ZStack(alignment: .center) {
                ForEach(0..<ToolbarGripperSpec.dotColumns, id: \.self) { column in
                    ForEach(0..<ToolbarGripperSpec.dotRows, id: \.self) { row in
                        Circle()
                            .fill(.secondary)
                            .frame(width: dot, height: dot)
                            .offset(
                                x: CGFloat(column) * pitchX - (gridWidth - dot) / 2,
                                y: CGFloat(row) * pitchY - (gridHeight - dot) / 2
                            )
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}

/// The handle itself: a hit area big enough to grab, over the SwiftUI-drawn
/// `ToolbarGripperDots` (T5/S5) — the view itself draws nothing, so the dots
/// render through the same appearance path as the bar's other glyphs.
final class ToolbarGripperView: NSView {
    /// Whether the gripper's own drag is running (T2/S3). While it does, the
    /// cursor is the closed hand — the same pair the board's pan shows.
    private(set) var isDragging = false

    /// The cursor the gripper shows while hovered (T2/S3): an open hand, or a
    /// closed one while the drag runs. Every cursor path below serves this
    /// one answer, so hover and drag can never disagree.
    var hoverCursor: NSCursor { isDragging ? .closedHand : .openHand }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        toolTip = ToolbarGripperSpec.tooltip
        setAccessibilityElement(true)
        setAccessibilityLabel(ToolbarGripperSpec.tooltip)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("ToolbarGripperView is created in code only")
    }

    override var intrinsicContentSize: NSSize {
        // Comfortably wider than the dots themselves, so the whole area grabs.
        NSSize(width: 16, height: 26)
    }

    override func mouseDown(with event: NSEvent) {
        beginDrag()
        window?.performDrag(with: event)
        endDrag()
    }

    override func rightMouseDown(with event: NSEvent) {
        ToolbarPanel.requestPositionReset()
    }

    /// Opens the drag (T2/S3): the closed hand takes over, exactly like the
    /// board's pan. Split from `mouseDown` so the selftest and the unit tests
    /// can pin the hand pair without performing a real window drag.
    func beginDrag() {
        isDragging = true
        NSCursor.closedHand.set()
    }

    /// Closes the drag (T2/S3): the pointer is over the gripper still after
    /// the move, so the open hand returns — never a stale closed hand or
    /// arrow left by the bar.
    func endDrag() {
        isDragging = false
        NSCursor.openHand.set()
    }

    /// The drag ends because the view is going away (T2/S3): forget the drag
    /// state and hand the cursor back as the neutral arrow — whatever sits
    /// under the bar (overlay or board) owns the real cursor next and
    /// re-asserts it on its first pointer event.
    func abandonDrag() {
        isDragging = false
        NSCursor.arrow.set()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { abandonDrag() }
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: hoverCursor)
    }

    /// The gripper's frame in window coordinates (T2/S3): what the bar's
    /// cursor arbitration reads to stand its hand down from over this rect.
    var frameInWindow: NSRect {
        convert(bounds, to: nil)
    }

    // MARK: Bar cursor arbitration (T6/S6)

    /// The cursor the bar shows for a pointer at `point` in window
    /// coordinates (T6/S6): the gripper's hand pair inside the gripper's
    /// frame, the arrow everywhere else on the bar. This is the one decision
    /// the overlay's cursor monitor applies (S6), split out here so the tests
    /// pin the arbitration without a live pointer over the panel.
    static func barCursor(at point: CGPoint, in window: NSWindow) -> NSCursor {
        locate(in: window)?.cursor(atWindowPoint: point) ?? .arrow
    }

    /// The answer for one pointer position over this bar: the hover pair over
    /// the gripper's own rect, the arrow off it. An instance method so the
    /// drag state is read live — closed hand while the drag runs.
    func cursor(atWindowPoint point: CGPoint) -> NSCursor {
        frameInWindow.contains(point) ? hoverCursor : .arrow
    }

    /// The gripper subview in `window`'s content tree, if present (T6/S6):
    /// the representable nests it below SwiftUI's intermediate views, so the
    /// lookup walks the tree — shallow, and only ever run when the pointer
    /// moves over the bar. Mirrors the hosting view's own private lookup.
    static func locate(in window: NSWindow) -> ToolbarGripperView? {
        guard var stack = window.contentView.map({ [$0] }) else { return nil }
        while let view = stack.popLast() {
            if let gripper = view as? ToolbarGripperView { return gripper }
            stack.append(contentsOf: view.subviews)
        }
        return nil
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(
            NSTrackingArea(
                rect: bounds,
                options: [.cursorUpdate, .activeAlways, .inVisibleRect],
                owner: self,
                userInfo: nil
            )
        )
    }

    /// `.activeAlways` mirrors the overlay's own cursor discipline: the bar
    /// floats above other apps, so its pointers must hold while Stare is not
    /// the active one, which cursor rectangles alone do not allow.
    override func cursorUpdate(with event: NSEvent) {
        hoverCursor.set()
    }
}

/// The Settings organiser's hooks on the real bar (T6/S5). The preview
/// embeds `ToolbarView` itself — not a mock — and installs these hooks so
/// every placeable item becomes a drag source and a two-sided drop target:
/// what the user arranges is the bar. The plain drawing bar installs
/// nothing and behaves exactly as before.
struct ToolbarOrganiserHooks {
    /// The side of the target item a drop landed on.
    enum Edge { case before, after }

    /// Builds the drag payload for `item`: its payload's wire string as
    /// plain text — the stable identifier (`ToolbarLayoutItem.identifier`)
    /// a placed item's drag carries. The payload names the item, never a
    /// slot, so both zones of the organiser decode the same wire format and
    /// a drag can start in the pool and land on the bar or the other way
    /// round, and it stays meaningful however the draft changes while the
    /// drag is in flight. Plain text because an `NSString` provider is the
    /// format both the drag source and every drop target read without
    /// registering a custom UTType.
    var dragProvider: (ToolbarLayoutItem) -> NSItemProvider
    /// Handles a drop of `payload` on the given side of `target`. Main-actor
    /// typed on purpose (S5, verifier finding): the drop path hops to the
    /// main actor before it delivers anything, so the handlers here can
    /// mutate the `@MainActor` `PreferencesModel` without a second hop.
    var drop: @MainActor (ToolbarLayoutItem, Edge, ToolbarLayoutItem) -> Void
    /// Handles the pool's Separator source chip dropped on the bar (S3):
    /// one drop adds one divider at the dropped spot. Only the bar's slots
    /// route it — the pool's targets refuse the source payload (a separator
    /// is never a pool item), so a source chip can only ever join the bar.
    var sourceDrop: @MainActor (ToolbarLayoutItem, Edge) -> Void
    /// Which items cannot leave the bar (T3/S2): the pool refuses their
    /// drag-out and the preview marks them fixed. Nil — the default, on
    /// every surface but the organiser — means everything placed can leave.
    var fixed: ((ToolbarLayoutItem) -> Bool)?
    /// Takes the item at that index off the bar — the separator right-clicked in
    /// the preview. Separators all carry the same value, so only the position
    /// names one.
    var removeItem: (@MainActor (Int) -> Void)? = nil

    /// The item-only view of the shared payload hop: decodes the wire and
    /// delivers every payload that names a `ToolbarLayoutItem`. The tests
    /// pin the hop through this seam with item payloads; the delegates
    /// themselves use `deliverDragPayload`, because the pool's Separator
    /// source chip drags a wire string that names no item.
    static func deliverPayload(
        of provider: NSItemProvider,
        onMain deliver: @escaping @MainActor (ToolbarLayoutItem) -> Void
    ) {
        deliverDragPayload(of: provider) { payload in
            if case .item(let item) = payload { deliver(item) }
        }
    }

    /// The single payload hop (S5, verifier finding): the completion of
    /// `NSItemProvider.loadObject` is NOT the main thread — pinned by
    /// `SettingsOrganiserDropTests.testALoadObjectCompletionCallsBackOffTheMainThread`
    /// — and everything downstream of it touches the `@MainActor`
    /// `PreferencesModel`. Applying a drop straight from the completion ran
    /// the read-modify-write off main, where two quick drops could read the
    /// same draft and lose one, and `persist()` hit UserDefaults off main.
    /// The completion therefore only decodes the payload; it is delivered
    /// on the main actor, always, so the applications serialize and both
    /// land.
    static func deliverDragPayload(
        of provider: NSItemProvider,
        onMain deliver: @escaping @MainActor (ToolbarDragPayload) -> Void
    ) {
        provider.loadObject(ofClass: NSString.self) { object, _ in
            guard let raw = object as? String, let payload = ToolbarDragPayload(wire: raw) else { return }
            Task { @MainActor in deliver(payload) }
        }
    }
}

/// The measured sizes of the bar's items for the organiser: a drop's side
/// needs the item's own midpoint, and the background GeometryReader passes
/// it up to the bar that hosts the drop targets.
private struct ToolbarItemSizeKey: PreferenceKey {
    static var defaultValue: [ToolbarLayoutItem: CGSize] { [:] }
    static func reduce(
        value: inout [ToolbarLayoutItem: CGSize],
        nextValue: () -> [ToolbarLayoutItem: CGSize]
    ) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

/// The drop delegate one organiser slot uses: the drop's position inside the
/// item decides the side — before its midpoint, after it. The payload is the
/// item's stable identifier, decoded the same way in every zone.
struct ToolbarSlotDropDelegate: DropDelegate {
    let target: ToolbarLayoutItem
    let size: CGSize
    let axisVertical: Bool
    let onDrop: @MainActor (ToolbarLayoutItem, ToolbarOrganiserHooks.Edge, ToolbarLayoutItem) -> Void
    /// The route for the pool's Separator source chip ("add a separator"),
    /// whose wire string names no `ToolbarLayoutItem`. The bar's slots
    /// install it; the pool's targets leave it nil — a separator is never a
    /// pool item, so a source drop there changes nothing. Defaulted, so the
    /// plain item-payload delegates (and the tests that pin their hop) need
    /// not mention it.
    var onSourceDrop: (@MainActor (ToolbarLayoutItem, ToolbarOrganiserHooks.Edge) -> Void)? = nil

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        guard let provider = info.itemProviders(for: [UTType.plainText]).first else { return false }
        let centre = axisVertical ? size.height / 2 : size.width / 2
        let along = axisVertical ? info.location.y : info.location.x
        let edge: ToolbarOrganiserHooks.Edge = along < centre ? .before : .after
        dropPayload(from: provider, edge: edge)
        return true
    }

    /// Decodes `provider`'s payload and delivers it through the organiser's
    /// main-actor hop (see `ToolbarOrganiserHooks.deliverPayload`). Split
    /// from `performDrop` — `DropInfo` cannot be constructed by anything but
    /// SwiftUI, so this seam is how the tests fire a real drop's payload path
    /// from a background queue.
    func dropPayload(from provider: NSItemProvider, edge: ToolbarOrganiserHooks.Edge) {
        ToolbarOrganiserHooks.deliverDragPayload(of: provider) { payload in
            switch payload {
            case .item(let item):
                self.onDrop(self.target, edge, item)
            case .addSeparator:
                // The pool's Separator source chip: only the bar's slots
                // install `onSourceDrop`, so a source drop joins the bar as
                // a divider (S3) and a drop on any pool target — which
                // leaves it nil — changes nothing.
                self.onSourceDrop?(self.target, edge)
            }
        }
    }
}

struct ToolbarView: View {
    /// S5: the ONE tooltip the tool cells build — the tool's name plus the
    /// user's key, read off the live map the router resolves against, so a
    /// rebound Arrow reads "Arrow (W)" and the shipped map keeps the
    /// familiar "Arrow (A)". Static so a test can pin the wording without
    /// building the chrome.
    static func toolTooltip(for tool: Tool, shortcuts: ToolShortcutMap) -> String {
        "\(tool.displayName) (\(shortcuts[tool]))"
    }

    @ObservedObject var state: EditorState
    let onUndo: () -> Void
    let onRedo: () -> Void
    let onClear: () -> Void
    let onDone: () -> Void
    var extraActions: [ToolbarAction] = []
    /// Whiteboard page controls (T6): shown while the board is open and the
    /// callbacks exist, hidden in the plain overlay and the editor bar.
    var onPreviousPage: (() -> Void)? = nil
    var onNextPage: (() -> Void)? = nil
    /// Whiteboard delete affordance (T12/S9): nil hides it (the plain overlay
    /// and the editor bar never show it). Disabled while one page remains,
    /// since the board can never go empty.
    var onDeletePage: (() -> Void)? = nil
    /// The clear button's tooltip (S2): the capture editor passes "Clear all
    /// marks" — its Escape closes the window, so no key belongs there — while
    /// the default keeps the shipped "Clear all (esc)", true where Escape
    /// really does clear the marks (the drawing overlay, S9).
    var clearHelp: String = "Clear all (esc)"
    /// Whether the bar draws the window chrome's tail (S4): the close button
    /// and the gripper. The overlay's bar and the whiteboard keep both — the
    /// floating bar needs the grab handle and its Done button — while the
    /// capture editor's chrome lives inside its own titled window, whose
    /// close traffic light already closes it (Escape does too), so neither
    /// item belongs there. The outside bar's default keeps the tail exactly
    /// as it always was; `ToolbarGripperTests` pins that tail on the static.
    var showsWindowChrome: Bool = true
    /// The tools the bar offers. Nil (the default) means the drawing toolbar:
    /// the section follows the persisted tool layout (T8/S10) mirrored in the
    /// state, so a Settings change re-lays the bar live. A non-nil value is a
    /// fixed palette — the capture editor passes the tools that can work over
    /// a still image, so no dead button is shown and the configurable layout
    /// never touches that surface.
    var toolGroups: [[Tool]]? = nil
    /// The exact items the bar draws (T6/S5): nil (the default) means the
    /// drawing toolbar follows the persisted layout's item list mirrored in
    /// the state, so a Settings change re-lays the bar live. A non-nil value
    /// pins the items — the Settings organiser's live preview passes the
    /// draft, so what the user arranges is what this bar shows.
    var toolItems: [ToolbarLayoutItem]? = nil
    /// The tools behind the `⁞` (S1/S2): nil (the default) means the drawing
    /// toolbar reads them from the persisted layout mirrored in the state, so
    /// a Settings change re-lays the overflow live. A non-nil value pins them
    /// — the Settings organiser's preview passes the draft's pool, never the
    /// saved one. An empty list draws no `⁞` at all.
    var toolPool: [Tool]? = nil
    /// The Settings organiser hooks (T6/S5): nil keeps the bar inert, exactly
    /// as every surface outside the organiser needs.
    var organiser: ToolbarOrganiserHooks? = nil

    /// S9/S6: the shape tools' style menus. When on, the Rectangle, Ellipse
    /// and Arrow cells each carry a small chevron INSIDE their own cell's
    /// bottom-right corner — the cell stays 28×26, so the bar never gets
    /// wider — and a click on the chevron or a right click on the cell opens
    /// the style menu, the way the Save split's chevron and the spotlight's
    /// context menu already work. “Outline”/“Filled” (the ONE shared
    /// `state.shapesFilled` the key `9` toggles) and “Open head”/“Filled
    /// head” (`state.arrowHeadStyle`); picking an option also arms that tool.
    /// The default is OFF — the drawing overlay's and the whiteboard's bar is
    /// byte-for-byte what it always was (S9): no chevron, no menu, no icon
    /// change. The capture editor's chrome is the one surface that opts in
    /// (`EditorChrome.chromeToolbar`).
    var shapeStyleMenus: Bool = false

    /// How the `⁞` shows what it hides (T6): the real bar asks the controller
    /// for the extras panel, which opens beside the bar; the Settings preview
    /// expands inside the pill instead, because a preview has no second window
    /// to open and the expansion is how it shows what is behind the button.
    enum OverflowPresentation: Equatable {
        case panel
        case inline
        /// Draw the button, do nothing with it: the Settings preview shows that
        /// the bar has one without pretending to open anything there.
        case inert
    }

    var overflowPresentation: OverflowPresentation = .panel

    /// Asked to open or close the extras panel (T6). Nil keeps the inline
    /// behaviour, which is what every surface other than the real bar wants.
    var onOverflowToggle: (() -> Void)? = nil

    /// Where the `⁞` sits, in the window's own top-left space (SwiftUI's
    /// `.global`), so the panel can centre on the button that opened it. The
    /// controller flips it into screen coordinates.
    var onOverflowFrame: ((CGRect) -> Void)? = nil
    /// E11/S5: where the one `anchorsPop` cell sits, in the same
    /// window's own top-left space, so the capture editor's chrome can
    /// anchor the background panel's pop to the Background button the way
    /// the extras panel centres on the `⁞`. Nil keeps the hook inert — every
    /// surface other than the editor's chrome, unchanged (S6).
    var onBackgroundFrame: ((CGRect) -> Void)? = nil
    /// The organiser's measured item sizes, for the drop targets' midpoints.
    @State private var itemSizes: [ToolbarLayoutItem: CGSize] = [:]

    /// Whether the `⁞` is open (S1): the extras sit beside the bar, in the
    /// same pill, only while this is true. A fresh overlay starts closed, so
    /// a new drawing session always starts on the short bar.
    @State private var isOverflowOpen = false

    /// The tools behind the `⁞` (S1/S2): the pool, which is everything the bar
    /// does not draw. The capture editor's fixed palette has no overflow — its
    /// tools are already narrowed to what works over a still image.
    var hiddenTools: [Tool] {
        guard toolGroups == nil else { return [] }
        return toolPool ?? state.toolbarTools.hiddenTools
    }

    /// Whether the bar offers a `⁞` at all: only when something waits behind
    /// it. A bar holding every tool looks exactly as it always did.
    var showsOverflow: Bool { !hiddenTools.isEmpty }

    /// The item list the bar draws (T6/S5): the organiser's draft when one
    /// is passed, or the persisted layout's items — the stored order with
    /// separators in place, no gaps, no phantom items, nothing duplicated.
    /// Exposed so the tests and the selftest can pin that the rendered bar
    /// follows the configured layout without poking SwiftUI internals.
    var toolSection: [ToolbarLayoutItem] {
        toolItems ?? state.toolbarTools.items
    }

    /// The fixed tool groups the capture editor passes (S5/S7): the fixed
    /// family-grouped palette over a still image, drawn with the same family
    /// dividers as always. Exposed for the tests and the selftest.
    var fixedToolGroups: [[Tool]]? { toolGroups }

    /// The fixed trailing items in the order the bar draws them (T3/S4): the
    /// `⠇⠇` grab handle sits directly after the close button. The array is
    /// the single source the `body` tail maps over, so the tests pin the
    /// order here instead of inspecting SwiftUI internals.
    enum TrailingItem: CaseIterable, Equatable {
        case undo, redo, clear, close, gripper
    }

    static let trailingItems: [TrailingItem] = TrailingItem.allCases

    /// The trailing items THIS surface draws: the full static list, or —
    /// where `showsWindowChrome` is off (S4, the capture editor's chrome) —
    /// the same list without the close button and the gripper. The static
    /// stays the single source the outside bar's tests pin.
    var drawnTrailingItems: [TrailingItem] {
        guard !showsWindowChrome else { return Self.trailingItems }
        return Self.trailingItems.filter { $0 != .close && $0 != .gripper }
    }

    /// The stacking direction the bar draws in (T9/S12), read from the
    /// state's mirror of the persisted preference so a Settings change re-lays
    /// out the bar live.
    private var isVertical: Bool {
        state.toolbarOrientation == .vertical
    }

    var body: some View {
        Group {
            if isVertical {
                // S1: the bar stacks its items, and the `⁞` opens the extras in
                // a second column of the same pill — beside the bar, never
                // below it, so opening it never makes the bar taller again.
                HStack(alignment: .top, spacing: 4) {
                    VStack(alignment: .center, spacing: 4) { barItems }
                    if isOverflowOpen, showsOverflow, overflowPresentation == .inline { overflowColumn }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 12)
            } else {
                VStack(alignment: .center, spacing: 4) {
                    HStack(spacing: 4) { barItems }
                    if isOverflowOpen, showsOverflow, overflowPresentation == .inline { overflowRow }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
        }
        .background(
            .ultraThinMaterial,
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
        )
        .onPreferenceChange(ToolbarItemSizeKey.self) { itemSizes = $0 }
    }

    /// The extras column of a vertical bar (S1): a rule, then every tool the
    /// bar does not draw, in pool order.
    @ViewBuilder
    private var overflowColumn: some View {
        divider
        VStack(alignment: .center, spacing: 4) { overflowItems }
    }

    /// The extras row of a horizontal bar (S1).
    @ViewBuilder
    private var overflowRow: some View {
        divider
        HStack(spacing: 4) { overflowItems }
    }

    @ViewBuilder
    private var overflowItems: some View {
        ForEach(hiddenTools, id: \.self) { tool in
            // Picking an extra closes the `⁞` again: one tool is what the
            // drawing needs, and the collapsed control then shows which one.
            toolButton(tool, pick: {
                state.select(tool)
                isOverflowOpen = false
            })
        }
    }

    /// Everything the bar offers, in the same order both orientations draw:
    /// the configured tools (T6/S5: the stored item list, or the capture
    /// editor's fixed grouped palette), inks, crop/extra actions, page
    /// controls, then the trailing tail (T3/S4) — undo, redo, clear, and
    /// the close button and the gripper only where the surface keeps its
    /// window chrome (S4: the editor's chrome draws neither).
    @ViewBuilder
    private var barItems: some View {
        if let toolGroups {
            ForEach(Array(toolGroups.enumerated()), id: \.offset) { index, group in
                if index > 0 { divider }
                ForEach(group) { tool in
                    toolButton(tool)
                }
            }

            divider
        } else {
            // The stored list, drawn exactly as stored: tools as buttons,
            // separators as the same dividers the grouped bar always drew.
            ForEach(Array(toolSection.enumerated()), id: \.offset) { index, item in
                switch item {
                case .tool(let tool):
                    organiserWrapped(toolButton(tool), item, index: index)
                case .separator:
                    organiserWrapped(divider, item, index: index)
                        .contentShape(Rectangle())
                        .contextMenu {
                            Button("Remove Separator") { organiser?.removeItem?(index) }
                        }
                }
            }
            // S1: the `⁞` closes the tool run, right where the extras begin.
            if showsOverflow {
                overflowButton
            }
            // The fixed divider before the inks, unless the layout already
            // ends in a placed separator — the bar must not draw two
            // adjacent dividers.
            if toolSection.last?.tool != nil {
                divider
            }
        }

            // S10/L29 + S11/L30: the palette folds into two columns when the bar
            // is a column, and the fold is paid for with the DOT, never with bar
            // width — the owner measured the wider pill and rejected it ("se ve
            // mas ancha y no debe cambiar el ancho"). Two 11 pt cells with 2 pt of
            // air between them fill exactly the 24 pt of ink content the bar
            // already reserves for inks, so the 26 pt tool cell is the widest
            // thing again and the pill keeps the 44 pt width the single-column bar
            // always had (measured 44×742 before the fold → 60×630 at 20 pt cells
            // → 44×630 now). The columns need to read as two, not as one blob
            // (S11 follow-up): the dots stay 10 pt inside an 11 pt cell, which
            // leaves 3 pt of visible air between neighbouring dots — the same air
            // the horizontal row puts between its 15 pt dots — so no further dot
            // shrink was needed. The rows keep the fold's rhythm: 24 pt tall, 4 pt
            // of vertical air between them, so the 112 pt height saving stands.
            // The selected ring is 1.5 pt so it stays visible on a 10 pt dot
            // without eating the colour. The horizontal bar has the room and keeps
            // the exact row it always drew: 24 pt cells, 15 pt dots, one row.
            if isVertical {
                VStack(spacing: 2) {
                    ForEach(InkGrid.rows(columns: 2), id: \.self) { row in
                        HStack(spacing: 2) {
                            ForEach(row) { ink in
                                inkButton(ink, cellWidth: 11, cellHeight: 11, dot: 10)
                            }
                        }
                    }
                }
            } else {
                ForEach(Ink.allCases) { ink in
                    inkButton(ink)
                }
            }

            if !extraActions.isEmpty {
                divider
                ForEach(extraActions) { action in
                    if action.isLabelledSplit {
                        // The neighbours' width discipline (owner's third
                        // report): the split keeps ITS pinned cell, the way
                        // the spotlight's cell keeps its 28×26 — a resizable
                        // row can never hand it spare width again.
                        ToolbarSplitAction(action: action)
                            .frame(
                                width: ToolbarSplitActionView.cellSize.width,
                                height: ToolbarSplitActionView.cellSize.height)
                            .help(Text(verbatim: action.help))
                            .explicitAccessibility(
                                label: action.accessibilityLabel ?? action.label,
                                hint: action.accessibilityHint)
                    } else {
                        iconButton(
                            action.symbolName,
                            help: action.help,
                            accessibilityLabel: action.accessibilityLabel,
                            accessibilityHint: action.accessibilityHint,
                            isMarked: action.isSelected,
                            action: action.handler
                        )
                        .modifier(CellFrameReporter(
                            active: action.anchorsPop, onFrame: onBackgroundFrame))
                    }
                }
            }

            if let page = state.whiteboardPage, let previous = onPreviousPage, let next = onNextPage {
                divider
                iconButton("chevron.left", help: "Previous page (⌘←)", action: previous)
                Text("\(page.current)/\(page.total)")
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .foregroundStyle(Color.secondary)
                    .frame(minWidth: 26)
                iconButton("chevron.right", help: "Next page (⌘→)", action: next)
                if let onDeletePage {
                    Button(action: onDeletePage) {
                        Image(systemName: "rectangle.stack.badge.minus")
                            .font(.system(size: 12, weight: .medium))
                            .frame(width: 26, height: 26)
                            .foregroundStyle(Color.secondary)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(page.total <= 1)
                    .opacity(page.total <= 1 ? 0.3 : 1)
                    .help(Text(verbatim: "Delete page (⌘⌫)"))
                }
            }

            divider

            ForEach(drawnTrailingItems, id: \.self) { item in
                switch item {
                case .undo:
                    iconButton(
                        "arrow.uturn.backward",
                        help: historyHelp(kind: .undo),
                        accessibilityLabel: EditorAccessibility.undoLabel(
                            step: state.historyAvailability.undoTarget),
                        accessibilityHint: EditorAccessibility.undoHint,
                        isEnabled: state.historyAvailability.canUndo,
                        action: onUndo)
                case .redo:
                    iconButton(
                        "arrow.uturn.forward",
                        help: historyHelp(kind: .redo),
                        accessibilityLabel: EditorAccessibility.redoLabel(
                            step: state.historyAvailability.redoTarget),
                        accessibilityHint: EditorAccessibility.redoHint,
                        isEnabled: state.historyAvailability.canRedo,
                        action: onRedo)
                case .clear:
                    // S2: the editor's clear disables itself while there are
                    // no marks to remove, and its tooltip lost the (esc) — in
                    // the editor Escape closes the window. The default keeps
                    // the shipped string and an always-enabled button (S9).
                    iconButton(
                        "trash", help: clearHelp,
                        accessibilityLabel: EditorAccessibility.clearLabel,
                        isEnabled: state.historyAvailability.canClear, action: onClear)
                case .close:
                    iconButton(
                        "xmark", help: "Done (esc)",
                        accessibilityLabel: EditorAccessibility.doneLabel,
                        accessibilityHint: EditorAccessibility.doneHint,
                        action: onDone)
                case .gripper:
                    ToolbarGripper()
                        .background(ToolbarGripperDots())
                        .frame(width: 16, height: 26)
                }
            }
        }

    /// Wraps an item in the organiser's drag and drop handling (T6/S5): a
    /// drag source carrying the item's stable identifier, and a two-sided
    /// drop target. Only the Settings preview installs the hooks. An item
    /// the organiser reports as unable to leave (T3/S2) says so: it reads as
    /// fixed in the same vocabulary the bar already dims an uninteractive
    /// control with (the delete-page button's 0.3 opacity), its help names
    /// the pin instead of its shortcut, and it stays a drop target for
    /// reordering (S5). Its drag hook stays too, so the item can still be
    /// reordered inside the bar; the pool targets are the ones that refuse
    /// it.
    @ViewBuilder
    private func organiserWrapped(_ view: some View, _ item: ToolbarLayoutItem, index: Int) -> some View {
        if let organiser {
            if organiser.fixed?(item) == true {
                view
                    .opacity(0.3)
                    .help(Text(verbatim: Self.fixedHelp(item)))
                    .onDrag { organiser.dragProvider(item) }
                    .background(
                        GeometryReader { geo in
                            Color.clear.preference(key: ToolbarItemSizeKey.self, value: [item: geo.size])
                        }
                    )
                    .onDrop(of: [UTType.plainText], delegate: ToolbarSlotDropDelegate(
                        target: item,
                        size: itemSizes[item] ?? Self.fallbackItemSize(item),
                        axisVertical: isVertical,
                        onDrop: { target, edge, payload in organiser.drop(target, edge, payload) },
                        onSourceDrop: { target, edge in organiser.sourceDrop(target, edge) }
                    ))
            } else {
                view
                    .onDrag { organiser.dragProvider(item) }
                    .background(
                        GeometryReader { geo in
                            Color.clear.preference(key: ToolbarItemSizeKey.self, value: [item: geo.size])
                        }
                    )
                    .onDrop(of: [UTType.plainText], delegate: ToolbarSlotDropDelegate(
                        target: item,
                        size: itemSizes[item] ?? Self.fallbackItemSize(item),
                        axisVertical: isVertical,
                        onDrop: { target, edge, payload in organiser.drop(target, edge, payload) },
                        onSourceDrop: { target, edge in organiser.sourceDrop(target, edge) }
                    ))
            }
        } else {
            view
        }
    }

    /// The help a fixed item carries (T3/S2): the reason, in the pane's own
    /// voice, instead of the shortcut tooltip.
    private static func fixedHelp(_ item: ToolbarLayoutItem) -> String {
        if case .tool(let tool) = item {
            return "\(tool.displayName) cannot leave the bar: the bar keeps its first tool."
        }
        return "This item cannot leave the bar."
    }

    /// The size an item renders before the first measurement pass answers.
    private static func fallbackItemSize(_ item: ToolbarLayoutItem) -> CGSize {
        if item.tool != nil {
            CGSize(width: 28, height: 26)
        } else {
            CGSize(width: 12, height: 28)
        }
    }

    /// The separator the bar places between groups: a vertical rule in the
    /// horizontal row, a horizontal rule in the vertical stack.
    private var divider: some View {
        Group {
            if isVertical {
                Divider()
                    .frame(width: 20)
            } else {
                Divider()
                    .frame(height: 20)
            }
        }
        .padding(.horizontal, isVertical ? 0 : 4)
        .padding(.vertical, isVertical ? 4 : 0)
    }

    private func toolButton(_ tool: Tool, pick: (() -> Void)? = nil) -> some View {
        // The marking answers the editor's single armed item (S6): with the
        // crop armed no tool is marked, exactly as picking a tool unmarks the
        // crop. Outside the capture editor the armed item is always the
        // current tool, so this reduces to today's `tool == tool` marking.
        let marked = state.isToolMarked(tool)
        return Group {
            // S2/S3, S4: the spotlight's own button hosts the shape's context
            // menu, so it takes the AppKit-backed surface a right-click
            // route lives on; every other tool keeps the plain button.
            // Round-four S4: without a fixed frame the row stretched that
            // AppKit host into its spare width (~400 pt against the plain
            // cells' 28) — the frame pins the cell to its neighbours' size;
            // the right-click menu is the AppKit view's own and unaffected.
            if tool == .spotlight {
                SpotlightToolButton(state: state, marked: marked, pick: pick)
                    .frame(width: 28, height: 26)
            } else if shapeStyleMenus, Self.styleMenuTitles(for: tool) != nil {
                // S9/S6: the opted-in bar draws the shape tools' style cells —
                // the chevron and the menu live inside the same 28×26
                // footprint every tool cell keeps, so the row never widens.
                ShapeStyleToolButton(state: state, tool: tool, marked: marked, pick: pick)
                    .frame(width: 28, height: 26)
            } else {
                Button { if let pick { pick() } else { state.select(tool) } } label: {
                    Image(systemName: tool.symbolName)
                        .font(.system(size: 13, weight: .medium))
                        .frame(width: 28, height: 26)
                        .foregroundStyle(marked ? Color.white : Color.secondary)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(marked ? Color.accentColor.opacity(0.55) : Color.clear)
                        )
                }
                .buttonStyle(.plain)
                .help(Text(verbatim: ToolbarView.toolTooltip(for: tool, shortcuts: state.toolShortcuts)))
                // S1: the cell's NAME is the tool, and the key rides the hint —
                // the tooltip above keeps the wording the shipped bar had.
                .accessibilityLabel(Text(verbatim: EditorAccessibility.toolLabel(tool)))
                .accessibilityHint(Text(verbatim: toolAccessibilityHint(for: tool)))
                .accessibilityAddTraits(marked ? [.isSelected] : [])
            }
        }
    }

    /// S1: the hint a tool cell carries — the user's key, plus where the style
    /// menu opens when this bar draws the tool's chevron.
    func toolAccessibilityHint(for tool: Tool) -> String {
        EditorAccessibility.toolHint(
            for: tool,
            shortcuts: state.toolShortcuts,
            hasStyleMenu: shapeStyleMenus && Self.styleMenuTitles(for: tool) != nil)
    }

    // MARK: - The shape tools' style cells (S9/S6)

    /// The icon variant the bar draws for a shape tool under the style menus
    /// (S6): nothing persists here — the answer is read off the live armed
    /// state, so both shape icons draw filled when the ONE shared fill is on
    /// and the arrow icon shows the chosen head. `nil` on every other tool:
    /// those keep today's `tool.symbolName`. `Tool.symbolName` itself lives in
    /// StareCore and stays untouched — the style variants are mapped here,
    /// inside ToolbarView, so the default bar never consults them (S9).
    static func styleGlyph(
        for tool: Tool, shapesFilled: Bool, arrowHeadStyle: ArrowHeadStyle
    ) -> StyleGlyph? {
        switch tool {
        case .rectangle: .symbol(shapesFilled ? "rectangle.fill" : "rectangle")
        case .ellipse: .symbol(shapesFilled ? "circle.fill" : "circle")
        case .arrow: .arrow(filledHead: arrowHeadStyle == .filled)
        default: nil
        }
    }

    /// The icon variant the style cells draw (S6). A `symbol` case is an SF
    /// Symbol variant of the tool's shipped symbol; the arrow draws its own
    /// shaft and head because the symbol set has no filled-head variant of
    /// the shipped `arrow.up.right`.
    enum StyleGlyph: Equatable {
        case symbol(String)
        case arrow(filledHead: Bool)
    }

    /// The exact titles a shape tool's style menu offers (S6), as data so
    /// the tests pin the words verbatim. `nil` on every other tool: no style
    /// menu exists there, and the default bar never draws one (S9).
    static func styleMenuTitles(for tool: Tool) -> [String]? {
        switch tool {
        case .rectangle, .ellipse: [Self.outlineTitle, Self.filledTitle]
        case .arrow: [Self.openHeadTitle, Self.filledHeadTitle]
        default: nil
        }
    }

    static let outlineTitle = "Outline"
    static let filledTitle = "Filled"
    static let openHeadTitle = "Open head"
    static let filledHeadTitle = "Filled head"

    /// The `⁞` (S1/S6): three dots along the bar's axis while nothing hidden
    /// is active, and the active tool's own symbol when that tool lives behind
    /// it — the bar never leaves the user guessing which tool is armed.
    private var overflowButton: some View {
        let hidden = hiddenTools
        let symbol = ToolbarOverflowSpec.symbolName(selected: state.tool, hidden: hidden)
        let activeHidden = hidden.contains(state.tool) ? state.tool : nil
        let marked = overflowPresentation == .inert
            ? false
            : activeHidden.map { state.isToolMarked($0) }
                ?? (overflowPresentation == .inline ? isOverflowOpen : false)
        let help = ToolbarOverflowSpec.help(selected: state.tool, hidden: hidden)
        return Button {
            switch overflowPresentation {
            case .panel: onOverflowToggle?()
            case .inline: isOverflowOpen.toggle()
            case .inert: break
            }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .rotationEffect(.degrees(
                    symbol == ToolbarOverflowSpec.glyph
                        ? ToolbarOverflowSpec.rotationDegrees(isVertical: isVertical)
                        : 0
                ))
                .frame(width: 26, height: 26)
                .foregroundStyle(marked ? Color.white : Color.secondary)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(marked ? Color.accentColor.opacity(0.55) : Color.clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(Text(verbatim: help))
        .accessibilityLabel(Text(verbatim: help))
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear { onOverflowFrame?(geo.frame(in: .global)) }
                    .onChange(of: geo.frame(in: .global)) { _, frame in onOverflowFrame?(frame) }
            }
        )
    }

    /// One palette cell: the dot with its selection ring. The horizontal bar
    /// keeps the cell and dot it always drew — 24 pt of air, a 15 pt dot, the
    /// 1–2 pt ring — exactly as before the grid existed. The vertical bar's
    /// folded grid pays for the fold with the dot, not with bar width
    /// (S11/L30): two 11 pt cells 2 pt apart, each holding a 10 pt dot, fill the
    /// same 24 pt of ink content a single column used to take.
    private func inkButton(
        _ ink: Ink,
        cellWidth: CGFloat = 24,
        cellHeight: CGFloat = 24,
        dot: CGFloat = 15
    ) -> some View {
        Button { state.ink = ink } label: {
            Circle()
                .fill(color(for: ink))
                .frame(width: dot, height: dot)
                .overlay(
                    Circle()
                        .strokeBorder(
                            state.ink == ink ? Color.primary : Color.primary.opacity(0.25),
                            lineWidth: state.ink == ink ? Self.selectedRingWidth(forDot: dot) : 1
                        )
                )
                .frame(width: cellWidth, height: cellHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(Text(verbatim: "\(ink.displayName) (\(ink.number))"))
        // S1: "Red colour", and the number is the key — so it rides the hint.
        .explicitAccessibility(label: EditorAccessibility.inkLabel(ink), hint: EditorAccessibility.inkHint(ink))
    }

    /// The selected ring's width for a dot (S11/L30): 2 pt on the 15 pt dot it
    /// always was, 1.5 pt on the folded 10 pt dot. A 2 pt `strokeBorder` on a
    /// 10 pt circle would eat 4 of its 10 pt and leave a 6 pt colour core —
    /// exactly the swallowing of the colour the fold must not become. 1.5 pt
    /// is still plainly stronger than the unselected stroke (which stays at
    /// 1 pt on both sizes: on 10 pt it leaves 8 pt of colour) and leaves 7 pt
    /// of visible colour, so the active ink stays readable at a glance.
    private static func selectedRingWidth(forDot dot: CGFloat) -> CGFloat {
        dot >= 15 ? 2 : 1.5
    }

    private func iconButton(
        _ symbol: String,
        help: String,
        accessibilityLabel: String? = nil,
        accessibilityHint: String? = nil,
        isMarked: Bool = false,
        isEnabled: Bool = true,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .frame(width: 26, height: 26)
                .foregroundStyle(isMarked ? Color.white : Color.secondary)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(isMarked ? Color.accentColor.opacity(0.55) : Color.clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // S3/S2: a command the surface cannot offer right now reads as dimmed
        // and unclickable in the vocabulary the bar already uses for that
        // (the delete-page button's 0.3), so an empty journal is a visibly
        // disabled Undo rather than a button that does nothing.
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.3)
        .help(help)
        // S1: the name the control answers to, and the key in the hint — the
        // tooltip above keeps its shipped wording. Attached only when the
        // caller names them: a cell nobody renamed keeps exactly the
        // accessibility it had (the overlay's and the board's included, S6).
        .explicitAccessibility(label: accessibilityLabel, hint: accessibilityHint)
    }

    /// S3: which history command a tooltip is being written for.
    enum HistoryCommand { case undo, redo }

    /// The bar's undo and redo tooltips (S3). A surface that names its steps —
    /// the capture editor — says which one the button would reverse ("Undo
    /// Arrow", "Redo Clear All"); a surface that does not — the drawing
    /// overlay, the whiteboard — keeps the shipped key-bearing wording, so
    /// its bar is exactly what it was (S9).
    func historyHelp(kind: HistoryCommand) -> String {
        let availability = state.historyAvailability
        switch kind {
        case .undo:
            return availability.undoTarget.map { "Undo \($0)" } ?? "Undo (⌘Z)"
        case .redo:
            return availability.redoTarget.map { "Redo \($0)" } ?? "Redo (⇧⌘Z)"
        }
    }

    private func color(for ink: Ink) -> Color {
        Color(
            .sRGB,
            red: Double(ink.rgb.red),
            green: Double(ink.rgb.green),
            blue: Double(ink.rgb.blue),
            opacity: 1
        )
    }
}

// MARK: - The labelled split control (editor-save-in-place, the owner's second
// report)

/// The labelled split button the bar draws for an action that carries a
/// `label`: one control, two arms — a WORD arm and a menu arm — where the
/// owner's complaint had two confusing glyphs beside each other. The
/// AppKit host follows the spotlight's precedent: a menu-bearing cell on
/// the bar takes a real NSView.
private struct ToolbarSplitAction: NSViewRepresentable {
    let action: ToolbarAction

    func makeNSView(context: Context) -> ToolbarSplitActionView {
        ToolbarSplitActionView(action: action)
    }

    func updateNSView(_ view: ToolbarSplitActionView, context: Context) {
        view.update(action)
    }
}

/// The handle itself: the click arm is the action's own words ("Save"), so
/// what a click does is on its face — the owner's constraint, no tooltip
/// asked and no glyph guessed — and the chevron arm opens the menu of the
/// secondary commands ("Save As…"), each under its own visible label. The
/// menu is built fresh per invocation so the labels and the targets are
/// the live truth, the same rule the spotlight's shape menu keeps.
final class ToolbarSplitActionView: NSView {
    /// The split's own cell, the neighbours' width discipline (editor
    /// -save-in-place S1, the owner's third report: "el btn save se ve muy
    /// grande (ocupa mucho ancho) igual que como se veia el spotlight
    /// antes"). The bar's other cells are fixed 26×26 / 28×26; the split
    /// used to size itself to whatever its word plus chevron needed and the
    /// row handed the rest, the same over-wide cell the spotlight's
    /// menu-bearing cell grew into before its fixed-frame fix. A tighter
    /// 11 pt word and a 9 pt chevron fit the compact constant, and nothing
    /// lays the control out wider than its cell again.
    static let cellSize = CGSize(width: 44, height: 26)

    private var action: ToolbarAction
    private let labelButton: NSButton
    private let menuButton: NSButton
    private let stack: NSStackView

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("ToolbarSplitActionView is created in code only")
    }

    init(action: ToolbarAction) {
        self.action = action
        labelButton = NSButton(title: action.label ?? "", target: nil, action: nil)
        labelButton.isBordered = false
        // The compact word: its face stays the bar's own system-medium look
        // at a small enough size that the control never outgrows its cell.
        labelButton.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        labelButton.contentTintColor = .secondaryLabelColor
        let chevron = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: "More actions")?
            .withSymbolConfiguration(.init(pointSize: 9, weight: .medium))
        menuButton = NSButton(
            image: chevron ?? NSImage(),
            target: nil,
            action: nil)
        menuButton.isBordered = false
        menuButton.font = NSFont.systemFont(ofSize: 9, weight: .medium)
        menuButton.contentTintColor = .tertiaryLabelColor
        stack = NSStackView(views: [labelButton, menuButton])
        stack.orientation = .horizontal
        stack.spacing = 2
        stack.translatesAutoresizingMaskIntoConstraints = false
        // The cell is the fixed frame just like the spotlight's cell: any
        // size the row offers never mints a wider control.
        super.init(frame: CGRect(origin: .zero, size: Self.cellSize))
        labelButton.target = self
        labelButton.action = #selector(runPrimaryArm)
        menuButton.target = self
        menuButton.action = #selector(openMenuArm)
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        toolTip = action.help
        labelButton.setAccessibilityElement(true)
        labelButton.setAccessibilityRole(.button)
        refreshAccessibility()
        menuButton.setAccessibilityElement(true)
        menuButton.setAccessibilityRole(.menuButton)
        menuButton.setAccessibilityLabel("More save actions")
    }

    private func refreshAccessibility() {
        let menu = action.menuItems.map(\.title).joined(separator: ", ")
        labelButton.setAccessibilityLabel(
            menu.isEmpty ? (action.label ?? action.help) : "\(action.label ?? "") (menu: \(menu))")
    }

    func update(_ action: ToolbarAction) {
        self.action = action
        labelButton.title = action.label ?? ""
        toolTip = action.help
        refreshAccessibility()
        invalidateIntrinsicContentSize()
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: Self.cellSize.width, height: Self.cellSize.height)
    }

    /// The word arm: exactly the primary action, nothing from the menu.
    @objc private func runPrimaryArm() {
        action.handler()
    }

    /// The chevron arm: the menu of the secondary commands under their own
    /// labels. A menu with no items is no affordance.
    @objc private func openMenuArm() {
        guard !action.menuItems.isEmpty else { return }
        let menu = NSMenu()
        menu.autoenablesItems = false
        for (index, item) in action.menuItems.enumerated() {
            let menuItem = NSMenuItem(
                title: item.title, action: #selector(chooseMenuItem(_:)), keyEquivalent: "")
            menuItem.target = self
            menuItem.representedObject = index
            menu.addItem(menuItem)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: bounds.maxY + 4), in: self)
    }

    /// The menu's route: one item, one handler — the click does exactly
    /// what its label said, never the primary arm's action.
    @objc private func chooseMenuItem(_ sender: NSMenuItem) {
        guard let index = sender.representedObject as? Int,
            action.menuItems.indices.contains(index)
        else { return }
        action.menuItems[index].handler()
    }
}

// MARK: - The spotlight's own button (S2/S3, S4)

/// The spotlight's tool cell, AppKit-backed on purpose (S2/S3): a plain click
/// arms the spotlight exactly like every other tool's button, and a
/// right-click opens a context menu on the same cell offering exactly the two
/// shapes (`SpotlightShape.menuChoices`) with the armed one checked. That menu
/// is S4's control — the owner rejected the ⌥-click gesture; a context menu
/// is the standard, findable mechanism for a button on a bar that cannot
/// become key, and it works over a non-key panel where a popover will not.
/// The AppKit host is what carries the menu, so a real `NSView` down to this
/// cell is the route both surfaces share — the drawing bar and the capture
/// editor's chrome — and the one seam the tests drive too.
private struct SpotlightToolButton: NSViewRepresentable {
    @ObservedObject var state: EditorState
    var marked: Bool
    /// The extra route some slots add (the overflow closes itself after a
    /// pick); nil on the palette's own body.
    var pick: (() -> Void)?

    func makeNSView(context: Context) -> SpotlightToolButtonView {
        SpotlightToolButtonView(state: state, marked: marked, pick: pick)
    }

    func updateNSView(_ view: SpotlightToolButtonView, context: Context) {
        view.refresh(state: state, marked: marked, pick: pick)
    }
}

/// The label the button draws: the very cell every tool button is — the SF
/// Symbol over the marked/unmarked plate — so the spotlight never reads as a
/// different genus of control.
private struct SpotlightToolButtonLabel: View {
    let marked: Bool
    var body: some View {
        Image(systemName: Tool.spotlight.symbolName)
            .font(.system(size: 13, weight: .medium))
            .frame(width: 28, height: 26)
            .foregroundStyle(marked ? Color.white : Color.secondary)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(marked ? Color.accentColor.opacity(0.55) : Color.clear)
            )
    }
}

/// The press surface: 28×26 like every tool cell, hosting the SwiftUI label
/// with hit-testing off (the label never swallows a click; this view owns the
/// presses and the context menu).
final class SpotlightToolButtonView: NSView {
    private var state: EditorState
    private var marked: Bool
    private var pick: (() -> Void)?
    private var host: LabelHost?
    private var rendered: (marked: Bool, shape: SpotlightShape)?

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("SpotlightToolButtonView is created in code only")
    }

    init(state: EditorState, marked: Bool, pick: (() -> Void)?) {
        self.state = state
        self.marked = marked
        self.pick = pick
        super.init(frame: CGRect(x: 0, y: 0, width: 28, height: 26))
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(accessibilityText)
        refreshLabel(marked: marked)
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: 28, height: 26)
    }

    func refresh(state: EditorState, marked: Bool, pick: (() -> Void)?) {
        self.state = state
        self.pick = pick
        refreshLabel(marked: marked)
    }

    private func refreshLabel(marked: Bool) {
        let shape = state.spotlightShape
        if let current = rendered, current == (marked, shape) { return }
        rendered = (marked, shape)
        let host = self.host ?? LabelHost(rootView: SpotlightToolButtonLabel(marked: marked))
        host.frame = bounds
        host.autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin, .maxYMargin, .width, .height]
        host.rootView = SpotlightToolButtonLabel(marked: marked)
        if self.host == nil {
            self.host = host
            addSubview(host)
        }
        toolTip = accessText(prefix: "right-click shows the shape: \(shape.displayName)")
        setAccessibilityLabel(accessibilityText)
        setAccessibilityHelp(accessibilityHintText)
    }

    override func layout() {
        super.layout()
        subviews.first?.frame = bounds
    }

    private func accessText(prefix: String) -> String {
        "\(ToolbarView.toolTooltip(for: .spotlight, shortcuts: state.toolShortcuts)) · \(prefix)"
    }

    /// S1: the NAME is the tool. The old text read "Spotlight (D) · right-click
    /// shows the shape: Shadow" as the control's name — key and clause and all.
    private var accessibilityText: String {
        EditorAccessibility.toolLabel(.spotlight)
    }

    private var accessibilityHintText: String {
        EditorAccessibility.spotlightHint(
            for: .spotlight,
            shortcuts: state.toolShortcuts,
            shape: state.spotlightShape.displayName)
    }

    override func mouseDown(with event: NSEvent) {
        state.select(.spotlight)
        pick?()
    }

    /// S4: the shape control lives here, in the standard mechanism every
    /// context-menu-bearing control on a panel that cannot become key uses.
    /// Built fresh per invocation so the checkmark is the armed truth at the
    /// moment the user opens it.
    override func menu(for event: NSEvent?) -> NSMenu? {
        // One shape left is still worth a menu: it names the shape the button
        // draws, checkmarked, instead of promising a choice that no longer
        // exists. The machinery takes a second shape the day one returns.
        let menu = NSMenu()
        for shape in SpotlightShape.menuChoices {
            let item = NSMenuItem(
                title: shape.displayName,
                action: #selector(chooseShapeMenuItem(_:)),
                keyEquivalent: "")
            item.target = self
            item.representedObject = shape
            let stateValue: NSControl.StateValue = shape == state.spotlightShape ? .on : .off
            item.state = stateValue
            menu.addItem(item)
        }
        return menu
    }

    @objc private func chooseShapeMenuItem(_ sender: NSMenuItem) {
        guard let shape = sender.representedObject as? SpotlightShape else { return }
        state.spotlightShape = shape
    }

    /// The label host refuses every event, so the presses and the right-click
    /// land here — the menu on the button itself.
    private final class LabelHost: NSHostingView<SpotlightToolButtonLabel> {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

// MARK: - The shape tools' style cells (S9/S6)

/// The opted-in shape tool cell (S6): an AppKit-backed press surface exactly
/// on the spotlight's precedent — a plain click arms the tool like every
/// other tool's button, and TWO routes open the style menu: a click on the
/// small chevron inside the cell's bottom-right corner, or a right click
/// anywhere on the cell. The cell keeps the tool cell's own 28×26 footprint,
/// so the bar never gets wider for it.
private struct ShapeStyleToolButton: NSViewRepresentable {
    @ObservedObject var state: EditorState
    var tool: Tool
    var marked: Bool
    /// The extra route some slots add (the overflow closes itself after a
    /// pick); nil on the palette's own body.
    var pick: (() -> Void)?

    func makeNSView(context: Context) -> ShapeStyleToolButtonView {
        ShapeStyleToolButtonView(state: state, tool: tool, marked: marked, pick: pick)
    }

    func updateNSView(_ view: ShapeStyleToolButtonView, context: Context) {
        view.refresh(state: state, tool: tool, marked: marked, pick: pick)
    }
}

/// The label the shape cell draws: the style variant the state names on the
/// very cell every tool button is — the marked/unmarked plate — plus the
/// little chevron tucked into the bottom-right corner. The chevron is the
/// cell's own affordance, never a second control beside it.
private struct ShapeStyleToolButtonLabel: View {
    let marked: Bool
    let glyph: ToolbarView.StyleGlyph

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            glyphView
            Image(systemName: "chevron.down")
                .font(.system(size: 5.5, weight: .semibold))
                .foregroundStyle(Color(marked ? .white : .secondaryLabelColor))
                .padding(.bottom, 2)
                .padding(.trailing, 2.5)
        }
        .frame(width: 28, height: 26)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(marked ? Color.accentColor.opacity(0.55) : Color.clear)
        )
    }

    @ViewBuilder private var glyphView: some View {
        switch glyph {
        case .symbol(let name):
            Image(systemName: name)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color(marked ? .white : .secondaryLabelColor))
                .frame(width: 28, height: 26)
        case .arrow(let filledHead):
            ToolbarArrowGlyph(filledHead: filledHead, marked: marked)
                .frame(width: 28, height: 26)
        }
    }
}

/// The arrow's own glyph (S6): the shipped `arrow.up.right` for the open
/// head, and for the filled head the same shaft with the solid triangle
/// spanning the two barbs the mark's renderer inks (`Stroke.arrowHead ==
/// .filled`). The symbol set offers no filled-head variant of a plain arrow,
/// so the icon draws its own — in the cell's own colour right path, over a
/// top-left-origin 18×18 box like every SwiftUI path.
private struct ToolbarArrowGlyph: View {
    let filledHead: Bool
    let marked: Bool

    /// The cell colour the label resolves the plate from.
    private var color: Color { Color(marked ? .white : .secondaryLabelColor) }

    /// The shaft, draw from the bottom-left to just under the tip.
    private var shaft: Path {
        Path { path in
            path.move(to: CGPoint(x: 3, y: 15.5))
            path.addLine(to: CGPoint(x: 15, y: 3.5))
        }
    }

    /// The head: two barbs from the tip — one straight down, one straight
    /// left — drawn as the barb pair when open, as the solid triangle
    /// spanning them when filled (S6: the icon shows the chosen head).
    private var barbs: Path {
        Path { path in
            path.move(to: CGPoint(x: 16.5, y: 1.5))
            path.addLine(to: CGPoint(x: 16.5, y: 8.5))
            path.move(to: CGPoint(x: 16.5, y: 1.5))
            path.addLine(to: CGPoint(x: 9.5, y: 1.5))
        }
    }

    /// The same triangle the barbs span, as one filled face.
    private var filledHeadPath: Path {
        Path { path in
            path.move(to: CGPoint(x: 16.5, y: 1.5))
            path.addLine(to: CGPoint(x: 9.5, y: 1.5))
            path.addLine(to: CGPoint(x: 16.5, y: 8.5))
            path.closeSubpath()
        }
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            shaft.stroke(color, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
            if filledHead {
                filledHeadPath.fill(color)
            } else {
                barbs.stroke(color, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
            }
        }
        .frame(width: 18, height: 18)
        .offset(x: 5, y: 4)
    }
}

/// The press surface: 28×26 like every tool cell, hosting the SwiftUI label
/// with hit-testing off (the label never swallows a click; this view owns
/// the presses and the context menu). The chevron's own hotspot is the
/// bottom-right corner of the cell.
final class ShapeStyleToolButtonView: NSView {
    private var state: EditorState
    private(set) var tool: Tool
    private var marked: Bool
    private var pick: (() -> Void)?
    private var host: LabelHost?
    private var rendered: (marked: Bool, glyph: ToolbarView.StyleGlyph)?

    /// The hotspot a plain click opens the style menu from: the cell's own
    /// bottom-right corner, where the chevron draws (the view is unflipped,
    /// so the visual bottom edge is y = 0 here).
    static let chevronHotspot = CGRect(x: 15, y: 0, width: 13, height: 10)

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("ShapeStyleToolButtonView is created in code only")
    }

    init(state: EditorState, tool: Tool, marked: Bool, pick: (() -> Void)?) {
        self.state = state
        self.tool = tool
        self.marked = marked
        self.pick = pick
        super.init(frame: CGRect(x: 0, y: 0, width: 28, height: 26))
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(accessibilityText)
        refreshLabel(marked: marked)
    }

    override var intrinsicContentSize: NSSize {
        // The chevron lives INSIDE the cell (S6): the neighbours' own
        // footprint, never a wider one — the bar must not get wider.
        NSSize(width: 28, height: 26)
    }

    func refresh(state: EditorState, tool: Tool, marked: Bool, pick: (() -> Void)?) {
        self.state = state
        self.tool = tool
        self.pick = pick
        refreshLabel(marked: marked)
    }

    private func refreshLabel(marked: Bool) {
        let glyph = ToolbarView.styleGlyph(
            for: tool, shapesFilled: state.shapesFilled, arrowHeadStyle: state.arrowHeadStyle)
            ?? .symbol(tool.symbolName)
        if let current = rendered, current == (marked, glyph) { return }
        rendered = (marked, glyph)
        let host = self.host ?? LabelHost(
            rootView: ShapeStyleToolButtonLabel(marked: marked, glyph: glyph))
        host.frame = bounds
        host.autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin, .maxYMargin, .width, .height]
        host.rootView = ShapeStyleToolButtonLabel(marked: marked, glyph: glyph)
        if self.host == nil {
            self.host = host
            addSubview(host)
        }
        // S9's shape discipline still applies to the opted-in surface's own
        // voice: the tooltip names the tool and its key, as the plain cells
        // always did.
        toolTip = ToolbarView.toolTooltip(for: tool, shortcuts: state.toolShortcuts)
        setAccessibilityLabel(accessibilityText)
        setAccessibilityHelp(accessibilityHintText)
    }

    /// S1: "Rectangle style" — the key and the chevron's own clause move to the
    /// hint, so the cell's name is what the cell is.
    private var accessibilityText: String {
        EditorAccessibility.styleLabel(for: tool)
    }

    private var accessibilityHintText: String {
        EditorAccessibility.styleHint(for: tool, shortcuts: state.toolShortcuts)
    }

    override func layout() {
        super.layout()
        subviews.first?.frame = bounds
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if Self.chevronHotspot.contains(point) {
            // The chevron's own click: the style menu, built fresh per
            // invocation so the checkmark is the armed truth at the moment
            // the user opens it — the spotlight's rule.
            shapeStyleMenu().popUp(
                positioning: nil,
                at: NSPoint(x: bounds.maxX - 12, y: bounds.minY),
                in: self)
            return
        }
        // The rest of the cell is the plain tool click, exactly as every
        // tool's button arms.
        state.select(tool)
        pick?()
    }

    /// S6: the right-click route, the standard mechanism every
    /// context-menu-bearing control on the bar already answers to — the same
    /// menu the chevron's click opens.
    override func menu(for event: NSEvent?) -> NSMenu? {
        shapeStyleMenu()
    }

    /// The style menu: exactly `ToolbarView.styleMenuTitles(for:)`'s items,
    /// the armed one checked, each item arming its choice on the state.
    func shapeStyleMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let titles = ToolbarView.styleMenuTitles(for: tool) ?? []
        let armed: Int
        switch tool {
        case .rectangle, .ellipse: armed = state.shapesFilled ? 1 : 0
        case .arrow: armed = state.arrowHeadStyle == .filled ? 1 : 0
        default: armed = 0
        }
        for (index, title) in titles.enumerated() {
            let item = NSMenuItem(
                title: title, action: #selector(chooseMenuItem(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = index
            item.state = index == armed ? NSControl.StateValue.on : .off
            menu.addItem(item)
        }
        return menu
    }

    /// The menu's route: one item, one choice — the title names the state
    /// change, and picking also arms the tool (S6), the same arm a plain
    /// click on the cell performs.
    @objc private func chooseMenuItem(_ sender: NSMenuItem) {
        guard let index = sender.representedObject as? Int,
            let title = ToolbarView.styleMenuTitles(for: tool).flatMap({ titles -> String? in
                titles.indices.contains(index) ? titles[index] : nil
            })
        else { return }
        apply(title)
        redrawFromState()
    }

    private func apply(_ title: String) {
        switch tool {
        case .rectangle, .ellipse:
            state.shapesFilled = title == ToolbarView.filledTitle
        case .arrow:
            state.arrowHeadStyle = title == ToolbarView.filledHeadTitle ? .filled : .open
        default: break
        }
        state.select(tool)
    }

    /// The pick changed the state the label reads: SwiftUI's own
    /// reconciliation (`updateNSView`) redraws from the live state; the menu
    /// route is not always inside one, so this nudges the same label
    /// directly — the same cache check keeps it a no-op when unchanged.
    private func redrawFromState() {
        refreshLabel(marked: marked)
    }

    /// The label host refuses every event, so the presses and the right-click
    /// land here — the menu on the button itself.
    private final class LabelHost: NSHostingView<ShapeStyleToolButtonLabel> {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

/// E11/S5: the frame reporter the one `anchorsPop` cell carries
/// (the same mechanic the `⁞` runs through `onOverflowFrame`): the cell's
/// frame, in the window's own top-left space (SwiftUI's `.global`), handed
/// to the surface that asked. Inert by default — a cell that anchors
/// nothing reports nothing, so every other bar surface is unchanged (S6).
private struct CellFrameReporter: ViewModifier {
    let active: Bool
    let onFrame: ((CGRect) -> Void)?

    func body(content: Content) -> some View {
        if active, let onFrame {
            content.background(
                GeometryReader { geo in
                    Color.clear
                        .onAppear { onFrame(geo.frame(in: .global)) }
                        .onChange(of: geo.frame(in: .global)) { _, frame in onFrame(frame) }
                }
            )
        } else {
            content
        }
    }
}
