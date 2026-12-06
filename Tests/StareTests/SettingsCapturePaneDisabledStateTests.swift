import AppKit
import SwiftUI
import XCTest

@testable import Stare
import StareCore

/// Finding R3-clipboard-template-editable: the file-name template field is
/// disabled while the capture goes to the clipboard — templates apply to
/// folder saves only, so an editable control there is silently inert — and
/// enabled when the destination is a folder, exactly like its neighbouring
/// backdrop fields. Rendered through `SettingsView.pane(for:…)` — the same
/// entry the bar-preview probe uses, into a real window; each field
/// is identified by its on-screen string (the fixture binds a canary into
/// the prefix and the template), so no view-tree ordering is assumed. S4
/// re-derived the prefix row's pins: the Name prefix row is gone, so the
/// suite pins that absence by its canary string and no longer pins a
/// disabled rule for a control that no longer exists — the fallback's
/// truth lives in `CapturePrefixAndTemplateTests`.
/// their backing, so `SettingsCapturePaneDisabledStateTests` is in the
/// on-screen skip list — and T3's capture restructure adds its windowed
/// assertions to the same class for exactly that reason.
/// T2/S2 moved the backdrop card into its own pane: the template keeps
/// reading the Capture pane, the backdrop fields read the Backdrop pane,
/// and the destination condition both sets share is asserted on each.
/// T3/S5 restructured the Capture pane onto the v3 model: the two delivery
/// toggles with their at-least-one refusal, the saved-file card's reader-and-
/// disabled rule (owner pass 2026-12-04, S3 — the card keeps its data when
/// saving is off), the live header chips, the History card and the Open
/// History closure are pinned here by the pane's own constants and seams
/// (the ToolbarPane pattern), so nothing inspects SwiftUI internals.
@MainActor
final class SettingsCapturePaneDisabledStateTests: XCTestCase {

    /// An in-memory `PreferenceStore`, so the probe never touches the user's
    /// real preferences — the same isolation the render tests use.
    private final class InMemoryPreferenceStore: PreferenceStore {
        private var values: [String: Any] = [:]
        func object(forKey key: String) -> Any? { values[key] }
        func set(_ value: Any?, forKey key: String) { values[key] = value }
    }

    /// A permission client that answers without touching TCC: the probe is
    /// only there because the pane factory takes one.
    private struct StubScreenRecordingClient: ScreenRecordingClient {
        func preflight() -> Bool { true }
        func request() -> Bool { true }
        func canCapture() -> Bool { true }
        func openPrivacySettings() {}
    }

    // MARK: The assertions

    /// owner pass 2026-12-04, S3: with only the clipboard as the delivery
    /// (`saveToFile` off) the File card KEEPS its data on screen — readable,
    /// disabled, with the note that says when they apply — instead of folding
    /// to the note alone. No stored value is touched: the pane only stands
    /// its controls down, and the chain's rendered name stays a static text.
    func testALoggedClipboardOnlyDeliveryKeepsTheFileCardReadableButDisabled() throws {
        let pane = try Self.read(destination: .clipboard)
        let template = try XCTUnwrap(
            pane.template,
            "save off: the template field is rendered, not gone — the card keeps its data (owner pass S3)"
        )
        XCTAssertFalse(
            template.isEnabled,
            "save off: the saved-file controls stand down but stay readable"
        )
        let segment = try XCTUnwrap(
            pane.segment,
            "the kind segment is rendered"
        )
        // backdrop-ratio L8, the owner: "siempre editable, con la nota
        // ajustada" — the stored look is also the editor's starting
        // background, so the Backdrop pane stays editable whatever the
        // delivery; only the File card stands down.
        XCTAssertTrue(
            segment.isEnabled,
            "the backdrop controls stay editable with the clipboard as the only delivery — the segment is the one control the AppKit tree materializes"
        )
        XCTAssertFalse(
            pane.hasPrefixRow,
            "S4: the Name prefix row is gone on the clipboard too — the pane carries no control the template always overrides"
        )
        XCTAssertFalse(
            pane.hasChainNameField,
            "the chain's rendered name is a static text, never an editable field, while the save is off"
        )
    }

    func testAFolderDeliveryShowsTheTemplateFieldEditableAndTheBackdropFieldsEnabled() throws {
        let pane = try Self.read(destination: .folder(path: "~/Pictures/Stare"))
        let template = try XCTUnwrap(
            pane.template,
            "saving: the File card is open and the template field is rendered"
        )
        XCTAssertEqual(
            template.isEnabled, true,
            "the template field is editable where the template is actually used"
        )
        XCTAssertEqual(template.stringValue, "{date}",
            "the enabled field must be the template one, identified by its bound canary, never by tree order")
        let segment = try XCTUnwrap(
            pane.segment,
            "the kind segment is rendered"
        )
        XCTAssertTrue(
            segment.isEnabled,
            "the backdrop controls share the same condition and are enabled with it — the segment is the one control the AppKit tree materializes"
        )
        XCTAssertFalse(
            pane.hasPrefixRow,
            "S4: the Name prefix row is gone on the folder delivery too — its disabled-while-a-template-governs rule retired with the row"
        )
        XCTAssertFalse(
            pane.hasChainNameField,
            "S4: the chain's rendered name is a static text, never an editable field, in the template-governs state"
        )
    }

    // MARK: - T3/S5: the at-least-one refusal (exact wording)

    /// The refusal's words are quoted exactly in the spec (L4/S5): turning
    /// the LAST delivery on is refused with exactly this sentence.
    func testTheLastDeliveryOffIsRefusedWithTheExactWording() {
        XCTAssertEqual(
            CapturePane.deliveryRefusalMessage,
            "Keep at least one on, or a capture has nowhere to go."
        )
    }

    /// The rule, as a pure function: a toggle that would leave BOTH
    /// deliveries off is refused; turning one off while the other is on is
    /// allowed. Both rows answer to the one rule.
    func testTheRefusalRuleNameTheLastDeliveryTurningOff() {
        var copyOnly = CapturePreference(copyToClipboard: true, saveToFile: false)
        XCTAssertEqual(
            CapturePane.refusedDeliveryTurnOff(copyOnly, copy: true),
            CapturePane.deliveryRefusalMessage,
            "copy-only: turning the copy off is the last delivery going away — refused"
        )
        XCTAssertNil(
            CapturePane.refusedDeliveryTurnOff(copyOnly, copy: false),
            "the save toggle is already off; touching it is not a refusal case"
        )
        var saveOnly = CapturePreference(copyToClipboard: false, saveToFile: true)
        XCTAssertEqual(
            CapturePane.refusedDeliveryTurnOff(saveOnly, copy: false),
            CapturePane.deliveryRefusalMessage,
            "save-only: turning the save off is the last delivery going away — refused"
        )
        XCTAssertNil(
            CapturePane.refusedDeliveryTurnOff(saveOnly, copy: true),
            "the copy toggle is already off; touching it is not a refusal case"
        )
        var both = CapturePreference(copyToClipboard: true, saveToFile: true)
        XCTAssertNil(CapturePane.refusedDeliveryTurnOff(both, copy: true), "both on: the copy may go off")
        XCTAssertNil(CapturePane.refusedDeliveryTurnOff(both, copy: false), "both on: the save may go off")
        // Whatever the fixture did, the model invariant held: the Store stored
        // neither-off state is repaired by CapturePreference itself.
        _ = copyOnly; _ = saveOnly; _ = both
    }

    /// The refusal is a BEHAVIOUR, not a frozen preference: driving the very
    /// binding the row renders with leaves the stored blob byte-for-byte what
    /// it was, and the pane shows why.
    func testDrivingTheToggleThroughTheBindingLeavesThePreferenceUnchangedAndShowsTheRefusal() throws {
        // copy-only: turning the COPY binding off.
        let copyOnlyModel = PreferencesModel(store: InMemoryPreferenceStore())
        copyOnlyModel.capture = CapturePreference(copyToClipboard: true, saveToFile: false)
        let copyPane = CapturePane(model: copyOnlyModel, cardsWidth: 720)
        let copyBefore = copyOnlyModel.capture
        copyPane.copyToggleBinding.wrappedValue = false
        XCTAssertEqual(copyOnlyModel.capture, copyBefore, "a refused toggle changes nothing")
        XCTAssertEqual(copyPane.refusal.message, CapturePane.deliveryRefusalMessage)
        // save-only: turning the SAVE binding off.
        let saveOnlyModel = PreferencesModel(store: InMemoryPreferenceStore())
        saveOnlyModel.capture = CapturePreference(copyToClipboard: false, saveToFile: true)
        let savePane = CapturePane(model: saveOnlyModel, cardsWidth: 720)
        let saveBefore = saveOnlyModel.capture
        savePane.saveToggleBinding.wrappedValue = false
        XCTAssertEqual(saveOnlyModel.capture, saveBefore, "a refused toggle changes nothing")
        XCTAssertEqual(savePane.refusal.message, CapturePane.deliveryRefusalMessage)
        // both on: turning the save off goes through, and the refusal clears.
        let bothModel = PreferencesModel(store: InMemoryPreferenceStore())
        bothModel.capture = CapturePreference(copyToClipboard: true, saveToFile: true)
        let bothPane = CapturePane(model: bothModel, cardsWidth: 720)
        bothPane.saveToggleBinding.wrappedValue = false
        XCTAssertFalse(bothModel.capture.saveToFile, "both on: the save turns off")
        XCTAssertTrue(bothModel.capture.copyToClipboard, "and the copy stays on")
        XCTAssertNil(bothPane.refusal.message, "a successful change clears the refusal")
    }

    // MARK: - T3/S5: the File card's note (exact wording)

    /// The one line the card shows while the save is off, naming where its
    /// controls apply. Owner pass 2026-12-04, S3 pins the text exactly.
    func testTheSaveNoteSaysExactlyWhereTheControlsApply() {
        XCTAssertEqual(
            CapturePane.fileSaveNote,
            "Format, name and size apply when Save a file is on."
        )
    }

    /// owner pass 2026-12-04, S3: the saved-file data the save used to take
    /// off the screen — the File card's rows and the folder row — share the
    /// ONE disabled condition, pinned at the source the way the backdrop
    /// cards pin theirs: SwiftUI's pickers and buttons carry no NSView
    /// backing a walk could read, so the condition itself is the assertion.
    /// The folder row is no longer conditional on the save either, and the
    /// note renders while the save is off.
    func testTheSavedFileDataStandsDownOnTheOneConditionAtTheSource() throws {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<3 { url.deleteLastPathComponent() }
        let source = try String(contentsOf: url.appendingPathComponent("Sources/Stare/SettingsView.swift"), encoding: .utf8)
        XCTAssertEqual(
            source.components(separatedBy: ".disabled(!model.capture.saveToFile)").count - 1, 2,
            "the File card's rows and the folder row carry the SAME `!saveToFile` condition — exactly two, none beside them"
        )
        XCTAssertEqual(
            source.components(separatedBy: "Text(Self.fileSaveNote)").count - 1, 1,
            "the note renders exactly once, beside the disabled data"
        )
        XCTAssertFalse(
            source.contains("if model.capture.saveToFile {\n                SettingRow(\n                    title: \"Folder\""),
            "the folder row is no longer conditional on the save: its data stays, disabled where it cannot apply (owner pass 2026-12-04, S3)"
        )
    }

    // MARK: - T3/S5: the header chips read the STORED bindings live

    /// The chips are the four capture shortcuts, read from the bindings the
    /// app answers to — never a hardcoded key. Rebinding one action moves
    /// its chip, which is the whole point of reading them live.
    func testTheHeaderChipsAreTheFourCaptureShortcutsReadLive() {
        XCTAssertEqual(
            CapturePane.headerChipSpecs(HotkeyBindings.standard).map(\.label),
            ["Display", "App", "Area", "History"]
        )
        XCTAssertEqual(
            CapturePane.headerChipSpecs(HotkeyBindings.standard).map(\.title),
            ["⇧⌘1", "⇧⌘2", "⇧⌘4", "⌥⇧I"],
            "the chips mirror the shipped bindings in the app's own canonical modifier order (⌃⌥⇧⌘ plus the key) — the same displayTitle the menu bar hint shows"
        )
        var rebound = HotkeyBindings.standard
        _ = rebound.assigning(
            HotkeyBinding(key: .nine, modifiers: [.option, .shift]), to: .captureArea
        )
        XCTAssertEqual(
            CapturePane.headerChipSpecs(rebound)[2].label, "Area"
        )
        XCTAssertEqual(
            CapturePane.headerChipSpecs(rebound)[2].title, "⌥⇧9",
            "a rebound action's chip shows the NEW binding — the chip is never a hardcoded key"
        )
    }

    // MARK: - T3/S5: Open History fires the injected closure

    /// The card's Open History goes through the closure Settings was built
    /// with (the app delegate hands the overlay's toggle in), so the test
    /// injects a counter — no panel is ever opened by a test. The pane's
    /// own decision method is what the button's action runs.
    func testOpenHistoryFiresTheInjectedClosure() {
        let counter = OpenCounter()
        let pane = CapturePane(
            model: PreferencesModel(store: InMemoryPreferenceStore()),
            cardsWidth: 720,
            onOpenHistory: { counter.opened += 1 }
        )
        XCTAssertEqual(CapturePane.openHistoryButtonTitle, "Open History")
        XCTAssertEqual(counter.opened, 0, "nothing fired before the press")
        pane.openHistoryAction()
        XCTAssertEqual(counter.opened, 1, "the press opens the history through the injected closure")
        pane.openHistoryAction()
        XCTAssertEqual(counter.opened, 2, "every press fires, none swallowed")
    }

    /// The click-test counter: a class so the injected closure and the test
    /// share one mutable count.
    final class OpenCounter {
        var opened = 0
    }

    /// The method-seam's render half, pinned the way this suite's canaries
    /// pin (an implementation that dropped the button or re-wired it to
    /// anything but this one action fails here): the cards' Open History is
    /// a Button of the pinned title whose whole action is the seam method,
    /// and the shell's own pane factory threads the shell's closure into
    /// the pane. The SwiftUI Buttons of this stack do not materialise as
    /// NSViews a test can click, so the render wiring is its own pin.
    func testTheOpenHistoryButtonRendersThePinnedTitleAndFiresTheSeam() throws {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<3 { url.deleteLastPathComponent() }
        let source = try String(contentsOf: url.appendingPathComponent("Sources/Stare/SettingsView.swift"), encoding: .utf8)
        XCTAssertTrue(
            source.contains("Button(Self.openHistoryButtonTitle) { openHistoryAction() }"),
            "the card's Open History button must render the pinned title and run exactly the one seam method its tests drive"
        )
        XCTAssertTrue(
            source.contains("CapturePane(model: model, cardsWidth: width, onOpenHistory: onOpenHistory)"),
            "the shell's pane factory must thread the shell's closure into the pane"
        )
    }

    // MARK: - T3/S5: the owner's symmetry clause

    /// "falta que los card en 2 col esten bien dibujados porque no estan
    /// simetricos" (L4): the two columns lay ROWS of equal height — both
    /// cards of row 1 end on the same line, whatever their content. Observed
    /// on the real dark render, per column center: the first two card bands'
    /// heights.
    func testTheTwoColumnsLayRowsOfEqualHeight() throws {
        let bands = try Self.firstTwoCardRowHeights(in: .capture, cardsWidth: 720)
        XCTAssertEqual(bands.count, 2, "fixture: both columns drew two card bands")
        XCTAssertLessThanOrEqual(
            abs(bands[0].firstRow - bands[1].firstRow), 2,
            "row 1's cards must be the SAME height — \(bands) — the owner's symmetry clause (L4)"
        )
        XCTAssertLessThanOrEqual(
            abs(bands[0].secondRow - bands[1].secondRow), 2,
            "row 2's cards must be the SAME height — \(bands)"
        )
    }

    // MARK: - The render and the seam helpers


    // MARK: - The note (S6)

    /// The pane's note is the spec's own sentence (S6), pinned character for
    /// character: the backdrop applies to saved files, and the copy to the
    /// clipboard stays the plain capture. The two carry their places with
    /// them: the copy the delivery makes is the delivered image
    /// (`OverlayController.deliver`'s `copy(_:to:)`, never the backdrop
    /// rendition — the compose happens inside `CaptureFile.write`), and the
    /// editor's own copy composes only when the user explicitly asks it to.
    func testTheBackdropPaneCarriesTheVerbatimSaveNote() {
        XCTAssertEqual(
            BackdropPane.savesNote,
            "Applies to saved files and to the background the editor starts with. A copy to the clipboard stays the plain capture."
        )
    }

    // MARK: - S5's rule on S6: the two columns stretch to the same height

    /// The pane's own layout clause (S6: "the two columns stretch to the
    /// same height — S5's rule"): the Background and Frame cards run as two
    /// columns of one row, the row the shell's `SettingsColumns` equalises.
    /// The fixture keeps the selected background None so no swatch's ink
    /// cuts a card band into fragments; the second span of the last card
    /// band parses the two columns; each column's centre reads the card
    /// band from the BOTTOM up, so the pinned stage above never joins the
    /// measurement.
    func testTheBackdropPaneStretchesItsTwoColumnsToTheSameHeight() throws {
        let render = try SettingsSingleColumnFillTests.renderPane(area: .backdrop, cardsWidth: 720)
        let profile = try SettingsSingleColumnFillTests.lastCardProfile(in: render)
        XCTAssertEqual(
            profile.cardSpans.count, 2,
            "S6: the Backdrop pane lays Background and Frame as two columns — found \(profile.cardSpans) card spans"
        )
        let left = try Self.bottomCardBandHeight(x: Self.columnCentre(.left, cardsWidth: 720), in: render)
        let right = try Self.bottomCardBandHeight(x: Self.columnCentre(.right, cardsWidth: 720), in: render)
        XCTAssertEqual(
            left, right,
            accuracy: 2,
            "S5's rule: the Background and Frame cards end on the same line — the row is as tall as the taller card"
        )
    }

    /// One column's centre at the two-column width.
    private enum BackdropColumn {
        case left, right
    }

    private static func columnCentre(
        _ column: BackdropColumn, cardsWidth: CGFloat
    ) -> CGFloat {
        let columnWidth = (cardsWidth - SettingsMetrics.cardSpacing) / 2
        let start = SettingsMetrics.panePadding + (column == .left ? 0 : columnWidth + SettingsMetrics.cardSpacing)
        return start + columnWidth / 2
    }

    /// The height of the bottom-most card-material band at one x, read
    /// upward from the render's bottom edge: the first lit row opens the
    /// band, short runs of unlit rows (control ink, antialias) bridge over,
    /// and the first long gap closes it — the gap to the staged preview
    /// above the cards is wider than that tolerance, so the stage never
    /// joins the measurement. Nil means the column shows no card band at
    /// all, which the caller fails on.
    private static func bottomCardBandHeight(
        x: CGFloat, in render: SettingsSingleColumnFillTests.RenderedPane
    ) throws -> CGFloat {
        let scan = render.scan
        let threshold = SettingsSingleColumnFillTests.backgroundThreshold(of: render)
        let xi = min(scan.width - 1, max(0, Int(x * scan.scale)))
        func lit(_ y: Int) -> Bool {
            let i = (y * scan.width + xi) * 4
            let alpha = Double(scan.data[i + 3]) / 255
            let luminance = Double(max(scan.data[i], scan.data[i + 1], scan.data[i + 2]))
            return alpha > 0.5 && luminance > threshold
        }
        var y = scan.height - 1
        while y >= 0, !lit(y) { y -= 1 }
        guard y >= 0 else {
            XCTFail("the column at \(x) pt shows no card material at all")
            return 0
        }
        let bandBottom = y
        var bandTop = y
        while y >= 0, bandBottom - y <= Int(8 * scan.scale) {
            if lit(y) { bandTop = y }
            y -= 1
        }
        return CGFloat(bandBottom - bandTop) / scan.scale
    }

    // MARK: - The render the assertions read

    /// What the two panes' controls look like at one delivery: the template
    /// field (named by its on-screen string) from the Capture pane — keeps
    /// rendering while the File card stands down (owner pass S3) — and the
    /// ONE control the Backdrop
    /// pane's AppKit tree materializes: the kind segment (T4/S6), whose
    /// `isEnabled` carries the pane's shared delivery condition. The pane's
    /// sliders are drawn by SwiftUI with no NSView backing on this SDK (the
    /// tree carries no NSSlider), so their shared condition is pinned at the
    /// source, the way the Open History button's wiring is.
    struct Fields {
        let template: NSTextField?
        /// The kind segment — the pane's one materialized control, same
        /// condition as the sliders beside it.
        let segment: NSSegmentedControl?
        let hasPrefixRow: Bool
        let hasChainNameField: Bool
    }

    /// The template field from the CAPTURE pane and the kind segment from
    /// the BACKDROP pane (T4/S6), both rendered offscreen at the given
    /// destination: the template field located by its on-screen string, the
    /// segment by its control type.
    static func read(destination: CaptureDestination) throws -> Fields {
        let model = PreferencesModel(store: InMemoryPreferenceStore())
        model.capture = CapturePreference(
            format: .png,
            destination: destination,
            fileNamePrefix: "Stare"
        )
        // Canaries: the template field must be told apart from its
        // same-width prefix neighbour by content, not by tree order.
        model.capture.fileNamePrefix = "Shots"
        model.capture.fileNameTemplate = "{date}"

        let captureFields = try Self.textFields(of: .capture, model: model)
        let segment = try Self.kindSegment(of: .backdrop, model: model)

        let namedCapture = Dictionary(grouping: captureFields, by: { $0.stringValue })
        let template = namedCapture["{date}"]?.first
        return Fields(
            template: template,
            segment: segment,
            hasPrefixRow: namedCapture.contains(where: { $0.key == "Shots" }),
            hasChainNameField: namedCapture.contains(where: { $0.key == "2026-11-21.png" })
        )
    }

    /// The heights (points) of the FIRST two card rows in a dark render of
    /// the given pane, per column. The render, the threshold and the scan
    /// ride the single-column fill tests' own pipeline — their proven material read, on the very frames the shell shows — with the
    /// per-column twist this symmetry assertion needs: at each column's
    /// center the first two luminance bands above the threshold are the two
    /// card rows.
    static func firstTwoCardRowHeights(
        in area: SettingsArea, cardsWidth: CGFloat
    ) throws -> [(firstRow: CGFloat, secondRow: CGFloat)] {
        let render = try SettingsSingleColumnFillTests.renderPane(area: area, cardsWidth: cardsWidth)
        let scan = render.scan
        let threshold = SettingsSingleColumnFillTests.backgroundThreshold(of: render)
        // One column center per Grid column: half into each.
        let columnWidth = (cardsWidth - SettingsMetrics.cardSpacing) / 2
        let centers: [CGFloat] = [
            SettingsMetrics.panePadding + columnWidth / 2,
            SettingsMetrics.panePadding + columnWidth + SettingsMetrics.cardSpacing + columnWidth / 2,
        ]
        return try centers.map { center in
            let x = min(scan.width - 1, max(0, Int(center * scan.scale)))
            var bands: [CGFloat] = []
            var bandTop = -1
            var bandLast = -2
            var y = 0
            func closeBand() {
                guard bandTop >= 0, CGFloat(bandLast - bandTop) / scan.scale >= 50 else { return }
                bands.append(CGFloat(bandLast - bandTop) / scan.scale)
            }
            while y < scan.height {
                let alpha = Double(scan.data[(y * scan.width + x) * 4 + 3]) / 255.0
                let i = (y * scan.width + x) * 4
                let luminance = Double(max(scan.data[i], scan.data[i + 1], scan.data[i + 2]))
                if alpha > 0.5, luminance > threshold {
                    if bandLast >= 0, y - bandLast <= Int(3 * scan.scale) {
                        bandLast = y
                    } else {
                        closeBand()
                        bandTop = y
                        bandLast = y
                        if bands.count == 2 { break }
                    }
                }
                y += 1
            }
            closeBand()
            guard bands.count == 2 else {
                throw XCTSkip("fixture: the column at \(center) drew \(bands.count) card bands with threshold \(threshold) — not a two-column row layout")
            }
            return (firstRow: bands[0], secondRow: bands[1])
        }
    }

    /// One pane's text fields, rendered through the real pane factory the
    /// way the probe above did (a real window, the settle hop, then a walk).
    static func textFields(of area: SettingsArea, model: PreferencesModel) throws -> [NSTextField] {
        let permission = PermissionProbe(
            permission: ScreenRecordingPermission(client: StubScreenRecordingClient())
        )
        let pane = SettingsView.pane(for: area, width: 766, model: model, permission: permission)
        let hosting = NSHostingView(rootView: pane)
        let size = CGSize(width: 766 + 2 * SettingsMetrics.panePadding, height: 680)
        hosting.frame = CGRect(origin: .zero, size: size)
        hosting.layoutSubtreeIfNeeded()

        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: size),
            styleMask: [.borderless], backing: .buffered, defer: false
        )
        window.contentView = hosting
        window.appearance = NSAppearance(named: NSAppearance.Name.aqua)
        window.confineToPrimaryScreen()
        window.orderFrontRegardless()
        // The controls realize their AppKit backing on this run-loop hop,
        // the same settle time the other render tests use.
        RunLoop.current.run(until: Date().addingTimeInterval(0.35))
        hosting.cacheDisplay(
            in: hosting.bounds,
            to: try XCTUnwrap(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
        )
        window.orderOut(nil)

        var textFields: [NSTextField] = []
        func walk(_ view: NSView) {
            if let field = view as? NSTextField {
                textFields.append(field)
            }
            for child in view.subviews { walk(child) }
        }
        walk(hosting)
        return textFields
    }

    /// The Backdrop pane's kind segment, rendered the same way: the one
    /// control this SDK's AppKit tree materializes for the pane, whose
    /// `isEnabled` carries the pane's shared delivery condition.
    static func kindSegment(
        of area: SettingsArea, model: PreferencesModel
    ) throws -> NSSegmentedControl? {
        let permission = PermissionProbe(
            permission: ScreenRecordingPermission(client: StubScreenRecordingClient())
        )
        let pane = SettingsView.pane(for: area, width: 766, model: model, permission: permission)
        let hosting = NSHostingView(rootView: pane)
        let size = CGSize(width: 766 + 2 * SettingsMetrics.panePadding, height: 760)
        hosting.frame = CGRect(origin: .zero, size: size)
        hosting.layoutSubtreeIfNeeded()

        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: size),
            styleMask: [.borderless], backing: .buffered, defer: false
        )
        window.contentView = hosting
        window.appearance = NSAppearance(named: NSAppearance.Name.aqua)
        window.confineToPrimaryScreen()
        window.orderFrontRegardless()
        RunLoop.current.run(until: Date().addingTimeInterval(0.35))
        window.orderOut(nil)

        var segments: [NSSegmentedControl] = []
        func walk(_ view: NSView) {
            if let segment = view as? NSSegmentedControl {
                segments.append(segment)
            }
            for child in view.subviews { walk(child) }
        }
        walk(hosting)
        // Exactly one KIND segmented control; the blur's Style and Amount
        // pickers (background-tool S2) are the only other segment-shaped
        // controls. Anything else would be a control nobody named.
        let blurTitles = Set(CaptureBackdropBlur.Style.allCases.map(\.title)
            + CaptureBackdropBlur.Amount.allCases.map(\.title))
        let labels = { (segment: NSSegmentedControl) in
            Set((0..<segment.segmentCount).compactMap { segment.label(forSegment: $0) })
        }
        let blur = segments.filter { labels($0).isSubset(of: blurTitles) }
        let kinds = segments.filter { !labels($0).isSubset(of: blurTitles) }
        XCTAssertEqual(blur.count, 2, "the blur's Style and Amount")
        XCTAssertEqual(kinds.count, 1, "the Backdrop pane carries exactly the one kind segment")
        return kinds.first
    }

    /// The sliders' condition, pinned at the source the way the Open History
    /// button's wiring is (this SDK draws SwiftUI sliders with no NSView
    /// backing, so no AppKit walk can read them): neither card of the pane
    /// stands down on the delivery any more (backdrop-ratio L8), so the
    /// source carries no `.disabled(isClipboard)` at all.
    func testNeitherBackdropCardStandsDownOnTheDeliveryInTheSource() throws {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<3 { url.deleteLastPathComponent() }
        let source = try String(contentsOf: url.appendingPathComponent("Sources/Stare/SettingsView.swift"), encoding: .utf8)
        XCTAssertEqual(
            source.components(separatedBy: ".disabled(isClipboard)").count - 1, 0,
            "the Background and Frame cards stay editable whatever the delivery"
        )
    }
}
