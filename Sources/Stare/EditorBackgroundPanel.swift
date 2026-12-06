import AppKit
import SwiftUI
import StareCore
import UniformTypeIdentifiers

// MARK: The panel's dials, named where the tests can pin them

/// The dials of `EditorBackgroundControl`, named where a test can pin the
/// panel's contents without instantiating its SwiftUI hierarchy — the same
/// seam `StatusBarMenuSpec` gives the status bar menu, which its tests read
/// in full and the controller only maps onto AppKit. The view builds every
/// slider from these, so a dial that appears on the panel is a dial declared
/// here, and a dial the spec does not carry binds nothing.
enum EditorBackgroundPanelSpec {
    /// One dial: the title drawn above it, the per-capture `EditorState`
    /// field it edits, the slider's range and whether it shows its value.
    /// The model keeps whole-number dials as `Int` and the shadow as
    /// `Double`, so the enum carries the right key path per case and bridges
    /// to the `Double` binding SwiftUI's slider speaks in `binding(into:)` —
    /// the same bridge the view's old `intBinding` helper performed, folded
    /// into the one place the field is named.
    enum Dial: Equatable {
        case integral(
            title: String,
            field: ReferenceWritableKeyPath<EditorState, Int>,
            steps: SliderSteps,
            showsValue: Bool
        )
        case fractional(
            title: String,
            field: ReferenceWritableKeyPath<EditorState, Double>,
            steps: SliderSteps,
            showsValue: Bool
        )

        var title: String {
            switch self {
            case .integral(let title, _, _, _): return title
            case .fractional(let title, _, _, _): return title
            }
        }

        /// The per-capture field the dial edits, as the tests read it. No
        /// dial here binds `backdropAutoBalance` — the layout ignores that
        /// stored value by design (R21), so binding it would let a slider
        /// edit a number nothing composes.
        var field: AnyKeyPath {
            switch self {
            case .integral(_, let field, _, _): return field
            case .fractional(_, let field, _, _): return field
            }
        }

        /// The dial's stops (sliders step in ticks); its range is theirs.
        var steps: SliderSteps {
            switch self {
            case .integral(_, _, let steps, _): return steps
            case .fractional(_, _, let steps, _): return steps
            }
        }

        var limits: ClosedRange<Double> { steps.range }

        var showsValue: Bool {
            switch self {
            case .integral(_, _, _, let showsValue): return showsValue
            case .fractional(_, _, _, let showsValue): return showsValue
            }
        }

        /// The binding the slider speaks: whole-number dials round into the
        /// model's `Int` (the inherited clamping in `EditorState` still
        /// guards the stored value), the shadow stays as is.
        func binding(into state: EditorState) -> Binding<Double> {
            switch self {
            case .integral(_, let field, _, _):
                return Binding(
                    get: { Double(state[keyPath: field]) },
                    set: { state[keyPath: field] = Int($0.rounded()) }
                )
            case .fractional(_, let field, _, _):
                return Binding(
                    get: { state[keyPath: field] },
                    set: { state[keyPath: field] = $0 }
                )
            }
        }
    }

    /// The four dials in the order the panel draws them. Auto-balance is
    /// deliberately absent: its stored field still decodes and travels
    /// through the presets, but the layout ignores it, and the panel draws
    /// only what composes (test: `BackgroundPanelTests`).
    static let padding = Dial.integral(
        title: "Padding", field: \.backdropPadding,
        steps: CaptureBackdrop.paddingSteps, showsValue: true
    )
    static let inset = Dial.integral(
        title: "Inset", field: \.backdropInset,
        steps: CaptureBackdrop.insetSteps, showsValue: true
    )
    static let shadow = Dial.fractional(
        title: "Shadow", field: \.backdropShadowStrength,
        steps: CaptureBackdrop.editorShadowStrengthSteps, showsValue: true
    )
    /// B4/R1: the shadow's three geometry dials. Angle counts degrees
    /// counterclockwise from due east (90 is the shipped straight-up
    /// shadow), Distance is the halo's reach in pixels, Diffusion its blur
    /// radius — the same three numbers the composition draws from.
    static let shadowAngle = Dial.fractional(
        title: "Angle", field: \.backdropShadowAngle,
        steps: CaptureBackdrop.shadowAngleSteps, showsValue: true
    )
    static let shadowDistance = Dial.fractional(
        title: "Distance", field: \.backdropShadowDistance,
        steps: CaptureBackdrop.shadowDistanceSteps, showsValue: true
    )
    static let shadowDiffusion = Dial.fractional(
        title: "Diffusion", field: \.backdropShadowDiffusion,
        steps: CaptureBackdrop.shadowDiffusionSteps, showsValue: true
    )
    static let corners = Dial.integral(
        title: "Corners", field: \.backdropCornerRadius,
        steps: CaptureBackdrop.cornerRadiusSteps, showsValue: true
    )

    /// background-tool S1/S2: the Blur row — a style and an amount for the
    /// image source behind the capture. It replaced the background-blur
    /// switch and the Blurred category. Declared here like the dials and the
    /// Layout row, so the row on the panel binds exactly the field the test
    /// reads.
    struct BlurRow: Equatable {
        let title: String
        let field: ReferenceWritableKeyPath<EditorState, CaptureBackdropBlur>

        /// The binding the shared `BackdropBlurControls` speaks.
        func binding(into state: EditorState) -> Binding<CaptureBackdropBlur> {
            Binding(
                get: { state[keyPath: field] },
                set: { state[keyPath: field] = $0 }
            )
        }
    }
    static let blurRow = BlurRow(title: "Blur", field: \.backdropBlur)

    /// Whether the Blur row is enabled over a chosen background (S2): only
    /// an image source has pixels a blur moves. Over a gradient, a colour or
    /// None the row stays drawn — the panel does not jump — but disabled.
    static func blurIsEnabled(for background: CaptureBackdropBackground) -> Bool {
        background.takesBlur
    }

    /// background-tool S7.5/S7.6: the left column's sections in order. The
    /// fifteen rich gradients come first, then the twenty classic ones —
    /// two sections of one category, so a stored `gradient:N` keeps its
    /// index — then the wallpapers and the plain colours.
    struct Section: Equatable, Identifiable {
        let id: String
        let title: String
        let kind: CaptureBackdropBackground.Kind
        /// The library indices the section draws; empty for the wallpapers,
        /// whose samples are the person's own images.
        let indices: Range<Int>
        let columns: Int
    }
    static let sections: [Section] = {
        let classic = CaptureBackdropLibrary.classicGradients.count
        return [
            Section(id: "gradients", title: "Gradients", kind: .gradient,
                    indices: classic..<CaptureBackdropLibrary.gradients.count, columns: 5),
            Section(id: "classicGradients", title: "Classic gradients", kind: .gradient,
                    indices: 0..<classic, columns: 5),
            Section(id: "wallpapers", title: "Wallpapers", kind: .wallpaper, indices: 0..<0, columns: 5),
            Section(id: "plainColours", title: "Plain color", kind: .plainColour,
                    indices: 0..<CaptureBackdropLibrary.plainColours.count, columns: 10),
        ]
    }()

    /// S7.6: every section but the new gradients opens folded to its first
    /// row, so the whole list shows when the panel opens.
    static let initiallyFolded: Set<String> = Set(sections.dropFirst().map(\.id))

    /// The library indices a section draws: all of them, or its first row
    /// when folded. The plain colours' row keeps a cell for the custom
    /// colour tile that always follows them.
    static func shownIndices(_ section: Section, folded: Bool) -> [Int] {
        guard folded else { return Array(section.indices) }
        let room = section.kind == .plainColour ? section.columns - 1 : section.columns
        return Array(section.indices.prefix(room))
    }

    /// S7.2/S7.3: the right column's sections, top to bottom.
    static let rightColumnSections = ["Frame", "Shadow", "Blur"]

    /// backdrop-ratio S8: the frame's Layout row — the canvas' ratio and
    /// where the capture sits in its slack. Not a dial (a menu and a 3×3
    /// grid), but declared here like the dials and the switch are, so the
    /// row on the panel binds exactly the fields the test reads and the
    /// editor offers the same model the Settings pane does (S4).
    struct LayoutRow: Equatable {
        let title: String
        let ratioField: ReferenceWritableKeyPath<EditorState, CaptureBackdropRatio>
        let alignmentField: ReferenceWritableKeyPath<EditorState, CaptureBackdropAlignment>

        /// The binding the shared `BackdropRatioPicker` speaks.
        func ratioBinding(into state: EditorState) -> Binding<CaptureBackdropRatio> {
            Binding(
                get: { state[keyPath: ratioField] },
                set: { state[keyPath: ratioField] = $0 }
            )
        }

        /// The binding the shared `BackdropAlignmentGrid` speaks.
        func alignmentBinding(into state: EditorState) -> Binding<CaptureBackdropAlignment> {
            Binding(
                get: { state[keyPath: alignmentField] },
                set: { state[keyPath: alignmentField] = $0 }
            )
        }
    }
    static let layoutRow = LayoutRow(
        title: "Layout", ratioField: \.backdropRatio, alignmentField: \.backdropAlignment
    )

    /// All of them, drawn order.
    static let dials: [Dial] = [
        padding, inset, shadow, shadowAngle, shadowDistance, shadowDiffusion, corners,
    ]
}

/// The capture's background tool (T2/S2, T4/S1-S4): the reference's panel,
/// in the same order — the presets row with its `+`, the full-width `None`,
/// the four categories with their sample grids and their `Show less` toggle,
/// then the dials. Everything here edits the PER-CAPTURE values seeded from
/// the stored default; nothing here writes into the stored preference. The
/// two lists the panel draws — wallpapers and presets — are seeded from the
/// stored default too, and stay this capture's for the same reason.
struct EditorBackgroundControl: View {
    @ObservedObject var state: EditorState
    /// The capture, so the Blurred category's first sample is the picture
    /// being composed rather than a stand-in.
    var capture: CGImage?

    /// The categories the person folded away. The reference's frames show
    /// every one of them open, which is the state this starts in.
    @State private var collapsed: Set<String> = EditorBackgroundPanelSpec.initiallyFolded

    /// The preset the rename alert edits, and the name typed so far.
    @State private var renamingIndex: Int?
    @State private var renameDraft = ""

    /// background-tool S6: two columns of the width the one column had —
    /// the background on the left, the frame on the right, like Settings'
    /// Background and Frame cards — so the panel's height is the taller
    /// column instead of the sum of both, and fits its popover.
    static let columnWidth: CGFloat = 208
    static let columnGap: CGFloat = 20
    static let panelWidth: CGFloat = 14 + columnWidth + columnGap + columnWidth + 14

    var body: some View {
        HStack(alignment: .top, spacing: Self.columnGap) {
            backgroundColumn
                .frame(width: Self.columnWidth, alignment: .topLeading)
            frameColumn
                .frame(width: Self.columnWidth, alignment: .topLeading)
        }
        .padding(14)
        .frame(width: Self.panelWidth)
        // R5: the categories' scroll view brings its own fill — the light grey the
        // grids already sat on — so the body is painted with THAT same colour
        // instead of leaving the dials on the popover's material. Measured: the
        // other way round (painting the body white) produced the very split the
        // owner reported.
        .background(Color(nsColor: .controlBackgroundColor))
    }

    /// The left column: what paints behind the capture. The scroll is
    /// taller than it was (S7.4), and with every section but the new
    /// gradients folded the whole list fits it when the panel opens.
    private var backgroundColumn: some View {
        VStack(alignment: .leading, spacing: 12) {
            presetsRow
            noneButton
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(EditorBackgroundPanelSpec.sections) { section in
                        sectionView(section)
                    }
                }
                .padding(.bottom, 2)
            }
            .frame(maxHeight: 440)
        }
    }

    /// The right column (S7.2/S7.3): the frame, the shadow and the blur,
    /// the dials paired two to a row so no row is half empty, then the note.
    private var frameColumn: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                sectionHeader(EditorBackgroundPanelSpec.rightColumnSections[0])
                pair(labeledDial(EditorBackgroundPanelSpec.padding), labeledDial(EditorBackgroundPanelSpec.inset))
                pair(labeledDial(EditorBackgroundPanelSpec.corners), ratioCell)
                alignRow
            }
            VStack(alignment: .leading, spacing: 8) {
                sectionHeader(EditorBackgroundPanelSpec.rightColumnSections[1])
                pair(labeledDial(EditorBackgroundPanelSpec.shadow), labeledDial(EditorBackgroundPanelSpec.shadowDiffusion))
                pair(labeledDial(EditorBackgroundPanelSpec.shadowAngle), labeledDial(EditorBackgroundPanelSpec.shadowDistance))
            }
            // background-tool S2/S7.3: the blur of the image source.
            BackdropBlurControls(
                title: EditorBackgroundPanelSpec.rightColumnSections[2],
                blur: EditorBackgroundPanelSpec.blurRow.binding(into: state),
                isEnabled: EditorBackgroundPanelSpec.blurIsEnabled(for: state.backdropBackground)
            )
            Text("Composed onto what this editor copies and saves. Applies to this capture only; Settings keeps the default.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// A right-column section's title, in the categories' own type.
    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
    }

    /// Two controls side by side, each half the column.
    private func pair<Leading: View, Trailing: View>(_ leading: Leading, _ trailing: Trailing) -> some View {
        HStack(alignment: .bottom, spacing: 14) {
            leading.frame(maxWidth: .infinity, alignment: .leading)
            trailing.frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// backdrop-ratio S8: the ratio the frame keeps, beside Corners.
    private var ratioCell: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Ratio")
                .font(.system(size: 11))
            BackdropRatioPicker(selection: EditorBackgroundPanelSpec.layoutRow.ratioBinding(into: state))
                .controlSize(.mini)
                .help("The shape the frame keeps; Auto follows the capture")
        }
    }

    /// backdrop-ratio S8: where the capture sits when the frame has room.
    private var alignRow: some View {
        HStack(alignment: .center) {
            Text("Align")
                .font(.system(size: 11))
            Spacer(minLength: 0)
            BackdropAlignmentGrid(selection: EditorBackgroundPanelSpec.layoutRow.alignmentBinding(into: state))
                .help("Where the capture sits when the frame has room to spare")
        }
    }

    // MARK: The presets row and None

    /// The reference's `Presets…` control with its `+`: picking one writes
    /// every dial it stored, and `+` saves what is on screen as a new one.
    private var presetsRow: some View {
        HStack(spacing: 6) {
            Menu {
                if state.backdropPresets.isEmpty {
                    Text("No presets yet")
                } else {
                    ForEach(state.backdropPresets.indices, id: \.self) { index in
                        Button(state.backdropPresets[index].name) {
                            apply(state.backdropPresets[index])
                        }
                    }
                    // background-tool S7.7: rename and delete, stored through
                    // the same seam as `+`.
                    Divider()
                    Menu("Rename") {
                        ForEach(state.backdropPresets.indices, id: \.self) { index in
                            Button("\(state.backdropPresets[index].name)…") {
                                renameDraft = state.backdropPresets[index].name
                                renamingIndex = index
                            }
                        }
                    }
                    Menu("Delete") {
                        ForEach(state.backdropPresets.indices, id: \.self) { index in
                            Button(state.backdropPresets[index].name, role: .destructive) {
                                state.removeBackdropPreset(at: index)
                            }
                        }
                    }
                }
            } label: {
                // B4/R1: the label is the text alone. The custom chevron is
                // gone — .borderlessButton draws its own indicator, and the
                // hand-added one drew doubled on top of it and squeezed the
                // label (the owner's screenshot).
                Text("Presets…")
                    .font(.system(size: 11))
            }
            .menuStyle(.borderlessButton)
            .focusEffectDisabled()
            .frame(maxWidth: .infinity)

            Button {
                savePreset()
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.borderless)
            .help("Save the current background as a preset")
        }
        .alert("Rename preset", isPresented: Binding(
            get: { renamingIndex != nil },
            set: { if !$0 { renamingIndex = nil } }
        )) {
            TextField("Name", text: $renameDraft)
            Button("Rename") {
                if let index = renamingIndex {
                    state.renameBackdropPreset(at: index, to: renameDraft)
                }
                renamingIndex = nil
            }
            Button("Cancel", role: .cancel) {
                renamingIndex = nil
            }
        }
    }

    /// The reference's full-width `None`: no background at all, which is the
    /// backdrop exactly as it was before this tool existed.
    private var noneButton: some View {
        Button {
            state.backdropBackground = .none
        } label: {
            Text("None")
                .font(.system(size: 11, weight: .medium))
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .tint(state.backdropBackground.isNone ? .accentColor : nil)
    }

    // MARK: One section: header, show more/less, and its samples

    private func sectionView(_ section: EditorBackgroundPanelSpec.Section) -> some View {
        let folded = collapsed.contains(section.id)
        let fills = CaptureBackdropLibrary.fills(for: section.kind)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Text(section.title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 4)
                // S1: the words say less or more; the caret is an IMAGE, so
                // the reading is "Show less" and never "Show less caret".
                Button {
                    if folded {
                        collapsed.remove(section.id)
                    } else {
                        collapsed.insert(section.id)
                    }
                } label: {
                    HStack(spacing: 2) {
                        Text(EditorAccessibility.foldLabel(folded: folded))
                        // S6: only the unfolded state gains the chevron.
                        if !folded {
                            Image(systemName: "chevron.up")
                                .imageScale(.small)
                        }
                    }
                }
                .buttonStyle(.plain)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .explicitAccessibility(
                    label: EditorAccessibility.foldLabel(folded: folded), hint: nil)
            }
            if section.kind == .wallpaper {
                wallpaperRow(folded: folded)
            } else {
                // S7.6: a folded section keeps its first row, exactly what
                // "Show more" then unfolds from.
                LazyVGrid(
                    columns: Array(
                        repeating: GridItem(.fixed(swatchSize(columns: section.columns)), spacing: 5),
                        count: section.columns),
                    spacing: 5
                ) {
                    ForEach(EditorBackgroundPanelSpec.shownIndices(section, folded: folded), id: \.self) { index in
                        sampleButton(fills[index], index: index, kind: section.kind, total: fills.count)
                    }
                    // background-tool S4: the person's own colour after the
                    // library's colours.
                    if section.kind == .plainColour {
                        BackdropCustomColourTile(
                            current: state.backdropBackground.customColour,
                            size: swatchSize(columns: section.columns)
                        ) { rgb in
                            state.backdropBackground = .customColour(rgb)
                        }
                    }
                }
            }
        }
    }

    private func swatchSize(columns: Int) -> CGFloat {
        let spacing = CGFloat(columns - 1) * 5
        return max(10, (Self.columnWidth - spacing) / CGFloat(columns))
    }

    private func sampleButton(
        _ fill: CaptureBackdropLibrary.Fill,
        index: Int,
        kind: CaptureBackdropBackground.Kind,
        total: Int
    ) -> some View {
        // A custom colour shares the library colours' kind and index 0, so
        // the whole value decides — never kind and index alone.
        let selected = state.backdropBackground == CaptureBackdropBackground(kind: kind, index: index)
        let label = EditorAccessibility.swatchLabel(kind: kind, index: index, total: total)
        // L12: ONE cell metric for the row, the way the wallpapers got theirs
        // (R2/B1). A blurredCapture swatch is an Image with `scaledToFill`, and
        // the old frame fixed only its HEIGHT, so the image grew past the
        // grid's fixed-width cell and the overflow spilled — the too-wide row
        // the owner photographed. Width AND height are the cell's now, clipped
        // to the rounded shape; the gradient and colour swatches are shapes
        // and still draw exactly as they did.
        let cell = swatchSize(columns: kind == .gradient ? 5 : kind == .plainColour ? 10 : 3)
        return Button {
            state.backdropBackground = CaptureBackdropBackground(kind: kind, index: index)
        } label: {
            SampleSwatch(fill: fill, capture: capture)
                .frame(width: cell, height: cell)
                .clipShape(RoundedRectangle(cornerRadius: 5))
                .overlay(
                    RoundedRectangle(cornerRadius: 5)
                        .strokeBorder(
                            selected ? Color.accentColor : Color.clear,
                            lineWidth: selected ? 2 : 0
                        )
                )
        }
        .buttonStyle(.plain)
        // S1: "Gradient 3 of 20" — the kind's singular and its place of the
        // category's OWN total, instead of "gradient 3" off the raw case name.
        .help(Text(verbatim: label))
        .explicitAccessibility(label: label, hint: nil)
    }

    /// Wallpapers are the person's own pictures (T4/S2): a thumbnail each,
    /// then the reference's dashed `+` tile to add one.
    private func wallpaperRow(folded: Bool) -> some View {
        // S7.6: folded, the row keeps the capture, the first three of the
        // person's pictures and the Add tile — one row of five.
        let paths = folded ? Array(state.backdropWallpapers.prefix(3)) : state.backdropWallpapers
        return LazyVGrid(
            columns: Array(repeating: GridItem(.fixed(swatchSize(columns: 5)), spacing: 5), count: 5),
            spacing: 5
        ) {
            // background-tool S1: the capture itself is the first wallpaper.
            captureWallpaperButton
            ForEach(Array(paths.enumerated()), id: \.offset) { _, path in
                wallpaperButton(path)
            }
            addWallpaperButton
        }
    }

    private var captureWallpaperButton: some View {
        let selected = state.backdropBackground.kind == .capture
        let cell = swatchSize(columns: 5)
        let label = CaptureBackdropBackground(kind: .capture).displayName
        return Button {
            state.backdropBackground = CaptureBackdropBackground(kind: .capture)
        } label: {
            Group {
                if let capture {
                    Image(decorative: capture, scale: 1)
                        .resizable()
                        .scaledToFill()
                } else {
                    RoundedRectangle(cornerRadius: 5)
                        .fill(Color.secondary.opacity(0.2))
                }
            }
            .frame(width: cell, height: cell)
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .overlay(
                RoundedRectangle(cornerRadius: 5)
                    .strokeBorder(selected ? Color.accentColor : Color.clear, lineWidth: selected ? 2 : 0)
            )
        }
        .buttonStyle(.plain)
        .help(Text(verbatim: label))
        .explicitAccessibility(label: label, hint: nil)
    }

    private func wallpaperButton(_ path: String) -> some View {
        let selected = state.backdropBackground.kind == .wallpaper
            && state.backdropBackground.path == path
        // R2: ONE cell metric for the whole panel. The thumbnail used to fix
        // only its height, so `scaledToFill` was free to grow the width past the
        // grid's cell and the clip cut the overflow against the enlarged frame —
        // the squashed rectangle the owner photographed.
        let cell = swatchSize(columns: 5)
        return Button {
            state.backdropBackground = CaptureBackdropBackground(kind: .wallpaper, path: path)
        } label: {
            Group {
                if let image = CaptureBackdropImage.load(path: path) {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .scaledToFill()
                } else {
                    RoundedRectangle(cornerRadius: 5)
                        .fill(Color.secondary.opacity(0.2))
                }
            }
            .frame(width: cell, height: cell)
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .overlay(
                RoundedRectangle(cornerRadius: 5)
                    .strokeBorder(selected ? Color.accentColor : Color.clear, lineWidth: selected ? 2 : 0)
            )
        }
        .buttonStyle(.plain)
        .help((path as NSString).lastPathComponent)
    }

    private var addWallpaperButton: some View {
        Button {
            addWallpaper()
        } label: {
            RoundedRectangle(cornerRadius: 5)
                .strokeBorder(
                    Color.secondary.opacity(0.6),
                    style: StrokeStyle(lineWidth: 1, dash: [3, 2])
                )
                .overlay(Image(systemName: "plus").font(.system(size: 11)).foregroundStyle(.secondary))
                .frame(width: swatchSize(columns: 5), height: swatchSize(columns: 5))
                // R3: the dashed STROKE is not hit-testable — only the glyph
                // answered the click, so the person had to aim at the `+`. The
                // whole cell is the button now, the way every other swatch is.
                .contentShape(RoundedRectangle(cornerRadius: 5))
        }
        .buttonStyle(.plain)
        .help("Add a wallpaper")
    }

    // MARK: The dials

    /// Draws one of the spec's dials, exactly as the old call sites did
    /// before the spec carried the definitions: the name, the value at the
    /// right when the dial carries one, and the slider under both.
    private func labeledDial(_ dial: EditorBackgroundPanelSpec.Dial) -> some View {
        labeledDial(
            dial.title,
            value: dial.binding(into: state),
            steps: dial.steps,
            showsValue: dial.showsValue
        )
    }

    /// One dial exactly as the reference draws it: the name, the value at the
    /// right when the dial carries one, and the slider under both.
    private func labeledDial(
        _ title: String,
        value: Binding<Double>,
        steps: SliderSteps,
        showsValue: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 11))
                if showsValue {
                    Spacer(minLength: 4)
                    Text("\(Int(value.wrappedValue.rounded()))")
                        .font(.system(size: 11))
                        .monospacedDigit()
                }
            }
            SteppedSlider(value: value, steps: steps) { editing in
                // S4: SwiftUI's own drag signal for a slider — the ONE
                // writer of the canvas's preview decision. Drag begin arms
                // the ground's preview, release composes full resolution
                // (the settle); nothing else writes the flag, so a preset
                // apply or a wallpaper pick is never a preview.
                state.isTuningBackdrop = editing
            }
            .controlSize(.mini)
        }
    }

    // MARK: Actions

    /// Writes every dial of the preset, which is what it was saved from: a
    /// preset that moved only some of them would not be the look it names.
    private func apply(_ preset: CaptureBackdropPreset) {
        state.applyBackdropPreset(preset)
    }

    /// Saves what is on screen as a new preset, named by its position so the
    /// list never holds two entries a person cannot tell apart.
    private func savePreset() {
        state.saveBackdropPreset()
    }

    /// Asks for an image and, once it is readable, adds it to this capture's
    /// wallpapers and picks it.
    private func addWallpaper() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = "Choose a wallpaper for this capture's background"
        // R3: the first click has to open it. This action runs from a popover on
        // a window that is not key, and a modal begun from there spends the
        // press bringing Stare to the front — the panel then appears behind the
        // popover and reads as "it did not open". Activating first is what makes
        // the first click count; nothing else about the panel changes.
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        state.addBackdropWallpaper(path: url.path)
    }
}

/// One sample of the reference's grids: a gradient, a flat colour, or the
/// capture itself blurred. Drawn, never loaded — the library ships no assets.
/// Internal since T4/S6: the Settings pane's own swatch grid draws with it —
/// the SAME swatch surface both panels use, never a look-alike.
struct SampleSwatch: View {
    let fill: CaptureBackdropLibrary.Fill
    /// The capture the backdrop is composed around: the Blurred row's own
    /// pixels. Settings passes its stand-in capture; every other caller keeps
    /// passing its own.
    let capture: CGImage?

    /// The swatch's SwiftUI blur for a sample's compose factor, scaled down
    /// to the tile's size: the old fixed 1.5 was the medium factor's blur
    /// (24 / 16), and the three variants keep that mapping.
    private static func swatchBlurRadius(factor: Int) -> CGFloat {
        CGFloat(factor) / 16
    }

    var body: some View {
        Group {
            switch fill.kind {
            case .gradient(let top, let bottom):
                LinearGradient(
                    colors: [top.color, bottom.color],
                    startPoint: .top,
                    endPoint: .bottom
                )
            case .colour(let rgb):
                rgb.color
            case .mesh(let start, let end, let blobs):
                // The same paint as the composition, in SwiftUI's terms.
                GeometryReader { proxy in
                    let reach = max(proxy.size.width, proxy.size.height)
                    ZStack {
                        LinearGradient(
                            colors: [start.color, end.color],
                            startPoint: .topLeading, endPoint: .bottomTrailing)
                        ForEach(Array(blobs.enumerated()), id: \.offset) { _, blob in
                            RadialGradient(
                                colors: [blob.colour.color.opacity(0.95), blob.colour.color.opacity(0)],
                                center: UnitPoint(x: blob.x, y: blob.y),
                                startRadius: 0, endRadius: blob.radius * reach)
                        }
                    }
                }
            case .blurredCapture(let factor):
                if let capture {
                    Image(decorative: capture, scale: 1)
                        .resizable()
                        .scaledToFill()
                        // The swatch blurs at the sample's own strength, mapped
                        // off the compose factor: the old fixed 1.5 WAS the
                        // medium variant's blur (factor 24 / 16), so the row's
                        // three swatches now grade soft, medium, strong.
                        .blur(radius: Self.swatchBlurRadius(factor: factor))
                } else {
                    // No capture yet: the same honest stand-in the row always
                    // drew — a gradient of the system's grey, never a pretend
                    // picture — darkened a little as the blur strengthens, so
                    // the three tiles do not read identical without pretending
                    // any of them shows the capture.
                    let top = min(0.55, max(0.15, 0.55 - (CGFloat(factor) - 12) / 144))
                    LinearGradient(
                        colors: [Color.secondary.opacity(top), Color.secondary.opacity(top * 0.36)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 5))
    }
}

extension CaptureBackdropLibrary.RGB {
    /// The same colour in SwiftUI's own terms. Internal since T4/S6: the
    /// pane's swatch grid paints the plain colours with the SAME colour this
    /// panel paints, never a second spelling.
    var color: SwiftUI.Color {
        SwiftUI.Color(.sRGB, red: red, green: green, blue: blue, opacity: 1)
    }
}

