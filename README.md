<div align="center">

<img src="Resources/app-icon.svg" width="112" alt="Stare app icon">

# Stare

**Draw on your screen, then paste it anywhere.**

An open-source menu bar app for macOS. Press `⌥⇧A` to draw over any app,
press `S` to capture the screen with your marks, and paste the image into a
chat, an issue or a doc.

[**Website**](https://stare.alvaldes.workers.dev) ·
[**Try it in your browser**](https://stare.alvaldes.workers.dev/#try) ·
**Out December 15**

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

> [!NOTE]
> Stare 1.0 comes out on **Tuesday, December 15, 2026, at 9:00 AM PT**. Until
> then there is no release to download and the commands below won't work yet.
> You can [try it in your browser](https://stare.alvaldes.workers.dev/#try)
> in the meantime.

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
| `V` `P` `H` `A` `L` `R` `O` | Select, pen, highlighter, arrow, line, rectangle, ellipse |
| `T` `N` `B` `D` `F` `E` | Text, numbered step, blur, spotlight, laser, eraser |
| `C` | Crop, in the capture editor |
| `1`–`8` | Red, orange, yellow, green, blue, purple, white, black |
| `[` · `]` | Smaller · larger: each tool keeps its own size (six steps, the middle one is the default); with marks selected, resizes them in one undoable step |
| `9` · `0` | Toggle whether the next shape is filled · cycle the next arrow's head (plain open, then filled); with marks selected, they restyle the selected shapes and arrows instead, in one undoable step |
| The tool's key again | With Pen, Blur, Arrow, Rectangle or Ellipse armed, its key again cycles its style: plain, pressure (the width follows a graphics tablet stylus) · Pixelate, Secure, Smooth, Black Out · open head, filled head · outline, filled |
| `S` · `⇧S` · `⌥S` | Capture the display · drag to capture an area · capture the front window |
| `⌘Z` · `⇧⌘Z` | Undo · redo |
| `Esc` | Clear and leave |

The bar's **more button** (three dots) keeps it short: line, numbered step,
blur, spotlight and laser live behind it, one click away, and keep their keys.
Settings → Toolbar decides what sits on the bar and what hides behind the
button.

<details>
<summary>More shortcuts</summary>

| Where | Keys |
| --- | --- |
| Drawing | Hold `⇧` for a straight line with the pen or highlighter, or a square or circle with the rectangle or ellipse · with the select tool, drag a box to select everything under it, `⇧` adds to the selection |
| Area capture | `⇧S` runs on a frozen frame of the screen, so what you frame is exactly what is captured · a magnifier shows the pixel edge (it needs Screen Recording) · hold `⇧` for a square · `⇧S` again reframes the last area, `Return` captures it as is · `Esc` cancels |
| Drawing | `Esc` clears the marks, and `⌘Z` brings back everything it cleared |
| Drawing | Click Blur, Arrow, Rectangle or Ellipse and a style strip slides out beside the bar with that tool's choices: the four blur modes, an open or filled arrow head, an outline or filled shape. It sets the next mark's style, and a blur mode picked there also becomes the default in Settings → Drawing. Moving the pointer away or a second click closes it |
| Drawing | `9` toggles filled or outline for the next rectangle or ellipse, `0` cycles the next arrow's head · each mark keeps the style it was drawn with · a new text mark starts at the last one's size and ink until you leave the overlay |
| Drawing | `V` selects a mark: drag its body to move it, a corner to stretch it freely (hold `⇧` to keep its proportions), and the knob above it to rotate it |
| Drawing | `D` arms the spotlight: drag an ellipse and everything outside it dims in a soft gradient. It is a mark like any other (undo, eraser, move, editor, whiteboard) and has no ink of its own |
| Whiteboard | `⌘←` `⌘→` change page (going past the last one adds a page) · `⌘B` flips the page between white and black · hold space and drag to pan (the pointer becomes a grabbing hand) · pinch, `⌘` + scroll or `⌘+`/`⌘−` zooms, `⌘0` resets pan and zoom |
| Whiteboard | `S` captures the marks over the page colour, no Screen Recording needed · `Esc` closes the board and keeps the pages for the session |
| Capture card | Hover shows the commands · the border is a 5 s timer that pauses under the pointer · the labelled button does what the capture has not done yet (Save after a copy, Copy after a save) · 🔒 keeps the card open · 📌 floats the capture on screen: drag it, scroll to resize, ⌥-scroll for opacity, ✕ to close · click the picture to edit, or drag it into another app |
| Recognise text | `⌘⇧0`, then drag: the text or QR code in the area goes to the clipboard. Recognition runs on-device with Vision and nothing is uploaded. If there is nothing to read, or Screen Recording is missing, Stare says so and leaves the clipboard alone |
| Whiteboard | Paste with `⌘V`, drag one in from a capture card or a history row, or pick one in the history (`⌥⇧I`): as many captures per page as you like, panning and zooming with it · `⌥`-drag moves or resizes one, its knob turns it, `⌫` removes it · `⌘]` / `⌘[` and `⌥⌘]` / `⌥⌘[` restack, also in the right-click menu · a capture from the history or a card stays with the board; one pasted from elsewhere lasts the session |
| Capture history | Arrows move between captures · `↵` picks one (copies it to the clipboard) · `Esc` closes · Clear empties it |
| Editor | Same tools and inks, plus `C` to crop · `⌘S` save, `⇧⌘S` save as, `⌘W` close · `⌘+`/`⌘−`, pinch or `⌘`-scroll zoom, `⌘0` fits, scroll or space-drag pans · `Esc` cancels a crop, then closes · an applied crop stays editable · drop or paste an image to stack it: `⌥`-drag moves or resizes it, `⌫` removes it, `[` `]` restack it · every step undoes with `⌘Z` |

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

- **General** — launch at login; the live Screen Recording status with its Refresh button, and an orange banner with **Open System Settings…** the moment capture cannot work (the General row carries an orange dot from any pane); update checks (how often, Check Now, and a panel with What's new and Download when a newer release is out — a scheduled check also posts a notification, once per version, and the menu bar menu names the release in its first row; Stare is not notarized, so it never installs anything itself); and the setup guide.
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
open the editor or drag it into another app. 🔒 keeps the card open while
later captures stack next to it, and 📌 floats the capture on the screen as an
always-on-top image. Every capture also stays in the history (`⌥⇧I`). Stare
does not upload anything.

</details>

## Build it yourself

```sh
swift build
Scripts/tests/serial-test.sh --headless   # the tests that keep the screen clear
Scripts/bundle.sh release install   # builds Stare.app and copies it to /Applications
```

Architecture, signing, releases and the decisions behind them are in
[docs/DEVELOPMENT.md](docs/DEVELOPMENT.md). The website lives in
[`landing/`](landing/).

## License

[MIT](LICENSE) © 2026 Angel Valdés
