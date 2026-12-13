import AppKit
import SwiftUI
import StareCore
import UniformTypeIdentifiers

/// The groups the sidebar is divided into, in sidebar order (T2/S2): the
/// product's objects, not the order the preferences happened to be added.
/// General sits ABOVE the groups on its own, so no case covers it; the
/// sidebar draws the General row before any group heading.
enum SettingsGroup: String, CaseIterable, Identifiable {
    case capture, draw, keyboard

    var id: Self { self }

    var title: String {
        switch self {
        case .capture: "Capture"
        case .draw: "Draw"
        case .keyboard: "Keyboard"
        }
    }

    /// The areas in this group, in the order they appear here.
    var areas: [SettingsArea] {
        SettingsArea.allCases.filter { $0.group == self }
    }
}

/// The areas of the Settings window, in sidebar order (T2/S2): the eight
/// panes of the Settings IA — General above the groups, then Capture
/// (Capture, Backdrop), Draw (Drawing, Toolbar, Pointer Highlight,
/// Whiteboard) and Keyboard (Shortcuts). The old History, About and
/// Permissions panes are not cases any more: the capture list lives in the
/// ⌥⇧I history panel (S5), and About's identity shows in the sidebar header
/// while Permissions folds into General (S3).
enum SettingsArea: String, CaseIterable, Identifiable {
    case general
    // Capture
    case capture, backdrop
    // Draw
    case drawing, toolbar, marker, whiteboard
    // Keyboard
    case shortcuts

    var id: Self { self }

    var title: String {
        switch self {
        case .general: "General"
        case .capture: "Capture"
        case .backdrop: "Backdrop"
        case .drawing: "Drawing"
        case .toolbar: "Toolbar"
        case .marker: "Pointer Highlight"
        case .whiteboard: "Whiteboard"
        case .shortcuts: "Shortcuts"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .capture: "camera.viewfinder"
        case .backdrop: "photo.on.rectangle"
        case .drawing: "rectangle.dashed"
        case .toolbar: "menubar.rectangle"
        case .marker: "cursorarrow.rays"
        case .whiteboard: "rectangle.on.rectangle"
        case .shortcuts: "keyboard"
        }
    }

    /// The group heading over the pane, or nil for General, which sits above
    /// the groups (T2/S2).
    var group: SettingsGroup? {
        switch self {
        case .general: nil
        case .capture, .backdrop: .capture
        case .drawing, .toolbar, .marker, .whiteboard: .draw
        case .shortcuts: .keyboard
        }
    }
}

/// Publishes the shared `ScreenRecordingPermission` for the Permissions pane
/// (General). The permission model is a plain `@MainActor` class whose single
/// `onChange` callback belongs to the onboarding guide, so this shell does
/// not take that callback: it registers on the permission's own observer
/// list (``addObservation``) instead — owner pass 2026-12-04, S1 — so a grant
/// proven by a capture the app delivered, by the guide's Check again, or by
/// any other consumer lands here, and the banner and the sidebar dot move
/// without the user pressing Refresh (a plain `refresh()` alone can never
/// promote a pending-restart grant to `.granted`). The probe still publishes
/// the state it reads with `refresh()` — on every open (owner pass round
/// three, S17),
/// on activation (back from System Settings) and on the pane's Refresh
/// button — and releases its observation when it goes away.
///
/// owner pass round two, S14: when *we* sent the user to System Settings
/// (`openSettings()`), the proof this process holds is stale by construction
/// and only `probe()` — a real capture — can promote the grant, so the FIRST
/// activation after the trip runs the real probe ONCE and spends the flag;
/// every later activation keeps the capture-free `refresh()`, so an ordinary
/// activation (a Space switch, returning to any other app) never captures
/// and can never raise macOS's bypass dialog.
@MainActor
final class PermissionProbe: ObservableObject {
    let permission: ScreenRecordingPermission
    @Published private(set) var access: ScreenRecordingAccess = .denied
    private var activeObserver: NSObjectProtocol?
    /// The entry the permission reports this shell through (S1).
    private var changeObservation: ScreenRecordingObservation?
    /// Set by `openSettings()`, spent by the first activation after it: only
    /// a trip WE started may promote an activation into a real-capture probe
    /// (owner pass round two, S14).
    private var sentToSystemSettings = false

    init(permission: ScreenRecordingPermission) {
        self.permission = permission
        access = permission.access
        changeObservation = permission.addObservation { [weak self] access in
            // The permission reports from the main thread it is confined to.
            MainActor.assumeIsolated { self?.access = access }
        }
        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.activation() }
        }
    }

    deinit {
        if let activeObserver {
            NotificationCenter.default.removeObserver(activeObserver)
        }
        if let changeObservation {
            permission.removeObservation(changeObservation)
        }
    }

    func refresh() {
        access = permission.refresh()
    }

    /// One activation: the ordinary read stays capture-free (screen-permission
    /// S2). Only the first activation after a trip WE sent the user on runs
    /// the real probe — that is the one moment a grant made in System
    /// Settings can land (S14) — and the flag spends there, so the probe is
    /// bounded to exactly one capture per System Settings trip.
    private func activation() {
        guard sentToSystemSettings else {
            refresh()
            return
        }
        sentToSystemSettings = false
        probe()
    }

    /// The explicit real-capture probe — only the Permissions pane's Refresh
    /// button asks for it on its own (screen-permission S3); plus the ONE
    /// bounded return-from-System-Settings probe (owner pass round two, S14)
    /// and the ONE bounded Settings-open probe below (round three, S17).
    /// Everything else that refreshes on its own (the guide's poll) stays on
    /// `refresh()`, which never captures and so can never raise a system
    /// dialog.
    func probe() {
        access = permission.probe()
    }

    /// Settings just opened (owner pass round three, S17): the state syncs
    /// with reality at EVERY open, so the owner never has to press anything
    /// when the grant changed while Settings was closed.
    ///
    /// The capture-free `refresh()` always runs. Then — and only when the
    /// system's own preflight already allows a capture (`refresh()` answering
    /// `.granted` or `.grantedPendingRestart`) — the real probe runs ONCE:
    /// with TCC already granting, a probe cannot raise macOS's bypass dialog,
    /// the only reason an open held the probe back. It never probes while the
    /// state is `.denied`: that is the state where a real capture would ask.
    ///
    /// The bound: this answers the OPEN, not the activations while the window
    /// sits open — the caller runs it once per open from the shell's
    /// `onAppear`, and the ordinary activations after it keep the
    /// capture-free `refresh()` (`activation()`), exactly as S14's
    /// trip-bounded probe does.
    func settingsOpened() {
        access = permission.refresh()
        // `.granted` and `.grantedPendingRestart` are both preflight-true
        // states: the system allows the capture, so the probe is dialog-safe.
        if access != .denied {
            probe()
        }
    }

    func openSettings() {
        // The trip is ours: the next activation may prove the grant with the
        // one bounded real-capture probe (owner pass round two, S14).
        sentToSystemSettings = true
        permission.openSettings()
    }
}

/// The Settings window content: a material sidebar of areas on the left and
/// the selected area's panes of cards on the right. Every control writes
/// through the single `PreferencesModel` (T6 slice 1) — never UserDefaults.
struct SettingsView: View {
    @ObservedObject var model: PreferencesModel
    @ObservedObject var permission: PermissionProbe

    /// Every open starts on General, like netty's Settings. The controller
    /// recreates the hosting view each `show()`, so this `@State` (and the
    /// pane scroll position) reset deterministically even though closing the
    /// window does not tear the SwiftUI tree down. The selftest renders a
    /// chosen pane directly through `initialArea`.
    @State private var area: SettingsArea = .general
    @Environment(\.colorScheme) private var colorScheme

    /// The window's floor, handed in instead of repeated as literals (B7):
    /// the root lays out to the same number `contentMinSize` stops the drag at.
    let minimumContentSize: CGSize

    /// Reopens the setup guide. Called from the Permissions pane, so the guide
    /// stays reachable after the menu stopped offering it; the selftest renders
    /// panes without one, which is why it defaults to nothing.
    let onShowGuide: () -> Void
    /// Opens the capture history panel (T3/S5): the Capture pane's History
    /// card fires this. The app delegate hands the overlay's own toggle in —
    /// the pane carries the decision, the overlay owns the panel. Defaults to
    /// nothing like `onShowGuide`, so a detached render still builds.
    let onOpenHistory: () -> Void

    init(
        model: PreferencesModel,
        permission: PermissionProbe,
        initialArea: SettingsArea = .general,
        minimumContentSize: CGSize = SettingsWindowController.minimumContentSize,
        onShowGuide: @escaping () -> Void = {},
        onOpenHistory: @escaping () -> Void = {}
    ) {
        self.model = model
        self.permission = permission
        self.minimumContentSize = minimumContentSize
        self.onShowGuide = onShowGuide
        self.onOpenHistory = onOpenHistory
        _area = State(initialValue: initialArea)
    }

    var body: some View {
        // The shell is the one place that knows the sidebar's width, so it is
        // the one place that turns the window into a cards width for the pane.
        GeometryReader { proxy in
            HStack(spacing: 0) {
                sidebar
                    // The ring belongs to the keyboard, not to the selection
                    // (S3): on open the selected row is also the window's
                    // first responder, and macOS draws a focus ring around
                    // what reads as a selected row. It stays off until the
                    // first Tab.
                    .focusEffectDisabled(!keyboardNavigationStarted)
                Divider()
                Self.pane(
                    for: area,
                    width: cardsWidth(in: proxy.size.width),
                    model: model,
                    permission: permission,
                    onShowGuide: onShowGuide,
                    onOpenHistory: onOpenHistory,
                    onShowShortcuts: { area = .shortcuts }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .frame(minWidth: minimumContentSize.width, minHeight: minimumContentSize.height)
        .onAppear { installTabMonitor() }
        // Owner pass round three, S17: every open syncs the permission with
        // reality — capture-free refresh always, and the ONE real probe
        // whenever the preflight already allows a capture. The shell recreates
        // the hosting view on every open (`show()`), so this runs exactly once
        // per open and never on the activations while the window sits open.
        .onAppear { permission.settingsOpened() }
        .onDisappear { removeTabMonitor() }
    }

    // MARK: Focus ring (S3)

    /// Whether the user has started moving through Settings with Tab. Until
    /// then the sidebar draws no focus ring, because the window's first
    /// responder being the selected row is not a keyboard decision.
    @State private var keyboardNavigationStarted = false
    /// The Tab watcher: removed with the window, so a closed Settings leaves
    /// nothing behind.
    @State private var tabMonitor: Any?

    private func installTabMonitor() {
        guard tabMonitor == nil else { return }
        tabMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 48 {
                keyboardNavigationStarted = true
            }
            return event
        }
    }

    private func removeTabMonitor() {
        if let tabMonitor { NSEvent.removeMonitor(tabMonitor) }
        tabMonitor = nil
    }

    /// What a pane's cards get: the window, less the sidebar and a divider,
    /// less the pane's own padding.
    private func cardsWidth(in totalWidth: CGFloat) -> CGFloat {
        max(0, totalWidth - SettingsMetrics.sidebarWidth - 1 - SettingsMetrics.panePadding * 2)
    }

    // MARK: Sidebar

    /// The What's new link's words (S2): pinned by SettingsSidebarIATests.
    static let whatsNewLinkTitle = "What's new"

    /// The page the header's What's new link opens: the newest release's
    /// notes when the update checker has found one — exactly
    /// `UpdateRelease.pageURL`, the page the Updates card's Download link
    /// opens — so the two never name different pages for the same release.
    static func whatsNewURL(for status: UpdateStatus) -> URL {
        status.available?.pageURL ?? releasesPageURL
    }

    /// The release page the What's new link falls back to before a check has
    /// named a newer release: the public release page of the very repository
    /// `GitHubUpdateFeed` polls (`alvaldes/stare`), written as the web twin
    /// of its `releasesURL`, so the link and the feed cannot disagree on the
    /// repo. No URL exists in the codebase before this beyond the feed's API
    /// endpoint and the per-release `pageURL`, so this derives from both.
    static let releasesPageURL = URL(string: "https://github.com/alvaldes/stare/releases/latest")!

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .top, spacing: 10) {
                AppMark(size: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Stare")
                        .font(.system(size: 15, weight: .bold))
                    Text("Version \(AppVersion.short)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    // S2: the What's new line sits UNDER the version, on its
                    // own line, and opens the release notes the update
                    // checker links to.
                    Link(Self.whatsNewLinkTitle, destination: Self.whatsNewURL(for: model.updateStatus))
                        .font(.caption)
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 8)

            // General first, above every group (S2) — and an orange dot on
            // it while Screen Recording is missing (S3), so the missing
            // permission is visible from any pane.
            sidebarButton(for: .general)

            ForEach(SettingsGroup.allCases) { group in
                Text(group.title.uppercased())
                    .font(.system(size: 10, weight: .bold))
                    .tracking(0.7)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.top, 10)
                    .padding(.bottom, 3)
                ForEach(group.areas) { area in
                    sidebarButton(for: area)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(SettingsMetrics.sidebarPadding)
        .frame(width: SettingsMetrics.sidebarWidth)
        .frame(maxHeight: .infinity)
        .background(.ultraThinMaterial)
    }

    private func sidebarButton(for area: SettingsArea) -> some View {
        Button {
            self.area = area
        } label: {
            HStack(spacing: SettingsMetrics.sidebarRowSpacing) {
                Image(systemName: area.symbol)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(self.area == area ? Color(nsColor: .controlAccentColor) : .secondary)
                    .frame(width: SettingsMetrics.sidebarRowSymbolWidth)
                Text(area.title)
                    .font(.system(size: 13,
                                  weight: self.area == area ? .semibold : .regular))
                    .foregroundStyle(self.area == area ? Color(nsColor: .controlAccentColor) : Color.primary)
                    // A row that reflows when it becomes the selected one
                    // makes the whole list jump; the title is one line, and
                    // the sidebar is sized for the semibold case.
                    .lineLimit(1)
                // S3: the missing permission is visible on the General row
                // itself, from any pane. The same rule the General pane's
                // banner answers to, and the same shade the pane's status
                // dot uses.
                if area == .general, permission.access != .granted {
                    StatusDot(state: permission.access)
                        .accessibilityLabel(Text(GeneralPane.permissionDotLabel))
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, SettingsMetrics.sidebarRowPadding)
            .padding(.vertical, 7)
            .background {
                if self.area == area {
                    // Card wash: an elevated card sitting on the material.
                    RoundedRectangle(cornerRadius: 9)
                        .fill(Color(nsColor: .controlBackgroundColor)
                            .opacity(colorScheme == .dark ? 0.28 : 0.75))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9)
                                .strokeBorder(Color(nsColor: .separatorColor))
                        )
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(self.area == area ? [.isSelected] : [])
    }

    // MARK: Panes

    /// The pane content for an area — header, stage and cards, each pane its
    /// own scroll container. The selftest renders each pane directly
    /// (`renderSettings`), so the switch lives here for one writer.
    @ViewBuilder
    static func pane(
        for area: SettingsArea,
        width: CGFloat,
        model: PreferencesModel,
        permission: PermissionProbe,
        onShowGuide: @escaping () -> Void = {},
        onOpenHistory: @escaping () -> Void = {},
        onShowShortcuts: @escaping () -> Void = {}
    ) -> some View {
        switch area {
        case .general:
            GeneralPane(
                model: model,
                cardsWidth: width,
                permission: permission,
                onShowGuide: onShowGuide
            )
        case .capture:
            CapturePane(model: model, cardsWidth: width, onOpenHistory: onOpenHistory)
        case .backdrop: BackdropPane(model: model, cardsWidth: width)
        case .drawing: DrawingPane(model: model, cardsWidth: width)
        // T5/S8: the live organiser pane, with the palette placement the
        // Overlay pane moved out of and the keys under the bar preview.
        case .toolbar:
            ToolbarPane(model: model, cardsWidth: width, onShowShortcuts: onShowShortcuts)
        case .marker: MarkerPane(model: model, cardsWidth: width)
        case .whiteboard: WhiteboardPane(model: model, cardsWidth: width)
        case .shortcuts: ShortcutsPane(model: model, cardsWidth: width)
        }
    }
}

// MARK: - Overlay

/// What drawing over the screen does: the frame that arms it, the displays it
/// reaches, and how long a laser mark lives. These rode along inside General
/// until the settings grew enough for each object to own a pane.
// (The backdrop pane's pinned constants — `presetsRowTitle`,
// `presetsRowDetail`, the verbatim `savesNote` — live on `BackdropPane`
// itself, which the tests read from the pane they render.)

// MARK: - Drawing

/// T5/S7 + T6/S10: the ONE drawing pane on the IA's two columns of rows of equal
/// height — row 1 "Where you draw" beside "Starting ink", row 2 "Between
/// sessions" beside "Tool behaviour". Every row is the row the T2 merge
/// carried moved, never dropped (S12): the palette placement left for the
/// Toolbar pane, and the tool-key recorder left for the Shortcuts pane's
/// While drawing card (T6/S9). The header carries the Draw and Pin keycaps
/// read LIVE from the stored bindings — a rebind moves its chip at once —
/// and each keycap IS the recorder (click, type, esc cancels), editing the
/// SAME stored binding the Shortcuts pane's row edits (S10).
/// Internal, not private, so the IA tests pin the copy and read the live
/// chip seams through it (the ToolbarPane seam).
struct DrawingPane: View {
    @ObservedObject var model: PreferencesModel
    let cardsWidth: CGFloat

    // MARK: The pane's copy, pinned by the IA tests (the CapturePane seam)

    /// The header chips in display order (S7): Draw and Pin. The TITLES are
    /// read from the LIVE bindings in `headerChipSpecs` — never stored,
    /// never hardcoded; the recorder behind them is T6's.
    static let headerChipOrder: [(label: String, action: HotkeyAction)] = [
        ("Draw", .drawOverlay),
        ("Pin", .pin),
    ]

    /// The specs the chips render: the label and the binding's
    /// `displayTitle`, read at call time — rebinding an action moves its
    /// chip the moment the model changes.
    static func headerChipSpecs(_ bindings: HotkeyBindings) -> [(label: String, title: String)] {
        headerChipOrder.map { (label: $0.label, title: bindings[$0.action].displayTitle) }
    }

    static let whereYouDrawCardTitle = "Where you draw"
    static let drawOnRowTitle = "Draw on"
    /// The Draw on row's detail (T6/S8, S12 round two: ONE short line — the
    /// identity rule the card's own Display row states, in its language).
    static let drawOnRowDetail =
        "Remembered by its internal identifier; a rename or reconnect keeps the pick."
    static let drawingFrameRowTitle = "Show drawing frame"
    /// The card's caption (T6/S8): resolution timing — the rule the row's
    /// own detail does not carry. Pinned by ``CopyPassCaptionTests``.
    static let whereYouDrawCardCaption =
        "One display per session — Focused app and Under the pointer are read when it starts, and the canvas stays there until it ends."
    /// The fallback choice's tag for a display that left, kept selectable so
    /// a stored UUID never disappears from the picker (the card's Display
    /// row keeps the same keep-the-tag rule).
    static let drawOnFallbackChoiceLabel = "A display that is not attached"
    /// The fallback legend (T6/S8): the chosen display that left, shown as a
    /// fallback exactly the way the capture card's row says it. Pinned by
    /// ``DrawingDisplayChoiceTests`` via `drawOnMissingLegend`.
    static let drawOnMissingLegend =
        "The chosen display is not attached; the drawing session covers the Mac's own main display until it reconnects."
    static let betweenSessionsCardTitle = "Between sessions"
    static let keepMarksRowTitle = "Keep marks and pages"
    /// The row's detail (T7/S11): one line. Pinned by ``CopyPassCaptionTests``.
    static let keepMarksRowDetail = "Your marks survive until the Mac restarts, and the board's pages a restart too. Turning it off discards what was stored."
    static let startingInkCardTitle = "Starting ink"
    static let startingInkRowTitle = "Start drawing with"
    /// The row's detail (T7/S11): one short line naming the exact ink the
    /// swatches stand for. Pinned by ``CopyPassCaptionTests``.
    static let startingInkRowDetail = "The ink the palette opens with, wherever Stare draws."
    /// The card's caption (T7/S11): the one fact the ink swatches row's
    /// detail does not carry — persistence. Pinned by
    /// ``CopyPassCaptionTests``.
    static let startingInkCardCaption = "The ink persists across launches; while drawing the number keys still switch it."
    static let toolBehaviourCardTitle = "Tool behaviour"
    static let redactionRowTitle = "Redaction"
    static let redactionRowDetail = "What a blur mark paints over what it covers."
    static let laserRowTitle = "Laser fades after"
    /// The card's caption (T7/S11): the one fact the redaction row's detail
    /// does not carry. The laser fact is the Laser row's own caption, never
    /// a second spelling. Pinned by ``CopyPassCaptionTests``.
    static let toolBehaviourCardCaption = "The redaction persists across launches."

    /// The two columns' cards, in row order — the layout the S1 canvas draws:
    /// left "Where you draw" then "Between sessions", right "Starting ink"
    /// then "Tool behaviour". The recorder card runs full width beneath the
    /// rows. Pinned so the tests read the pane's whole shape.
    static let leftColumnCards = [whereYouDrawCardTitle, betweenSessionsCardTitle]
    static let rightColumnCards = [startingInkCardTitle, toolBehaviourCardTitle]

    /// The Draw on picker's own labels (T6/S8): the capture card's Display
    /// row language — the Mac's main display, the FOCUSED app's display and
    /// the display UNDER THE POINTER carry the card's Follow-row strings
    /// verbatim, and the attached displays show their own names (`Card
    /// DisplayOption`, stored by UUID, shown by name). Order is the owner's
    /// own: main, the monitors, focus, pointer (L4).
    static let drawOnMainChoiceLabel = "Main display"
    static let drawOnFocusChoiceLabel = "Focused app"
    static let drawOnPointerChoiceLabel = "Display under the pointer"
    /// The redaction row's alternatives, CleanShot's four in its order
    /// (redaction-spotlight-parity S3).
    static let redactionChoices: [RedactionStyle] = RedactionStyle.menuOrder
    /// The laser row's picker offers exactly the lifetime cases.
    static let lifetimeOptions = LaserLifetime.allCases

    /// The laser row's caption, pinned: the fact the old Laser card carried.
    static let laserRowCaption = "Laser marks fade out and never appear in a capture."

    var body: some View {
        SettingsPane(
            title: "Drawing",
            subtitle: "What drawing over the screen does, and where it reaches — the ink you start with, and the tool keys.",
            chips: AnyView(chipRow)
        ) {
            VStack(spacing: SettingsMetrics.cardSpacing) {
                // The IA's two rows of two (S7, S5's rule): the Grid
                // equalises each row to its taller card, exactly the shape
                // the Capture and Backdrop panes pin.
                SettingsColumns(
                    width: cardsWidth,
                    left: [AnyView(whereYouDrawCard), AnyView(betweenSessionsCard)],
                    right: [AnyView(inkCard), AnyView(toolBehaviourCard)]
                )
            }
        }
    }

    /// The header chips, read live: the keycap IS the recorder (T6/S10), a
    /// rebind in Shortcuts — or a recording started from the chip itself —
    /// moves or edits the key the moment the stored map changes.
    private var chipRow: some View {
        ShortcutChipRow(model: model, chips: Self.headerChipOrder)
    }

    // MARK: Row 1, left — where you draw

    private var whereYouDrawCard: some View {
        SettingsCard(title: Self.whereYouDrawCardTitle, symbol: "display") {
            // S19: the display picker is capped at 220 pt — beside the two-
            // column card's detail it left ~88 pt of text column and a ~47
            // pt empty band, so the picker moves below the text.
            SettingStackedRow(
                title: Self.drawOnRowTitle,
                detail: Self.drawOnRowDetail,
                content: drawOnPicker
            )
            // T6/S8: the fallback legend, the card's missing rule mirrored
            // — a chosen display that left is a fallback, never an error.
            if case .missing = model.drawingDisplay.rowState(in: attachedDisplayOptions) {
                Text(Self.drawOnMissingLegend)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            SettingRow(
                title: Self.drawingFrameRowTitle,
                detail: "A thin frame in the active ink marks every display that will take a mark.",
                content: Toggle("", isOn: $model.showArmedFrame)
                    .labelsHidden()
            )
            Text(Self.whereYouDrawCardCaption)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    /// The Draw on picker (T6/S8, S13 of owner pass round two): the capture
    /// card's Display row shape, not a second idiom — main, the attached
    /// monitors by name, a missing one's retained tag, then the two
    /// follow-like choices. The tags carry OverlayDisplay ITSELF (not `String`
    /// tokens — a `String` tag can never equal the `OverlayDisplay` selection
    /// because the enum is not raw-representable, which is why the menu
    /// rendered with no selected item and a click wrote nothing); a stored
    /// UUID for a missing display still gets its own tag, so it never
    /// disappears.
    private var drawOnPicker: some View {
        Picker("", selection: drawOnSelection) {
            Text(Self.drawOnMainChoiceLabel).tag(OverlayDisplay.main)
            ForEach(attachedDisplayOptions, id: \.uuid) { option in
                Text(option.name).tag(OverlayDisplay.chosen(uuid: option.uuid))
            }
            // A chosen display that is NOT attached keeps its tag, so it is
            // still one honest selection the picker can show while the
            // fallback legend above says what really holds.
            if case .chosen(let missing) = model.drawingDisplay,
                !attachedDisplayOptions.contains(where: { $0.uuid == missing }) {
                Text(Self.drawOnFallbackChoiceLabel).tag(OverlayDisplay.chosen(uuid: missing))
            }
            Text(Self.drawOnFocusChoiceLabel).tag(OverlayDisplay.focus)
            Text(Self.drawOnPointerChoiceLabel).tag(OverlayDisplay.pointer)
        }
        .labelsHidden()
        .pickerCompactWidth(cap: 220)
    }

    /// The attached displays as the row lists them: UUID for the picker's
    /// tag, name for the menu item — never stored by name (the card's S2). The
    /// same list `CaptureCardController` builds for the capture card's row.
    private var attachedDisplayOptions: [CardDisplayOption] {
        CaptureCardController.attachedDisplayOptions()
    }

    /// The Draw on row's selection binding: internal so the picker-selection
    /// tests (S13) drive the same binding the rendered picker follows — the
    /// pane-seam pattern. A tag no menu item carries still reads back through
    /// the getter, so a stored choice never disappears.
    var drawOnSelection: Binding<OverlayDisplay> {
        Binding(
            get: { model.drawingDisplay },
            set: { model.drawingDisplay = $0 }
        )
    }

    // MARK: Row 2, left — between sessions

    private var betweenSessionsCard: some View {
        SettingsCard(title: Self.betweenSessionsCardTitle, symbol: "arrow.counterclockwise") {
            SettingRow(
                title: Self.keepMarksRowTitle,
                detail: Self.keepMarksRowDetail,
                content: Toggle("", isOn: $model.persistsSession)
                    .labelsHidden()
            )
        }
    }

    // MARK: Row 1, right — starting ink

    private var inkCard: some View {
        SettingsCard(title: Self.startingInkCardTitle, symbol: "paintpalette") {
            // S19: the eight swatches span 209 pt — wider than the card can
            // spare beside its text — so the swatch row moves below.
            SettingStackedRow(
                title: Self.startingInkRowTitle,
                detail: Self.startingInkRowDetail,
                content: HStack(spacing: 7) {
                    ForEach(Ink.allCases) { ink in
                        swatch(ink)
                    }
                }
            )
            Text(Self.startingInkCardCaption)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: Row 2, right — tool behaviour

    private var toolBehaviourCard: some View {
        SettingsCard(title: Self.toolBehaviourCardTitle, symbol: "slider.horizontal.3") {
            SettingRow(
                title: Self.redactionRowTitle,
                detail: Self.redactionRowDetail,
                content: Picker("", selection: $model.redactionStyle) {
                    ForEach(Self.redactionChoices, id: \.self) { style in
                        Text(style.title).tag(style)
                    }
                }
                .labelsHidden()
                .pickerCompactWidth()
            )
            SettingRow(
                title: Self.laserRowTitle,
                content: Picker("", selection: $model.laserLifetime) {
                    ForEach(Self.lifetimeOptions, id: \.self) { lifetime in
                        Text(lifetime.title).tag(lifetime)
                    }
                }
                .labelsHidden()
                .pickerCompactWidth()
            )
            Text(Self.toolBehaviourCardCaption)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(Self.laserRowCaption)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    /// One ink as a round swatch; the starting ink carries an accent ring.
    private func swatch(_ ink: Ink) -> some View {
        Button {
            model.ink = ink
        } label: {
            Circle()
                .fill(Color(cgColor: ink.cgColor()))
                .frame(width: 20, height: 20)
                .overlay(Circle().strokeBorder(Color(nsColor: .separatorColor)))
                .overlay {
                    if model.ink == ink {
                        Circle().strokeBorder(Color(nsColor: .controlAccentColor), lineWidth: 2)
                            .padding(-3)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Start drawing with \(ink.displayName)")
    }
}

// MARK: - Toolbar

/// The Toolbar pane (T5/S8): the live bar organiser — the real `ToolbarView`,
/// not a mock, so the order the organiser shows is the order the overlay
/// draws — with each tool's key beneath its icon on the stage, the "one click
/// away" pool with its + Separator chip and a one-line help whose link opens
/// Shortcuts, then the Placement card with the rows the canvas names:
/// Orientation, Docks at and Position Reset. The organiser's behaviour is
/// UNCHANGED — the handlers, the draft and the pool below are exactly what
/// they were — and since T6/S9 the card is three rows: the palette follows
/// the ONE drawing display, so "Palette opens" is retired.
/// Internal, not private, so the tests can instantiate the pane and drive its
/// real drop handlers against a real `PreferencesModel` (T4/S4): the handlers
/// and the draft they write are the organiser's behaviour.
struct ToolbarPane: View {
    @ObservedObject var model: PreferencesModel
    let cardsWidth: CGFloat
    /// Opens the Shortcuts pane (S8): the pool card's one-line help carries a
    /// link to it, and the shell injects the closure so the pane carries the
    /// decision and the shell owns the pane. Defaults to nothing (the way the
    /// shell's other callbacks do), so a detached render still builds.
    var onShowShortcuts: () -> Void = {}

    /// The Settings link in the pool card's help: the pane it opens is the
    /// one place the tool keys it mentions are edited (T6's keycap recorder).
    static let shortcutLinkTitle = "Shortcuts"

    /// The help link's action, the seam the Button runs — the same shape the
    /// Capture pane's Open History seam takes.
    func tapShortcutsLink() {
        onShowShortcuts()
    }

    // MARK: Toolbar edge validity (T3/S4)

    /// The orientation picker's binding: flipping the orientation may leave
    /// the stored border invalid for the new shape (a top dock on a vertical
    /// column), so the same fallback the decode applies re-docks the border on
    /// the new orientation's default edge at once — the stored pair is never
    /// left inconsistent, and the bar moves to that edge through the panel's
    /// own re-dock path.
    private var toolbarOrientationSelection: Binding<ToolbarOrientation> {
        Binding(
            get: { model.toolbarOrientation },
            set: { orientation in
                model.toolbarOrientation = orientation
                model.toolbarBorder = model.toolbarBorder.validated(for: orientation)
            }
        )
    }

    // MARK: Toolbar organiser (T6/S5)

    /// A detached editor state the live preview runs on: the real bar view
    /// on the current orientation, border, tool and ink. The organiser keeps
    /// it in step with the model below; it never touches the app's own
    /// state.
    @StateObject private var toolbarPreviewState = EditorState()
    /// The bar's measured item sizes, picked up from the real bar view's
    /// own measurement, and the pool chips' measured sizes.
    @State private var poolSizes: [Tool: CGSize] = [:]

    /// The bar's size before scaling, measured from the bar itself the first
    /// time it lays out: what the fit-to-width factor is computed from.
    @State private var barNaturalSize: CGSize = .zero

    /// How much the preview shrinks to sit inside the stage: never up, only
    /// down, so a narrow window still shows the whole bar (S2).
    /// How much the preview shrinks: it fits the stage on BOTH axes, because a
    /// vertical column is tall — a fit that only looked at the width drew it
    /// 700 pt high and pushed the pane apart, which is why the preview used to be
    /// pinned to horizontal instead.
    static func previewScale(naturalSize: CGSize, cardsWidth: CGFloat) -> CGFloat {
        let available = cardsWidth - SettingsMetrics.stageChrome
        guard naturalSize.width > 0, naturalSize.height > 0, available > 0 else { return 1 }
        return min(
            1,
            available / naturalSize.width,
            SettingsMetrics.stageMaxPreviewHeight / naturalSize.height
        )
    }

    private var barPreviewScale: CGFloat {
        Self.previewScale(naturalSize: barNaturalSize, cardsWidth: cardsWidth)
    }

    /// The bar's own width and height, reported by the bar in the stage.
    private struct ToolbarPreviewSizeKey: PreferenceKey {
        static var defaultValue: CGSize { .zero }
        static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
            let next = nextValue()
            if next != .zero { value = next }
        }
    }

    /// The measured chip sizes the pool's drop targets read.
    private struct ToolbarPoolChipSizeKey: PreferenceKey {
        static var defaultValue: [Tool: CGSize] { [:] }
        static func reduce(
            value: inout [Tool: CGSize],
            nextValue: () -> [Tool: CGSize]
        ) {
            value.merge(nextValue(), uniquingKeysWith: { _, new in new })
        }
    }

    /// The drop delegate the pool's end zone uses: a tool lands at the end
    /// of the pool, and a placed separator comes back off the bar — the one
    /// way out for a placed separator. The pool's Separator source chip is
    /// refused by the handler (a separator is never a pool item). The pool
    /// never stores separators as pool items.
    private struct ToolbarPoolEndDropDelegate: DropDelegate {
        let onDrop: @MainActor (ToolbarDragPayload) -> Void

        func dropUpdated(info: DropInfo) -> DropProposal? {
            DropProposal(operation: .move)
        }

        func performDrop(info: DropInfo) -> Bool {
            guard let provider = info.itemProviders(for: [UTType.plainText]).first else { return false }
            // The shared main-actor hop (S5, verifier finding): the
            // completion of `loadObject` is off the main thread and this
            // drop's handler mutates the `@MainActor` `PreferencesModel`.
            ToolbarOrganiserHooks.deliverDragPayload(of: provider) { payload in
                onDrop(payload)
            }
            return true
        }
    }

    private func syncToolbarPreview() {
        toolbarPreviewState.toolbarTools = model.toolbarTools
        // The preview is ALWAYS horizontal (owner's call, and v0.5's reason still
        // holds): the pane is for arranging what is on the bar, and a scaled
        // column reads as a sliver. The orientation picker answers the rest.
        toolbarPreviewState.toolbarOrientation = .horizontal
        toolbarPreviewState.toolbarBorder = model.toolbarBorder
        toolbarPreviewState.tool = model.tool
        toolbarPreviewState.ink = model.ink
    }

    // MARK: The hidden section (T3/S4)

    /// What the pool card says it is (T3/S4): the bar's hidden section, not
    /// a graveyard — the tools the bar keeps behind its `⁞`. Constants, not
    /// literals in the body, so a test pins the exact reading instead of
    /// inspecting SwiftUI internals.
    static let poolCardTitle = "More tools"
    /// The card's symbol is the bar's own overflow glyph, so the card and
    /// the control it names are one mark.
    static let poolCardSymbol = ToolbarOverflowSpec.glyph
    /// The card's caption (T5/S8): ONE line — the bar's hidden section, one
    /// click away while drawing, the two drags that move a tool between the
    /// sections and the separator's exit — then the rendered link to
    /// Shortcuts where every tool key the section mentions is edited. The
    /// old caption's mechanics all survive: a placed separator comes back
    /// off the bar, and the bar's first tool cannot leave (the preview dims
    /// it — the organiser itself says why on the item).
    static let poolCardHelp = "The bar's hidden tools, one click away while drawing, and they keep their shortcuts. Drag one onto the bar to bring it back, drag a bar tool onto a spot here to hide it; right-click a separator on the bar to remove it."

    /// The keys the stage draws under the bar preview (S8): one icon and key
    /// per placed tool, in the draft's own order — the strip the pool's chips
    /// drag under. Same data the live bar holds, re-read on every draft change.
    var keyStripEntries: [(tool: Tool, key: String)] {
        model.toolbarTools.items.compactMap { item in
            guard case .tool(let tool) = item else { return nil }
            return (tool, String(model.toolShortcuts[tool]))
        }
    }

    /// The stage note (T7/S11): the one act the stage teaches, naming the
    /// card the drag hides a tool into by its own pinned title. Pinned by
    /// ``CopyPassCaptionTests``.
    static let stageNote = "Drag one off the bar to hide it in More tools."

    /// The real bar the stage renders (T4/S5): the draft's item list AND the
    /// draft's pool, so the preview is the whole bar — the `⁞` included —
    /// drawing what is hidden behind it in the draft, not the saved layout's.
    /// The pool is pinned as a value (`toolPool:`) instead of left to the
    /// state's mirror because what the user arranges is the draft's second
    /// run. Internal, not private, so a test can pin the configuration —
    /// `showsOverflow` and `hiddenTools` on the very view the stage renders —
    /// through the same seam the other bar seams use.
    /// The preview's `⁞` is drawn, never answered: the pane is for arranging,
    /// and the card below already says what is hidden behind the button.
    static let previewOverflowPresentation: ToolbarView.OverflowPresentation = .inert

    var previewToolbar: ToolbarView {
        ToolbarView(
            state: toolbarPreviewState,
            onUndo: {}, onRedo: {}, onClear: {}, onDone: {},
            toolItems: model.toolbarTools.items,
            toolPool: model.toolbarTools.hiddenTools,
            organiser: ToolbarOrganiserHooks(
                dragProvider: { ToolbarDragPayload.item($0).provider },
                drop: { target, edge, payload in
                    handleBarDrop(target: target, edge: edge, payload: .item(payload))
                },
                sourceDrop: { target, edge in
                    handleBarDrop(target: target, edge: edge, payload: .addSeparator)
                },
                fixed: { item in !model.toolbarTools.canLeave(item) },
                removeItem: { index in
                    model.toolbarTools = model.toolbarTools.removingItem(at: index)
                }
            ),
            overflowPresentation: Self.previewOverflowPresentation
        )
    }

    /// The pool: the tools that are not on the bar, in the pool's order,
    /// plus the separator — always available, never stored, one drop adds
    /// one. Chips drag into the bar and reorder among themselves by their
    /// halves; the dashed zone at the end always accepts a drop at the end
    /// of the pool, even when it is empty.
    private var toolbarPoolRow: some View {
        ToolbarPoolFlowLayout(spacing: 8) {
            ForEach(model.toolbarTools.pool) { tool in
                toolbarPoolChip(tool)
            }
            toolbarPoolSeparatorChip
            toolbarPoolEndZone
        }
        .onPreferenceChange(ToolbarPoolChipSizeKey.self) { poolSizes = $0 }
    }

    /// The pool's row that fits (T2/S2): the chips wrap into as many rows as
    /// the card's width needs instead of squeezing together. The bare
    /// `HStack` this replaces denied every chip its width once the window
    /// reached its minimum (860 − sidebar − pane padding = 601 pt of cards)
    /// and broke the labels onto three lines — a chip's face is its label, a
    /// wrapped face neither reads nor offers a drag. A `Layout` only places
    /// the very views the old row did, so every chip keeps its own drag
    /// source, drop target, size report and `.help`, and the end zone yields
    /// its width by taking the next row when the row above is full. Chips
    /// measure at their single-line width (an unspecified proposal), so a
    /// wrap never happens inside a chip — it happens between the chips.

    private func toolbarPoolChip(_ tool: Tool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: tool.symbolName)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
            Text(tool.displayName)
                .font(.system(size: 12))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.secondary.opacity(0.10))
        )
        .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .onDrag { ToolbarDragPayload.item(.tool(tool)).provider }
        .background(
            GeometryReader { geo in
                Color.clear.preference(key: ToolbarPoolChipSizeKey.self, value: [tool: geo.size])
            }
        )
        .onDrop(of: [UTType.plainText], delegate: ToolbarSlotDropDelegate(
            target: .tool(tool),
            size: poolSizes[tool] ?? CGSize(width: 80, height: 26),
            axisVertical: false,
            onDrop: { target, edge, payload in
                handlePoolDrop(target: target, edge: edge, payload: .item(payload))
            }
        ))
        .help(Text(verbatim: "Drag \(tool.displayName) onto the bar"))
    }

    /// The separator chip's word (S8): the canvas names it "+ Separator" —
    /// the add, not a placed one. The chip's drag still carries the source
    /// payload ("add a separator"), never a placed separator's identifier.
    static let separatorChipTitle = "+ Separator"

    /// The payload the pool's separator chip drags (S3): a *source* for a new
    /// divider, never a placed one. One property, used by the chip and read by
    /// the tests, so a revert to a placed separator's identifier fails a test
    /// instead of silently deleting a divider from the bar again.
    var poolSeparatorChipPayload: ToolbarDragPayload { .addSeparator }

    /// The separator chip: always available to drag onto the bar; it never
    /// takes drops, because separators do not stack in the pool. Its drag
    /// carries the source payload ("add a separator"), not the identifier a
    /// placed separator's own drag carries — the verifier's regression had
    /// both drags sharing one identifier, so a pool target could not tell
    /// them apart and a source-chip drop onto the pool deleted the placed
    /// separator.
    private var toolbarPoolSeparatorChip: some View {
        HStack(spacing: 6) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
            Text(Self.separatorChipTitle)
                .font(.system(size: 12))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.secondary.opacity(0.10))
        )
        .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .onDrag { poolSeparatorChipPayload.provider }
        .help(Text(verbatim: "Drag a separator onto the bar"))
    }


    /// The always-open end of the pool: guides a drop when there is nothing
    /// else to drop onto, landing the tool at the end of the pool.
    private var toolbarPoolEndZone: some View {
        HStack(spacing: 4) {
            Image(systemName: "plus")
                .font(.system(size: 11, weight: .medium))
            Text("Hide it here")
                .font(.system(size: 11))
        }
        .foregroundStyle(.tertiary)
        .frame(minWidth: 170, minHeight: 36)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4]))
                .foregroundStyle(Color.secondary.opacity(0.35))
        )
        .onDrop(of: [UTType.plainText], delegate: ToolbarPoolEndDropDelegate { payload in
            handlePoolEndDrop(payload: payload)
        })
    }

    // MARK: Toolbar organiser drops (T6/S5)

    /// Handles a drop on the bar: a payload already on the bar reorders in
    /// place, a payload from the pool is inserted — a tool comes out of the
    /// pool at that very spot, a separator joins the bar. The pool's
    /// Separator source chip is "add a separator", not a placed one (S3):
    /// one drop adds one divider at that very spot, exactly as the chip's
    /// help promises. The destination slot is the target item's position
    /// plus the drop's side.
    /// Internal (T4/S4) so the tests drive the real handler on a real model.
    func handleBarDrop(target: ToolbarLayoutItem, edge: ToolbarOrganiserHooks.Edge, payload: ToolbarDragPayload) {
        let layout = model.toolbarTools
        guard let targetIndex = layout.items.firstIndex(of: target) else { return }
        let slot = targetIndex + (edge == .after ? 1 : 0)
        switch payload {
        case .addSeparator:
            model.toolbarTools = layout.inserting(.separator, at: slot)
        case .item(let item):
            if layout.items.contains(item) {
                // The move index is the insert position in the list as it would
                // be without the item, so a slot the payload itself sits before
                // closes up by one.
                guard let currentIndex = layout.items.firstIndex(of: item) else { return }
                let adjusted = currentIndex < slot ? slot - 1 : slot
                model.toolbarTools = layout.moving(item, to: adjusted)
            } else {
                model.toolbarTools = layout.inserting(item, at: slot)
            }
        }
    }

    /// Handles a drop on a pool chip: a payload already in the pool
    /// reorders, a payload on the bar enters the pool at that very spot, and
    /// a placed separator comes off the bar (T4/S3) — the pool never stores
    /// separators as pool items, so the drop's side lands it nowhere but
    /// off the bar. The pool's Separator source chip is refused: its drag
    /// carries "add a separator" (never a placed one — the source chip's
    /// wire names no `ToolbarLayoutItem`), so the chip dropped anywhere in
    /// the pool changes nothing; this is the verifier's regression, where
    /// the shared identifier made the same drop delete the placed
    /// separator. The bar's first tool cannot leave (T3/S2): the drag-out
    /// refuses on either half of a chip and the draft stays as it was.
    /// Internal (T4/S4) so the tests drive the real handler on a real model.
    func handlePoolDrop(target: ToolbarLayoutItem, edge: ToolbarOrganiserHooks.Edge, payload: ToolbarDragPayload) {
        guard case .item(let item) = payload else { return }
        let layout = model.toolbarTools
        if case .separator = item {
            guard layout.items.contains(item) else { return }
            model.toolbarTools = layout.removing(.separator)
            return
        }
        guard case .tool(let tool) = item, case .tool(let targetTool) = target else { return }
        guard layout.canLeave(item) else { return }
        guard let targetIndex = layout.pool.firstIndex(of: targetTool) else { return }
        let slot = targetIndex + (edge == .after ? 1 : 0)
        if layout.pool.contains(tool) {
            let currentIndex = layout.pool.firstIndex(of: tool) ?? layout.pool.count
            let adjusted = currentIndex < slot ? slot - 1 : slot
            model.toolbarTools = layout.movingInPool(tool, to: adjusted)
        } else {
            model.toolbarTools = layout.removing(.tool(tool), intoPoolAt: slot)
        }
    }

    /// Handles a drop on the pool's end zone: a bar tool lands at the end of
    /// the pool and a pool tool moves there, a placed separator comes off
    /// the bar, and the pool's Separator source chip is refused — it is
    /// "add a separator", never a pool item (its wire names no
    /// `ToolbarLayoutItem`), so the drop changes nothing. The bar's first
    /// tool cannot leave (T3/S2) — the drag-out refuses and the draft stays
    /// as it was. Internal (T4/S4) so the tests drive the real handler on a
    /// real model.
    func handlePoolEndDrop(payload: ToolbarDragPayload) {
        guard case .item(let item) = payload else { return }
        let layout = model.toolbarTools
        guard layout.canLeave(item) else { return }
        if case .tool(let tool) = item {
            if layout.items.contains(item) {
                model.toolbarTools = layout.removing(.tool(tool))
            } else if layout.pool.contains(tool) {
                model.toolbarTools = layout.movingInPool(tool, to: layout.pool.count)
            }
        } else if layout.items.contains(item) {
            model.toolbarTools = layout.removing(.separator)
        }
    }

    // MARK: Pane

    var body: some View {
        StageSettingsPane(
            title: "Toolbar",
            subtitle: "The tools palette, where it docks, and what it carries."
        ) {
            // The pool is the other half of the bar (S1): it sits in the pinned
            // region directly under the preview, so dragging between the two
            // never needs a scroll. Placement — which is about where the bar
            // docks, not what it carries — scrolls below them.
            VStack(spacing: SettingsMetrics.cardSpacing) {
                toolbarStage
                poolCard
            }
        } cards: {
            // The placement card is the pool's sibling directly above it, so
            // it takes the pane's whole width too (S4): the single-column cap
            // stopped it 700 pt in and left the pane's right edge bare.
            VStack(spacing: SettingsMetrics.cardSpacing) {
                placementCard
            }
        }
    }

    /// The stage: the bar itself, on the draft layout. Every item is a drag
    /// source and a two-sided drop target, and the pool below is the other half
    /// of the same draft. It renders horizontal whatever the bar's orientation
    /// is (S1), and it is fitted to the stage's width (S2) instead of
    /// scrolling: the whole bar stays visible, because a preview that cuts the
    /// tools it is meant to show answers nothing. Scaling is a transform, so
    /// every item keeps its drag hooks.
    private var toolbarStage: some View {
        SettingsStage(
            label: "On the bar",
            note: ToolbarPane.stageNote
        ) {
            VStack(spacing: 10) {
                previewToolbar
                    .fixedSize()
                .background(
                    GeometryReader { geo in
                        Color.clear.preference(key: ToolbarPreviewSizeKey.self, value: geo.size)
                    }
                )
                .scaleEffect(barPreviewScale, anchor: .center)
                .frame(
                    width: max(barNaturalSize.width, 1) * barPreviewScale,
                    height: max(barNaturalSize.height, 34) * barPreviewScale
                )
                // S2: nothing draws before the bar has reported its natural size.
                // Until the measurement settles the fit factor sits at its neutral
                // 1 (the `previewScale` rule for an unmeasured bar), and an
                // unscaled bar would overflow the narrowest stage for a frame.
                // Opacity keeps the view laid out — its own size report still
                // flows through the preference above — but hides it before it can
                // draw oversized.
                .opacity(barNaturalSize == .zero ? 0 : 1)
                .onPreferenceChange(ToolbarPreviewSizeKey.self) { size in
                    barNaturalSize = size
                }
                .padding(.vertical, 8)

                // S8: each tool's key under its icon — the strip sits directly
                // under the preview, in the draft's own order, so the key a
                // drag re-arranges is the one the user sees follow the tool.
                keyStrip
            }
        }
        // The stage is the preview: it follows the model on every change, and
        // starts in step on appear instead of waiting for the first change.
        .onAppear { syncToolbarPreview() }
        .onReceive(model.$toolbarTools) { _ in syncToolbarPreview() }
        .onReceive(model.$toolbarOrientation) { _ in syncToolbarPreview() }
        .onReceive(model.$toolbarBorder) { _ in syncToolbarPreview() }
        .onReceive(model.$tool) { _ in syncToolbarPreview() }
        .onReceive(model.$ink) { _ in syncToolbarPreview() }
    }

    /// The keys under the icons (S8): one icon-plus-key legend per placed
    /// tool, in the draft's order, wrapping like the pool's chips do. The key
    /// reads the stored map live, the same value the router answers to — a
    /// rebind (in Shortcuts, T6's keycap recorder) moves it at once.
    private var keyStrip: some View {
        ToolbarPoolFlowLayout(spacing: 14) {
            ForEach(keyStripEntries, id: \.tool) { entry in
                HStack(spacing: 5) {
                    Image(systemName: entry.tool.symbolName)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    KeyBadge(title: entry.key)
                }
                .help(Text(verbatim: "\(entry.tool.displayName) key: \(entry.key)"))
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(entry.tool.displayName) key \(entry.key)")
            }
        }
    }

    // MARK: Placement (S8)

    /// The Placement card's rows, pinned by the IA tests (the pool card's
    /// seam): the three rows the canvas names, in order — Orientation, Docks
    /// at and Position Reset. The Palette opens row is RETIRED (T6/S9): with
    /// ONE drawing display the palette follows it (the mode's canvas), so
    /// the choice has no meaning and its row and stored value left Settings
    /// (the board's retired scope, the same keepsake in the blob).
    static let orientationRowTitle = "Orientation"
    static let docksAtRowTitle = "Docks at"
    static let positionResetRowTitle = "Position Reset"

    /// The card's caption (T7/S11): the two facts neither row's own detail
    /// carries — the edge applies at once, and the handle is always the way
    /// back. Pinned by ``CopyPassCaptionTests``.
    static let placementCardCaption =
        "The bar moves the moment you pick, and right-clicking the ⠇⠇ handle always returns it."

    /// The docks-at picker's options for a given orientation — the valid
    /// edges only, the same list the row's `ForEach` offers (one rule, never
    /// two).
    func docksAtOptions(for orientation: ToolbarOrientation) -> [ToolbarBorder] {
        ToolbarBorder.validEdges(for: orientation)
    }

    private var placementCard: some View {
        SettingsCard(title: "Placement", symbol: "rectangle.inset.filled") {
            SettingRow(
                title: Self.orientationRowTitle,
                detail: "Horizontal lays the tools in a row; vertical stacks them in one column.",
                content: Picker("", selection: toolbarOrientationSelection) {
                    ForEach(ToolbarOrientation.allCases, id: \.self) { orientation in
                        Text(orientation.title).tag(orientation)
                    }
                }
                .labelsHidden()
                .pickerCompactWidth()
            )
            SettingRow(
                title: Self.docksAtRowTitle,
                detail: "The edge of the screen the bar rests at when it has not been dragged.",
                content: Picker("", selection: $model.toolbarBorder) {
                    // Only the edges the chosen orientation can sit on
                    // (T3/S4): horizontal → top/bottom, vertical → left/right.
                    ForEach(ToolbarBorder.validEdges(for: model.toolbarOrientation), id: \.self) { border in
                        Text(border.title).tag(border)
                    }
                }
                .labelsHidden()
                .pickerCompactWidth()
            )
            SettingRow(
                title: Self.positionResetRowTitle,
                detail: "Puts the bar back where a fresh install opens it, and moves it at once if it is on screen.",
                content: Button("Reset") {
                    ToolbarPanel.requestPositionReset()
                }
            )
            Text(Self.placementCardCaption)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var poolCard: some View {
        SettingsCard(title: Self.poolCardTitle, symbol: Self.poolCardSymbol) {
            toolbarPoolRow
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(Self.poolCardHelp)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button(Self.shortcutLinkTitle) { tapShortcutsLink() }
                    .buttonStyle(.link)
                    .controlSize(.small)
                    .help("Edit the tool keys in Shortcuts")
            }
        }
    }
}

/// The pool's wrapping row (T2/S2): a left-aligned flow of the pool's chips.
/// The row is as tall as its tallest row needs, and every chip keeps its own
/// measured width — the wrapping happens between the chips, never inside one.
private struct ToolbarPoolFlowLayout: Layout {
    /// The same gap the bare row it replaces used, on both axes.
    var spacing: CGFloat

    /// One wrap row: the widths of the chips in it, its own width, and its
    /// height (the tallest chip's).
    private struct FlowRow {
        var items: [(index: Int, size: CGSize)] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    /// Walks the subviews once at their ideal (single-line) sizes, opening a
    /// new row when the next chip cannot fit the current one. The first chip
    /// of a row always places, whatever its width: a row that cannot offer a
    /// chip's full width still denies the chip its label, and no bar pool chip
    /// approaches a card's width at the window's real minimum.
    private static func rows(
        maxWidth: CGFloat,
        subviews: Subviews,
        spacing: CGFloat
    ) -> [FlowRow] {
        var rows: [FlowRow] = []
        var current = FlowRow()
        for (index, subview) in subviews.enumerated() {
            let size = subview.sizeThatFits(.unspecified)
            let pendingWidth = current.items.isEmpty
                ? size.width
                : current.width + spacing + size.width
            if !current.items.isEmpty, pendingWidth > maxWidth {
                rows.append(current)
                current = FlowRow()
            }
            if current.items.isEmpty {
                current.width = size.width
                current.height = size.height
            } else {
                current.width = pendingWidth
                current.height = max(current.height, size.height)
            }
            current.items.append((index, size))
        }
        if !current.items.isEmpty { rows.append(current) }
        return rows
    }

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        let rows = Self.rows(maxWidth: maxWidth, subviews: subviews, spacing: spacing)
        let width = maxWidth.isFinite
            ? min(maxWidth, rows.map(\.width).max() ?? 0)
            : (rows.map(\.width).max() ?? 0)
        let height = rows.reduce(0) { $0 + $1.height }
            + CGFloat(max(0, rows.count - 1)) * spacing
        return CGSize(width: width, height: height)
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        let rows = Self.rows(maxWidth: bounds.width, subviews: subviews, spacing: spacing)
        var y = bounds.minY
        for row in rows {
            var x = bounds.minX
            for (index, size) in row.items {
                subviews[index].place(
                    at: CGPoint(x: x + size.width / 2, y: y + row.height / 2),
                    anchor: .center,
                    proposal: ProposedViewSize(size)
                )
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }
}

// MARK: - General

/// What an app-level General pane owns now that drawing, the displays, the
/// bar and the backdrop have panes of their own (T2/S3): Startup and Updates,
/// plus the two things the old Permissions and About panes used to own —
/// the Screen Recording status and the setup guide. When Screen Recording is
/// missing (off, or granted but pending a restart) an orange banner tops the
/// pane.
/// Internal, not private, so the sidebar IA tests read the pane's pinned
/// copy through it (the `ToolbarPane` seam).
struct GeneralPane: View {
    /// The pane's copy, pinned by `SettingsSidebarIATests`: the two cards
    /// the removed Permissions pane owned, the one control that refreshes
    /// the state, and the word the sidebar dot reads out.
    static let permissionsCardTitle = "Permissions"
    static let refreshButtonTitle = "Refresh"
    static let guideCardTitle = "Setup Guide"
    static let guideRowTitle = "Show the guide again"
    static let openGuideButtonTitle = "Open the Guide"
    static let permissionDotLabel = "Screen Recording is needed"

    /// The Updates card's caption (T7/S11): the one fact the Download link
    /// does not say, and the how-to left to the link and the release page
    /// it opens. A manifest-installed Stare updates itself through that
    /// same check. Pinned by ``CopyPassCaptionTests``.
    static let updatesCardCaption =
        "Stare is not notarized — checking never installs anything; Download names the latest release."

    /// The pane's cards, top to bottom: how Stare starts, then what it needs
    /// from macOS, then how it keeps itself current. Pinned by
    /// `GeneralPaneUpdatesTests`.
    enum Card: CaseIterable {
        case startup, permissions, updates
    }

    static let cardOrder: [Card] = [.startup, .permissions, .updates]

    /// The Updates card's one status line and the tone it is drawn in.
    struct UpdateStatusLine: Equatable {
        enum Tone: Equatable { case available, upToDate, failed, unchecked }
        let text: String
        let tone: Tone

        /// The symbol drawn before the line.
        var symbol: String {
            switch tone {
            case .available: "arrow.down.circle.fill"
            case .upToDate: "checkmark.circle.fill"
            case .failed: "exclamationmark.triangle.fill"
            case .unchecked: "clock"
            }
        }

        var color: Color {
            switch tone {
            case .available: .accentColor
            case .upToDate: .green
            case .failed: .orange
            case .unchecked: .secondary
            }
        }
    }

    /// The status line for a check: the release when one is out, else the
    /// checker's own message (`UpdateStatus.message`, pinned by its tests).
    static func updateStatusLine(for status: UpdateStatus) -> UpdateStatusLine {
        let tone: UpdateStatusLine.Tone
        if status.available != nil {
            tone = .available
        } else if status.lastCheckFailed {
            tone = .failed
        } else if status.lastCheck == nil {
            tone = .unchecked
        } else {
            tone = .upToDate
        }
        return UpdateStatusLine(text: status.message, tone: tone)
    }

    /// The Updates card's link to what a newer release brings: shown only
    /// while one is available, and opening the very page the sidebar's
    /// What's new link opens for it (`SettingsView.whatsNewURL(for:)`).
    static func whatsNewLink(for status: UpdateStatus) -> (title: String, url: URL)? {
        guard status.available != nil else { return nil }
        return (SettingsView.whatsNewLinkTitle, SettingsView.whatsNewURL(for: status))
    }

    @ObservedObject var model: PreferencesModel
    let cardsWidth: CGFloat
    /// The shared permission probe: the banner, the Permissions card and the
    /// sidebar's General dot read the one state it publishes.
    @ObservedObject var permission: PermissionProbe
    /// Reopens the setup guide — the one route left to it once the menu
    /// stopped carrying a first-run tour.
    let onShowGuide: () -> Void
    /// The real login-item service, re-read every time the pane appears; the
    /// pane never caches a status the system has since changed.
    @StateObject private var login = LaunchAtLogin()

    var body: some View {
        SettingsPane(title: "General", subtitle: "How Stare starts, what it needs from macOS, and how it keeps itself current.") {
            VStack(spacing: SettingsMetrics.cardSpacing) {
                // S3: while Screen Recording is missing, the banner tops the
                // pane — above every card on it.
                if SettingsPermissionBanner.isNeeded(for: permission.access) {
                    SettingsPermissionBanner(
                        access: permission.access,
                        onOpenSettings: { permission.openSettings() },
                        onRefresh: { permission.probe() }
                    )
                }
                ForEach(Self.cardOrder, id: \.self) { card in
                    switch card {
                    case .permissions: permissionsCard
                    case .updates: updatesCard
                    case .startup: startupCard
                    }
                }
                // S2: the Setup Guide card is a development door — the owner
                // can reach the guide that is otherwise lost after the first
                // launch, and a shipped build never shows it. The guide
                // itself and its route stay reachable in production exactly
                // as they are. The wrap sits under the comment, and the
                // sidebar tests pin the exact `#if DEBUG` / use / `#endif`
                // adjacency.
#if DEBUG
                setupGuideCard
#endif
            }
            .settingsSingleColumn()
        }
        // The pane opens with a fresh read: the probe never captures, so
        // this can never raise a system dialog (screen-permission S1), and
        // the state the banner, the card and the sidebar dot show is the
        // TCC state as of now.
        .onAppear { permission.refresh() }
    }

    // MARK: Startup (launch at login, T10/S6)

    /// The toggle drives the real login-item registration, the status is the
    /// service's own, an approval requirement opens the exact system pane,
    /// and a registration error is shown instead of swallowed.
    private var startupCard: some View {
        SettingsCard(title: "Startup", symbol: "power") {
            SettingRow(
                title: "Open Stare at login",
                detail: loginDetail,
                content: Toggle("", isOn: Binding(
                    get: { login.isEnabled },
                    set: { login.setEnabled($0) }
                ))
                .labelsHidden()
            )
            HStack(spacing: 8) {
                Text("Login item: \(login.statusDescription)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            if login.needsApproval {
                HStack(spacing: 8) {
                    Label(
                        "macOS needs your approval before Stare can start at login.",
                        systemImage: "person.badge.shield.checkmark"
                    )
                    .font(.caption)
                    .foregroundStyle(.orange)
                    Spacer()
                    Button("Open Login Items…") { login.openLoginItemsSettings() }
                }
            }
            if let error = login.lastError {
                RefusalNote(text: error)
            }
        }
        .onAppear { login.refresh() }
    }

    /// Registration is meaningful for an app in /Applications — where the
    /// login item keeps pointing. Running from somewhere else is never
    /// blocked, but the detail says so plainly instead of implying the entry
    /// will survive.
    private var loginDetail: String {
        if login.runsFromApplications {
            return "Starts Stare automatically when you log in."
        }
        return "Login items are honoured for apps in /Applications; Stare is running from \(Bundle.main.bundlePath)."
    }

    // MARK: Updates (T10/S6)

    /// Three rows, one job each, so nothing piles up: the schedule with
    /// Check Now beside it and when the last check ran; the status of the
    /// last check; and, while a newer release is out, its own panel with
    /// what it brings and its two links. Stare is not notarized, so it never
    /// installs anything.
    private var updatesCard: some View {
        SettingsCard(title: "Updates", symbol: "arrow.down.circle") {
            SettingRow(
                title: "Check for updates",
                detail: lastCheckDetail,
                content: HStack(spacing: 8) {
                    Picker("", selection: $model.updateSchedule) {
                        ForEach(UpdateCheckSchedule.allCases, id: \.self) { schedule in
                            Text(schedule.title).tag(schedule)
                        }
                    }
                    .labelsHidden()
                    .pickerCompactWidth()
                    Button("Check Now") {
                        Task { await UpdateFlow.checkNow(model: model) }
                    }
                }
            )
            if let release = model.updateStatus.available {
                releasePanel(release)
            } else {
                let line = Self.updateStatusLine(for: model.updateStatus)
                Label {
                    Text(line.text)
                } icon: {
                    Image(systemName: line.symbol)
                        .foregroundStyle(line.color)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Text(Self.updatesCardCaption)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .onAppear {
            Task { await UpdateFlow.checkIfDue(model: model, notifies: false) }
        }
    }

    /// When the last check ran, under the schedule row.
    private var lastCheckDetail: String {
        guard let lastCheck = model.updateLastCheck else { return "Not checked yet." }
        return "Last checked \(lastCheck.formatted(date: .abbreviated, time: .shortened))."
    }

    /// The newer release, set apart from the rows: its version, what it
    /// brings, and its two links with Download as the prominent one.
    private func releasePanel(_ release: UpdateRelease) -> some View {
        let line = Self.updateStatusLine(for: model.updateStatus)
        return HStack(alignment: .top, spacing: 12) {
            Image(systemName: line.symbol)
                .font(.system(size: 22))
                .foregroundStyle(line.color)
            VStack(alignment: .leading, spacing: 4) {
                Text(line.text)
                    .font(.headline)
                ForEach(Array(release.highlights.enumerated()), id: \.offset) { _, highlight in
                    Text("• \(highlight)")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 12)
            HStack(spacing: 8) {
                if let whatsNew = Self.whatsNewLink(for: model.updateStatus) {
                    Button(whatsNew.title) { NSWorkspace.shared.open(whatsNew.url) }
                }
                Button("Download") { NSWorkspace.shared.open(release.pageURL) }
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.accentColor.opacity(0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(Color.accentColor.opacity(0.25))
        )
        .accessibilityElement(children: .contain)
    }

    // MARK: Permissions (the removed pane's controls, S3/S12)

    /// The Screen Recording card, moved verbatim from the old Permissions
    /// pane: the status dot and title row, the REFRESH that runs the real
    /// capture probe (screen-permission S3 — only the user's press does),
    /// the way into the System Settings pane, and the pending-restart line.
    private var permissionsCard: some View {
        SettingsCard(title: Self.permissionsCardTitle, symbol: "lock.shield") {
            HStack(alignment: .top, spacing: 12) {
                StatusDot(state: permission.access)
                VStack(alignment: .leading, spacing: 6) {
                    SettingRow(
                        title: permission.access.title,
                        detail: permission.access.detail,
                        content: HStack(spacing: 8) {
                            Button(Self.refreshButtonTitle) { permission.probe() }
                            Button(SettingsPermissionBanner.openSettingsButtonTitle) {
                                permission.openSettings()
                            }
                        }
                    )
                    if permission.access == .grantedPendingRestart {
                        Label(
                            "Quit and reopen Stare. If it still shows this afterwards, switch Stare off and on in System Settings → Screen Recording.",
                            systemImage: "arrow.triangle.2.circlepath"
                        )
                        .font(.caption)
                        .foregroundStyle(.orange)
                    }
                }
            }
        }
    }

    /// The setup guide's only home now that the menu does not carry it: the
    /// first-run tour of what Stare does, the shortcuts it uses and the
    /// Screen Recording grant. Moved verbatim from the old Permissions pane.
    /// A development door (owner pass 2026-12-04, S2): the card renders only
    /// in a DEBUG build — so a shipped build never shows it — while the
    /// guide itself and its route stay reachable in production exactly as
    /// they are.
#if DEBUG
    private var setupGuideCard: some View {
        SettingsCard(title: Self.guideCardTitle, symbol: "sparkles") {
            SettingRow(
                title: Self.guideRowTitle,
                detail: "The first-run tour: what Stare does, the shortcuts it uses and the Screen Recording grant.",
                content: Button(Self.openGuideButtonTitle) { onShowGuide() }
            )
        }
    }
#endif
}

/// The orange banner that tops the General pane while Screen Recording is
/// missing (T2/S3): its presence is one rule the banner, the Permissions
/// card's state and the sidebar's General dot all answer to, and its button
/// goes to the exact System Settings pane the grant lives in — the same
/// route the Permissions card's row offers, and the one the guide's
/// Check-again flow used.
struct SettingsPermissionBanner: View {
    /// One line at one size: what is missing and what it costs (S11 keeps
    /// the banner to one short line; the per-state's longer explanation —
    /// the pending-restart walk — stays in the Permissions card, where the
    /// row's detail already carries it).
    static let title = "Screen Recording is needed"

    /// The button's word, the same one the Permissions card offers.
    static let openSettingsButtonTitle = "Open System Settings…"

    /// The banner's own Refresh (owner pass round two, S14): the state's
    /// proven path — the real-capture probe — stays in reach without
    /// scrolling to the Permissions card, for the case the trip did not
    /// start here.
    static let refreshButtonTitle = "Refresh"

    /// When the banner shows: the app cannot capture while Screen Recording
    /// is off, and a grant still pending a restart leaves this Stare capture-
    /// blind too — both are missing, and both get the banner and the sidebar
    /// dot. Only a proven `.granted` clears them.
    static func isNeeded(for access: ScreenRecordingAccess) -> Bool {
        !access.isGranted
    }

    /// The one status line the banner reads: the state's own word, so the
    /// banner and the Permissions card never disagree on what is on.
    static func message(for access: ScreenRecordingAccess) -> String {
        switch access {
        case .denied: "Stare needs Screen Recording to draw over the screen."
        case .grantedPendingRestart: "This Stare cannot capture yet — restart or refresh below."
        case .granted: "Screen Recording is on."
        }
    }

    /// The state the banner reads.
    let access: ScreenRecordingAccess
    /// The pane's open-settings callback — `permission.openSettings()`.
    let onOpenSettings: () -> Void
    /// The banner's own Refresh — `permission.probe()`, the real-capture
    /// probe (owner pass round two, S14).
    let onRefresh: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11, weight: .semibold))
            VStack(alignment: .leading, spacing: 1) {
                Text(Self.title)
                    .font(.system(size: 12, weight: .semibold))
                Text(Self.message(for: access))
                    .font(.caption)
            }
            Spacer(minLength: 8)
            Button(Self.refreshButtonTitle) { onRefresh() }
                .controlSize(.small)
            Button(Self.openSettingsButtonTitle) { onOpenSettings() }
                .controlSize(.small)
        }
        .foregroundStyle(.orange)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Color.orange.opacity(0.14))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(Color.orange.opacity(0.45))
        )
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Shortcut keys (the badge and the refusal both shortcut panes draw)

/// A rounded key badge: what both shortcut panes show as a row's current key.
private struct KeyBadge: View {
    let title: String

    var body: some View {
        Text(verbatim: title)
            .font(.system(size: 12, weight: .medium).monospacedDigit())
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(nsColor: .separatorColor)))
    }
}

/// A visible refusal (T8/T9/S6): the map is left unchanged, and the pane says
/// why instead of failing silently. Internal, so the chip rows the feature
/// panes share show the same note shape (T6/S10).
struct RefusalNote: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle")
            .font(.caption)
            .foregroundStyle(.orange)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The starting ink and the per-tool shortcuts (T8/S6). Every control writes
/// through the one preferences blob. The bar itself has its own pane now, so
/// its Reset control lives there instead of riding along here.
// MARK: - Shortcuts

/// The Shortcuts pane (T6/S9): the ONE place every shortcut is edited. "In
/// any app" carries the global bindings grouped DRAW and CAPTURE — with
/// Recognise Text in the CAPTURE group since S7, so its row is a recorder
/// over the SAME stored map like every other row; "While drawing" carries
/// the 13 tool keys in two columns over the SAME stored map the overlay's
/// router reads; Restore Defaults resets both. THE KEYCAP IS THE RECORDER:
/// a row's cap is clicked, the next keystroke replaces the binding, esc
/// cancels — the 21 Record buttons the panes carried are gone, and every
/// press runs through the SAME validation as before: `ShortcutRecording`'s
/// own state machine for the global bindings and the tool map's own
/// `assigning` for the tool keys, so conflict and macOS-owned refusals keep
/// their exact messages. This is a change of control, never of validation.
///
/// An accepted binding macOS itself also answers says the line saying which
/// macOS entry also answers and where that entry is unticked, and a
/// registration the system refused keeps the "another app owns … kept …"
/// explanation while the previous binding stays registered.
internal struct ShortcutsPane: View {
    @ObservedObject var model: PreferencesModel
    let cardsWidth: CGFloat
    /// The global recording the keycaps drive. Injectable on purpose: a
    /// `@StateObject` only materialises inside a view hierarchy, so the
    /// tests hand their own instance in and drive the very capture the
    /// keycaps run (the same injection the chip rows take).
    @StateObject var recorder: ShortcutRecording
    /// The tool-key recording the While drawing grid drives.
    @StateObject var toolRecording: ToolKeyRecording
    /// The editor Save row's recording (toolbar-style-strip S4).
    @StateObject var saveRecording: EditorSaveRecording

    init(
        model: PreferencesModel,
        cardsWidth: CGFloat,
        recorder recorderOverride: ShortcutRecording? = nil,
        toolRecording toolRecordingOverride: ToolKeyRecording? = nil,
        saveRecording saveRecordingOverride: EditorSaveRecording? = nil
    ) {
        self.model = model
        self.cardsWidth = cardsWidth
        _recorder = StateObject(wrappedValue: recorderOverride ?? ShortcutRecording(model: model))
        _toolRecording = StateObject(wrappedValue: toolRecordingOverride ?? ToolKeyRecording())
        _saveRecording = StateObject(wrappedValue: saveRecordingOverride ?? EditorSaveRecording())
    }

    // MARK: The pane's copy, pinned by SettingsShortcutsKeycapTests

    static let inAnyAppCardTitle = "In any app"
    static let drawGroupLabel = "DRAW"
    static let captureGroupLabel = "CAPTURE"

    /// The DRAW group's rows, in the order the spec names them.
    static let drawRowActions: [HotkeyAction] = [
        .drawOverlay, .pointerHighlight, .pin, .whiteboard,
    ]

    /// The CAPTURE group's rows: Display, App, Area, History — and the
    /// Recognise Text gesture (S7), which joins the map like the rest instead
    /// of riding a read-only group of its own.
    static let captureRowActions: [HotkeyAction] = [
        .captureFullDisplay, .captureApp, .captureArea, .captureHistory, .recognizeText,
    ]

    static let whileDrawingCardTitle = "While drawing"

    static let toolGridOrder: [Tool] = [
        .select, .pen, .pressurePen, .highlighter, .arrow, .line, .rectangle,
        .ellipse, .text, .number, .eraser, .blur, .spotlight, .laser,
    ]

    /// The tool grid's two columns: the first seven tools of the grid order,
    /// then the last seven — together every tool exactly once, reading
    /// V P I H A L R | O T N E B D F.
    static let toolColumns: [[Tool]] = [
        Array(toolGridOrder.prefix(7)),
        Array(toolGridOrder.suffix(7)),
    ]

    static let restoreDefaultsButtonTitle = "Restore defaults"

    static let editorCardTitle = "In the editor"
    static let editorSaveDetail = "Writes to the same file; the editor stays open."
    /// The editor's fixed keys, listed under Save for reference.
    static let editorFixedRows: [(title: String, detail: String, key: String)] = [
        ("Save As…", "Asks for a new file.", "⇧⌘S"),
        ("Close", "Asks to save when there are changes.", "⌘W"),
    ]

    /// The caption the In any app card carries.
    static let inAnyAppCaption = "These shortcuts work in any app, without extra permissions."

    /// The caption the While drawing card carries, verbatim from the card
    /// the Drawing pane kept until the recorder moved here.
    static let whileDrawingCaption = "One key per tool: assigning a key another tool already holds is refused, so every tool stays reachable while drawing."

    var body: some View {
        SettingsPane(title: "Shortcuts", subtitle: "The system-wide shortcuts Stare answers to.") {
            VStack(spacing: SettingsMetrics.cardSpacing) {
                inAnyAppCard
                whileDrawingCard
                editorCard
                HStack {
                    Spacer()
                    Button(Self.restoreDefaultsButtonTitle) { restoreDefaults() }
                }
            }
            .settingsSingleColumn()

            KeyCaptureField(
                includesModifiers: true,
                active: recorder.recording != nil || recordingTool != nil || isRecordingSave,
                onCapture: { record($0) },
                onCancel: { cancelRecording() }
            )
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
        }
        // Leaving the pane (or closing Settings) ends any recording, so the
        // probe's temporary registrations never linger routing presses of
        // the reserved combinations into a dead recording.
        .onDisappear { cancelRecording() }
    }

    /// The In any app card: the global bindings in their two groups, and the
    /// two refusal lines — the recorder's own (a conflict, a modifier-less
    /// key, or the macOS-owned reminder) and the registration path's system
    /// rejection — keeping their words from the Record-button pane.
    private var inAnyAppCard: some View {
        SettingsCard(title: Self.inAnyAppCardTitle, symbol: "globe") {
            VStack(alignment: .leading, spacing: 12) {
                groupLabel(Self.drawGroupLabel)
                actionRows(Self.drawRowActions)
                groupLabel(Self.captureGroupLabel)
                actionRows(Self.captureRowActions)
                Text(Self.inAnyAppCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let rejection = model.hotkeyRejection {
                    RefusalNote(text: Self.rejectionText(rejection, model: model))
                }
                if let notice = recorder.notice {
                    RefusalNote(text: notice)
                }
            }
            .settingsSingleColumn()
        }
    }

    /// One group's label, drawn like the sidebar's group headings: small,
    /// bold, tracked.
    private func groupLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .bold))
            .tracking(0.7)
            .foregroundStyle(.secondary)
    }

    /// One group of editable rows: title and detail on the left, the LIVE
    /// binding inside a keycap that records on the right.
    private func actionRows(_ actions: [HotkeyAction]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(actions, id: \.self) { action in
                SettingRow(
                    title: action.title,
                    detail: rowDetail(for: action),
                    content: SettingsKeycap(
                        title: bindingTitle(for: action),
                        recording: recorder.recording == action,
                        inactive: isRecording && recorder.recording != action,
                        start: { startRecording(action) }
                    )
                )
            }
        }
    }

    /// The While drawing card: the 13 tool keys in two columns, each row's
    /// keycap a recorder over the ONE stored map — the same map the router
    /// resolves with and the one the old Drawing pane's recorders edited.
    private var whileDrawingCard: some View {
        SettingsCard(title: Self.whileDrawingCardTitle, symbol: "keyboard") {
            HStack(alignment: .top, spacing: 28) {
                ForEach(Self.toolColumns.indices, id: \.self) { index in
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Self.toolColumns[index], id: \.rawValue) { tool in
                            SettingRow(
                                title: tool.displayName,
                                content: SettingsKeycap(
                                    title: String(model.toolShortcuts[tool]),
                                    recording: recordingTool == tool,
                                    inactive: isRecording && recordingTool != tool,
                                    start: { startToolRecording(tool) }
                                )
                            )
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
            }
            if let toolNotice {
                RefusalNote(text: toolNotice)
            }
            Text(Self.whileDrawingCaption)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    /// The In the editor card (toolbar-style-strip S4): Save's key, which
    /// records like the other rows, then Save As and Close, which are fixed.
    private var editorCard: some View {
        SettingsCard(title: Self.editorCardTitle, symbol: "photo") {
            VStack(alignment: .leading, spacing: 10) {
                SettingRow(
                    title: "Save",
                    detail: Self.editorSaveDetail,
                    content: SettingsKeycap(
                        title: editorSaveTitle,
                        recording: isRecordingSave,
                        inactive: isRecording && !isRecordingSave,
                        start: { startSaveRecording() }
                    )
                )
                ForEach(Self.editorFixedRows, id: \.title) { row in
                    SettingRow(
                        title: row.title,
                        detail: row.detail,
                        content: Text(verbatim: row.key)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 9)
                    )
                }
                if let saveNotice {
                    RefusalNote(text: saveNotice)
                }
            }
            .settingsSingleColumn()
        }
    }

    /// The Save row's keycap title: the live binding.
    var editorSaveTitle: String { model.editorSave.displayTitle }
    var isRecordingSave: Bool { saveRecording.isRecording }
    var saveNotice: String? { saveRecording.notice }

    /// Starts the Save row's recording, ending any other recording first.
    func startSaveRecording() {
        guard !saveRecording.isRecording else { return }
        recorder.cancel()
        toolRecording.tool = nil
        saveRecording.notice = nil
        saveRecording.isRecording = true
    }

    /// Whether any capture is mid-flight in this pane — a global row's, a
    /// tool key's or Save's. One at a time, so the other keycaps go inert
    /// (the rule the old disabled Record buttons kept).
    private var isRecording: Bool {
        recorder.recording != nil || toolRecording.tool != nil || saveRecording.isRecording
    }

    /// The tool key the While drawing grid is capturing, if any.
    var recordingTool: Tool? {
        toolRecording.tool
    }

    /// The last tool-capture refusal, shown instead of a silent no-op.
    var toolNotice: String? {
        toolRecording.notice
    }

    /// The title a global row's keycap shows: the binding's canonical display
    /// form, read live from the ONE stored map the chips edit too.
    func bindingTitle(for action: HotkeyAction) -> String {
        model.hotkeys[action].displayTitle
    }

    /// The row detail texts, verbatim from the Record-button pane.
    func rowDetail(for action: HotkeyAction) -> String {
        switch action {
        case .drawOverlay: "Arms and disarms drawing over the screen."
        case .pointerHighlight: "Shows the highlight that follows the pointer."
        case .pin: "Keeps the drawing on screen while you work in other apps."
        case .whiteboard: "Opens the opaque whiteboard."
        case .captureHistory: "Opens the capture history; picking one copies it to the clipboard."
        case .captureFullDisplay: "Captures a whole display in one press, without entering drawing."
        case .captureApp: "Captures the front window of the app on screen."
        case .captureArea: "Frames an area with a drag, like drawing's ⇧S; Esc cancels."
        // S7: the gesture is in the map, so its row says what it does, not
        // that the combination is fixed.
        case .recognizeText: "Drag an area and Stare copies its text to the clipboard."
        }
    }

    // MARK: The recording the keycaps drive

    /// Starts (or re-arms) one global binding's recording. Arming a global
    /// recording ends any tool key recording first: one capture at a time,
    /// the rule the old disabled buttons kept.
    func startRecording(_ action: HotkeyAction) {
        guard recorder.recording != action else { return }
        toolRecording.tool = nil
        saveRecording.isRecording = false
        toolRecording.notice = nil
        recorder.start(action)
    }

    /// Starts one tool key's recording, ending any global recording first.
    func startToolRecording(_ tool: Tool) {
        guard toolRecording.tool != tool else { return }
        recorder.cancel()
        saveRecording.isRecording = false
        toolRecording.notice = nil
        toolRecording.tool = tool
    }

    /// Ends any recording (esc, or the pane going away) without touching
    /// either stored map, exactly as the panes always did.
    func cancelRecording() {
        recorder.cancel()
        toolRecording.tool = nil
        saveRecording.isRecording = false
    }

    /// Restore Defaults: both maps back to the shipped values and any
    /// recording ended. The hotkey write re-registers through the app's own
    /// subscription, the same path every rebind travels.
    func restoreDefaults() {
        cancelRecording()
        toolRecording.notice = nil
        model.hotkeys = .standard
        model.toolShortcuts = .standard
        saveRecording.notice = nil
        model.editorSave = EditorSaveShortcut.standard
    }

    /// One captured keystroke, routed to whichever recording the pane holds:
    /// a global row's press into `ShortcutRecording`'s own state machine
    /// (the same one the feature panes' chips run), a tool key's into the
    /// map's own assignment — the same validation the router relies on, with
    /// the same refusal messages.
    func record(_ binding: HotkeyBinding?) {
        if recorder.recording != nil {
            recorder.captured(binding)
            return
        }
        if saveRecording.isRecording {
            saveRecording.isRecording = false
            let kept = model.editorSave
            guard let binding else {
                saveRecording.notice = EditorSaveRecording.notice(for: nil, binding: nil, kept: kept)
                return
            }
            switch EditorSaveShortcut.validate(binding, hotkeys: model.hotkeys) {
            case .success(let accepted):
                model.editorSave = accepted
                saveRecording.notice = nil
            case .failure(let error):
                saveRecording.notice = EditorSaveRecording.notice(for: error, binding: binding, kept: kept)
            }
            return
        }
        guard let tool = toolRecording.tool else { return }
        toolRecording.tool = nil
        let outcome = ToolShortcutRecording.assigning(binding, to: tool, in: model.toolShortcuts)
        model.toolShortcuts = outcome.map
        toolRecording.notice = outcome.notice
    }

    /// The refusal the registration path reported for this pane's last
    /// attempt: the system refused the binding, the model went back to the
    /// previous one, and that previous binding is still armed. A binding
    /// macOS itself also answers says where its own twin is unticked as
    /// well (v0.8 R8): the refusal must never be the only word one gets.
    func rejectionText(_ rejection: HotkeyRejection) -> String {
        Self.rejectionText(rejection, model: model)
    }

    /// The instance method's reading, shared with the feature panes' chip
    /// rows so the same rejection never grows a second spelling.
    @MainActor
    static func rejectionText(_ rejection: HotkeyRejection, model: PreferencesModel) -> String {
        var text = "Another app owns \(rejection.binding.displayTitle); \(rejection.action.title) kept \(model.hotkeys[rejection.action].displayTitle)."
        if let owner = ReservedMacOSShortcut.owner(for: rejection.binding) {
            text += " macOS's own “\(owner.menuEntry)” may be holding the combination — untick it in \(ReservedMacOSShortcut.settingsPath) to free it."
        }
        return text
    }
}

// MARK: - Pointer Highlight

/// The pointer highlight's appearance settings (T7/S5). Every control writes
/// through the one preferences blob, and the preview draws the highlight with
/// the production renderer (`PointerHighlightRenderer`) at the real chosen
/// size over a light and a dark background, so what the user configures is
/// exactly what the bound combination shows (T6/S10: the header carries the
/// LIVE binding in its recorder keycap, instead of the hardcoded "(⌥⇧M)"
/// the subtitle used to carry).
/// Internal, not private, so the T6 tests pin the copy and read the live
/// chip seams through it (the DrawingPane pattern).
struct MarkerPane: View {
    @ObservedObject var model: PreferencesModel
    let cardsWidth: CGFloat
    /// Representative ink for the preview and the swatch-less case: the real
    /// highlight follows the active ink while drawing.
    private let sampleInk: Ink = .red

    /// The pane's copy, pinned by SettingsShortcutsKeycapTests (S10): the
    /// header's chip carries the live key, so the subtitle no longer repeats
    /// a hardcoded one — a rebind keeps the header honest.
    static let subtitle = "The highlight that follows the pointer."

    /// The header's chip in display order, exactly one: the pane's own
    /// shortcut. The TITLES are read from the LIVE bindings in
    /// `headerChipSpecs` — never stored, never hardcoded.
    static let headerChipOrder: [(label: String, action: HotkeyAction)] = [
        ("Pointer Highlight", .pointerHighlight),
    ]

    /// The Shape card's caption (T7/S11): the one core fact the old caption's
    /// sentence still carried. The card used to write the hardcoded
    /// "(⌥⇧M)" into it — the header chip carries the binding live now
    /// (S10), so a caption repeating a key could only go stale — and the
    /// old "presentation mode" phrasing named the mode by the codename its
    /// early experiments used. Pinned by ``CopyPassCaptionTests``.
    static let shapeCardCaption = "Never takes focus — the app underneath stays yours."

    /// The specs the chips render: the label and the binding's
    /// `displayTitle`, read at call time — rebinding the action moves the
    /// chip the moment the model changes.
    static func headerChipSpecs(_ bindings: HotkeyBindings) -> [(label: String, title: String)] {
        headerChipOrder.map { (label: $0.label, title: bindings[$0.action].displayTitle) }
    }

    /// Where the highlight's colour comes from, as the picker sees it.
    private enum ColourMode {
        case followInk, fixed
    }

    var body: some View {
        StageSettingsPane(
            title: "Pointer Highlight",
            subtitle: Self.subtitle,
            chips: AnyView(ShortcutChipRow(model: model, chips: Self.headerChipOrder))
        ) {
            pointerStage
        } cards: {
            SettingsColumns(
                width: cardsWidth,
                left: [AnyView(shapeCard), AnyView(strokeCard)],
                right: [AnyView(motionCard), AnyView(colourCard)]
            )
        }
    }

    /// The pane's stage (S4): the live preview sits pinned above the cards
    /// instead of ending the pane below them, so every size and colour change
    /// is visible the moment it is made. The tiles keep the shorter
    /// 120-point canvas (`PointerPreviewView.tileSide`).
    private var pointerStage: some View {
        SettingsStage(
            label: "Live preview",
            note: "Same renderer the overlay uses. Too large a size is scaled down."
        ) {
            PointerPreviewView(style: model.pointer, ink: sampleInk)
        }
    }

    private var shapeCard: some View {
        SettingsCard(title: "Shape", symbol: "scope") {
            // Under a card called Shape the row repeated the card's name,
            // so the row reads Preset — the named preset it picks.
            SettingRow(
                title: "Preset",
                content: Picker("", selection: $model.pointer.preset) {
                    ForEach(PointerStylePreset.allCases, id: \.self) { preset in
                        Text(preset.title).tag(preset)
                    }
                }
                .labelsHidden()
                .pickerCompactWidth()
            )
            // S19: the 130+44+8 = 182 pt slider stack fills the card from
            // BENEATH the row's text, value at the far right (same idiom —
            // S19 — as the four slider rows below).
            SettingStackedRow(
                title: "Size",
                content: stackedSlider(value: $model.pointer.size, steps: PointerStyle.sizeSteps, label: "\(Int(model.pointer.size)) pt")
            )
            SettingStackedRow(
                title: "Band width",
                detail: bandDetail,
                content: stackedSlider(value: $model.pointer.bandWidth, steps: PointerStyle.bandWidthSteps, label: "\(Int((model.pointer.bandWidth * 100).rounded())) %")
                    .disabled(!bandApplies)
            )
            Text(MarkerPane.shapeCardCaption)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var strokeCard: some View {
        SettingsCard(title: "Stroke", symbol: "circle.dashed") {
            SettingRow(
                title: "Border style",
                detail: borderDetail,
                content: Picker("", selection: $model.pointer.borderStyle) {
                    ForEach(PointerBorderStyle.allCases, id: \.self) { style in
                        Text(style.title).tag(style)
                    }
                }
                .labelsHidden()
                .pickerCompactWidth()
                .disabled(!borderApplies)
            )
            // S19: the 182 pt slider stack moves below its detail.
            SettingStackedRow(
                title: "Opacity",
                detail: "How translucent the whole highlight is, glow included.",
                content: stackedSlider(value: $model.pointer.opacity, steps: PointerStyle.opacitySteps, label: "\(Int((model.pointer.opacity * 100).rounded())) %")
            )
        }
    }

    private var motionCard: some View {
        SettingsCard(title: "Motion", symbol: "sparkles") {
            // S19: the 130-pt segmented control is wider than a two-column
            // card can spare beside its text — it moves below and fills.
            SettingStackedRow(
                title: "Click animation",
                detail: "What a click does: it grows, or it turns.",
                content: Picker("", selection: $model.pointer.clickAnimation) {
                    ForEach(PointerClickAnimation.allCases, id: \.self) { animation in
                        Text(animation.title).tag(animation)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
            )
            // S19: the 182 pt slider stack moves below its detail.
            SettingStackedRow(
                title: "Glow",
                detail: "Soft halo outside the edge; zero turns it off.",
                content: stackedSlider(value: $model.pointer.glowIntensity, steps: PointerStyle.glowSteps, label: glowLabel)
            )
            SettingRow(
                title: "Fade when idle",
                detail: "Lower the highlight while the pointer stops moving.",
                content: Toggle("", isOn: $model.pointer.fadeWhenIdle)
                    .labelsHidden()
            )
            // The fade's own amount (S6): it only makes sense with the switch
            // on, so it appears beside it — stacked, S19, like every other
            // slider row in the pane.
            if model.pointer.fadeWhenIdle {
                SettingStackedRow(
                    title: "Fade amount",
                    detail: "How far the highlight falls while the pointer rests.",
                    content: stackedSlider(value: $model.pointer.idleFadeAmount, steps: PointerStyle.idleFadeSteps, label: "\(Int((model.pointer.idleFadeAmount * 100).rounded())) %")
                )
            }
        }
    }

    private var colourCard: some View {
        SettingsCard(title: "Colour", symbol: "paintpalette") {
            // S19: the segmented colour control (~155 pt) moves below the
            // row's detail; short enough to not need a wider declared frame,
            // it fills the card's width from beneath the text (the detail
            // copy already spells out what each side means).
            SettingStackedRow(
                title: "Colour",
                detail: "Either the ink active while drawing, or the highlight's own fixed one.",
                content: Picker("", selection: colourMode) {
                    Text("Follow ink").tag(ColourMode.followInk)
                    Text("Fixed").tag(ColourMode.fixed)
                }
                .pickerStyle(.segmented)
            )
            if case .fixed = model.pointer.colorSource {
                SettingStackedRow(
                    title: "Fixed colour",
                    detail: nil,
                    content: HStack(spacing: 7) {
                        ForEach(Ink.allCases) { ink in
                            swatch(ink)
                        }
                    }
                )
            }
        }
    }

    /// S19's slider idiom for the pointer settings: no fixed slider frame —
    /// the slider fills the row's full width, the value label rides the far
    /// right inside `SettingStackedRow`'s full-width control band.
    private func stackedSlider(
        value: Binding<Double>, steps: SliderSteps, label: String
    ) -> some View {
        HStack(spacing: 8) {
            SteppedSlider(value: value, steps: steps)
            Text(label)
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 44, alignment: .trailing)
        }
    }

    /// The band is part of the hollow shapes only: the Dot is filled and the
    /// Spotlight has no hard edge, so their appearance ignores the thickness
    /// and the control says so instead of silently doing nothing. The rhombus
    /// is a band like the ring and the squircle.
    private var bandApplies: Bool {
        switch model.pointer.preset {
        case .dot, .spotlight: false
        case .ring, .squircle, .rhombus: true
        }
    }

    /// A border is drawn only by the banded ring shapes; for the filled dot
    /// and the edge-less spotlight the picker is disabled and says so instead
    /// of pretending to do something.
    private var borderApplies: Bool {
        switch model.pointer.preset {
        case .ring, .squircle, .rhombus: true
        case .dot, .spotlight: false
        }
    }

    private var borderDetail: String? {
        borderApplies
            ? "Solid draws the band filled with one line on the outer edge; dashed turns that line into dashes."
            : "The \(model.pointer.preset.title) style has no border; border style is ignored."
    }

    private var bandDetail: String {
        bandApplies
            ? "Thickness of the band, as a share of size."
            : "The \(model.pointer.preset.title) style has no band; thickness is ignored."
    }

    /// The glow is a strength (0...1); the label reads it as one: off at
    /// zero, full at one, a percentage in between.
    private var glowLabel: String {
        let intensity = model.pointer.glowIntensity
        if intensity == 0 { return "Off" }
        if intensity == PointerStyle.glowRange.upperBound { return "Full" }
        return "\(Int((intensity * 100).rounded())) %"
    }

    private var colourMode: Binding<ColourMode> {
        Binding(
            get: {
                if case .fixed = model.pointer.colorSource { return .fixed }
                return .followInk
            },
            set: { mode in
                switch (mode, model.pointer.colorSource) {
                case (.followInk, _):
                    model.pointer.colorSource = .ink
                case (.fixed, .fixed(let ink)):
                    model.pointer.colorSource = .fixed(ink)
                case (.fixed, _):
                    model.pointer.colorSource = .fixed(.red)
                }
            }
        )
    }

    /// One ink as a round swatch; the chosen one carries an accent ring.
    private func swatch(_ ink: Ink) -> some View {
        Button {
            model.pointer.colorSource = .fixed(ink)
        } label: {
            Circle()
                .fill(Color(cgColor: ink.cgColor()))
                .frame(width: 20, height: 20)
                .overlay(
                    Circle().strokeBorder(Color(nsColor: .separatorColor))
                )
                .overlay {
                    if case .fixed(let chosen) = model.pointer.colorSource, chosen == ink {
                        Circle().strokeBorder(Color(nsColor: .controlAccentColor), lineWidth: 2)
                            .padding(-3)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(ink.displayName) colour")
    }
}


// MARK: - Capture

/// The capture pane on the v3 model (T3/S5): TWO columns laid as ROWS of
/// EQUAL height — the owner's own clause (L4): "falta que los card en 2 col
/// esten bien dibujados porque no estan simetricos". Row 1 is "After a
/// capture" beside "While framing an area"; row 2 is "File" beside
/// "History". The File card keeps its data while `saveToFile` is off —
/// readable but disabled, the note names when they apply (owner pass
/// 2026-12-04, S3) — and the folder row beside the save toggle stands down
/// the same way instead of leaving the screen.
/// The History card is the Settings home the removed History pane left open
/// (L6): thumbnail size, the count the store remembers, Open History through
/// the shell's injected closure, and the two-step Clear — the SAME store the
/// ⌥⇧I panel reads. The capture LIST itself is not rendered here: it stays
/// in the panel (S5). The header chips are the four capture shortcuts read
/// LIVE from the stored bindings — the keycap recorder and the shared chip
/// component are T6's, so T3 ships the read-only live chip.
/// Internal, not private, so the tests pin the copy and drive the bindings
/// through the pane's own constants (the ToolbarPane seam).
struct CapturePane: View {
    @ObservedObject var model: PreferencesModel
    let cardsWidth: CGFloat
    /// The persisted store the History card reads: the ONE store the ⌥⇧I
    /// panel reads, so a Clear here is a Clear there (the R3-001 rule the
    /// old Settings History pane pinned). Tests inject a detached one.
    let store: CaptureHistoryStore
    /// The session history, observed so a capture that lands while the pane
    /// stands open re-renders the count row: every real delivery records
    /// into BOTH the store and the session list (the delivery tail's rule).
    @ObservedObject var history: CaptureHistory
    /// Opens the ⌥⇧I panel, wired by the shell (the app delegate hands the
    /// overlay's toggle in — the pane carries the decision, the overlay
    /// owns the panel). Defaults to nothing the way `onShowGuide` does, so
    /// a detached render still builds.
    let onOpenHistory: () -> Void

    /// The clear's two-step state: the SAME value type the ⌥⇧I panel uses,
    /// so the wording and the steps cannot drift between the surfaces.
    @State private var clearConfirmation = HistoryClearConfirmation()

    /// The refusal the at-least-one rule is showing. A class the pane observes,
    /// not a `@State`: a `@State` write made OUTSIDE a render tree — exactly
    /// what the tests' direct binding drives are — is lost, while a write
    /// into an observed object's published field lands wherever the object
    /// lives, rendered or not.
    final class DeliveryRefusal: ObservableObject {
        @Published var message: String?
    }
    /// Owned by the pane instance, created with it. A Settings body
    /// re-evaluation that has changed the model rebuilds the pane and the
    /// box clears with it — a successful change clears the refusal, which
    /// is the behaviour the toggle flow wants.
    @ObservedObject var refusal: DeliveryRefusal = DeliveryRefusal()

    init(
        model: PreferencesModel,
        cardsWidth: CGFloat,
        store: CaptureHistoryStore = .shared,
        history: CaptureHistory = .shared,
        onOpenHistory: @escaping () -> Void = {}
    ) {
        self.model = model
        self.cardsWidth = cardsWidth
        self.store = store
        self.onOpenHistory = onOpenHistory
        _history = ObservedObject(wrappedValue: history)
        _refusal = ObservedObject(wrappedValue: DeliveryRefusal())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                PaneHeader(
                    title: "Capture",
                    subtitle: "Where captures go, and what framing an area shows while you drag."
                )
                chipRow
            }
            .padding(.horizontal, SettingsMetrics.panePadding)
            .padding(.top, 18)
            .padding(.bottom, 14)

            ScrollView {
                VStack(spacing: SettingsMetrics.cardSpacing) {
                    // The IA's four cards, two rows of two (S5): the Grid
                    // equalises each row to its taller card, so both cards of
                    // a row end on the same line — the owner's symmetry clause.
                    SettingsColumns(
                        width: cardsWidth,
                        left: [AnyView(deliveringCard), AnyView(fileCard)],
                        right: [AnyView(areaCard), AnyView(historyCard)]
                    )
                    // The capture cards' placement: its own card, full width —
                    // the fifth object of this pane, unchanged from its rows.
                    cardPlacementCard
                }
                .padding(.horizontal, SettingsMetrics.panePadding)
                .padding(.bottom, 22)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .toggleStyle(.switch)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: The header chips (S5)

    /// The chips' four actions in display order, with the word each carries.
    /// Pure metadata: the TITLES are read from the LIVE bindings in
    /// `headerChipSpecs` — never stored here, never hardcoded.
    static let headerChipOrder: [(label: String, action: HotkeyAction)] = [
        ("Display", .captureFullDisplay),
        ("App", .captureApp),
        ("Area", .captureArea),
        ("History", .captureHistory),
    ]

    /// The specs the chips render: the label and the binding's
    /// `displayTitle`, read at call time — rebinding an action moves its
    /// chip the moment the model changes.
    static func headerChipSpecs(_ bindings: HotkeyBindings) -> [(label: String, title: String)] {
        headerChipOrder.map { (label: $0.label, title: bindings[$0.action].displayTitle) }
    }

    private var chipRow: some View {
        // The recorder-enabled chip row (T6/S10): the SAME component the
        // feature panes share — each keycap a recorder over the stored
        // binding the Shortcuts pane's row edits.
        ShortcutChipRow(model: model, chips: Self.headerChipOrder)
    }

    // MARK: Row 1, left — after a capture

    /// The refusal's exact wording (S5): turning the LAST delivery off is
    /// refused, and the pane says so instead of leaving the repair to the
    /// model's silent didSet.
    static let deliveryRefusalMessage = "Keep at least one on, or a capture has nowhere to go."

    /// The rule as a pure function. `copy == true` means the Copy row's
    /// toggle asked to turn ITSELF off, `false` the Save row's; the refusal
    /// fires exactly when the OTHER delivery is already off. The model's own
    /// didSets repair a both-off blob regardless; this rule keeps the refusal
    /// visible and the blob untouched.
    static func refusedDeliveryTurnOff(_ preference: CapturePreference, copy: Bool) -> String? {
        let thisOne = copy ? preference.copyToClipboard : preference.saveToFile
        guard thisOne else { return nil }
        let otherOn = copy ? preference.saveToFile : preference.copyToClipboard
        return otherOn ? nil : deliveryRefusalMessage
    }

    /// The Copy row's binding — internal, so the tests drive the very
    /// binding the toggle renders with (the seam `destinationSelection` was).
    var copyToggleBinding: Binding<Bool> {
        Binding(
            get: { model.capture.copyToClipboard },
            set: { on in setDelivery(copy: true, on: on) }
        )
    }

    /// The Save row's binding — internal like the copy one.
    var saveToggleBinding: Binding<Bool> {
        Binding(
            get: { model.capture.saveToFile },
            set: { on in setDelivery(copy: false, on: on) }
        )
    }

    /// Both delivery toggles come through here: turning off the last
    /// delivery is refused and shown; turning the save ON onto an unusable
    /// folder prefills the folder a fresh install really writes into (S6 —
    /// the exact rule the removed destination picker's setter carried); any
    /// accepted change clears the refusal.
    private func setDelivery(copy: Bool, on: Bool) {
        refusal.message = nil
        if !on {
            if let message = Self.refusedDeliveryTurnOff(model.capture, copy: copy) {
                refusal.message = message
                return
            }
        }
        if copy {
            model.capture.copyToClipboard = on
        } else {
            if on, !model.capture.isUsableFolder {
                model.capture.folder = CapturePreference.defaultDestinationFolder
            }
            model.capture.saveToFile = on
        }
    }

    private var deliveringCard: some View {
        SettingsCard(title: "After a capture", symbol: "tray.full") {
            SettingRow(
                title: "Copy to clipboard",
                detail: "Copies the capture onto the pasteboard, wherever it is saved.",
                content: Toggle("", isOn: copyToggleBinding)
                    .labelsHidden()
            )
            SettingRow(
                title: "Save a file",
                detail: "Writes the capture into the folder below, in the chosen format.",
                content: Toggle("", isOn: saveToggleBinding)
                    .labelsHidden()
            )
            // Owner pass 2026-12-04, S3: the folder stays with the File
            // card's data — visible and disabled where it cannot apply — so
            // turning the save off does not take the destination off the
            // screen. No value changes: the row simply stands down.
            SettingRow(
                title: "Folder",
                detail: model.capture.folder,
                content: Button("Choose…") { chooseFolder() }
            )
            .disabled(!model.capture.saveToFile)
            if let message = refusal.message {
                RefusalNote(text: message)
            }
            Text("One delivery is always on: a capture always has somewhere to go.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: Row 1, right — while framing an area

    /// Area drag chrome (S1/S2), exactly the rows the old Area drag card
    /// carried: the magnifier and the dotted edge guides, both ON by
    /// default. View chrome only: they never appear in the capture.
    private var areaCard: some View {
        SettingsCard(title: "While framing an area", symbol: "plus.magnifyingglass") {
            SettingRow(
                title: "Loupe",
                detail: "A magnifier floats beside the pointer, showing the exact pixel you would capture.",
                content: Toggle("", isOn: $model.capture.showAreaLoupe)
                    .labelsHidden()
            )
            SettingRow(
                title: "Edge guides",
                detail: "Dotted lines run from the selection's edges out to the display's edges.",
                content: Toggle("", isOn: $model.capture.showAreaGuides)
                    .labelsHidden()
            )
            Text(Self.areaCardCaption)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: Row 2, left — file

    /// The save note's exact wording (owner pass 2026-12-04, S3, pinned): the
    /// one line beside the disabled data that says when they apply.
    static let fileSaveNote = "Format, name and size apply when Save a file is on."

    /// The Area card's caption (T7/S11): the one fact neither row's detail
    /// carries. Pinned by ``CopyPassCaptionTests``.
    static let areaCardCaption =
        "Both are view chrome while you frame a capture; they never appear in the saved image."

    /// Format, the name template with its saved-name preview, and the save
    /// size — and they stay ON the screen while the capture is not saved
    /// to a file (owner pass 2026-12-04, S3): the rows stand down — readable
    /// but disabled — and the note says when they apply. No stored value is
    /// touched: nothing resets, the save simply does not apply.
    private var fileCard: some View {
        SettingsCard(title: "File", symbol: "doc.text") {
            Group {
                // S19 (owner pass round four): the owner's File card marked
                // empty boxes beside the detail text — each control here is
                // too wide for the space beside a two-column card's copy
                // (the compact picker still leaves a dead band the owner
                // marked at 64 pt, the fields sit at 160/140 pt), so all
                // four controls move below their rows on the full width.
                SettingStackedRow(
                    title: "Format",
                    detail: "PNG is lossless, JPEG is smaller. The clipboard always carries PNG and TIFF.",
                    content: Picker("", selection: $model.capture.format) {
                        ForEach(CaptureFormat.allCases, id: \.self) { format in
                            Text(format.title).tag(format)
                        }
                    }
                    .labelsHidden()
                    .pickerCompactWidth()
                )
                SettingStackedRow(
                    title: "Name template",
                    detail: Self.templateRowDetail,
                    content: TextField("", text: $model.capture.fileNameTemplate)
                )
                Text(Self.templateRuleCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                FileNameChain(
                    source: Self.fileNameSource(fileNameTemplate: model.capture.fileNameTemplate),
                    name: exampleName
                )
                if Self.templateCanBeRefused(model.capture.fileNameTemplate) {
                    Text(Self.tokenFallbackHint)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                SettingStackedRow(
                    title: "Size",
                    detail: "Shrinks a Retina capture when written — logical size or a width limit; never upscales.",
                    content: Picker("", selection: $model.capture.downscaleMode) {
                        ForEach(CaptureDownscale.Mode.allCases, id: \.self) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .pickerCompactWidth()
                )
                if model.capture.downscaleMode == .maxWidth {
                    SettingStackedRow(
                        title: "Max width",
                        detail: "Wider captures are scaled down to this many pixels; narrower ones are left alone.",
                        content: TextField("", value: $model.capture.maxSaveWidth, format: .number)
                    )
                }
            }
            .disabled(!model.capture.saveToFile)
            if !model.capture.saveToFile {
                Text(Self.fileSaveNote)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Row 2, right — history

    /// The count's line, pinned by the tests (S5): how many captures the
    /// store remembers, singular for one.
    static func rememberedCapturesLabel(count: Int) -> String {
        "\(count) \(count == 1 ? "capture" : "captures") remembered"
    }

    /// The Open History button's title, a constant so the tests pin it (the
    /// ToolbarPane seam).
    static let openHistoryButtonTitle = "Open History"

    /// The card's Open History — the one line the button's action runs, and
    /// the seam the tests drive: the shell's closure fires exactly once per
    /// press, and the overlay owns what opens.
    func openHistoryAction() {
        onOpenHistory()
    }

    /// The card's Clear decision — the same two steps (first arms, second
    /// clears) through the SAME value type the ⌥⇧I panel runs, taken on the
    /// store the card reads. Non-mutating in self and inout in the
    /// confirmation, so the rendered button and the tests drive the ONE rule:
    /// the tests hand a confirmation of their own and check the store.
    func tapClear(_ confirmation: inout HistoryClearConfirmation) -> Bool {
        let confirmed = confirmation.tap(count: store.entries.count)
        if confirmed {
            store.clear()
        }
        return confirmed
    }

    /// The Settings home the removed History pane left open (L6): the
    /// thumbnail size B1 governed, the count the on-disk store remembers,
    /// the panel itself through Open History, and the two-step Clear on the
    /// SAME store — a Clear here is a Clear at ⌥⇧I. The capture list is NOT
    /// rendered here: it stays in the panel.
    private var historyCard: some View {
        SettingsCard(title: "History", symbol: "clock.arrow.circlepath") {
            // S19: the 130+46+8 = 184 pt slider stack moves below its long
            // detail; the slider fills the card, the value at the far right.
            SettingStackedRow(
                title: "Thumbnail size",
                detail: "How wide each capture is in the history grid. Bigger previews mean fewer per row.",
                content: HStack(spacing: 8) {
                    SteppedSlider(value: $model.history.thumbnailSize, steps: HistoryPreference.thumbnailSizeSteps)
                    Text("\(Int(model.history.thumbnailSize)) pt")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 46, alignment: .trailing)
                }
            )
            SettingRow(
                title: "Remembered captures",
                content: Text(verbatim: Self.rememberedCapturesLabel(count: store.entries.count))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            )
            SettingRow(
                title: "Open History",
                detail: "The capture list lives in the history panel — the same list this counts.",
                content: Button(Self.openHistoryButtonTitle) { openHistoryAction() }
            )
            SettingRow(
                title: "Clear the history",
                detail: "Removes every remembered capture, from this session and every earlier one.",
                content: Button(
                    HistoryClearConfirmation.title(
                        armed: clearConfirmation.isArmed,
                        count: store.entries.count
                    )
                ) {
                    var confirmation = clearConfirmation
                    _ = tapClear(&confirmation)
                    clearConfirmation = confirmation
                }
                .foregroundStyle(clearConfirmation.isArmed ? Color.red : Color.accentColor)
                .disabled(store.entries.isEmpty)
                .help(
                    clearConfirmation.isArmed
                        ? "Click again to delete every capture"
                        : "Clear the whole history"
                )
            )
            Text("The history lives on disk and survives quitting Stare; the clipboard and the saved files are never touched by a clear.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        // A walk away drops the armed confirmation, the same rule the old
        // pane and the panel keep.
        .onDisappear { clearConfirmation.disarm() }
    }

    // MARK: The capture cards' placement (S1–S5 of the card IA)

    /// The capture card's placement (S1-S3, S5): the corner the stack hangs
    /// from, the display it first appears on (chosen by UUID, shown by
    /// name) and what — if anything — it follows. One card, three rows; each
    /// write is the model's own persist. The card is unchanged from its old
    /// rows — full width beneath the paired cards, its own object.
    private var cardPlacementCard: some View {
        SettingsCard(title: "Card placement", symbol: "rectangle.stack") {
            SettingRow(
                title: "Corner",
                detail: "Where the stack hangs: it moves with the edge as one.",
                content: Picker("", selection: cornerSelection) {
                    ForEach(CardCorner.allCases, id: \.self) { corner in
                        Text(corner.title).tag(corner)
                    }
                }
                .labelsHidden()
                .pickerCompactWidth()
            )
            SettingRow(
                title: "Display",
                detail: "Remembered by its internal identifier; a rename or reconnect keeps the pick.",
                content: Picker("", selection: displaySelection) {
                    Text("Main display").tag("main")
                    Text("The capture's display").tag("captured")
                    ForEach(attachedDisplayOptions, id: \.uuid) { option in
                        Text(option.name).tag(option.uuid)
                    }
                    // A chosen display that is NOT attached keeps its tag, so
                    // it is still one honest selection the picker can show
                    // while the fallback legend below says what really holds.
                    if case .chosen(let missing) = model.card.display,
                       !attachedDisplayOptions.contains(where: { $0.uuid == missing }) {
                        Text("A display that is not attached").tag(missing)
                    }
                }
                .labelsHidden()
                .pickerCompactWidth()
            )
            if case .missing = model.card.displayRowState(in: attachedDisplayOptions) {
                Text(
                    "The chosen display is not attached; the stack falls back to the Mac's own main "
                        + "display until it reconnects."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            SettingRow(
                title: "Follow",
                detail: "Optional: it follows the focused app's display or the one under the pointer, keeping order and corner.",
                content: Picker("", selection: followSelection) {
                    ForEach(CardFollow.allCases, id: \.self) { follow in
                        Text(follow.title).tag(follow)
                    }
                }
                .labelsHidden()
                // The items carry display NAMES (data): the picker hugs to
                // its own box, but never past the bound the row always gave
                // it — a wildly long monitor name squeezes to the cap.
                .pickerCompactWidth(cap: 180)
            )
        }
    }

    /// The attached displays as the row lists them: UUID for the picker's
    /// tag, name for the menu item — never stored by name (S2).
    private var attachedDisplayOptions: [CardDisplayOption] {
        CaptureCardController.attachedDisplayOptions()
    }

    /// The corner row's binding into the placement mirror.
    private var cornerSelection: Binding<CardCorner> {
        Binding(get: { model.card.corner }, set: { model.card.corner = $0 })
    }

    /// The follow row's binding into the placement mirror.
    private var followSelection: Binding<CardFollow> {
        Binding(get: { model.card.follow }, set: { model.card.follow = $0 })
    }

    /// The display row's selection as plain strings; a tag no menu item
    /// carries still reads back through the getter, so a stored UUID for a
    /// missing display never disappears from the picker.
    private var displaySelection: Binding<String> {
        Binding(
            get: {
                switch model.card.display {
                case .main: "main"
                case .captured: "captured"
                case .chosen(let uuid): uuid
                }
            },
            set: { value in
                switch value {
                case "main": model.card.display = .main
                case "captured": model.card.display = .captured
                case let uuid: model.card.display = .chosen(uuid: uuid)
                }
            }
        )
    }

    // MARK: The file-name card's copy (T1/S3, pinned by CaptureFileNameCardTests)

    /// The template row's detail, cut from the old four-block prose to what a
    /// user needs before typing: the tokens, the safe characters and the
    /// extension rule (S12 round two: ONE short line at the owner's wide
    /// Settings width; the token list stays complete — where a wrap remains
    /// at a narrower column, it is a real wrap, not padding). The {app}/
    /// {display} refusal lives in `tokenFallbackHint`.
    static let templateRowDetail = """
    Tokens: {date} · {time} · {app} · {display}, plus letters, numbers, \
    hyphen, underscore and dot. The extension is added automatically.
    """

    /// The fallback rule: with the prefix row gone — the template supersedes
    /// it — the caption names the stored prefix, the value that keeps
    /// working when the template is cleared.
    static let templateRuleCaption = """
    Templates apply to folder saves. While a template is set it builds the \
    whole file name.
    """

    /// The {app}/{display} refusal, under the chain, where the user sees the
    /// name fall back — shown only when the typed template uses one of the
    /// two tokens.
    static let tokenFallbackHint = """
    {app} and {display} come from the capture itself; when they aren't \
    known, as in this preview, the name falls back to the prefix.
    """

    /// Which control governs the name for the given template state.
    static func fileNameSource(fileNameTemplate: String) -> FileNameSource {
        FileNameSource.source(fileNameTemplate: fileNameTemplate)
    }

    /// Whether the template can be refused at save time: only `{app}` and
    /// `{display}` can — their values need a capture taken, which neither the
    /// preview nor an editor save has — so the fallback hint shows exactly
    /// when the typed template uses one of them. An unknown token or an
    /// unsafe character cannot be stored at all (the field keeps only what
    /// it can honour — `sanitisedTemplate`), so "anything else isn't kept"
    /// in the detail is the whole of that fact.
    static func templateCanBeRefused(_ template: String) -> Bool {
        template.contains("{app}") || template.contains("{display}")
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = URL(fileURLWithPath: (model.capture.folder as NSString).expandingTildeInPath, isDirectory: true)
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            model.capture.folder = url.path
        }
    }

    /// One sample name at a fixed instant, so the chain does not tick every
    /// second with the clock — produced by the same call with the same
    /// inputs the editor's save panel uses
    /// (`CaptureEditorCanvas.savePanelFileName`): no app, no display,
    /// because neither can be known before a capture is taken. An `{app}` or
    /// `{display}` template therefore previews the fallback the save really
    /// writes, never a name no path can produce.
    private var exampleName: String {
        var components = DateComponents()
        components.year = 2026
        components.month = 11
        components.day = 21
        components.hour = 14
        components.minute = 5
        components.second = 33
        let sample = Calendar.current.date(from: components) ?? Date()
        return CaptureEditorCanvas.savePanelFileName(preference: model.capture, at: sample)
    }
}
// MARK: - Backdrop

/// The Backdrop pane (T4/S6): a PINNED live preview of the production
/// backdrop renderer — `CaptureBackdrop.composed`, the compose `CaptureFile`
/// writes into every saved file — with the saved looks (presets) as chips
/// beside it; below, a Background card (a segmented control of the five kinds
/// and a swatch grid of THAT kind's samples) beside a Frame card (Padding,
/// Corner radius, Inset and ONE Shadow slider, where 0 means off), the two
/// columns of one row stretched to the same height (S5's rule).
///
/// Everything below binds the stored default the editor's background tool
/// seeds from — the same fields the old card's nine controls wrote — moved,
/// never dropped (S12): the flat 44-item picker became the kind's own grid,
/// the Padding/Inset/Radius fields became px sliders, the Shadow switch and
/// its strength slider became the one Shadow slider, and the wallpapers
/// Manage… menu became the wallpaper grid's own Add… tile with a Remove
/// context menu; the presets Manage… menu became the chips (click applies,
/// the context menu removes), still the ONE list both surfaces read.
/// Internal, not private, so the tests read the pane's own seams and pinned
/// strings — the pattern `CapturePane` pinned first.
struct BackdropPane: View {
    @ObservedObject var model: PreferencesModel
    let cardsWidth: CGFloat

    /// The presets' name on the stage, pinned by the strings the tests read
    /// (T1/S2) — the pool card's pattern: the row exists by these constants
    /// rendering, and "one list for both surfaces" is the sentence a person
    /// reads about it. A chip applies the saved look; its context menu
    /// removes it from the one list.
    static let presetsRowTitle = "Presets"
    static let presetsRowDetail =
        "The saved presets the editor's panel lists — one list both surfaces read. Removing one here drops it from the editor's next opening."

    /// The pane's note, verbatim (S6, reworded by the owner's L8 in
    /// backdrop-ratio): the backdrop reaches saved files AND is the look the
    /// editor's background panel opens with, which is why the pane stays
    /// editable whatever the delivery; the capture's own copy to the
    /// clipboard is still the plain capture.
    static let savesNote = "Applies to saved files and to the background the editor starts with. A copy to the clipboard stays the plain capture."

    /// The kind segments: None, Gradient, Wallpaper, Colour — the editor
    /// panel's order. The Blurred segment is gone (background-tool S1): the
    /// capture itself is the Wallpaper grid's first tile, and the Blur row
    /// blurs it or a wallpaper.
    static let backgroundKinds: [CaptureBackdropBackground.Kind] = [
        .none, .gradient, .wallpaper, .plainColour,
    ]

    /// The segment a stored background shows under: the capture lives in
    /// the Wallpaper grid, and a retired Blurred value reads as it too.
    static func segment(for kind: CaptureBackdropBackground.Kind) -> CaptureBackdropBackground.Kind {
        switch kind {
        case .capture, .blurred: return .wallpaper
        default: return kind
        }
    }

    /// The segment's word for a kind. One spelling for both surfaces — the
    /// words the pane and the editor's panel share (the panel's own grid
    /// titles differ where its categories fold, and that is the panel's own
    /// copy pass, not this default's).
    static func kindTitle(for kind: CaptureBackdropBackground.Kind) -> String {
        switch kind {
        case .none: return "None"
        case .gradient: return "Gradient"
        case .blurred: return "Blurred"
        case .plainColour: return "Colour"
        case .wallpaper: return "Wallpaper"
        case .capture: return "This capture"
        }
    }

    /// The library samples a kind's grid draws, straight from the shared
    /// library — the SAME list the renderer paints and the editor's panel
    /// grid reads (20 gradients, 3 blurs, 20 colours). `none` and `wallpaper`
    /// carry none: the wallpapers are the person's own images.
    static func samples(for kind: CaptureBackdropBackground.Kind) -> [CaptureBackdropLibrary.Fill] {
        CaptureBackdropLibrary.fills(for: kind)
    }

    /// The stand-in capture the preview composes around and the Blurred
    /// row's swatches blur: the pane has no capture of its own, so it draws
    /// one that reads as one — a light page with a window and its own
    /// content bars, pure CoreGraphics, deterministic byte for byte. The
    /// draw cannot fail at these fixed dimensions; if a context ever
    /// refused anyway, the fallback is ONE plain light pixel — the smallest
    /// honest picture, never a blank stage.
    static let sampleCapture: CGImage = {
        func singlePixel() -> CGImage {
            let context = CGContext(
                data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )!
            context.setFillColor(CGColor(red: 0.9, green: 0.9, blue: 0.9, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
            return context.makeImage()!
        }
        let width = 480
        let height = 320
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return singlePixel() }

        // The page the capture is of: a light desktop with one window.
        context.setFillColor(CGColor(red: 0.90, green: 0.91, blue: 0.93, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let window = CGRect(x: 62, y: 42, width: 356, height: 236)
        let windowPath = CGPath(
            roundedRect: window, cornerWidth: 10, cornerHeight: 10, transform: nil)
        context.addPath(windowPath)
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fillPath()
        context.setStrokeColor(CGColor(red: 0.75, green: 0.76, blue: 0.80, alpha: 1))
        context.setLineWidth(1)
        context.addPath(windowPath)
        context.strokePath()

        // The window's title strip and its traffic lights.
        let header = CGRect(x: window.minX, y: window.maxY - 38, width: window.width, height: 38)
        let headerPath = CGPath(
            roundedRect: header, cornerWidth: 10, cornerHeight: 10, transform: nil)
        context.addPath(headerPath)
        context.setFillColor(CGColor(red: 0.95, green: 0.95, blue: 0.96, alpha: 1))
        context.fillPath()
        let lightY = header.midY - 2
        let lightColors: [CGColor] = [
            CGColor(red: 1, green: 0.37, blue: 0.34, alpha: 1),
            CGColor(red: 1, green: 0.75, blue: 0.20, alpha: 1),
            CGColor(red: 0.33, green: 0.86, blue: 0.30, alpha: 1),
        ]
        for (index, colour) in lightColors.enumerated() {
            context.setFillColor(colour)
            context.fillEllipse(in: CGRect(
                x: window.minX + 18 + CGFloat(index) * 18 - 5,
                y: lightY - 5, width: 10, height: 10))
        }

        // The window's own content: three rounded bars, the picture a
        // capture is honest about, never text that cannot be delivered in
        // every typeface this machine ships.
        let bars: [CGRect] = [
            CGRect(x: window.minX + 22, y: window.maxY - 78, width: 264, height: 20),
            CGRect(x: window.minX + 22, y: window.maxY - 120, width: 196, height: 20),
            CGRect(x: window.minX + 22, y: window.maxY - 162, width: 142, height: 20),
        ]
        let barColors: [CGColor] = [
            CGColor(red: 0.16, green: 0.52, blue: 0.94, alpha: 1),
            CGColor(red: 0.20, green: 0.72, blue: 0.38, alpha: 1),
            CGColor(red: 1, green: 0.55, blue: 0.16, alpha: 1),
        ]
        for (bar, colour) in zip(bars, barColors) {
            context.setFillColor(colour)
            context.addPath(CGPath(
                roundedRect: bar, cornerWidth: 5, cornerHeight: 5, transform: nil))
            context.fillPath()
        }
        return context.makeImage() ?? singlePixel()
    }()

    var body: some View {
        StageSettingsPane(
            title: "Backdrop",
            subtitle: "The picture behind a saved capture."
        ) {
            backdropStage
        } cards: {
            // S6's layout rule, S5's own: Background beside Frame in one row
            // of columns whose heights stretch to the taller card. At the
            // narrow widths the columns fold to a single stack, the way
            // every two-column pane does.
            SettingsColumns(
                width: cardsWidth,
                left: [AnyView(backgroundCard)],
                right: [AnyView(frameCard)]
            )
        }
    }

    // MARK: The pinned stage

    /// The stage (S6): the note verbatim above a preview of what a save
    /// would carry — `CaptureBackdrop.composed` at the stored look, or the
    /// capture as it is when the look composes nothing — with the layout
    /// controls and the presets in a column beside it (backdrop-ratio S5:
    /// the right side used to be an empty `.infinity` band beside the chips).
    private var backdropStage: some View {
        SettingsStage(
            label: "Live preview",
            note: BackdropPane.savesNote
        ) {
            HStack(alignment: .top, spacing: 18) {
                previewBox
                stageColumn
            }
        }
    }

    /// The preview's slot and box (backdrop-ratio S5): the slot is the same
    /// size whatever the look, so the stage never moves; the box inside it
    /// has the ratio's shape, so a padding or inset change shrinks the
    /// capture inside a frame that holds still instead of resizing it. The
    /// composed image already has the ratio's shape (T1's layout), so fitting
    /// it fills the box exactly.
    private var previewBox: some View {
        let box = Self.previewBoxSize(for: model.capture, capture: Self.sampleCapture)
        return Image(decorative: previewImage, scale: 1)
            .resizable()
            .scaledToFit()
            .frame(width: box.width, height: box.height)
            .accessibilityLabel("Preview of the backdrop a saved capture would carry")
            .frame(width: Self.previewMaxWidth, height: Self.previewMaxHeight)
    }

    /// The preview slot's caps: inside the stage's own height limit, and
    /// narrow enough that the column beside it keeps its fixed width at the
    /// two-column fold.
    static let previewMaxWidth: CGFloat = 340
    static let previewMaxHeight: CGFloat = 220
    /// The stage column's fixed width — wide enough for the preset chips to
    /// flow two or three to a line, never a band that stretches with the
    /// window.
    static let stageColumnWidth: CGFloat = 220

    /// The preview box for a look: the ratio's shape (Auto: the sample's own,
    /// held in the model's limit) at the largest size the slot allows. Only
    /// the ratio enters — padding, inset and shadow change what the box
    /// shows, never its size (S5: no jumps between edits).
    static func previewBoxSize(for preference: CapturePreference, capture: CGImage) -> CGSize {
        let aspect = preference.backdropRatio.aspect(
            for: CGSize(width: capture.width, height: capture.height)
        )
        guard aspect > 0 else { return CGSize(width: previewMaxHeight, height: previewMaxHeight) }
        if previewMaxWidth / aspect <= previewMaxHeight {
            return CGSize(width: previewMaxWidth, height: previewMaxWidth / aspect)
        }
        return CGSize(width: previewMaxHeight * aspect, height: previewMaxHeight)
    }

    /// The column beside the preview: the canvas's Ratio and Alignment — the
    /// two dials that change the frame's shape, so they sit next to the
    /// picture they shape — then the presets.
    private var stageColumn: some View {
        VStack(alignment: .leading, spacing: 12) {
            stageRow("Ratio") {
                BackdropRatioPicker(selection: ratioBinding)
                    .fixedSize()
            }
            stageRow("Alignment") {
                BackdropAlignmentGrid(selection: alignmentBinding)
            }
            presetChips
        }
        .frame(width: Self.stageColumnWidth, alignment: .topLeading)
    }

    private func stageRow<Control: View>(
        _ title: String, @ViewBuilder control: () -> Control
    ) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 68, alignment: .leading)
                .padding(.top, 3)
            control()
        }
    }

    /// Whatever a save would write with the stored look: the production
    /// composition, or the plain capture when the look composes nothing —
    /// the same images each delivery path produces (S12: values apply
    /// live, and the preview answers live with them).
    private var previewImage: CGImage {
        Self.previewImage(for: model.capture, capture: Self.sampleCapture) ?? Self.sampleCapture
    }

    /// The saved looks beside the preview (background-tool S8): the same
    /// presets bar the editor's panel draws — a dropdown that selects and
    /// shows the selected look, with `+`, rename and delete beside it —
    /// over the ONE list both surfaces read (T1/S2).
    @ViewBuilder
    private var presetChips: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(BackdropPane.presetsRowTitle.uppercased())
                .font(.system(size: 10, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(.secondary)
            BackdropPresetsBar(
                presets: model.capture.backdropPresets,
                current: model.capture.backdropStyle,
                onApply: { index in apply(model.capture.backdropPresets[index]) },
                onCreate: { name in saveCurrentPreset(named: name) },
                onRename: { index, name in renamePreset(at: index, to: name) },
                onDelete: { index in removePreset(at: index) }
            )
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .explicitAccessibility(label: BackdropPane.presetsRowTitle, hint: BackdropPane.presetsRowDetail)
    }

    // MARK: The Background card

    /// The five kinds as a segmented control, and beneath it a swatch grid
    /// of THAT kind's samples — the person's own wallpapers with an Add…
    /// tile for the wallpaper kind — replacing the flat 44-item picker (S6).
    @ViewBuilder
    private var backgroundCard: some View {
        SettingsCard(title: "Background", symbol: "paintpalette") {
            // backdrop-ratio S7: the kinds at the regular size, the one a
            // person reads without leaning in (the mini size read as fine
            // print), filling the card's width. A segmented control never
            // draws narrower than its labels, and how wide those labels draw
            // depends on the screen: at the two-column fold (~325 pt of
            // interior at 720 cards) the regular five-way control is wider
            // than the card on every screen, and even the small one is on a
            // 1x display — the last segment then bled across the seam into
            // the Frame card. So the control takes the largest size that
            // really fits where it is drawn, measured by the layout itself,
            // and falls back to the mini size only when nothing larger fits.
            ViewThatFits(in: .horizontal) {
                kindPicker.controlSize(.regular)
                kindPicker.controlSize(.small)
                kindPicker.controlSize(.mini)
            }
            .frame(maxWidth: .infinity)
            switch kindSelection.wrappedValue {
            case .none:
                Text("The capture as it is.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            case .wallpaper:
                wallpaperGrid
            default:
                swatchGrid(kind: kindSelection.wrappedValue)
            }
            // background-tool S2: the blur of the capture or a wallpaper, in
            // the retired switch's place; drawn for every kind so the card
            // never jumps, enabled only where a blur changes something.
            BackdropBlurControls(
                title: "Blur",
                blur: $model.capture.backdropBlur,
                isEnabled: model.capture.backdropBackground.takesBlur
            )
        }
    }

    /// The five kinds as one segmented picker, sized by the caller.
    private var kindPicker: some View {
        Picker("", selection: kindSelection) {
            ForEach(Self.backgroundKinds, id: \.self) { kind in
                Text(Self.kindTitle(for: kind)).tag(kind)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }

    /// Which kind the segment shows. The stored look decides when the person
    /// has not clicked yet; a click chooses which grid IS shown and stays a
    /// display decision until a swatch is picked — picking the Wallpaper
    /// segment with an empty list must not write a wallpaper nobody chose,
    /// and the Add… tile under the same segment is how the list grows.
    private var kindSelection: Binding<CaptureBackdropBackground.Kind> {
        Binding(
            get: { selectedKind ?? Self.segment(for: model.capture.backdropBackground.kind) },
            set: { selectedKind = $0 }
        )
    }
    @State private var selectedKind: CaptureBackdropBackground.Kind?

    /// One kind's swatches in the editor panel's own grid idiom — the SAME
    /// `SampleSwatch` surface, the system's accent ring on the stored look.
    /// The cells are a FIXED size (backdrop-ratio S7): flexible columns
    /// stretched three blurred samples into tiles a third of the card wide
    /// and squeezed twenty colours into slivers. An adaptive column of one
    /// fixed width fits as many as the card holds and leaves the rest of the
    /// line empty, the way a palette reads.
    private func swatchGrid(kind: CaptureBackdropBackground.Kind) -> some View {
        let fills = Self.samples(for: kind)
        return fixedCellGrid {
            ForEach(Array(fills.enumerated()), id: \.offset) { index, fill in
                swatchButton(fill, index: index, kind: kind, total: fills.count)
            }
            // background-tool S4: the person's own colour after the library's.
            if kind == .plainColour {
                BackdropCustomColourTile(
                    current: model.capture.backdropBackground.customColour,
                    size: Self.swatchCell
                ) { rgb in
                    model.capture.backdropBackground = .customColour(rgb)
                }
            }
        }
    }

    /// The swatch grids' one cell size and gap, shared by the samples and the
    /// wallpapers so both kinds read as the same palette.
    static let swatchCell: CGFloat = 28
    static let swatchSpacing: CGFloat = 6

    private func fixedCellGrid<Cells: View>(@ViewBuilder cells: () -> Cells) -> some View {
        LazyVGrid(
            columns: [
                GridItem(
                    .adaptive(minimum: Self.swatchCell, maximum: Self.swatchCell),
                    spacing: Self.swatchSpacing,
                    alignment: .leading
                ),
            ],
            alignment: .leading,
            spacing: Self.swatchSpacing,
            content: cells
        )
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func swatchButton(
        _ fill: CaptureBackdropLibrary.Fill,
        index: Int,
        kind: CaptureBackdropBackground.Kind,
        total: Int
    ) -> some View {
        let selected = model.capture.backdropBackground
            == CaptureBackdropBackground(kind: kind, index: index)
        let label = EditorAccessibility.swatchLabel(kind: kind, index: index, total: total)
        return Button {
            model.capture.backdropBackground = CaptureBackdropBackground(kind: kind, index: index)
        } label: {
            SampleSwatch(fill: fill, capture: Self.sampleCapture)
                .frame(width: Self.swatchCell, height: Self.swatchCell)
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

    /// The person's wallpapers: a thumbnail each, then the editor panel's own
    /// dashed Add… tile, and a Remove in the context menu so every value
    /// today's Manage… menu carried stays reachable (S12).
    private var wallpaperGrid: some View {
        fixedCellGrid {
            // background-tool S1: the capture itself is the first wallpaper.
            captureWallpaperButton
            ForEach(Array(model.capture.backdropWallpapers.enumerated()), id: \.offset) {
                _, path in
                wallpaperButton(path)
            }
            addWallpaperButton
        }
    }

    private var captureWallpaperButton: some View {
        let capture = CaptureBackdropBackground(kind: .capture)
        let selected = model.capture.backdropBackground == capture
        return Button {
            model.capture.backdropBackground = capture
        } label: {
            Image(decorative: Self.sampleCapture, scale: 1)
                .resizable()
                .scaledToFill()
                .frame(width: Self.swatchCell, height: Self.swatchCell)
                .clipShape(RoundedRectangle(cornerRadius: 5))
                .overlay(
                    RoundedRectangle(cornerRadius: 5)
                        .strokeBorder(selected ? Color.accentColor : Color.clear, lineWidth: selected ? 2 : 0)
                )
        }
        .buttonStyle(.plain)
        .help(Text(verbatim: capture.displayName))
        .explicitAccessibility(label: capture.displayName, hint: nil)
    }

    private func wallpaperButton(_ path: String) -> some View {
        let selected = model.capture.backdropBackground
            == CaptureBackdropBackground(kind: .wallpaper, path: path)
        return Button {
            model.capture.backdropBackground = CaptureBackdropBackground(kind: .wallpaper, path: path)
        } label: {
            wallpaperThumbnail(path)
                .frame(width: Self.swatchCell, height: Self.swatchCell)
                .clipShape(RoundedRectangle(cornerRadius: 5))
                .overlay(
                    RoundedRectangle(cornerRadius: 5)
                        .strokeBorder(selected ? Color.accentColor : Color.clear, lineWidth: selected ? 2 : 0)
                )
        }
        .buttonStyle(.plain)
        .help((path as NSString).lastPathComponent)
        .contextMenu {
            Button("Remove \((path as NSString).lastPathComponent)") {
                removeWallpaper(path)
            }
        }
    }

    @ViewBuilder
    private func wallpaperThumbnail(_ path: String) -> some View {
        if let image = CaptureBackdropImage.load(path: path) {
            Image(decorative: image, scale: 1)
                .resizable()
                .scaledToFill()
        } else {
            RoundedRectangle(cornerRadius: 5)
                .fill(Color.secondary.opacity(0.2))
        }
    }

    private var addWallpaperButton: some View {
        Button {
            addBackdropWallpaper()
        } label: {
            RoundedRectangle(cornerRadius: 5)
                .strokeBorder(
                    Color.secondary.opacity(0.6),
                    style: StrokeStyle(lineWidth: 1, dash: [3, 2])
                )
                .overlay(Image(systemName: "plus").font(.system(size: 11)).foregroundStyle(.secondary))
                .frame(width: Self.swatchCell, height: Self.swatchCell)
                .contentShape(RoundedRectangle(cornerRadius: 5))
        }
        .buttonStyle(.plain)
        .help("Add a wallpaper")
        .explicitAccessibility(label: "Add…", hint: nil)
    }

    // MARK: The Frame card

    /// Padding, Corner radius, Inset and ONE Shadow slider where 0 means off
    /// (S6) — today's separate shadow controls are folded into it: the
    /// slider's 0 writes the switch off, anything above it writes the switch
    /// on with that strength.
    private var frameCard: some View {
        SettingsCard(title: "Frame", symbol: "rectangle.inset.filled") {
            // S19 (owner pass round four): four rows whose control is wide
            // — 130 pt of slider + 54 pt of value = 192 pt inside a ~335 pt
            // two-column interior, the copy left ~114 pt beside an empty
            // band. Each control moves BELOW its title and detail on the
            // full card width; the slider fills, the value rides the far
            // right (`pxSlider` / `strengthSlider`).
            SettingStackedRow(
                title: "Padding",
                detail: "A margin around the capture, in pixels. 0 keeps the capture as is.",
                content: pxSlider(paddingBinding, steps: CaptureBackdrop.paddingSteps)
            )
            SettingStackedRow(
                title: "Corner radius",
                detail: "Rounds the capture's corners. 0 keeps them square.",
                content: pxSlider(cornerRadiusBinding, steps: CaptureBackdrop.cornerRadiusSteps)
            )
            SettingStackedRow(
                title: "Inset",
                detail: "Extra room between the capture and the frame's edge, on all four sides — the inner frame's thickness.",
                content: pxSlider(insetBinding, steps: CaptureBackdrop.insetSteps)
            )
            SettingStackedRow(
                title: "Shadow",
                detail: "Draws a soft shadow behind the capture. 0 turns it off; 100% is the strength the look always drew.",
                content: strengthSlider(shadowBinding)
            )
        }
    }

    /// The frame card's px slider, S19-stacked: no fixed 130-pt frame — the
    /// slider fills the card's width and the value label rides the far
    /// right (SettingStackedRow's full-width control band).
    private func pxSlider(_ binding: Binding<Double>, steps: SliderSteps) -> some View {
        HStack(spacing: 8) {
            SteppedSlider(value: binding, steps: steps)
            Text("\(Int(binding.wrappedValue.rounded())) px")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 54, alignment: .trailing)
        }
    }

    /// The one Shadow slider's stacked idiom, same rule as `pxSlider`.
    private func strengthSlider(_ binding: Binding<Double>) -> some View {
        HStack(spacing: 8) {
            SteppedSlider(value: binding, steps: CaptureBackdrop.shadowStrengthSteps)
            Text("\(Int((binding.wrappedValue * 100).rounded())) %")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 54, alignment: .trailing)
        }
    }

    /// The three px dials, in the Double a slider speaks and back into the
    /// Int the preference stores — the whole-number round the editor's dials
    /// carry, and the clamp the stored fields enforce again.
    private func pxRound(_ value: Double) -> Int { Int(value.rounded()) }

    var paddingBinding: Binding<Double> {
        Binding(
            get: { Double(model.capture.backdropPadding) },
            set: { model.capture.backdropPadding = pxRound($0) }
        )
    }

    var cornerRadiusBinding: Binding<Double> {
        Binding(
            get: { Double(model.capture.backdropCornerRadius) },
            set: { model.capture.backdropCornerRadius = pxRound($0) }
        )
    }

    var insetBinding: Binding<Double> {
        Binding(
            get: { Double(model.capture.backdropInset) },
            set: { model.capture.backdropInset = pxRound($0) }
        )
    }

    /// The one Shadow slider's binding: 0 reads and writes off — the stored
    /// switch and its strength carry today's two controls' meaning between
    /// them, and an old blob with the switch on still reads its strength.
    var shadowBinding: Binding<Double> {
        Binding(
            get: { model.capture.backdropShadow ? model.capture.backdropShadowStrength : 0 },
            set: { value in
                let pooled = max(0, min(1, value))
                model.capture.backdropShadow = pooled > 0
                model.capture.backdropShadowStrength = pooled
            }
        )
    }

    /// The stage's Ratio and Alignment, straight into the stored default the
    /// save path composes from (backdrop-ratio S4/S5).
    var ratioBinding: Binding<CaptureBackdropRatio> {
        Binding(
            get: { model.capture.backdropRatio },
            set: { model.capture.backdropRatio = $0 }
        )
    }

    var alignmentBinding: Binding<CaptureBackdropAlignment> {
        Binding(
            get: { model.capture.backdropAlignment },
            set: { model.capture.backdropAlignment = $0 }
        )
    }

    // MARK: The seams the bindings and menus run

    /// Writes every dial of the preset, which is what it was saved from: a
    /// preset that moved only some of them would not be the look it names —
    /// the same whole-style apply the editor's panel runs.
    func apply(_ preset: CaptureBackdropPreset) {
        Self.applying(preset.style, to: &model.capture)
        // The kinds the segment shows follow the look it just restored.
        selectedKind = nil
    }

    /// The preset's whole style into the stored default, one field per
    /// feature. The stored fields re-clamp on assign; a preset blob decodes
    /// clamped already, so this normalises instead of degrading.
    static func applying(_ style: CaptureBackdropStyle, to preference: inout CapturePreference) {
        let style = style.clamped
        preference.backdropBackground = style.background
        preference.backdropPadding = style.padding
        preference.backdropInset = style.inset
        preference.backdropCornerRadius = style.cornerRadius
        // The one shadow: its strength IS the dial, and the off line turns
        // the stored switch off, the exact folds the pane's slider makes.
        preference.backdropShadowStrength = style.shadowStrength
        preference.backdropShadow = style.shadowStrength > 0
        preference.backdropShadowAngle = style.shadowAngle
        preference.backdropShadowDistance = style.shadowDistance
        preference.backdropShadowDiffusion = style.shadowDiffusion
        preference.backdropBlur = style.blur
        // backdrop-ratio S4: the frame's shape and where the capture sits in
        // it are part of the look a preset names.
        preference.backdropRatio = style.ratio
        preference.backdropAlignment = style.alignment
    }

    /// Appends the stored look as a new preset, named by the editor's own
    /// rule (`EditorState.saveBackdropPreset`: "Preset N+1") so a preset
    /// reads the same whichever surface saved it.
    func saveCurrentPreset(named name: String = "") {
        let presets = model.capture.backdropPresets
        model.capture.backdropPresets = presets + [
            CaptureBackdropPreset(
                name: CaptureBackdropPreset.resolvedName(name, existing: presets.count),
                style: model.capture.backdropStyle
            ),
        ]
    }

    /// Renames a preset in the stored list. A blank name is refused and the
    /// old one kept: a chip with no text would be a button nobody can read
    /// or tell apart from its neighbours.
    func renamePreset(at index: Int, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, model.capture.backdropPresets.indices.contains(index) else { return }
        model.capture.backdropPresets[index].name = trimmed
    }

    /// Removes the chip's preset from the ONE stored list — the same
    /// mutation the editor's save seam settles into (T1/S2).
    func removePreset(at index: Int) {
        guard model.capture.backdropPresets.indices.contains(index) else { return }
        model.capture.backdropPresets.remove(at: index)
    }

    /// Removes a wallpaper from the stored list, the one list the editor's
    /// tool seeds from.
    func removeWallpaper(_ path: String) {
        model.capture.backdropWallpapers.removeAll { $0 == path }
    }

    /// Asks for an image and appends it to the stored wallpaper library —
    /// the same panel, the same words, the same one list the card owned.
    private func addBackdropWallpaper() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = "Choose a picture for the background list"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        var wallpapers = model.capture.backdropWallpapers
        wallpapers.append(url.path)
        model.capture.backdropWallpapers = wallpapers
    }

    /// The production composition a save would carry (S6): the renderer's
    /// own compose — the one `CaptureFile.write` rides — with the wallpaper
    /// resolved by the caller, because StareCore's renderer never opens a
    /// file. Nil when the look composes nothing: the caller then shows the
    /// plain capture, which is exactly what such a save writes.
    static func previewImage(
        for preference: CapturePreference,
        capture: CGImage
    ) -> CGImage? {
        let style = preference.backdropStyle
        let wallpaper = style.background.kind == .wallpaper
            ? CaptureBackdropImage.load(path: style.background.path) : nil
        return CaptureBackdrop.composed(capture, style: style, wallpaper: wallpaper)
    }
}

/// Which control governs the file name right now (T1/S3 of D4): a non-empty
/// template builds the whole name and the prefix stands down; an empty one
/// hands the name back to the prefix. A pure decision on the template
/// string, so the chain's source is testable without SwiftUI internals.
enum FileNameSource: Equatable {
    case template
    case prefix

    /// The source for a given template state.
    static func source(fileNameTemplate: String) -> Self {
        fileNameTemplate.isEmpty ? .prefix : .template
    }

    /// The word the chain names the governor with — its own row's word.
    var label: String {
        switch self {
        case .template: FileNameChain.templateLabel
        case .prefix: FileNameChain.prefixLabel
        }
    }
}

/// One visible line of the file-name card (T1/S3 of D4): the control that
/// governs, then the name it writes — the consequence on the same line as
/// the name, so the rule the caption explains is also seen. The chain runs
/// from the template while a template governs and from the prefix while it
/// does not. Presentation only: the name is whatever the pane hands in —
/// the same `CaptureEditorCanvas.savePanelFileName` value the save path
/// writes — and nothing here names anything differently.
struct FileNameChain: View {
    /// The labels, constants so a test pins the exact reading instead of
    /// inspecting SwiftUI internals (the pool card's seam).
    static let templateLabel = "Template"
    static let prefixLabel = "Prefix"

    /// The control the chain runs from.
    let source: FileNameSource
    /// The name it writes, rendered verbatim.
    let name: String

    var body: some View {
        HStack(spacing: 6) {
            // The governor, accent-marked: the one control the chain runs
            // from. The control that stands down reads grey in its row.
            Text(source.label)
                .font(.system(size: 11, weight: .semibold))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color(nsColor: .controlAccentColor).opacity(0.15))
                )
                .foregroundStyle(Color(nsColor: .controlAccentColor))
            Image(systemName: "arrow.right")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.tertiary)
            Text(name)
                .font(.caption.monospaced())
                .lineLimit(1)
        }
        // A handover between controls should read as a transition, not a
        // jump (D4's motion note): the repo's one short idiom.
        .animation(.easeOut(duration: 0.12), value: source)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Whiteboard

/// What a new whiteboard opens with (T11/S6): background and page count. The
/// overlay's board creation reads the same blob, so a fresh session really
/// starts with these. Pages beyond 10 are what the core model opens ahead —
/// the stepper names the cap instead of faking a bigger one. The header
/// carries the pane's live shortcut as a recorder keycap (T6/S10) instead of
/// the hardcoded "(⌥⇧W)" the subtitle used to carry.
/// Internal, not private, so the T6 tests pin the copy and read the live
/// chip seams through it (the DrawingPane pattern).
struct WhiteboardPane: View {
    @ObservedObject var model: PreferencesModel
    let cardsWidth: CGFloat

    /// The pane's copy, pinned by SettingsShortcutsKeycapTests (S10): the
    /// header's chip carries the live key, so the subtitle no longer repeats
    /// a hardcoded one — a rebind keeps the header honest.
    static let subtitle = "What a new board opens with."

    /// The header's chip in display order, exactly one: the pane's own
    /// shortcut. The TITLES are read from the LIVE bindings in
    /// `headerChipSpecs` — never stored, never hardcoded.
    static let headerChipOrder: [(label: String, action: HotkeyAction)] = [
        ("Whiteboard", .whiteboard),
    ]

    /// The specs the chips render: the label and the binding's
    /// `displayTitle`, read at call time — rebinding the action moves the
    /// chip the moment the model changes.
    static func headerChipSpecs(_ bindings: HotkeyBindings) -> [(label: String, title: String)] {
        headerChipOrder.map { (label: $0.label, title: bindings[$0.action].displayTitle) }
    }

    var body: some View {
        SettingsPane(
            title: "Whiteboard",
            subtitle: Self.subtitle,
            chips: AnyView(ShortcutChipRow(model: model, chips: Self.headerChipOrder))
        ) {
            // One column (B8): Background and Pages against a lone Board is
            // the same 2-vs-1 shape Overlay had — a hole in the second row.
            VStack(spacing: SettingsMetrics.cardSpacing) {
                backgroundCard
                pagesCard
                boardCard
            }
            .settingsSingleColumn()
        }
    }

    private var backgroundCard: some View {
        SettingsCard(title: "Background", symbol: "square.fill") {
            SettingRow(
                title: "New pages start",
                // The detail follows the selection: the System entry states
                // what it resolves to in either appearance (T13/S8).
                detail: model.whiteboard.background.detail + " ⌘B still flips the page you are on, at any time.",
                content: Picker("", selection: $model.whiteboard.background) {
                    ForEach(WhiteboardBackgroundChoice.allCases, id: \.self) { choice in
                        Text(choice.title).tag(choice)
                    }
                }
                .labelsHidden()
                .pickerCompactWidth()
            )
        }
    }

    private var pagesCard: some View {
        SettingsCard(title: "Pages", symbol: "square.grid.2x2") {
            Stepper(
                "Opens with \(model.whiteboard.pagesOnOpen) \(model.whiteboard.pagesOnOpen == 1 ? "page" : "pages")",
                value: $model.whiteboard.pagesOnOpen,
                in: WhiteboardDefaults.pageRange
            )
            Text(
                "Up to \(WhiteboardDefaults.pageRange.upperBound) pages are opened ahead. Going past the last one with › "
                    + "keeps creating empty pages, as before."
            )
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private var boardCard: some View {
        SettingsCard(title: "Board", symbol: "rectangle.on.rectangle") {
            SettingRow(
                title: "Show border",
                detail: "The board's own frame, whatever the drawing frame does.",
                content: Toggle("", isOn: $model.whiteboard.showsBorder)
                    .labelsHidden()
            )
            SettingRow(
                title: "Dot grid",
                detail: "The page's dots. Off leaves it one plain colour.",
                content: Toggle("", isOn: $model.whiteboard.showsDotGrid)
                    .labelsHidden()
            )
        }
    }
}
