<div align="center">

<img src="Resources/app-icon.svg" width="112" alt="Stare app icon">

# Stare

**Draw on your screen, then paste it anywhere.**

An open-source menu bar app for macOS. Press `⌥⇧A` to draw over any app,
press `S` to capture the screen with your marks, and paste the image into a
chat, an issue or a doc.

[**Website**](https://stare.alvaldes.workers.dev) ·
[**Try it in your browser**](https://stare.alvaldes.workers.dev/#try) ·
[**Download**](https://github.com/alvaldes/stare/releases/latest)

<a href="https://stare.alvaldes.workers.dev">
  <img src="docs/assets/landing-hero.png" alt="Stare: draw on your screen, then paste it anywhere" width="860">
</a>

</div>

## Three keys, start to finish

From "look at this" to an image in someone's chat, without leaving your keyboard.

1. **Press `⌥⇧A`.** A clear sheet covers your screen, even full-screen apps.
   The app underneath keeps focus.
2. **Mark it up.** Arrows, highlights, boxes, numbered steps, a blur and a
   spotlight, in eight inks. Every tool is one key.
3. **Press `S`, then paste.** Your screen and your marks land on a card in the
   corner. Copy it, save it or drag it out. `⇧S` takes just an area, `⌥S` one
   window.

**Presenting? Point at it.** Press `⌥⇧M` and a highlight follows your pointer, so
everyone watching your screen knows where to look. Clicks and focus stay with
the app you're presenting.

Lives in the menu bar · No account to create · Captures stay on your Mac · Open source

## Install

Stare runs on **macOS 26 or later**.

```sh
brew install --cask alvaldes/tap/stare
```

Or download [Stare.dmg](https://github.com/alvaldes/stare/releases/latest/download/Stare.dmg),
open it and drag Stare to Applications.

<details>
<summary>First launch from a browser download</summary>

Stare is not notarized (there is no Apple Developer account behind it), so a
DMG downloaded in a browser is stopped the first time you open it. Choose
**Done**, then open **System Settings → Privacy & Security** and click
**Open Anyway** next to "Stare.app" was blocked. Removing the quarantine flag
also works:

```sh
xattr -d com.apple.quarantine /Applications/Stare.app
```

Homebrew does not quarantine its downloads, so `brew install --cask` opens
Stare without this step.

</details>

**Permissions.** Drawing works without any permission. To capture the screen,
Stare asks for **Screen Recording** once (System Settings → Privacy & Security →
Screen Recording), and updates keep the grant.

**First run.** The first time Stare starts, a setup guide shows the app icon
and one line about what Stare does, then the permission it needs — Screen
Recording — and why. Its button opens System Settings right at the Screen
Recording pane, so you only have to flip the switch. When you come back, Stare
notices the grant on its own, enables **Continue**, and Continue opens
Settings. If macOS granted the permission but the running session cannot see
it yet, the guide offers a **Restart Stare** button. Closing the guide without
granting still marks it as seen — it never reopens by itself — and you can
reopen it any time from Settings → General → **Open the Guide**.

## Every tool is one key away

| Keys | What they do |
| --- | --- |
| `⌥⇧A` | Start drawing over any app |
| `⌥⇧W` | Open the whiteboard |
| `⌥⇧M` | Point at things with the pointer highlight |
| `⌥⇧P` | Pin your marks so clicks pass through |
| `⌥⇧I` | Open the capture history — pick one to copy it to the clipboard; with the whiteboard open, the pick pastes it onto the current page instead |
| `⌘⇧0` | Recognise the text and QR code in an area you drag — on-device, straight to the clipboard; the screen dims the moment you press, the pointer becomes the same crosshair the area capture uses, and a magnifier follows the drag so the exact pixel edge is visible; `Esc` or a second press cancels it |
| `⌘⇧1` | Capture a whole display without entering any mode: one display and it captures it straight away, several and every display is marked with a blue border, hovering one says “Click to capture” and a click captures that display. `Esc` cancels, and nothing from Stare is ever in the picture |
| `⌘⇧2` | Capture one window: the pointer highlights the window under it and a click captures that one — only what is on screen can be chosen, and clicking where nothing is leaves the picker up. `Esc` cancels |
| `⌘⇧4` | Drag an area to capture, exactly the gesture `⇧S` gives you inside drawing mode — frozen frame, magnifier, `Esc` to cancel — reached without entering the overlay first |
| `P` `H` `A` `L` `R` `O` | Pen, highlighter, arrow, line, rectangle, ellipse |
| `T` `N` `B` `D` `F` `E` | Text, numbered step, blur, spotlight, laser, eraser |
| `T` `N` `F` `B` `E` | Text, numbered step, laser, blur (hides content — pixelate instead, below), eraser |
| `C` | Crop, in the capture editor |
| `1`–`8` | Red, orange, yellow, green, blue, purple, white, black |
| `9` · `0` | Toggle whether the next shape is filled · cycle the next arrow's head (plain open, then filled) |
| The tool's key again | With Blur, Arrow, Rectangle or Ellipse armed, its key again cycles its style: Pixelate, Secure, Smooth, Black Out · open head, filled head · outline, filled |
| `S` · `⇧S` · `⌥S` | Capture the display · drag to capture an area · capture the front window |
| `⌘Z` · `⇧⌘Z` | Undo · redo |
| `Esc` | Clear and leave |

The bar's **more button** — three dots — holds the tools that are not the main
ones: line, numbered step, blur, spotlight and laser ship behind it, so the bar
stays short, most of all when it stands vertical, and every one of them is still
one click away and keeps its own key wherever it lives. Click it and a small
panel opens beside the bar, toward the middle of the screen rather than off the
edge it is docked to; picking a tool closes it again, and the button then shows
that tool's icon, so the bar always says which tool is armed. Settings → Toolbar
decides what sits on the bar and what hides behind the button.

<details>
<summary>More shortcuts</summary>

| Where | Keys |
| --- | --- |
| Drawing | Hold `⇧` for a straight line with the pen or highlighter, or a square or circle with the rectangle or ellipse · with the pointer tool, drag a box to select everything under it and hold `⇧` to add to the selection · hold `⇧` while dragging a capture area (`⇧S`) to force a square · the `⇧S` area drag runs on a frozen frame that exists before you press it — the screen as it was when you entered drawing mode, refreshed in the background after each capture — so what you see while choosing is the frame that gets captured no matter how short the drag is, a magnifier follows the pointer over the frozen frame so the exact pixel edge is visible (without Screen Recording the drag runs live and the magnifier stays away) — and `Esc` cancels the drag and brings the live screen back |
| Drawing | The `⇧S` area capture remembers the last rectangle for the session: press `⇧S` again and the old area is already framed — `Return` captures it as is, dragging chooses a new one — and leaving the overlay forgets it |
| Drawing | `Esc` clears the marks, and `⌘Z` brings back everything it cleared |
| Drawing | Click Blur, Arrow, Rectangle or Ellipse and a small style strip slides out beside the bar (under it in the capture editor) with that tool's choices, one click each: the blur's four modes, the arrow's open or filled head, and outline or filled for the shapes; the tool's button shows the armed style. A mark already drawn keeps its style; the strip sets what the next one uses. It closes when the pointer leaves the tool and the strip, or with a second click on the tool, and arming a tool by its key does not open it. A tool picked from behind the more button gets a cell of its own beside it while it is armed, so the more button keeps its dots. The strip steps aside while the more button's panel is open |
| Drawing | `9` toggles whether the next rectangle or ellipse is drawn filled or as an outline, and `0` cycles the next arrow's head between the plain open head and a solid one — the style is a property of the mark, so each shape keeps whatever it was drawn with through undo, redo and the capture. The next text mark also starts with the style the last one was typed at (its size and ink) for the session, and leaving the overlay forgets it |
| Drawing | `V` selects what you painted: drag the body to move it, a corner to **deform** it — each axis follows the pointer on its own, so you can squeeze it narrow, stretch it wide or pull it out of shape — and hold `⇧` while dragging a corner for the shape it had, the one uniform resize that keeps its proportions. The knob above the mark rotates it. A text mark's font follows its box width, so its height follows that width too: its text stretches and squeezes sideways instead of turning tall and thin |
| Drawing | `D` arms the spotlight: drag a region and everything outside it dims — the region's ellipse stays clear and the dim fades away from it in one soft gradient, wider on a large region and tighter on a small one, settling at its deepest shade far from the light. While you are still dragging, the mark previews as a plain ellipse outline — the ellipse tool's own look, no dim on screen — and the dim paints the moment the mark is committed, so a capture always carries it. The spotlight is a mark like any other: undo, redo, the eraser, the pointer tool's move and the capture editor all treat it as one, it works on the whiteboard too, and it has no ink of its own — the number keys keep choosing inks while it is selected |
| Whiteboard | `⌘←` `⌘→` change page (going past the last one adds a page) · `⌘B` flips the page between white and black · hold space and drag to pan (the pointer becomes a grabbing hand) · pinch, `⌘` + scroll or `⌘+`/`⌘−` zooms, `⌘0` resets pan and zoom |
| Whiteboard | `S` captures the marks over the page colour, no Screen Recording needed · `Esc` closes the board and keeps the pages for the session |
| Capture card | At rest the card is just the picture; hover brings up its commands · its border is the timer: it drains over 5 s, freezes while the pointer is over the card and carries on from there when you leave (never with less than 1.5 s) · the labelled button is the step the capture has not taken yet — Save after a clipboard capture, Copy after a folder capture — and the corner beside it is Copy again or Show in Finder · 🔒 keeps the card open until you close it, out of the stack's limit, with its border full · 📌 pins the capture to the screen as a borderless always-on-top window beside the card and takes the card away (a locked card stays): drag it anywhere, scroll to resize, ⌥-scroll to change its opacity, ✕ closes it · ✕ closes the card (the capture stays on the clipboard, on disk and in the history) · click the picture to edit · drag it into another app · the pinned images stay on screen no matter what you open or close in Stare, and they never leave your machine |
| Recognise text | Drag the area and the text it holds — and a QR code, if that is what you framed — goes straight to the clipboard: recognition runs on-device with Vision, nothing is uploaded, and everything proceeds without opening a drawing session; the pointer is the crosshair for the whole gesture (it comes back whatever way the gesture ends) and a magnifier follows the drag, showing the display as the gesture opened so the exact pixel edge is visible the way the ⇧S area drag's magnifier does; a missing Screen Recording grant, a selection with nothing in it, or a failed read each say so on screen instead of ever touching your clipboard |
| Whiteboard | Captures land on the current page as image layers, as many as you like: pick one in the history (`⌥⇧I`), drag it off a capture card or a history row, or paste it with `⌘V` — each pans and zooms with the page, shows in captures and under blur marks · a selected capture wears the same frame as a mark: hold `⌥` and drag to move it or a corner to resize it, turn it by its knob, `⌫` removes it after an `⌥`-click selects it; the area selector and a multi-selection move captures and marks together · `⌘]` / `⌘[` bring forward and send backward, `⌥⌘]` / `⌥⌘[` bring to front and send to back, also in the right-click menu · a capture that came from the history or a card stays with the board, and the history will not erase it while a page uses it; an image pasted from anywhere else lasts for the session |
| Capture history | Arrows move between captures · `↵` picks one (copies it to the clipboard) · `Esc` closes · Clear empties it |
| Editor | Same tools and inks · `⌘Z` undo · `⇧⌘Z` redo · zoom and pan to annotate a fine detail: `⌘+`/`⌘−` zoom, `⌘0` resets to the fit, `⌘` + scroll or pinch zooms about the pointer, plain scroll or space-drag pans (the pointer becomes a hand) · tool keys never change · `Esc` cancels a crop, then closes · an applied crop stays editable: drag its edges to adjust it, and `⌘Z` returns the previous crop · drop or paste an image onto the window to stack it over the capture: hold `⌥` and drag to move it or a corner to resize it, `⌥`-click selects it, `⌫` removes it, `[` and `]` restack it, and what the canvas shows is exactly what saves — every step is one `⌘Z` (or `⇧⌘Z`) away |

All of these — the eight global shortcuts and each tool's key — can be
rebound in Settings. The card's 📌 button is what floats a capture and keeps
it on screen — its ✕ takes it down — while `⌥⇧I` opens the
capture history and `⌘⇧0` recognises text and QR codes where you drag
on-device.
The pin's lock has no key: it is the 🔒 on the pin itself, which stays
drawn and clickable even while locked. A fixed shortcut that cannot act
right now — a pin with nothing captured yet — says so on screen instead of
being a silent dead key.

</details>

## Settings

Every preference Stare has lives in its Settings window (**Settings…** in the
menu bar): a resizable window with a sidebar of eight panes — **General**
first, then the groups **Capture** (Capture, Backdrop), **Draw** (Drawing,
Toolbar, Pointer Highlight, Whiteboard) and **Keyboard** (Shortcuts). The
header shows the app, the version and a What's new link to the release notes,
and every change applies immediately.

- **General** — launch at login; update checks (how often, Check Now, and a Download link when a newer release is out — Stare is not notarized, so it never installs anything itself); the live Screen Recording status with its Refresh button, and an orange banner with **Open System Settings…** the moment capture cannot work (the General row carries an orange dot from any pane); and the setup guide.
- **Capture** — where captures go: copy to the clipboard and/or save to a file (one of them always stays on), into the folder the pane remembers; the file format (PNG or JPEG), the name template — build it from the tokens `{date}`, `{time}`, `{app}` and `{display}`, letters, numbers, hyphen, underscore and dot, the extension added automatically — with the saved name previewed live, and the save size (a Retina capture at its logical size or scaled to a maximum width, never upscaled; the clipboard always carries the full capture); what framing an area shows (the loupe and the edge guides, view chrome only); the history (thumbnail size, how many captures are remembered, Open History and a two-step Clear); and the capture card's corner, display and follow. The four capture shortcuts sit live in the header, and each one is a recorder.
- **Backdrop** — the picture behind a saved capture, shown live: the saved presets as chips beside the preview, the background (None, Gradient, Blurred, Colour, or your own wallpapers) with only that kind's swatches, and the frame — padding, corner radius, inset and one shadow slider where 0 turns it off, all in pixels. Applies to saved files; a copy to the clipboard stays the plain capture.
- **Drawing** — where you draw (one display: the one under the pointer by default, the main display, the focused app's display or a monitor you name; with the drawing frame), the ink drawing starts with, what survives between sessions (your marks until the Mac restarts, and the board's pages, which survive a restart too), and tool behaviour (what a blur mark paints over — Pixelate (blocks about a text line's cap height), Blur (secure) (the pixelate blurred over), Blur (smooth) (the audited gaussian blur) or Black Out — and how long the laser lasts). The Draw and Pin shortcuts sit live in the header.
- **Toolbar** — the live bar organiser: the bar itself with each tool's key beneath its icon, and the More tools pool (with its + Separator chip) holding what hides behind the bar's more button; below, the placement — orientation, which screen edge it docks to, where the palette opens, and a position reset.
- **Pointer Highlight** — the style of the highlight that follows the pointer: five shapes (Ring, Squircle, Rhombus, Dot, Spotlight), size up to 240 pt, band width, border style, opacity, glow, the click animation (Scale or Rotate), colour (the active ink or a fixed one) and idle fade, with a live preview drawn by the same renderer the overlay uses.
- **Whiteboard** — the page colour a new board opens with (White, Black or System — ⌘B flips the page you are on at any time), how many pages it opens with, and whether its border is drawn.
- **Shortcuts** — every shortcut Stare answers to, in one pane: the global ones grouped by task (Draw Over Screen, Pointer Highlight, Pin, Whiteboard; Capture Display, App, Area, History) with the fixed `⌘⇧0` Recognise Text beside them, the 13 tool keys in two columns, and the editor's Save (`⌘S` by default: it writes to the same file and the editor stays open) with Save As `⇧⌘S` and Close `⌘W` beside it. The keycap is the recorder — click it, type the combination, `Esc` cancels — with the same conflict checks the app always ran; Restore defaults resets them all.

All preferences persist together in one stored document, so an existing
install keeps the pointer settings it already had. The capture history
(`⌥⇧I`) keeps the newest 50 captures as PNG files in its own folder in
Application Support (`…/Stare/CaptureHistory`), and the panel's **Clear**
deletes them with the index, except the captures a whiteboard page still
uses: those stay until the board lets them go. The board itself (its pages,
marks, captures and their order) is stored on its own and, while Settings →
Drawing keeps what survives between sessions, comes back after a quit or a
restart; an image pasted onto it from anywhere but the history or a
capture card lasts for the session only.

## Questions

<details>
<summary>How is it different from a screenshot tool?</summary>

You mark up the live screen first and capture second. There is no editor in
between unless you want one, so pointing at something takes a couple of key
presses.

</details>

<details>
<summary>Does drawing take focus away from the app I am using?</summary>

No. The app underneath stays active, so you can draw over it and keep working
in it.

</details>

<details>
<summary>Where do my captures go?</summary>

Each capture appears as a small card in the corner of the screen. Click it to
open the editor, drag it into another app, or pin it: a pinned card stays
exactly where you left it while later captures stack next to it, and the close
button dismisses it. Stare does not upload anything.

</details>

## Build it yourself

```sh
swift build
swift test
Scripts/bundle.sh release install   # builds Stare.app and copies it to /Applications
```

Architecture, signing, releases and the decisions behind them are in
[docs/DEVELOPMENT.md](docs/DEVELOPMENT.md). The website lives in
[`landing/`](landing/).

## License

[MIT](LICENSE) © 2026 Angel Valdés
