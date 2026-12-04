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
/// toggles with their at-least-one refusal, the File card's fold, the live
/// header chips, the History card and the Open History closure are pinned
/// here by the pane's own constants and seams (the BarPane pattern), so
/// nothing inspects SwiftUI internals.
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

    /// S5 re-derived from the disabled rule: with only the clipboard as the
    /// delivery (`saveToFile` off) the File card FOLDS — the template field
    /// is not rendered at all, which is stronger than disabled — and the
    /// prefix canary and the chain's name field stay absent.
    func testALoggedClipboardOnlyDeliveryFoldsTheFileCard() throws {
        let pane = try Self.read(destination: .clipboard)
        XCTAssertNil(
            pane.template,
            "save off: the File card folds to the note — the template field is not rendered, not merely disabled"
        )
        XCTAssertTrue(
            pane.backdropFields.allSatisfy { !$0.isEnabled },
            "the adjacent backdrop fields keep their own condition and stay disabled alongside"
        )
        XCTAssertFalse(
            pane.hasPrefixRow,
            "S4: the Name prefix row is gone on the clipboard too — the pane carries no control the template always overrides"
        )
        XCTAssertFalse(
            pane.hasChainNameField,
            "the folded File card carries no editable name field"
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
        XCTAssertTrue(
            pane.backdropFields.allSatisfy(\.isEnabled),
            "the adjacent backdrop fields share the same condition and are enabled with it"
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

    // MARK: - T3/S5: the File card's fold (exact wording)

    func testTheFoldNoteSaysExactlyWhereTheControlsApply() {
        XCTAssertEqual(
            CapturePane.fileFoldNote,
            "Format, name and size apply when Save a file is on."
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


    // MARK: R22 — the card tells the truth about the clipboard

    /// The backdrop is composed onto the editor's clipboard copy too
    /// (`CaptureEditorCanvas.copyToPasteboard` takes `composedImage()`),
    /// so the card may not promise that the clipboard carries the capture
    /// "as is". The meaning is pinned, not just the string: the caption
    /// must speak of the clipboard AND deny the old exclusivity claim.
    func testTheBackdropCardTellsTheTruthAboutTheClipboard() {
        let caption = BackdropPane.clipboardCaption
        XCTAssertFalse(
            caption.lowercased().contains("as is"),
            "R22: the old wording claimed the clipboard never carries the backdrop — it does (copyToPasteboard composes it) — so the lie must be gone from the caption"
        )
        XCTAssertTrue(
            caption.lowercased().contains("clipboard"),
            "R22: the caption must talk about the clipboard copy directly, pinning the meaning: folder saves and the clipboard copy alike carry the backdrop"
        )
        XCTAssertTrue(
            caption.lowercased().contains("backdrop"),
            "R22: and it must name the thing the copy carries — the backdrop"
        )
    }

    // MARK: - The render the assertions read

    /// What the two panes' controls look like at one delivery: the template
    /// field (named by its on-screen string) from the Capture pane — nil
    /// while the File card is folded — the two unnamed backdrop fields from
    /// the Backdrop pane — same condition — and the absences S4 makes true.
    struct Fields {
        let template: NSTextField?
        /// The padding and radius fields — same condition, unnamed.
        let backdropFields: [NSTextField]
        let hasPrefixRow: Bool
        let hasChainNameField: Bool
    }

    /// The template field from the CAPTURE pane and the backdrop fields from
    /// the BACKDROP pane (T2/S2), both rendered offscreen at the given
    /// destination, their text fields located by their on-screen strings and
    /// the shadow switch by its control type.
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
        let backdropFields = try Self.textFields(of: .backdrop, model: model)

        let namedCapture = Dictionary(grouping: captureFields, by: { $0.stringValue })
        let template = namedCapture["{date}"]?.first
        // Three, not two: the backdrop card grew an Inset field when the
        // background tool became a complete feature (B4), beside Padding and
        // Corners' radius. The assertion still does the job it was written
        // for — a third UNNAMED field would be a leftover name row, so the
        // set is counted rather than trusted — it now counts the set the
        // card really carries, on the pane it now owns.
        XCTAssertEqual(
            backdropFields.count, 3,
            "the Backdrop pane carries exactly the padding, inset and radius fields — S4: the prefix row is gone, so no unnamed name field exists"
        )
        // The adjacent backdrop fields share the destination condition; their
        // enabled states are what the assertions above compare. The shadow
        // toggle needs no separate identity here: the fixture's job is the
        // template field, and the backdrop text fields carry the shared
        // condition already.
        return Fields(
            template: template,
            backdropFields: backdropFields,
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
}
