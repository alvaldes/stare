import Combine
import CoreGraphics
import Foundation
import StareCore

/// The capture editor's one armed item (S6): a drawing tool or the crop
/// action. The rule is the value itself — picking one replaces the other, so
/// exactly one palette item is marked at any moment. Surfaces without a crop
/// action (the drawing overlay, the whiteboard) hold `.tool(tool)` in step
/// with `tool`, so their marking is today's behaviour.
enum CaptureSelection: Equatable {
    case tool(Tool)
    case crop
}

/// What a bar's undo, redo and clear buttons may offer and how they name it
/// (S3/S2). The capture editor publishes the real state of its journals here,
/// so its undo and redo disable themselves on an empty stack and say which
/// step they would reverse ("Undo Arrow", "Redo Clear All"); a surface that
/// never publishes — the drawing overlay, the whiteboard — keeps the shipped
/// all-enabled value and its key-bearing tooltips, so its bar is exactly what
/// it was (S9).
struct EditorHistoryAvailability: Equatable, Sendable {
    /// Whether the surface has a step to reverse.
    var canUndo = true
    /// The name of the step ⌘Z would reverse — the tool that minted the mark,
    /// "Crop", "Layer" or "Clear All" — or nil where the surface does not
    /// name its steps (the overlay's shipped bar).
    var undoTarget: String?
    /// Whether the surface has a step to reapply.
    var canRedo = true
    /// The name of the step ⇧⌘Z would reapply, on the same terms.
    var redoTarget: String?
    /// Whether the surface has marks a Clear could remove (S2): the editor
    /// disables its clear button while the session holds no marks. Default
    /// true keeps the surfaces that never publish — the drawing overlay, the
    /// whiteboard — exactly today's always-enabled clear (S9).
    var canClear = true
}

/// Editor state shared by the overlay views and the floating toolbar: the
/// current tool, the current ink and whether the armed frame is drawn.
///
/// Persistence lives in the injected `PreferencesModel` (T6 slice 1): every
/// general and pointer value below is a mirror of a field of the model's one
/// blob, written through it on change — `EditorState` never touches
/// `UserDefaults` itself. The published property names and types are kept
/// exactly as the existing consumers (`OverlayView`, `OverlayController`,
/// `ToolbarPanel`, `CaptureEditor`, `SelfTest`, and the current
/// `SettingsView`) use them; consumers that used to compare strings compare
/// the typed accessors (`drawingDisplay`, `pointerPreset`) instead. `tool`,
/// `ink` and the shortcut map persist too (T8/S6).
final class EditorState: ObservableObject {
    /// The single preferences owner. Nil in surfaces that never see the
    /// app's instance — the capture editor (created per capture, detached
    /// from the app's own state) and the selftest harness (which must not
    /// read or write the user's real preferences). They run on the shipped
    /// defaults in memory only.
    private let preferences: PreferencesModel?
    private var preferenceCancellables: Set<AnyCancellable> = []
    /// True while the mirrors are being refreshed from the preferences
    /// model, so a refresh does not bounce back into the model and persist.
    private var syncingFromModel = false

    @Published var tool: Tool = .pen {
        didSet {
            Diag.log("tool=\(tool.rawValue)")
            writeIfNotSyncing { $0.tool = tool }
            // S6: a tool picked through any route (palette, keyboard, history)
            // becomes the armed item again, so the crop's marking falls off at
            // the same moment the tool's comes on — one state, one marked item.
            if captureSelection != .tool(tool) { captureSelection = .tool(tool) }
            // toolbar-style-strip L8: an open strip belongs to the tool that
            // was clicked; arming another one closes it.
            if let revealed = revealedStyleTool, revealed != tool { closeStyleStrip() }
        }
    }
    /// The one armed item the palette marks (S6): `selectCrop` arms the crop
    /// action and any tool selection (including `tool`'s own `didSet`) arms the
    /// tool again. Never stored stale: it always answers `tool` unless the crop
    /// is armed right now.
    @Published private(set) var captureSelection: CaptureSelection = .tool(.pen)
    @Published var ink: Ink = .red {
        didSet { writeIfNotSyncing { $0.ink = ink } }
    }
    /// Mirror of the persisted tool-shortcut map (T8/S6): the overlay and the
    /// capture editor route key presses through `shortcutRouter`, which is
    /// rebuilt from this map, so a shortcut edited in Settings routes
    /// everywhere. Detached state (capture editor, selftest harness) keeps
    /// the shipped `.standard` map in memory only.
    @Published var toolShortcuts: ToolShortcutMap = .standard {
        didSet { writeIfNotSyncing { $0.toolShortcuts = toolShortcuts } }
    }
    /// S15 slice A: whether the next rectangle or ellipse is drawn filled, and
    /// the head the next arrow carries — the style keys of the drawing
    /// session (`9` toggles the fill, `0` cycles the head).
    /// Deliberately NOT wired into the preferences mirror plumbing: nothing
    /// persists them, nothing in Settings references them. The capture editor
    /// now adopts the same armed state (S6): every bar's style strip
    /// (toolbar-style-strip S1) sets them, its canvas routes `9`/`0`
    /// exactly as the overlay does, and its `session.begin` call stamps the
    /// armed fill and head into the minted mark. A detached state (the
    /// capture editor, the selftest harness) keeps the outline/open default
    /// in memory only.
    @Published var shapesFilled: Bool = false
    /// S15 slice A: the arrowhead style the next arrow is drawn with (see
    /// `shapesFilled` for why this stays out of the persistence plumbing).
    /// The capture editor adopts it too, armed state like the fill (S6).
    @Published var arrowHeadStyle: ArrowHeadStyle = .open
    /// pressure-pen S1: whether the next pen mark follows the stylus
    /// pressure. The pen's style (its strip, or `P` pressed again), armed
    /// state like the fill and the head: nothing persisted.
    @Published var penPressure: Bool = false
    /// tool-size-keys S2: each tool's own size step (`MarkSize.weights`), so
    /// the pen and the highlighter keep separate sizes. A tool missing here
    /// is at the default step. Armed state like the styles: nothing persisted.
    @Published var toolSizeSteps: [Tool: Int] = [:]
    /// S2/S3 with S4's revision: the shape the next spotlight draws. One tool
    /// — the spotlight keeps its one button — and the shape is picked from a
    /// context menu on that button itself, exactly the two shapes the owner
    /// wants (`SpotlightShape.menuChoices`), in the `arrowHeadStyle`
    /// disposition deliberately: armed state, nothing persisted, and
    /// detached surfaces (the capture editor, the selftest harness) keep the
    /// shipped ellipse that has always been there. It rides every minting
    /// site: the drawing overlay and the capture editor stamp marks with the
    /// state's shape.
    @Published var spotlightShape: SpotlightShape = .roundedRectangle
    /// The router the drawing surfaces resolve keys with: always rebuilt from
    /// the live map, so the map the Settings pane edits is the map that
    /// routes.
    var shortcutRouter: ShortcutRouter {
        ShortcutRouter(shortcuts: toolShortcuts)
    }
    @Published var showArmedFrame: Bool {
        didSet { writeIfNotSyncing { $0.showArmedFrame = showArmedFrame } }
    }
    /// Presentation mode: the layer is visible but passes clicks through, so the
    /// pointer highlight works while the user keeps working in another app.
    @Published var pointerActive: Bool = false
    /// Mirror of the ONE display the drawing overlay covers (T6/S8): the
    /// choice the Settings Draw on row writes and the overlay's canvas plan
    /// resolves when a session starts. Detached state (the capture editor,
    /// the selftest) keeps the shipped pointer default in memory only.
    @Published var drawingDisplay: OverlayDisplay = .pointer {
        didSet { writeIfNotSyncing { $0.drawingDisplay = drawingDisplay } }
    }
    /// Mirror of the toolbar's orientation (T9/S12): a horizontal row or a
    /// vertical stack. The Settings pane writes the model, this state mirrors
    /// it, and the toolbar panel and view react from here; detached state
    /// (capture editor, selftest) keeps the shipped horizontal default.
    @Published var toolbarOrientation: ToolbarOrientation {
        didSet { writeIfNotSyncing { $0.toolbarOrientation = toolbarOrientation } }
    }
    /// Mirror of the toolbar's docked border (T9/S12): the edge the bar rests
    /// at when it has not been dragged, which is also the gripper's reset
    /// target for the current choice.
    @Published var toolbarBorder: ToolbarBorder {
        didSet { writeIfNotSyncing { $0.toolbarBorder = toolbarBorder } }
    }
    /// Mirror of the drawing toolbar's tool layout (T8/S10): the persisted
    /// order and visibility the bar renders. The Settings pane writes the
    /// model, this state mirrors it, and the toolbar's tool section follows;
    /// detached state (capture editor, selftest) keeps the shipped
    /// `.standard` layout — the capture editor passes its own fixed palette
    /// anyway, and a keyboard shortcut is not the bar, so a hidden tool stays
    /// shortcut-armed everywhere.
    @Published var toolbarTools: ToolbarToolLayout = .standard {
        didSet { writeIfNotSyncing { $0.toolbarTools = toolbarTools } }
    }
    /// The capture's per-capture background (T2/S2), one mirrored field per
    /// backdrop knob: padding, corner radius and the fixed shadow. Seeded by
    /// the editor content from the stored default in `CapturePreference` and
    /// edited by the editor's own background control. Deliberately NOT wired
    /// into `writeIfNotSyncing` like the mirrors above: the choice is per
    /// capture, so it must never persist — a change made while annotating
    /// stays in memory only, and Settings keeps the default (S2).
    @Published var backdropPadding: Int = 0 {
        didSet {
            // Reassigning inside a @Published field's own didSet triggers the
            // observers again, so the clamp must converge: reassign only when
            // the value actually changed (a plain reassignment recurses
            // forever — observed in a crash).
            let clamped = CaptureBackdrop.clampedPadding(backdropPadding)
            if clamped != backdropPadding { backdropPadding = clamped }
        }
    }
    @Published var backdropCornerRadius: Int = 0 {
        didSet {
            let clamped = CaptureBackdrop.clampedCornerRadius(backdropCornerRadius)
            if clamped != backdropCornerRadius { backdropCornerRadius = clamped }
        }
    }
    @Published var backdropShadow = false
    /// The background the panel paints behind the capture (T4/S1): the
    /// reference's categories as one value. Per capture like the dials above.
    @Published var backdropBackground: CaptureBackdropBackground = .none
    /// The reference's Inset dial (T4/S4), clamped the way the padding is.
    /// It is the frame's inner thickness on all four sides (R21).
    @Published var backdropInset: Int = 0 {
        didSet {
            let clamped = CaptureBackdrop.clampedInset(backdropInset)
            if clamped != backdropInset { backdropInset = clamped }
        }
    }
    /// The retired Auto-balance checkbox (R21): kept so a stored blob's
    /// value still travels through the seeding and presets unchanged, while
    /// the layout ignores it.
    @Published var backdropAutoBalance = false
    /// The reference's Shadow dial, `0...1`; `backdropShadow` stays the
    /// switch, and one is the shadow this backdrop always drew.
    @Published var backdropShadowStrength: Double = 1 {
        didSet {
            let clamped = CaptureBackdrop.clampedShadowStrength(backdropShadowStrength)
            if clamped != backdropShadowStrength { backdropShadowStrength = clamped }
            // The dial and the switch are one control to the person using it:
            // moving the dial off zero turns the shadow on, and dragging it to
            // zero turns it off. Reassigning only on a change keeps the two
            // observers from chasing each other.
            let wantsShadow = backdropShadowStrength > 0
            if backdropShadow != wantsShadow { backdropShadow = wantsShadow }
        }
    }
    /// The shadow's Angle dial (B4/R1), a compass bearing for where the
    /// shadow is thrown: 0 up, 90 right, 180 DOWN — the shipped look — and
    /// 270 left. Per capture like the strength dial, and deliberately NOT
    /// the switch: only the strength dial turns the shadow on or off, so a
    /// geometry drag alone never composes a shadow.
    @Published var backdropShadowAngle: Double = 180 {
        didSet {
            let clamped = CaptureBackdrop.clampedShadowAngle(backdropShadowAngle)
            if clamped != backdropShadowAngle { backdropShadowAngle = clamped }
        }
    }
    /// The shadow's Distance dial (B4/R1), how far the halo reaches out
    /// from the capture, in pixels.
    @Published var backdropShadowDistance: Double = 6 {
        didSet {
            let clamped = CaptureBackdrop.clampedShadowDistance(backdropShadowDistance)
            if clamped != backdropShadowDistance { backdropShadowDistance = clamped }
        }
    }
    /// The shadow's Diffusion dial (B4/R1), the halo's blur radius in
    /// pixels; zero is a hard shadow.
    @Published var backdropShadowDiffusion: Double = 12 {
        didSet {
            let clamped = CaptureBackdrop.clampedShadowDiffusion(backdropShadowDiffusion)
            if clamped != backdropShadowDiffusion { backdropShadowDiffusion = clamped }
        }
    }

    /// The blur's style and amount (background-tool S2): how an image
    /// source — the capture, a wallpaper — is blurred behind the capture.
    /// Per capture like the dials above, seeded from the stored default and
    /// deliberately NOT persisted back.
    @Published var backdropBlur: CaptureBackdropBlur = .none

    /// The canvas' ratio (backdrop-ratio S4/S8): per capture like the dials,
    /// seeded from the stored default and carried by presets, so the frame
    /// the editor shows, copies and saves keeps the shape the panel picked
    /// whatever the padding or inset do. Auto is the capture's own shape.
    @Published var backdropRatio: CaptureBackdropRatio = .auto
    /// Where the capture sits in the ratio's slack (backdrop-ratio S4/S8).
    /// Per capture and carried exactly like the ratio it depends on.
    @Published var backdropAlignment: CaptureBackdropAlignment = .center

    /// The wallpapers the panel's Wallpapers category shows (T4/S2). Seeded
    /// from the stored default like the dials, and per capture for the same
    /// reason: the capture editor's state is detached from the preferences
    /// model by design, so nothing it does can reach the stored document.
    /// The stored list is Settings' to keep.
    @Published var backdropWallpapers: [String] = []
    /// The presets the panel's `Presets…` row lists, seeded from the stored
    /// default. A SAVED preset reaches the store through the seam below (T1)
    /// so the list survives the editor closing and the app relaunching.
    @Published var backdropPresets: [CaptureBackdropPreset] = []
    /// S4: a background-panel slider is being dragged right now. The ONLY
    /// writer is the panel's `Slider`s through SwiftUI's own drag signal
    /// (`onEditingChanged:`) — a knob change without a drag (a preset apply,
    /// a wallpaper pick, a first slider step armed by nothing) is a single
    /// deliberate change and composes full resolution. The editor's canvas
    /// reads this FIRST to decide the live ground's compose scale: preview
    /// at the canvas's pixel size while a drag runs, full resolution
    /// otherwise. Published, so the canvas's settle (release ⇒ compose full
    /// once and redraw) observes it; per capture like the backdrop values,
    /// and nothing persists it.
    @Published var isTuningBackdrop = false
    /// S3: what the bar's undo and redo buttons answer to. Published, so the
    /// buttons disable themselves and name their step the moment the journal
    /// changes — the bar reads it the way it reads the tool and the ink. A
    /// surface that never sets it keeps the shipped value above, which is
    /// today's always-enabled bar with its key-bearing tooltips (S9).
    @Published var historyAvailability = EditorHistoryAvailability()
    /// crop-redesign S3/S4: the crop toolbar's live values, published by the
    /// capture editor's canvas. `cropDraft` is the staged rectangle in
    /// original-pixel space (nil while nothing is staged) — the W and H
    /// fields and the "Image size" readout read it; `cropAspect` is the
    /// preset the "Freeform ▾" menu shows; `cropSnapsToEdges` is the footer's
    /// "Snap to edges" checkbox; `cropCanRevert` enables "Revert to Original"
    /// while a crop is applied. Per capture, never persisted.
    @Published var cropDraft: CGRect?
    @Published var cropAspect: CropAspect = .freeform
    @Published var cropSnapsToEdges = false
    @Published var cropCanRevert = false
    /// Whether the background panel's popover is open (R23). It lives here,
    /// not in the chrome's local view state, so there is ONE truth: the
    /// toolbar pill sets it, the G key toggles it, and the popover binds it.
    /// Per capture like the backdrop values — the detached editor state owns
    /// its own and nothing persists.
    @Published var showsBackgroundPanel = false
    /// The preset-persistence seam (T1): the ONE route a preset added on the
    /// panel reaches the stored preference through. The production capture
    /// editor wires it to the one `PreferencesModel`'s capture mirror
    /// (OverlayController's editor handoff); a detached state — the selftest
    /// harness, the toolbar preview — keeps it nil and saving stays per
    /// capture, exactly as the read-only contract T1 establishes. The whole
    /// list is written, so one closure also carries Settings' deletion
    /// through the same store — no second store ever exists beside it. The
    /// dials and the wallpaper list stay per capture by design (see below).
    var backdropPersist: (([CaptureBackdropPreset]) -> Void)? = nil
    /// The per-capture backdrop as the one value the renderer takes, built
    /// the same way `CapturePreference.backdropStyle` builds the stored one.
    var backdropStyle: CaptureBackdropStyle {
        CaptureBackdropStyle(
            background: backdropBackground,
            padding: backdropPadding,
            inset: backdropInset,
            autoBalance: backdropAutoBalance,
            cornerRadius: backdropCornerRadius,
            shadowStrength: backdropShadow ? backdropShadowStrength : 0,
            shadowAngle: backdropShadowAngle,
            shadowDistance: backdropShadowDistance,
            shadowDiffusion: backdropShadowDiffusion,
            blur: backdropBlur,
            ratio: backdropRatio,
            alignment: backdropAlignment
        )
    }
    /// Every per-capture background dial as one value (editor-canvas-tools
    /// S5): what one undo step restores. Wider than `backdropStyle` on
    /// purpose — the shadow's switch and its dial are kept apart, so an
    /// undo brings back a dial the switch had turned off.
    var backdropSnapshot: EditorBackdropSnapshot {
        get {
            EditorBackdropSnapshot(
                background: backdropBackground,
                padding: backdropPadding,
                inset: backdropInset,
                autoBalance: backdropAutoBalance,
                cornerRadius: backdropCornerRadius,
                shadow: backdropShadow,
                shadowStrength: backdropShadowStrength,
                shadowAngle: backdropShadowAngle,
                shadowDistance: backdropShadowDistance,
                shadowDiffusion: backdropShadowDiffusion,
                blur: backdropBlur,
                ratio: backdropRatio,
                alignment: backdropAlignment)
        }
        set {
            // Only what differs is written: each write publishes, and an
            // unchanged dial must not ask for a repaint.
            if backdropBackground != newValue.background { backdropBackground = newValue.background }
            if backdropPadding != newValue.padding { backdropPadding = newValue.padding }
            if backdropInset != newValue.inset { backdropInset = newValue.inset }
            if backdropAutoBalance != newValue.autoBalance { backdropAutoBalance = newValue.autoBalance }
            if backdropCornerRadius != newValue.cornerRadius { backdropCornerRadius = newValue.cornerRadius }
            if backdropShadowStrength != newValue.shadowStrength { backdropShadowStrength = newValue.shadowStrength }
            if backdropShadow != newValue.shadow { backdropShadow = newValue.shadow }
            if backdropShadowAngle != newValue.shadowAngle { backdropShadowAngle = newValue.shadowAngle }
            if backdropShadowDistance != newValue.shadowDistance { backdropShadowDistance = newValue.shadowDistance }
            if backdropShadowDiffusion != newValue.shadowDiffusion { backdropShadowDiffusion = newValue.shadowDiffusion }
            if backdropBlur != newValue.blur { backdropBlur = newValue.blur }
            if backdropRatio != newValue.ratio { backdropRatio = newValue.ratio }
            if backdropAlignment != newValue.alignment { backdropAlignment = newValue.alignment }
        }
    }
    /// Whether the per-capture background composes anything at all with the
    /// current values — the same guard `CaptureBackdrop.composed` applies to
    /// its own parameters. The save path consults it to know whether the
    /// JPEG flatten `CaptureFile.write` performs before its encode applies.
    var backdropIsActive: Bool {
        backdropStyle.isActive
    }
    /// Seeds the per-capture background controls from the stored default the
    /// overlay hands in at open time (T2/S2). Called once by the capture
    /// editor's content; everything the user changes afterwards is per
    /// capture and never follows — or writes back to — the preference.
    func seedBackdrop(from preference: CapturePreference) {
        let style = preference.backdropStyle.clamped
        backdropBackground = style.background
        backdropPadding = style.padding
        backdropInset = style.inset
        backdropAutoBalance = style.autoBalance
        backdropCornerRadius = style.cornerRadius
        // The switch and the dial are seeded together, so a stored shadow
        // that was never given a strength reads as the full one it was drawn
        // with.
        backdropShadowStrength = preference.backdropShadowStrength
        backdropShadow = preference.backdropShadow
        backdropShadowAngle = style.shadowAngle
        backdropShadowDistance = style.shadowDistance
        backdropShadowDiffusion = style.shadowDiffusion
        backdropBlur = style.blur
        backdropRatio = style.ratio
        backdropAlignment = style.alignment
        backdropWallpapers = preference.backdropWallpapers
        backdropPresets = preference.backdropPresets
    }
    /// Writes every dial a preset stored (T4/S2). All of them, because a
    /// preset that moved only some of them would not be the look it was saved
    /// from. The shadow's switch follows its dial: a preset saved without a
    /// shadow turns the shadow off rather than leaving the old one on.
    func applyBackdropPreset(_ preset: CaptureBackdropPreset) {
        let style = preset.style.clamped
        backdropBackground = style.background
        backdropPadding = style.padding
        backdropInset = style.inset
        backdropAutoBalance = style.autoBalance
        backdropCornerRadius = style.cornerRadius
        backdropShadowStrength = style.shadowStrength
        backdropShadow = style.shadowStrength > 0
        backdropShadowAngle = style.shadowAngle
        backdropShadowDistance = style.shadowDistance
        backdropShadowDiffusion = style.shadowDiffusion
        backdropBlur = style.blur
        backdropRatio = style.ratio
        backdropAlignment = style.alignment
    }

    /// Saves what the panel is showing as a new preset, named by its position
    /// so the list never holds two entries a person cannot tell apart. The
    /// new list goes out through the wired seam (T1/S4): it lands in the one
    /// stored preference, so it survives this editor closing, another capture
    /// opening and the app relaunching. A detached state (no seam) keeps it
    /// this capture's own, as T1 established.
    @discardableResult
    func saveBackdropPreset(named name: String = "") -> CaptureBackdropPreset {
        // background-tool S8: the name typed in the create prompt, or the
        // default "Preset N".
        let preset = CaptureBackdropPreset(
            name: CaptureBackdropPreset.resolvedName(name, existing: backdropPresets.count),
            style: backdropStyle
        )
        backdropPresets.append(preset)
        backdropPersist?(backdropPresets)
        return preset
    }

    /// Renames a preset (background-tool S7.7) and stores the list through
    /// the same seam `+` uses. A blank name is refused and the old one kept:
    /// a preset with no name is an entry nobody can tell apart.
    func renameBackdropPreset(at index: Int, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, backdropPresets.indices.contains(index) else { return }
        backdropPresets[index].name = trimmed
        backdropPersist?(backdropPresets)
    }

    /// Deletes a preset (background-tool S7.7) and stores the list through
    /// the same seam `+` uses.
    func removeBackdropPreset(at index: Int) {
        guard backdropPresets.indices.contains(index) else { return }
        backdropPresets.remove(at: index)
        backdropPersist?(backdropPresets)
    }

    /// Adds a wallpaper to this capture's list once and picks it: the same
    /// file chosen twice is one thumbnail, not two.
    func addBackdropWallpaper(path: String) {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if !backdropWallpapers.contains(trimmed) {
            backdropWallpapers.append(trimmed)
        }
        backdropBackground = CaptureBackdropBackground(kind: .wallpaper, path: trimmed)
    }
    /// Mirror of the pointer highlight diameter, in points.
    @Published var pointerSize: CGFloat {
        didSet { writeIfNotSyncing { $0.pointer.size = Double(pointerSize) } }
    }
    /// Mirror of the pointer shape as the legacy "circle"/"squircle" strings;
    /// the slice-2 Settings pane binds the full `PointerStyle` instead.
    /// Compare it through `pointerPreset` instead of the string.
    @Published var pointerShape: String {
        didSet { writeIfNotSyncing { $0.pointer.preset = pointerShape == "squircle" ? .squircle : .ring } }
    }
    /// Mirror of whether the glow is on: any positive glow intensity reads
    /// as on, and writing maps on/off to today's full/off intensities.
    @Published var pointerGlow: Bool {
        didSet { writeIfNotSyncing { $0.pointer.glowIntensity = pointerGlow ? 1 : 0 } }
    }
    /// Fade the highlight down when the pointer stops moving.
    @Published var pointerFadeWhenIdle: Bool {
        didSet { writeIfNotSyncing { $0.pointer.fadeWhenIdle = pointerFadeWhenIdle } }
    }
    /// Mirror of the band thickness as a ratio of the radius.
    @Published var pointerBandWidth: Double {
        didSet { writeIfNotSyncing { $0.pointer.bandWidth = pointerBandWidth } }
    }
    /// Mirror of the glow strength, 0...1; 0 turns the glow off.
    @Published var pointerGlowStrength: Double {
        didSet { writeIfNotSyncing { $0.pointer.glowIntensity = pointerGlowStrength } }
    }
    /// Mirror of where the highlight's colour comes from: true follows the
    /// active ink, false uses `pointerFixedInk`.
    @Published var pointerColorFollowsInk: Bool {
        didSet {
            writeIfNotSyncing {
                $0.pointer.colorSource = pointerColorFollowsInk ? .ink : .fixed(pointerFixedInk)
            }
        }
    }
    /// Mirror of the fixed ink, used whenever the colour does not follow the
    /// active ink.
    @Published var pointerFixedInk: Ink {
        didSet {
            guard !pointerColorFollowsInk else { return }
            writeIfNotSyncing { $0.pointer.colorSource = .fixed(pointerFixedInk) }
        }
    }
    /// Mirror of the laser lifetime in seconds; only today's picker values
    /// are persisted, anything else falls back to the default on write.
    @Published var laserLifetime: TimeInterval {
        didSet {
            writeIfNotSyncing {
                $0.laserLifetime = LaserLifetime(rawValue: laserLifetime) ?? .twoPointFive
            }
        }
    }
    /// Mirror of the first page's colour: "system" follows the appearance
    /// (light → white, dark → black), "white" and "black" fix it. New pages
    /// inherit the page they came from; ⌘B still flips the current page.
    /// Persisted in the one blob's whiteboard defaults, never as its own key.
    @Published var boardPageBackground: String {
        didSet {
            writeIfNotSyncing {
                $0.whiteboard.background = WhiteboardBackgroundChoice(rawValue: boardPageBackground) ?? .system
            }
        }
    }
    /// Mirror of whether the whiteboard draws its border. The board's own
    /// preference, decided independently of the drawing frame
    /// (`showArmedFrame`); persisted in the one blob's whiteboard defaults.
    @Published var boardShowBorder: Bool {
        didSet { writeIfNotSyncing { $0.whiteboard.showsBorder = boardShowBorder } }
    }
    /// Mirror of whether the whiteboard draws its dot grid. The board's own
    /// preference, on by default; off leaves the page one plain colour. It is
    /// persisted beside the border in the one blob's whiteboard defaults.
    @Published var boardShowsDotGrid: Bool {
        didSet { writeIfNotSyncing { $0.whiteboard.showsDotGrid = boardShowsDotGrid } }
    }
    /// Whiteboard pages indicator for the toolbar: nil hides the page controls.
    @Published var whiteboardPage: (current: Int, total: Int)? = nil

    /// Mirror of what a blur mark produces over what it covers (T6b/S13): the
    /// Settings pane writes the model, this state mirrors it, and every mark
    /// the surface mints — the drawing overlay and the capture editor alike —
    /// stamps its own redaction from here. Detached state (capture editor
    /// with no model, selftest harness) keeps the shipped blur, today's
    /// behaviour, in memory only — the `laserLifetime` precedent.
    @Published var redactionStyle: RedactionStyle = .blur {
        didSet { writeIfNotSyncing { $0.redactionStyle = redactionStyle } }
    }

    /// Mirrors of the area drag's chrome switches (S1/S2), which live inside
    /// the capture document's own structure: whether the `⇧S` drag paints the
    /// magnifier loupe, and whether it draws the dotted edge guides. Both
    /// default ON and both reach the drag through here the way
    /// `pointerStyle` serves the pointer highlight — a detached state
    /// (capture editor, selftest) keeps the shipped ON defaults in memory.
    @Published var showAreaLoupe: Bool {
        didSet { writeIfNotSyncing { $0.capture.showAreaLoupe = showAreaLoupe } }
    }
    @Published var showAreaGuides: Bool {
        didSet { writeIfNotSyncing { $0.capture.showAreaGuides = showAreaGuides } }
    }

    /// The mirrors' typed seam (T6/S8): the drawing display is typed
    /// `OverlayDisplay` in the mirror itself — the string mirrors the scope
    /// and the palette placement kept are retired.
    /// Typed value behind the `pointerShape` string mirror, mapped the way
    /// today's renderer maps it — anything that is not "squircle" is a ring.
    var pointerPreset: PointerStylePreset {
        pointerShape == "squircle" ? .squircle : .ring
    }

    /// The style the pointer highlight draws from (T7/S5): with a
    /// preferences model it is the one blob's `PointerStyle`, which the
    /// Settings pane writes directly; detached state (selftest harness,
    /// capture editor) projects it from the mirrors on the shipped defaults.
    /// `OverlayView` reads this for both the renderer and the invalidation
    /// rect, so the highlight and its dirty rect answer to the same style.
    var pointerStyle: PointerStyle {
        guard let preferences else {
            return PointerStyle(
                preset: pointerPreset,
                size: Double(pointerSize),
                colorSource: pointerColorFollowsInk ? .ink : .fixed(pointerFixedInk),
                bandWidth: pointerBandWidth,
                glowIntensity: pointerGlowStrength,
                fadeWhenIdle: pointerFadeWhenIdle
            )
        }
        return MainActor.assumeIsolated { preferences.pointer }
    }

    /// Creates the state. With `preferences`, every value seeds from the one
    /// blob and every change persists through it; without it (capture
    /// editor, selftest) the state runs on the shipped defaults in memory.
    /// The editor's chrome is ALWAYS a horizontal row at the top (S4), so a
    /// detached state keeps exactly that: the shipped horizontal/top
    /// defaults, in memory only, whatever the user's own bar stores. The
    /// orientation snapshot T1 once took is withdrawn (L4).
    init(preferences: PreferencesModel? = nil) {
        self.preferences = preferences
        if let preferences {
            // The model is main-actor isolated and this state is only ever
            // created on the main thread, so the assumed isolation holds.
            let style = MainActor.assumeIsolated { preferences.pointer }
            let frame = MainActor.assumeIsolated { preferences.showArmedFrame }
            let drawing = MainActor.assumeIsolated { preferences.drawingDisplay }
            let lifetime = MainActor.assumeIsolated { preferences.laserLifetime }
            let orientation = MainActor.assumeIsolated { preferences.toolbarOrientation }
            let border = MainActor.assumeIsolated { preferences.toolbarBorder }
            let toolsLayout = MainActor.assumeIsolated { preferences.toolbarTools }
            let whiteboard = MainActor.assumeIsolated { preferences.whiteboard }
            let redactionStyle = MainActor.assumeIsolated { preferences.redactionStyle }
            let capture = MainActor.assumeIsolated { preferences.capture }
            pointerSize = CGFloat(style.size)
            pointerShape = style.preset == .squircle ? "squircle" : "circle"
            pointerGlow = style.glowIntensity > 0
            pointerFadeWhenIdle = style.fadeWhenIdle
            pointerBandWidth = style.bandWidth
            pointerGlowStrength = style.glowIntensity
            if case .fixed(let fixedInk) = style.colorSource {
                pointerFixedInk = fixedInk
                pointerColorFollowsInk = false
            } else {
                pointerFixedInk = .red
                pointerColorFollowsInk = true
            }
            showArmedFrame = frame
            drawingDisplay = drawing
            laserLifetime = lifetime.rawValue
            toolbarOrientation = orientation
            toolbarBorder = border
            toolbarTools = toolsLayout
            boardPageBackground = whiteboard.background.rawValue
            boardShowBorder = whiteboard.showsBorder
            boardShowsDotGrid = whiteboard.showsDotGrid
            self.redactionStyle = redactionStyle
            showAreaLoupe = capture.showAreaLoupe
            showAreaGuides = capture.showAreaGuides
            MainActor.assumeIsolated {
                self.tool = preferences.tool
                self.ink = preferences.ink
                self.toolShortcuts = preferences.toolShortcuts
            }
        } else {
            pointerSize = CGFloat(PointerStyle.standard.size)
            pointerShape = "squircle"
            pointerGlow = true
            pointerFadeWhenIdle = true
            pointerBandWidth = PointerStyle.defaultBandWidth
            pointerGlowStrength = PointerStyle.defaultGlowIntensity
            pointerFixedInk = .red
            pointerColorFollowsInk = true
            showArmedFrame = true
            drawingDisplay = OverlayDisplay.standard
            laserLifetime = LaserLifetime.twoPointFive.rawValue
            // S4: the editor's chrome is always the horizontal row at the
            // top, so the detached state keeps the shipped horizontal/top
            // defaults — nothing stored is read, no snapshot is taken.
            toolbarOrientation = .horizontal
            toolbarBorder = .top
            boardPageBackground = WhiteboardDefaults.standard.background.rawValue
            boardShowBorder = WhiteboardDefaults.standard.showsBorder
            boardShowsDotGrid = WhiteboardDefaults.standard.showsDotGrid
            showAreaLoupe = true
            showAreaGuides = true
        }
        if let preferences {
            MainActor.assumeIsolated { subscribeToModel(preferences) }
        }
        // S6: the armed item starts as the seeded tool, so a fresh state marks
        // exactly one thing — set explicitly instead of leaning on whether the
        // `tool` observers fire during initialization.
        captureSelection = .tool(tool)
    }

    /// Keeps the mirrors in step with the one blob, so a change made
    /// directly on the model (the slice-2 Settings panes) reaches every view
    /// that observes this state.
    @MainActor
    private func subscribeToModel(_ model: PreferencesModel) {
        model.$pointer.dropFirst().sink { [weak self] style in
            self?.syncFromModel {
                $0.pointerSize = CGFloat(style.size)
                $0.pointerShape = style.preset == .squircle ? "squircle" : "circle"
                $0.pointerGlow = style.glowIntensity > 0
                $0.pointerFadeWhenIdle = style.fadeWhenIdle
                $0.pointerBandWidth = style.bandWidth
                $0.pointerGlowStrength = style.glowIntensity
                if case .fixed(let fixedInk) = style.colorSource {
                    $0.pointerFixedInk = fixedInk
                    $0.pointerColorFollowsInk = false
                } else {
                    $0.pointerColorFollowsInk = true
                }
            }
        }.store(in: &preferenceCancellables)
        model.$showArmedFrame.dropFirst().sink { [weak self] value in
            self?.syncFromModel { $0.showArmedFrame = value }
        }.store(in: &preferenceCancellables)
        model.$drawingDisplay.dropFirst().sink { [weak self] value in
            self?.syncFromModel { $0.drawingDisplay = value }
        }.store(in: &preferenceCancellables)
        model.$laserLifetime.dropFirst().sink { [weak self] value in
            self?.syncFromModel { $0.laserLifetime = value.rawValue }
        }.store(in: &preferenceCancellables)
        model.$toolbarOrientation.dropFirst().sink { [weak self] value in
            self?.syncFromModel { $0.toolbarOrientation = value }
        }.store(in: &preferenceCancellables)
        model.$toolbarBorder.dropFirst().sink { [weak self] value in
            self?.syncFromModel { $0.toolbarBorder = value }
        }.store(in: &preferenceCancellables)
        model.$toolbarTools.dropFirst().sink { [weak self] value in
            self?.syncFromModel { $0.toolbarTools = value }
        }.store(in: &preferenceCancellables)
        model.$tool.dropFirst().sink { [weak self] value in
            self?.syncFromModel { $0.tool = value }
        }.store(in: &preferenceCancellables)
        model.$ink.dropFirst().sink { [weak self] value in
            self?.syncFromModel { $0.ink = value }
        }.store(in: &preferenceCancellables)
        model.$toolShortcuts.dropFirst().sink { [weak self] value in
            self?.syncFromModel { $0.toolShortcuts = value }
        }.store(in: &preferenceCancellables)
        model.$whiteboard.dropFirst().sink { [weak self] defaults in
            self?.syncFromModel {
                $0.boardPageBackground = defaults.background.rawValue
                $0.boardShowBorder = defaults.showsBorder
                $0.boardShowsDotGrid = defaults.showsDotGrid
            }
        }.store(in: &preferenceCancellables)
        model.$redactionStyle.dropFirst().sink { [weak self] style in
            self?.syncFromModel { $0.redactionStyle = style }
        }.store(in: &preferenceCancellables)
        model.$capture.dropFirst().sink { [weak self] capture in
            self?.syncFromModel {
                $0.showAreaLoupe = capture.showAreaLoupe
                $0.showAreaGuides = capture.showAreaGuides
            }
        }.store(in: &preferenceCancellables)
    }

    /// Writes a value into the preferences model unless the write came from
    /// a model refresh, which must not persist back.
    private func writeIfNotSyncing(_ write: @MainActor (PreferencesModel) -> Void) {
        guard !syncingFromModel, let preferences else { return }
        // EditorState is only ever created and used on the main thread (the
        // overlay, the toolbar and the editors are main-thread objects), so
        // the assumed isolation holds.
        MainActor.assumeIsolated { write(preferences) }
    }

    private func syncFromModel(_ update: (EditorState) -> Void) {
        syncingFromModel = true
        update(self)
        syncingFromModel = false
    }

    /// The board's page-colour choice, parsed from the mirror above. An
    /// unknown value falls back to following the system, the documented
    /// default.
    var boardBackgroundChoice: BoardBackground {
        BoardBackground(rawValue: boardPageBackground) ?? .system
    }

    // MARK: - Selected-tool state (S6)

    /// What the palette marks for `candidate` (S6): the armed item decides, so
    /// in the capture editor a tool is marked only while it is the one armed —
    /// picking the crop unmarks it. Surfaces without crop hold `.tool(tool)`
    /// always, which reduces this to today's `tool == candidate` marking.
    func isToolMarked(_ candidate: Tool) -> Bool {
        switch captureSelection {
        case .tool(let armed): return armed == candidate
        case .crop: return false
        }
    }

    /// Whether the palette marks the extra crop action (S6).
    var isCropMarked: Bool {
        if case .crop = captureSelection { return true }
        return false
    }

    /// Picking any tool is the editor's way of giving the crop up. Routing the
    /// pick through `tool` keeps the persisted tool and the armed item one
    /// state — the `didSet` above does the realignment.
    func select(_ candidate: Tool) {
        tool = candidate
    }

    // MARK: - The style strip (toolbar-style-strip S1/S2)

    /// The three armed styles as one value: the blur's mode, the arrow's
    /// head and the shapes' shared fill. Setting it writes only what changed,
    /// so the redaction's preference mirror is not touched by a head pick.
    var toolStyles: ToolStyles {
        get {
            ToolStyles(redaction: redactionStyle, head: arrowHeadStyle, filled: shapesFilled, pressure: penPressure)
        }
        set {
            if newValue.redaction != redactionStyle { redactionStyle = newValue.redaction }
            if newValue.head != arrowHeadStyle { arrowHeadStyle = newValue.head }
            if newValue.filled != shapesFilled { shapesFilled = newValue.filled }
            if newValue.pressure != penPressure { penPressure = newValue.pressure }
        }
    }

    /// The tool the strip shows choices for: the armed tool when it has a
    /// style, nil otherwise (and while the editor's crop is armed).
    var styleStripTool: Tool? {
        guard case .tool(let armed) = captureSelection,
              !ToolStyleStrip.choices(for: armed).isEmpty else { return nil }
        return armed
    }

    // MARK: Opening and closing the strip (L8)

    /// The tool whose strip a click opened; nil while it is closed. The
    /// strip shows only for a click on the tool (the keyboard arms without
    /// it) and closes a moment after the pointer has left both the tool and
    /// the strip.
    @Published private(set) var revealedStyleTool: Tool?

    /// How long the strip waits after the pointer leaves the tool and the
    /// strip, so the pointer can travel from one to the other.
    var styleStripHideDelay: TimeInterval = 0.35
    /// The longer wait for a tool picked from the ⁞ panel: the pointer is
    /// not on the bar then, so the strip waits for it to arrive.
    var styleStripRevealGrace: TimeInterval = 1.5

    private var styleAnchorHovered = false
    private var styleStripHovered = false
    private var styleStripHideWork: DispatchWorkItem?

    /// The tool the strip shows right now: opened by a click, still armed,
    /// and a tool that has a style.
    var visibleStyleStripTool: Tool? {
        guard let revealed = revealedStyleTool, revealed == styleStripTool else { return nil }
        return revealed
    }

    /// A click on a tool's cell opens its strip (the pointer is on the cell).
    /// `pointerOnAnchor` false — a pick from the ⁞ panel — waits the longer
    /// grace for the pointer to reach the strip.
    func revealStyleStrip(for candidate: Tool, pointerOnAnchor: Bool = true) {
        guard !ToolStyleStrip.choices(for: candidate).isEmpty else {
            closeStyleStrip()
            return
        }
        styleStripHideWork?.cancel()
        styleAnchorHovered = pointerOnAnchor
        styleStripHovered = false
        if revealedStyleTool != candidate { revealedStyleTool = candidate }
        if !pointerOnAnchor { scheduleStyleStripClose(after: styleStripRevealGrace) }
    }

    /// A click on a styled tool's cell (L8): opens its strip, or closes it
    /// when that strip is already open.
    func toggleStyleStrip(for candidate: Tool) {
        if visibleStyleStripTool == candidate {
            closeStyleStrip()
        } else {
            revealStyleStrip(for: candidate)
        }
    }

    /// The pointer entered or left the cell the open strip belongs to.
    func setStyleAnchorHovered(_ hovering: Bool, for candidate: Tool) {
        guard candidate == revealedStyleTool else { return }
        styleAnchorHovered = hovering
        reconsiderStyleStrip()
    }

    /// The pointer entered or left the strip itself.
    func setStyleStripHovered(_ hovering: Bool) {
        guard revealedStyleTool != nil else { return }
        styleStripHovered = hovering
        reconsiderStyleStrip()
    }

    private func reconsiderStyleStrip() {
        if styleAnchorHovered || styleStripHovered {
            styleStripHideWork?.cancel()
        } else {
            scheduleStyleStripClose(after: styleStripHideDelay)
        }
    }

    private func scheduleStyleStripClose(after delay: TimeInterval) {
        styleStripHideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.closeStyleStrip() }
        styleStripHideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// Closes the strip now.
    func closeStyleStrip() {
        styleStripHideWork?.cancel()
        styleStripHideWork = nil
        styleAnchorHovered = false
        styleStripHovered = false
        if revealedStyleTool != nil { revealedStyleTool = nil }
    }

    /// A strip button: arms the choice and the tool it belongs to.
    func chooseStyle(_ choice: ToolStyleChoice, for candidate: Tool) {
        toolStyles = ToolStyleStrip.applying(choice, to: toolStyles)
        select(candidate)
    }

    /// The size step `tool` draws at (tool-size-keys S2).
    func sizeStep(for tool: Tool) -> Int {
        toolSizeSteps[tool] ?? MarkSize.defaultStep
    }

    /// The multiplier the next mark of `tool` is minted with.
    func sizeWeight(for tool: Tool) -> CGFloat {
        MarkSize.isSized(tool) ? MarkSize.weights[sizeStep(for: tool)] : 1
    }

    /// `[`/`]` (tool-size-keys S1): `tool`'s size one step smaller or larger,
    /// clamped. Returns the new step, or nil for a tool without a size.
    @discardableResult
    func stepSize(of tool: Tool, by delta: Int) -> Int? {
        guard MarkSize.isSized(tool) else { return nil }
        let step = MarkSize.step(sizeStep(for: tool), by: delta)
        if toolSizeSteps[tool] != step { toolSizeSteps[tool] = step }
        return step
    }

    /// The hint a size key shows (tool-size-keys S5): "Pen size 4/6".
    static func sizeHint(for tool: Tool, step: Int?) -> String {
        guard let step else { return "\(tool.displayName) has no size" }
        return "\(tool.displayName) size \(step + 1)/\(MarkSize.weights.count)"
    }

    /// A tool's key (S2): the first press arms the tool; pressing it again
    /// while it is armed cycles its style. A tool without a style just stays
    /// armed.
    func pressToolKey(_ candidate: Tool) {
        if isToolMarked(candidate), !ToolStyleStrip.choices(for: candidate).isEmpty {
            toolStyles = ToolStyleStrip.cycled(candidate, in: toolStyles)
        } else {
            tool = candidate
        }
    }

    /// Picking the crop arms it as the palette's single selection (S6): the
    /// active tool is unmarked but remembered (`tool` keeps its value), so the
    /// editor can hand the mark back when the crop is given up.
    func selectCrop() {
        captureSelection = .crop
    }

    /// Ends the crop's turn as the armed item, giving the mark back to the
    /// remembered tool — used when the staged rectangle is confirmed with
    /// Return or cancelled with Escape (T4/S6). Picking a tool instead
    /// reroutes through `select(_:)`, whose `didSet` does the same.
    func endCropSelection() {
        captureSelection = .tool(tool)
    }
}

/// The per-capture background dials as one value (editor-canvas-tools S5):
/// what a background step of the editor's journal restores.
struct EditorBackdropSnapshot: Equatable {
    var background: CaptureBackdropBackground
    var padding: Int
    var inset: Int
    var autoBalance: Bool
    var cornerRadius: Int
    var shadow: Bool
    var shadowStrength: Double
    var shadowAngle: Double
    var shadowDistance: Double
    var shadowDiffusion: Double
    var blur: CaptureBackdropBlur
    var ratio: CaptureBackdropRatio
    var alignment: CaptureBackdropAlignment
}
