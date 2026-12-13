import AppKit
import SwiftUI
import XCTest

@testable import Stare
import StareCore

/// T6/S9 + T6/S10: the Shortcuts pane becomes the ONE place every shortcut
/// is edited — "In any app" (DRAW, CAPTURE, with Recognise Text in the map
/// since S7) and "While drawing" over the same stored tool map — with the
/// keycap itself acting as the recorder (no Record buttons), and every
/// feature pane's header chip editing the SAME stored binding from its own
/// pane. The validation never moves: the conflict and macOS-owned refusal
/// messages keep today's wording, produced by the same `assigning` paths the
/// router relies on. Everything is pinned through the panes' own constants
/// and seams (the ToolbarPane/DrawingPane pattern), so no window is opened.
@MainActor
final class SettingsShortcutsKeycapTests: XCTestCase {

    private final class InMemoryPreferenceStore: PreferenceStore {
        private var values: [String: Any] = [:]
        func object(forKey key: String) -> Any? { values[key] }
        func set(_ value: Any?, forKey key: String) { values[key] = value }
    }

    private func makeModel() -> PreferencesModel {
        PreferencesModel(store: InMemoryPreferenceStore())
    }

    // MARK: S9 — the pane's shape

    func testInAnyAppCarriesDrawAndCaptureGroups() {
        XCTAssertEqual(ShortcutsPane.inAnyAppCardTitle, "In any app")
        XCTAssertEqual(ShortcutsPane.drawGroupLabel, "DRAW")
        XCTAssertEqual(ShortcutsPane.captureGroupLabel, "CAPTURE")
        XCTAssertEqual(
            ShortcutsPane.drawRowActions,
            [.drawOverlay, .pointerHighlight, .pin, .whiteboard],
            "S9: DRAW lists Draw Over Screen, Pointer Highlight, Pin, Whiteboard"
        )
        XCTAssertEqual(
            ShortcutsPane.captureRowActions,
            [.captureFullDisplay, .captureApp, .captureArea, .captureHistory, .recognizeText],
            "S7: Recognise Text sits in the CAPTURE group — rebindable now, so the read-only FIXED group is gone"
        )
    }

    func testTheShortcutsRowsKeepEveryActionAndDetailReachable() {
        let model = makeModel()
        let pane = ShortcutsPane(model: model, cardsWidth: 600)
        XCTAssertEqual(
            Set(ShortcutsPane.drawRowActions + ShortcutsPane.captureRowActions),
            Set(HotkeyAction.allCases),
            "S12: every global action is reachable from the pane's two groups"
        )
        XCTAssertEqual(
            ShortcutsPane.drawRowActions.count + ShortcutsPane.captureRowActions.count,
            HotkeyAction.allCases.count,
            "no action is listed twice"
        )
        XCTAssertNotNil(pane.rowDetail(for: .drawOverlay), "the rows keep their detail lines")
        XCTAssertNotNil(pane.rowDetail(for: .captureHistory))
        XCTAssertNotNil(pane.rowDetail(for: .recognizeText))
    }

    func testWhileDrawingCarriesEveryToolKeyInTwoColumns() {
        XCTAssertEqual(ShortcutsPane.whileDrawingCardTitle, "While drawing")
        XCTAssertEqual(ShortcutsPane.toolColumns.count, 2, "S9: the tool keys draw in two columns")
        XCTAssertEqual(
            ShortcutsPane.toolColumns.flatMap { $0 },
            ShortcutsPane.toolGridOrder,
            "the two columns together offer every tool exactly once, in the spec's own order"
        )
        XCTAssertEqual(
            Set(ShortcutsPane.toolColumns.flatMap { $0 }),
            Set(Tool.allCases),
            "the grid is every tool, none dropped, none doubled"
        )
        XCTAssertEqual(
            ShortcutsPane.toolColumns.flatMap { $0 }.map { String($0.shortcut) },
            ["V", "P", "I", "H", "A", "L", "R", "O", "T", "N", "E", "B", "D", "F"],
            "S9: the shipped defaults read V P I H A L R O T N E B D F (the pressure pen joined after the pen)"
        )
    }

    // MARK: S9 — the keycap captures, the map's own validation answers

    func testTheToolCaptureKeepsTodaysRefusalWordingAndLeavesTheMapUntouched() {
        let map = ToolShortcutMap.standard

        let unmappable = ToolShortcutRecording.assigning(nil, to: .blur, in: map)
        XCTAssertEqual(unmappable.notice, "That key can't be a tool shortcut.")
        XCTAssertEqual(unmappable.map, map, "an unmappable keystroke leaves the map exactly as it was")

        let conflict = ToolShortcutRecording.assigning(
            HotkeyBinding(key: .v, modifiers: []), to: .blur, in: map
        )
        XCTAssertEqual(
            conflict.notice,
            ToolShortcutRecording.conflictNotice("v", holder: .select),
            "the conflict message keeps today's wording, naming the tool that holds the key"
        )
        XCTAssertEqual(conflict.map, map, "a refused assignment leaves the map exactly as it was")
    }

    func testTheShortcutsPaneCapturesToolKeysThroughOneSeam() {
        let model = makeModel()
        let toolRecording = ToolKeyRecording()
        let pane = ShortcutsPane(model: model, cardsWidth: 600, toolRecording: toolRecording)

        pane.startToolRecording(.laser)
        XCTAssertEqual(pane.recordingTool, .laser, "clicking the keycap arms the tool's recording")
        pane.record(HotkeyBinding(key: .z, modifiers: []))
        XCTAssertEqual(
            model.toolShortcuts[.laser], "Z",
            "the typed key goes through the map's own assignment into the stored map"
        )
        XCTAssertNil(pane.recordingTool, "one keystroke ends one recording")
        XCTAssertNil(pane.toolNotice)
    }

    func testTheToolCaptureRefusalsKeepTheirWordsThroughThePaneSeam() {
        let model = makeModel()
        let toolRecording = ToolKeyRecording()
        let pane = ShortcutsPane(model: model, cardsWidth: 600, toolRecording: toolRecording)

        // An unmappable keystroke fails the capture itself.
        pane.startToolRecording(.blur)
        pane.record(nil)
        XCTAssertEqual(pane.toolNotice, "That key can't be a tool shortcut.")

        // A taken character is refused by the map with today's wording.
        pane.startToolRecording(.blur)
        pane.record(HotkeyBinding(key: .v, modifiers: []))
        XCTAssertEqual(
            pane.toolNotice,
            ToolShortcutRecording.conflictNotice("v", holder: .select)
        )
        XCTAssertEqual(model.toolShortcuts[.blur], "B", "the refusal leaves the map untouched")
        XCTAssertNil(pane.recordingTool, "one keystroke ends one recording regardless of the outcome")
    }

    func testRecordingCancelsWithoutTouchingTheMapAndNeverOverlaps() {
        let model = makeModel()
        let toolRecording = ToolKeyRecording()
        let pane = ShortcutsPane(model: model, cardsWidth: 600, toolRecording: toolRecording)

        pane.startToolRecording(.pen)
        pane.cancelRecording()
        XCTAssertEqual(pane.recordingTool, nil, "esc (the keycap's cancel) ends the recording")
        XCTAssertEqual(model.toolShortcuts[.pen], "P", "a cancelled recording leaves the map exactly as it was")

        pane.startToolRecording(.pen)
        // A tool key recording and a global binding recording never stand at
        // the same time — arming one ends the other.
        pane.startRecording(.pin)
        XCTAssertEqual(pane.recordingTool, nil, "arming a global row ends any tool key recording")
        pane.cancelRecording()
    }

    // MARK: S9 — Restore Defaults

    func testRestoreDefaultsResetsBothStoredMaps() {
        let model = makeModel()
        var hotkeys = model.hotkeys
        guard case .success = hotkeys.assigning(
            HotkeyBinding(key: .nine, modifiers: [.command, .shift]), to: .pin
        ) else { return XCTFail("the fixture rebind must go through") }
        model.hotkeys = hotkeys
        var map = model.toolShortcuts
        guard case .success = map.assigning("Z", to: .laser) else {
            return XCTFail("the fixture rebind must go through")
        }
        model.toolShortcuts = map

        let toolRecording = ToolKeyRecording()
        let pane = ShortcutsPane(model: model, cardsWidth: 600, toolRecording: toolRecording)
        pane.restoreDefaults()

        XCTAssertEqual(model.hotkeys, .standard, "Restore Defaults resets the global bindings")
        XCTAssertEqual(model.toolShortcuts, .standard, "Restore Defaults resets the tool map")
        XCTAssertNil(pane.recordingTool, "Restore Defaults ends any recording")
    }

    // MARK: S7 — Recognise Text records like the others

    func testRecogniseTextRowRecordsRefusesAndRestoresLikeTheOthers() {
        let model = makeModel()
        let recorder = ShortcutRecording(model: model)
        let pane = ShortcutsPane(model: model, cardsWidth: 600, recorder: recorder)

        // Accepted like any other row: the keycap records into the ONE stored map.
        recorder.start(.recognizeText)
        XCTAssertEqual(recorder.recording, .recognizeText, "clicking the keycap arms the gesture's recording")
        pane.record(HotkeyBinding(key: .nine, modifiers: [.control, .option]))
        XCTAssertEqual(recorder.recording, nil, "one keystroke ends one recording")
        XCTAssertEqual(
            model.hotkeys[.recognizeText], HotkeyBinding(key: .nine, modifiers: [.control, .option]),
            "the capture goes through the map's own assignment into the stored binding"
        )

        // Refused like any other row: a binding another action holds is named,
        // with the exact wording every other row gets, and the map keeps the
        // previous value. The binding the gesture holds now is the one every
        // other action must be refused.
        recorder.start(.whiteboard)
        pane.record(HotkeyBinding(key: .nine, modifiers: [.control, .option]))
        XCTAssertEqual(
            recorder.notice,
            "⌃⌥9 is already used by Recognise Text.",
            "the conflict refusal names Recognise Text"
        )
        XCTAssertEqual(model.hotkeys[.whiteboard], HotkeyAction.whiteboard.defaultBinding)

        // Restore Defaults puts the shipped ⇧⌘0 back.
        pane.restoreDefaults()
        XCTAssertEqual(
            model.hotkeys[.recognizeText], TextRecognitionHotkeyDefaults.binding,
            "Restore Defaults covers the newest row exactly like the rest"
        )
    }

    // MARK: S10 — the feature panes' chips are recorders over the SAME stored binding

    func testPointerHighlightAndWhiteboardChipsReadTheLiveBinding() {
        XCTAssertEqual(
            MarkerPane.headerChipSpecs(.standard).map(\.label), ["Pointer Highlight"],
            "S10: the Pointer Highlight header carries the pane's own chip"
        )
        XCTAssertEqual(
            MarkerPane.headerChipSpecs(.standard).map(\.title), ["⌥⇧M"],
            "S10: the Pointer Highlight header shows the live binding, not a hardcode"
        )
        XCTAssertEqual(
            WhiteboardPane.headerChipSpecs(.standard).map(\.label), ["Whiteboard"],
            "S10: the Whiteboard header carries the pane's own chip"
        )
        XCTAssertEqual(
            WhiteboardPane.headerChipSpecs(.standard).map(\.title), ["⌥⇧W"],
            "S10: the Whiteboard header shows the live binding, not a hardcode"
        )
        var rebound = HotkeyBindings.standard
        guard case .success = rebound.assigning(
            HotkeyBinding(key: .nine, modifiers: [.option, .shift]), to: .pointerHighlight
        ) else { return XCTFail("the fixture rebind must go through") }
        XCTAssertEqual(
            MarkerPane.headerChipSpecs(rebound)[0].title, "⌥⇧9",
            "a rebind moves the header's chip the moment the stored map changes"
        )
    }

    func testTheFeaturePaneSubtitlesDropTheHardcodedBindings() {
        XCTAssertFalse(
            MarkerPane.subtitle.contains("⌥⇧M"),
            "S10: the subtitle no longer repeats the stale hardcoded ⌥⇧M — the chip carries the live key"
        )
        XCTAssertFalse(
            WhiteboardPane.subtitle.contains("⌥⇧W"),
            "S10: the subtitle no longer repeats the stale hardcoded ⌥⇧W — the chip carries the live key"
        )
    }

    func testAFeaturePaneChipStartsRecordsAndCancelsOverTheStoredMap() {
        let model = makeModel()
        let recorder = ShortcutRecording(model: model)
        let row = ShortcutChipRow(model: model, chips: [("Draw", .drawOverlay)], recorder: recorder)

        XCTAssertEqual(row.recording, nil, "nothing records before a click")
        row.start(.drawOverlay)
        XCTAssertEqual(row.recording, .drawOverlay, "clicking the keycap begins the recording")

        row.cancel()
        XCTAssertEqual(row.recording, nil, "esc (the keycap's cancel) ends it")
        XCTAssertEqual(
            model.hotkeys[.drawOverlay], HotkeyAction.drawOverlay.defaultBinding,
            "the cancel leaves the map as it was"
        )

        row.start(.drawOverlay)
        let conflict = HotkeyBinding(key: .m, modifiers: [.option, .shift])
        row.capture(conflict)
        XCTAssertEqual(
            row.notice,
            "\(conflict.displayTitle) is already used by Pointer Highlight.",
            "the chip's capture runs the same validation — and keeps today's conflict wording"
        )
        XCTAssertEqual(
            model.hotkeys[.drawOverlay], HotkeyAction.drawOverlay.defaultBinding,
            "the refusal leaves the map untouched"
        )
    }

    func testAFeaturePaneChipEditsTheSameBindingTheShortcutsRowShows() {
        let model = makeModel()
        let recorder = ShortcutRecording(model: model)
        let row = ShortcutChipRow(model: model, chips: [("Pin", .pin)], recorder: recorder)
        let binding = HotkeyBinding(key: .seven, modifiers: [.command, .control])
        row.start(.pin)
        row.capture(binding)

        XCTAssertEqual(model.hotkeys[.pin], binding, "the chip edits the stored binding directly")
        // The Shortcuts pane over the SAME model reads — and would edit — the
        // one value the chip wrote: one stored binding, two editors (S10).
        XCTAssertEqual(
            binding.displayTitle,
            ShortcutsPane(model: model, cardsWidth: 600).bindingTitle(for: .pin),
            "the Shortcuts row shows exactly what the chip stored"
        )
    }

    // MARK: A recording cap keeps its row's height

    /// The height a While drawing row takes in a column `width` wide.
    private func rowHeight(recording: Bool, width: CGFloat) -> CGFloat {
        let row = SettingRow(
            title: "Cursor",
            content: SettingsKeycap(title: "V", recording: recording, start: {})
        )
        let host = NSHostingController(rootView: row)
        return host.sizeThatFits(in: CGSize(width: width, height: 10_000)).height
    }

    /// Recording in a narrow While drawing column used to squeeze the
    /// "Recording…" face to a sliver that wrapped one letter per line, a tall
    /// empty box that pushed the whole column down. Where the row has room the
    /// caption stays beside the cap and the row keeps its height; where it
    /// does not, the caption drops under the cap and adds one caption line.
    func testARecordingKeycapNeverWrapsIntoATallBox() {
        let wide = CGFloat(600)
        XCTAssertEqual(rowHeight(recording: true, width: wide), rowHeight(recording: false, width: wide),
                       accuracy: 1, "with room, the caption sits beside the cap")
        for width in [CGFloat(330), 280, 240] {
            let idle = rowHeight(recording: false, width: width)
            let recording = rowHeight(recording: true, width: width)
            XCTAssertLessThanOrEqual(recording, idle + 20,
                                     "a recording row at \(width) pt grows by one caption line at most (idle \(idle), recording \(recording))")
        }
    }
}
