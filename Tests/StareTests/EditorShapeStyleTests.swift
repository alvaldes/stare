import AppKit
import SwiftUI
import XCTest

@testable import Stare
@testable import StareCore

/// T5/S6: the shape tools carry their style menus without new bar width —
/// Rectangle, Ellipse and Arrow each hold a small chevron inside their own
/// button's bottom-right corner (the cell stays 28×26); a click on the
/// chevron or a right click on the cell opens the menu the way the Save
/// split's chevron and the spotlight's context menu already work.
/// Rectangle and Ellipse share ONE fill value (`EditorState.shapesFilled`,
/// the one key `9` toggles) and both icons draw filled when it is on; the
/// Arrow icon shows the chosen head (`EditorState.arrowHeadStyle`). Picking
/// an option also arms that tool, `9` and `0` work in the editor exactly as
/// in the overlay, and the minted mark carries the armed style.
///
/// S9 is pinned here against the same bar: without the explicit opt-in the
/// drawing bar draws today's cell — no chevron, no menu, no icon change.
@MainActor
final class EditorShapeStyleTests: XCTestCase {
    // MARK: - Fixtures

    private func solidImage(width: Int = 300, height: Int = 200) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(gray: 0.5, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    /// A real style cell — the AppKit-backed view the opted-in bar hosts for
    /// the shape tools — so menu and press routes are the user's, not a copy.
    private func shapeCell(
        _ tool: Tool,
        state: EditorState = EditorState(),
        file: StaticString = #filePath, line: UInt = #line
    ) throws -> ShapeStyleToolButtonView {
        try XCTUnwrap(
            ShapeStyleToolButtonView(state: state, tool: tool, marked: true, pick: nil),
            "the shape cell must build", file: file, line: line)
    }

    /// The menu a right click on the cell opens, read off the real route.
    private func menu(on cell: NSView, file: StaticString = #filePath, line: UInt = #line) throws -> NSMenu {
        let press = try XCTUnwrap(NSEvent.mouseEvent(
            with: .leftMouseDown, location: CGPoint(x: cell.bounds.midX, y: 5),
            modifierFlags: [], timestamp: 0, windowNumber: cell.window?.windowNumber ?? 0,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1),
            file: file, line: line)
        return try XCTUnwrap(
            cell.menu(for: press), "the shape cell must carry a context menu", file: file, line: line)
    }

    private func pick(_ item: NSMenuItem, file: StaticString = #filePath, line: UInt = #line) throws {
        _ = try XCTUnwrap(item.target).perform(try XCTUnwrap(item.action), with: item)
    }

    private func item(_ title: String, in menu: NSMenu) throws -> NSMenuItem {
        try XCTUnwrap(menu.items.first { $0.title == title }, "menu must offer “\(title)”")
    }

    private struct Editor {
        let canvas: CaptureEditorCanvas
        let state: EditorState
        let window: NSWindow
    }

    /// A real canvas over a real capture — never ordered front, no full-screen
    /// window can appear from a test.
    private func makeEditor() -> Editor {
        let canvas = CaptureEditorCanvas(image: solidImage())
        let state = EditorState()
        canvas.state = state
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 300, height: 200),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = canvas
        return Editor(canvas: canvas, state: state, window: window)
    }

    private func key(_ editor: Editor, characters: String) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: editor.window.windowNumber, context: nil,
            characters: characters, charactersIgnoringModifiers: characters,
            isARepeat: false, keyCode: 0))
    }

    /// A real mark drag through the canvas, answering the committed stroke.
    private func dragMark(_ editor: Editor) throws -> Stroke {
        func event(_ type: NSEvent.EventType, at point: CGPoint) throws -> NSEvent {
            try XCTUnwrap(NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: 0,
                windowNumber: editor.window.windowNumber, context: nil,
                eventNumber: 0, clickCount: 1, pressure: 1))
        }
        let inset = CGRect(x: 90, y: 60, width: 120, height: 80)
        editor.canvas.mouseDown(with: try event(.leftMouseDown, at: inset.origin))
        editor.canvas.mouseDragged(with: try event(.leftMouseDragged, at: CGPoint(x: inset.maxX, y: inset.maxY)))
        editor.canvas.mouseUp(with: try event(.leftMouseUp, at: CGPoint(x: inset.maxX, y: inset.maxY)))
        return try XCTUnwrap(
            editor.canvas.marks.first { $0.tool == editor.state.tool }, "the drag must commit a mark")
    }

    // MARK: - The style menus themselves (S6)

    func testTheShapeCellsOfferExactlyTheOwnersTitlesWithTheArmedOneChecked() throws {
        for (tool, titles) in [
            (Tool.rectangle, ["Outline", "Filled"]),
            (Tool.ellipse, ["Outline", "Filled"]),
            (Tool.arrow, ["Open head", "Filled head"]),
        ] {
            let state = EditorState()
            state.tool = tool
            let cell = try shapeCell(tool, state: state)
            let openedMenu = try menu(on: cell)
            XCTAssertEqual(
                openedMenu.items.map(\.title), titles,
                "\(tool) must offer exactly the owner's titles")
            // The shipped state is Outline / Open head: the first item is the
            // armed one everywhere.
            XCTAssertEqual(openedMenu.items.first?.state, .on, "the armed choice is checked")
            XCTAssertNotEqual(openedMenu.items.dropFirst().first?.state, .on)

            // And after arming a style, the rebuilt menu moves the checkmark —
            // the menu is built fresh per invocation, the spotlight's rule.
            state.shapesFilled = true
            state.arrowHeadStyle = .filled
            let armedMenu = try menu(on: cell)
            XCTAssertEqual(armedMenu.items.dropFirst().first?.state, .on, "the armed style is the checked one")
            XCTAssertEqual(armedMenu.items.first?.state, .off)
        }
    }

    func testPickingAStyleSetsTheStateAndArmsThatTool() throws {
        // Rectangle/Ellipse share the one fill value.
        for tool in [Tool.rectangle, .ellipse] {
            let state = EditorState()
            state.tool = .pen
            let cell = try shapeCell(tool, state: state)
            try pick(try item("Filled", in: menu(on: cell)))
            XCTAssertEqual(state.shapesFilled, true, "Filled sets the shared fill")
            XCTAssertEqual(state.tool, tool, " choosing also arms the tool")
            XCTAssertEqual(state.captureSelection, .tool(tool), "the tool is the marked one afterwards")

            let cell2 = try shapeCell(tool, state: state)
            try pick(try item("Outline", in: menu(on: cell2)))
            XCTAssertEqual(state.shapesFilled, false)
            XCTAssertEqual(state.captureSelection, .tool(tool))
        }

        let state = EditorState()
        state.tool = .pen
        let cell = try shapeCell(.arrow, state: state)
        try pick(try item("Filled head", in: menu(on: cell)))
        XCTAssertEqual(state.arrowHeadStyle, .filled, "Filled head sets the head")
        XCTAssertEqual(state.captureSelection, .tool(.arrow), "the tool is the marked one afterwards")
        try pick(try item("Open head", in: menu(on: cell)))
        XCTAssertEqual(state.arrowHeadStyle, .open)
        XCTAssertEqual(state.captureSelection, .tool(.arrow))
    }

    func testAPlainClickArmsTheToolLikeEveryToolButton() throws {
        let state = EditorState()
        let cell = try shapeCell(.rectangle, state: state)
        // The top-left corner is the glyph's own face, never the chevron.
        let event = try XCTUnwrap(NSEvent.mouseEvent(
            with: .leftMouseDown, location: CGPoint(x: cell.bounds.minX + 4, y: cell.bounds.maxY - 4),
            modifierFlags: [], timestamp: 0, windowNumber: (cell.window?.windowNumber ?? 0),
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        cell.mouseDown(with: event)
        XCTAssertEqual(state.tool, .rectangle, "the plain click arms the tool")
        XCTAssertEqual(state.captureSelection, .tool(.rectangle))
        XCTAssertEqual(state.shapesFilled, false, "and the style menu stays shut (no pick)")
    }

    // MARK: - One fill value shared by Rectangle and Ellipse (S6)

    func testTheFillIsOneValueSharedByRectangleAndEllipse() throws {
        let state = EditorState()
        let ellipseCell = try shapeCell(.ellipse, state: state)
        try pick(try item("Filled", in: menu(on: ellipseCell)))
        XCTAssertEqual(state.shapesFilled, true, "the Ellipse menu turned the shared fill on")

        // One value: the Rectangle icon the bar asks for, drawn from the same
        // state, is the filled variant now — without touching the Ellipse menu.
        XCTAssertEqual(
            ToolbarView.styleGlyph(for: .rectangle, shapesFilled: state.shapesFilled, arrowHeadStyle: state.arrowHeadStyle),
            .symbol("rectangle.fill"))
        XCTAssertEqual(
            ToolbarView.styleGlyph(for: .ellipse, shapesFilled: state.shapesFilled, arrowHeadStyle: state.arrowHeadStyle),
            .symbol("circle.fill"))

        // The rebuilt Rectangle menu shows the fill from the Ellipse pick.
        let rectangleCell = try shapeCell(.rectangle, state: state)
        XCTAssertEqual(try menu(on: rectangleCell)
            .items.first { $0.state == .on }?.title, "Filled")
    }

    func testTheStyleGlyphSeamNamesTheVariantsTheBarDraws() throws {
        XCTAssertEqual(
            ToolbarView.styleGlyph(for: .rectangle, shapesFilled: false, arrowHeadStyle: .open),
            .symbol("rectangle"), "the outline rectangle keeps today's silhouette")
        XCTAssertEqual(
            ToolbarView.styleGlyph(for: .arrow, shapesFilled: false, arrowHeadStyle: .open),
            .arrow(filledHead: false), "the open-head arrow keeps today's silhouette")
        XCTAssertEqual(
            ToolbarView.styleGlyph(for: .arrow, shapesFilled: false, arrowHeadStyle: .filled),
            .arrow(filledHead: true), "the icon shows the chosen head")
        XCTAssertNil(
            ToolbarView.styleGlyph(for: .pen, shapesFilled: true, arrowHeadStyle: .filled),
            "every other tool keeps `tool.symbolName`")
        XCTAssertNil(ToolbarView.styleMenuTitles(for: .pen), "non-shape tools carry no style menu")
    }

    func testTheShapeCellStaysItsNeighboursSize() throws {
        // The chevron lives INSIDE the cell (S6): 28×26, the tool cell's own
        // footprint — the bar must not get wider.
        let cell = try shapeCell(.rectangle, state: EditorState())
        XCTAssertEqual(cell.intrinsicContentSize, CGSize(width: 28, height: 26))
        XCTAssertEqual(cell.bounds.size, CGSize(width: 28, height: 26))
    }

    // MARK: - `9` and `0` in the editor, as in the overlay (S6)

    func testNineTogglesTheFillThroughARealKeyToTheCanvas() throws {
        let editor = makeEditor()
        editor.canvas.keyDown(with: try key(editor, characters: "9"))
        XCTAssertEqual(editor.state.shapesFilled, true)
        editor.canvas.keyDown(with: try key(editor, characters: "9"))
        XCTAssertEqual(editor.state.shapesFilled, false)
    }

    func testZeroCyclesTheHeadThroughARealKeyToTheCanvas() throws {
        let editor = makeEditor()
        editor.canvas.keyDown(with: try key(editor, characters: "0"))
        XCTAssertEqual(editor.state.arrowHeadStyle, .filled)
        editor.canvas.keyDown(with: try key(editor, characters: "0"))
        XCTAssertEqual(editor.state.arrowHeadStyle, .open)
    }

    // MARK: - The minted mark carries the armed style (S6)

    func testARectangleMintedAfterChoosingFilledCarriesTheFill() throws {
        let editor = makeEditor()
        editor.state.tool = .pen
        // The user picks "Filled" from the Rectangle cell's menu: it sets the
        // shared fill and arms the tool. Then the drag mints.
        let cell = try shapeCell(.rectangle, state: editor.state)
        try pick(try item("Filled", in: menu(on: cell)))
        XCTAssertEqual(editor.state.tool, .rectangle, "the pick armed the tool")
        let mark = try dragMark(editor)
        XCTAssertEqual(mark.tool, .rectangle)
        XCTAssertTrue(mark.isFilled, "the mark carries the armed fill")
    }

    func testAnArrowMintedAfterChoosingFilledHeadCarriesTheHead() throws {
        let editor = makeEditor()
        editor.state.tool = .pen
        let cell = try shapeCell(.arrow, state: editor.state)
        try pick(try item("Filled head", in: menu(on: cell)))
        XCTAssertEqual(editor.state.tool, .arrow, "the pick armed the tool")
        let mark = try dragMark(editor)
        XCTAssertEqual(mark.tool, .arrow)
        XCTAssertEqual(mark.arrowHead, .filled, "the mark carries the armed head")
    }

    func testAnUnstyledDragKeepsOutlineAndOpen() throws {
        let editor = makeEditor()
        editor.state.tool = .rectangle
        let mark = try dragMark(editor)
        XCTAssertEqual(mark.tool, .rectangle)
        XCTAssertFalse(mark.isFilled, "no style picked: the mark stays outline")
    }

    // MARK: - S9: the shared bar keeps today's behaviour by default

    /// A real bar in a real small borderless window, laid out the way the
    /// spotlight tests host it — never fullscreen, ordered out in `defer`.
    private func hostedBar(optedIn: Bool) throws -> (NSWindow, NSView) {
        let state = EditorState()
        state.tool = .pen
        state.toolbarTools = ToolbarToolLayout(
            items: ToolbarToolLayout.itemsWithFamilySeparators(Tool.allCases), pool: [])
        let hosting = NSHostingView(
            rootView: ToolbarView(
                state: state, onUndo: {}, onRedo: {}, onClear: {}, onDone: {},
                shapeStyleMenus: optedIn))
        hosting.frame = CGRect(origin: .zero, size: hosting.fittingSize)
        hosting.layoutSubtreeIfNeeded()
        let window = NSWindow(
            contentRect: hosting.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.confineToPrimaryScreen()
        window.contentView = hosting
        window.orderFrontRegardless()
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        hosting.layoutSubtreeIfNeeded()
        return (window, hosting)
    }

    func testTheDefaultBarDrawsNoShapeStyleCellAndNoMenu() throws {
        let (window, root) = try hostedBar(optedIn: false)
        defer { window.orderOut(nil) }
        var stack: [NSView] = [root]
        while let view = stack.popLast() {
            stack.append(contentsOf: view.subviews)
            XCTAssertFalse(
                view is ShapeStyleToolButtonView,
                "the default bar must draw no style cell anywhere (S9)")
        }
    }

    func testTheOptedInBarHostsTheCellsAtTheirNeighboursSize() throws {
        let (window, root) = try hostedBar(optedIn: true)
        defer { window.orderOut(nil) }
        var cells: [ShapeStyleToolButtonView] = []
        var stack: [NSView] = [root]
        while let view = stack.popLast() {
            if let cell = view as? ShapeStyleToolButtonView { cells.append(cell) }
            stack.append(contentsOf: view.subviews)
        }
        let shapeTools = Tool.toolbarGroups.flatMap({ $0 }).filter { ToolbarView.styleMenuTitles(for: $0) != nil }
        XCTAssertEqual(
            Set(cells.compactMap(\.tool)), Set(shapeTools),
            "the opted-in bar hosts a style cell for every shape tool — and only for them")
        for cell in cells {
            XCTAssertEqual(
                cell.frame.size, CGSize(width: 28, height: 26),
                "the style cell keeps the tool cell's footprint — the bar must not get wider (measured \(cell.frame.size))")
            XCTAssertNotNil(
                cell.menu(for: nil), "the cell carries the style menu for the right-click route")
        }
    }

    // MARK: - The editor's chrome opts in (S9)

    func testTheEditorChromeOptsIntoTheStyleMenus() throws {
        let content = CaptureEditorContent(
            image: solidImage(width: 120, height: 90),
            capture: .standard,
            redactionStyle: .blur)
        let toolbar = content.chrome.rootView.chromeToolbar
        XCTAssertTrue(toolbar.shapeStyleMenus, "the editor's chrome turns the style menus on")
    }
}
