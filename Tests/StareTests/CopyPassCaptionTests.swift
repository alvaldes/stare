import XCTest

@testable import Stare
import StareCore

/// T7/S11: the copy pass. Every row keeps at most ONE short detail line and
/// every multi-line caption shrinks to ONE line. The pins read each pane's
/// own string constant — the seam the panes render with (the pool card's
/// pattern), so a caption that drifts away from the pinned words fails here
/// without any test reading SwiftUI internals.
///
/// The two assignments the T6 report left open are the first pins:
/// the Marker Highlight Shape card's caption still carried a hardcoded
/// `(⌥⇧M)` (S10 had dropped the hardcode from the subtitles but not from
/// this caption), and the Toolbar stage note read "hide it with the more
/// tools", which the pool card it describes names "More tools". The rest
/// pin every caption this pass shortened or re-covered, each in ONE line.
final class CopyPassCaptionTests: XCTestCase {

    // MARK: The T6 report's Shape card caption (the hardcoded ⌥⇧M)

    /// The caption is one short line, no longer mentions any key —
    /// the header's chip carries the binding live (S10), so a rebind
    /// cannot stale it — and it keeps the sentence's surviving core truth.
    func testTheShapeCardCaptionDropsTheHardcodedKeyAndStaysOneLine() {
        let caption = MarkerPane.shapeCardCaption
        XCTAssertFalse(caption.contains("⌥"), "the caption no longer names any key — the header's chip carries the live binding (S10)")
        XCTAssertFalse(caption.contains("presentation"), "the caption keeps the highlight, not the pull-up mode's spelling")
        XCTAssertTrue(caption.contains("Never takes focus"), "S12: the sentence's surviving core fact stays")
        XCTAssertFalse(caption.contains("\n"), "S11: one short line")
    }

    // MARK: The Toolbar stage note named the card with the wrong words

    func testTheToolbarStageNoteNamesTheCardItDescribes() {
        XCTAssertEqual(
            ToolbarPane.stageNote,
            "Drag one off the bar to hide it in More tools.",
            "the pinned region's note names the card the drag hides a tool into"
        )
    }

    // MARK: The shrunk multi-line captions, each one line

    func testTheCaptionsThatShrankAreOneLineOfTheFactsTheirRowsMiss() {
        XCTAssertEqual(
            DrawingPane.startingInkCardCaption,
            "The ink persists across launches; while drawing the number keys still switch it.",
            "the ink swatches row's own detail left the card's caption"
        )
        XCTAssertEqual(
            DrawingPane.toolBehaviourCardCaption,
            "The redaction persists across launches.",
            "the laser fact is the Laser row's own caption, never a second spelling"
        )
        XCTAssertEqual(
            GeneralPane.updatesCardCaption,
            "Stare is not notarized — checking never installs anything; Download names the latest release.",
            "S3's notarized fact stays, and the Download link carries the how-to"
        )
        XCTAssertEqual(
            ToolbarPane.placementCardCaption,
            "The bar moves the moment you pick, and right-clicking the ⠇⠇ handle always returns it.",
            "the palette clause is the Palette opens row's own detail"
        )
        XCTAssertEqual(
            DrawingPane.keepMarksRowDetail,
            "Your marks survive until the Mac restarts, and the board's pages a restart too. Turning it off discards what was stored.",
            "one line, naming what survives: since the board outlived a reboot (98f069f) only the marks stop at a restart"
        )
        XCTAssertEqual(
            CapturePane.templateRuleCaption,
            "Templates apply to folder saves. While a template is set it builds the whole file name.",
            "the prefix handover is what the chain renders when the template clears"
        )
        XCTAssertEqual(
            CapturePane.templateRowDetail,
            "Tokens: {date} · {time} · {app} · {display}, plus letters, numbers, hyphen, underscore and dot. The extension is added automatically.",
            "the refusal line is its own hint's, not the typed line's"
        )
    }

    // MARK: The one-line captions this pass left standing (S12)

    func testTheOneLineCaptionsStayAsThePanesRenderThem() {
        XCTAssertEqual(
            CapturePane.fileSaveNote,
            "Format, name and size apply when Save a file is on.",
            "S3's save note, untouched by the copy pass"
        )
        XCTAssertEqual(
            ToolbarPane.poolCardHelp,
            "The bar's hidden tools, one click away while drawing, and they keep their shortcuts. Drag one onto the bar to bring it back, drag a bar tool onto a spot here to hide it; right-click a separator on the bar to remove it.",
            "T5's one line, untouched"
        )
        XCTAssertEqual(
            DrawingPane.laserRowCaption,
            "Laser marks fade out and never appear in a capture.",
            "every shorter row's line stays"
        )
        XCTAssertEqual(
            DrawingPane.redactionRowDetail,
            "What a blur mark paints over what it covers.",
            "allowed to run one line"
        )
        XCTAssertEqual(
            DrawingPane.whereYouDrawCardCaption,
            "One display per session — Focused app and Under the pointer are read when it starts, and the canvas stays there until it ends.",
            "the one-display resolution timing in one line (T6/S8)"
        )
        XCTAssertEqual(
            CapturePane.areaCardCaption,
            "Both are view chrome while you frame a capture; they never appear in the saved image.",
            "one line, untouched"
        )
    }
}
