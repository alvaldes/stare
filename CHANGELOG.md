# Changelog

Each `## <version>` section becomes that version's GitHub release notes
(`Scripts/release.sh --upload`). Keep each bullet one short line about what a
user gets.

## 0.5.0

- Pointer Highlight: "Fade when idle" gains its own amount — a slider beside the switch decides how far the highlight falls while the pointer rests, from barely darkening to fading away, with today's drop to a quarter kept as the default
- Shortcuts: Recognise Text joins the rebindable shortcuts — ⇧⌘0 is its default and the Shortcuts pane's row records it like every other row; the menu item and the row always show the binding that is live
- Board: the whiteboard gets the macOS menu bar out of its way while it is open — the Dock stays where it is, and closing the board (or quitting Stare with the board up) puts the menu bar back exactly as it was
- Shortcuts: recording a shortcut now reaches the recorder when the combination belongs to the app itself — the app's live global shortcuts stand down while a keycap records, so the press is recorded instead of firing its action, a refusal leaves the previous registration working, and capturing, cancelling or closing the pane restores every registration exactly

- Settings: the Screen Recording banner and the General sidebar dot update themselves — a grant proven by a capture or by the setup guide lands the moment it happens, without the Refresh press
- Settings: turning "Save a file" off keeps the File card on the screen — its format, name template and size stay readable while disabled with the note of when they apply, and the folder row stays visible the same way; turning the save on again brings everything back changed nothing
- Settings: the Setup Guide card in General shows only in a development build — the guide itself and the Settings route to it stay where they were
- Settings: the copy pass — every row keeps one short detail line and every multi-line caption shrank to one; the Pointer Highlight card no longer names a hardcoded `⌥⇧M` (its header chip carries the live binding), and the tool-key caption that described the recorder while it lived in Drawing names the Shortcuts pane that owns it now
- Settings: the Drawing pane is the drawing workflow, two equal columns — "Where you draw" (displays, frame) beside "Starting ink" (swatches), then "Between sessions" (what survives) beside "Tool behaviour" (redaction, laser) — its header carries the Draw and Pin shortcut chips read from the stored bindings, and the palette placement moved to the Toolbar pane where the bar lives
- Settings: the Toolbar pane keeps the live organiser unchanged and completes the placement — each tool's key shows beneath its icon in the bar preview, the pool's separator chip reads "+ Separator", the hidden-tools help is one line with a link to Shortcuts, and the Placement card is Orientation, Docks at, Palette opens and Position Reset

- Settings: the Backdrop pane is rebuilt around a pinned live preview of exactly what a saved capture will carry — the saved presets sit beside it as chips (click applies the look, right-click removes it from the one list the editor reads), a Background card picks the kind (None, Gradient, Blurred, Colour, Wallpaper) from a segmented control and shows only that kind's swatches (20 gradients, 3 blurs, 20 colours, your own wallpapers with Add…), a Frame card lays Padding, Corner radius, Inset and one Shadow slider where 0 turns the shadow off, and the note says plainly: applies to saved files, a copy to the clipboard stays the plain capture

- Settings: the sidebar is one clearer map of what Stare does — **General** opens first, then **Capture** (Capture, Backdrop), **Draw** (Drawing, Toolbar, Pointer Highlight, Whiteboard) and **Keyboard** (Shortcuts); the About and Permissions panes fold into General — startup, updates, the Screen Recording status with its refresh and an orange banner with "Open System Settings…" the moment capture cannot work (the General row carries an orange dot from any pane), and the setup guide; the sidebar header now shows the app, the version and a What's new link to the release notes

- Board: a multi-selection moves as one drag — dragging one of several selected captures takes every selected capture with it, and a selection holding marks and captures TOGETHER travels as one group, so a pen line no longer stays behind while the captures move; the group stops as one at the page's edge instead of letting the piece nearest the edge stay put, the selection survives the drag, a press on something outside it still narrows the selection to that one the way it always did, a grip still edits the one thing you grabbed, and the whole drag is one ⌘Z
- Capture card: the card is the picture until you hover it — then a labelled button offers the step the capture has not taken yet (Save after a clipboard capture, Copy after a folder capture, with Copy again or Show in Finder beside it), 🔒 keeps the card open, 📌 pins the capture to the screen and ✕ closes the card; the edit button is gone because a click on the picture already edits, and the border is the timer: it drains over 5 s, freezes while you hover and carries on from there, never with less than 1.5 s
- Capture card: dragging the picture out of the card or out of the history lands wherever you drop it — a browser page or a field that takes an image used to do nothing, because the drag offered a file promise those apps cannot read; the drag now carries the capture's PNG and a real file named the way captures are named, so Finder, Mail, a web drop zone, an editor and Stare itself all take it
- Recognise text: the OCR/QR gesture answers to `⌘⇧0` — it joins `⌘⇧1` / `⌘⇧2` / `⌘⇧4` in the same digit group, which is where the menu now shows it beside the other three; `⌥⇧O` is gone everywhere the app and the site name it, and the shift away from `⌥⇧` means the four mode shortcuts and the four capture shortcuts each keep their own band
- Menu bar: the menu now carries only what has no other surface, and every shortcut reads the way `Delete Page`'s `⌘⌫` did — the drawing commands carried their shortcut as text inside the title (`Draw Over Screen  ⌥⇧A`) beside the real key equivalents, so two conventions sat side by side; AppKit now draws all of them, the shortcut shown is the one you have bound (rebind it in Settings and the menu follows on the next open), the three captures that need no mode (`⌘⇧1` display, `⌘⇧2` app, `⌘⇧4` area) sit in one section beside Recognise Text, and `Pin Drawing`, the whiteboard's page actions, `Reset Pan` and **Setup Guide…** left the menu — they keep their own shortcuts, toolbar buttons and board keys, and the guide still opens by itself on the first run, with Settings → Permissions → **Open the Guide** to reopen it
- Shortcuts: every Command shortcut now registers the combination it shows. The modifier bits were wrong — Command was sent as Control and Control as right-Option — so `⌘⇧1` / `⌘⇧2` / `⌘⇧4` were really registered as `⌃⇧` and pressing what the app advertised did nothing, while the `⌥⇧` shortcuts worked only because their bits happened to be right. A shortcut you rebind to `⌃` now answers too

- Shortcuts: an install that had already saved Stare's settings now picks up the `⌘⇧1` / `⌘⇧2` / `⌘⇧4` capture shortcuts — before, a copy of a default this app no longer ships stayed in the saved bindings, so those three shortcuts did nothing until you rebound them by hand. Saved bindings now follow a default that changed, once: every other binding you picked stays as you picked it, and moving one of these three back by hand keeps it where you put it

- Capture: the two pickers say what they are — the window highlight follows a window's own rounded corners instead of boxing it, and both the window picker and the display picker carry the same “Click to capture” hover under the pointer; the display picker shows borders on the displays themselves instead of a thumbnail per display, so opening it no longer captures anything before you click

- Capture: the area shortcut arms the gesture and nothing else — `⌘⇧4` used to reach the `⇧S` drag through drawing mode, so the tool bar, the card and the drawing hint came up with it; now it is the frozen frame, the crosshair and the magnifier, `Esc` cancels, and a change of display layout ends the gesture instead of leaving drawing mode's chrome behind

- Capture: three global shortcuts that capture without entering a mode — `⌘⇧1` captures a whole display (one display and it goes straight away, several and each display carries a blue border, with a “Click to capture” hover on the one under the pointer), `⌘⇧2` captures one window by highlighting it under the pointer and taking the one you click, and `⌘⇧4` drags an area the way `⇧S` does inside drawing mode; every one of them delivers like any other capture — clipboard or folder, the history, the card — and `Esc` cancels before anything is written. The digits skip `⌘⇧3` because macOS keeps that one for its own full-screen capture, they are rebindable in Settings, and if macOS refuses one of them the app says so instead of pretending: it keeps the last binding that worked

- Drawing: the pointer tool deforms a mark instead of only scaling it — drag a corner and each axis follows the pointer on its own, so a rectangle can be squeezed narrow, stretched wide or pulled out of shape, and holding `⇧` while dragging a corner gives back the shape the mark had (one uniform resize, the proportions it started with); the opposite corner stays put whichever way the drag goes, a numbered step keeps its badge round, and a text mark stretches and squeezes with its width like the font it draws with

## 0.4.0

- Bar: the tools that are not the main ones move behind a more button (three dots), so the bar stops growing — most of all when it stands vertical. A fresh install keeps the pointer, pen, highlighter, arrow, rectangle, ellipse, text and eraser on the bar, and line, numbered step, blur, spotlight and laser hide behind it: click it and a small panel opens beside the bar, toward the middle of the screen instead of off the edge it is docked to; pick a tool and the panel closes with that tool's icon left on the button, so the bar always says which tool is armed. Every tool keeps its own key wherever it lives, and Settings decides what sits on the bar and what hides behind the button
- Settings: the pool is the bar's hidden section now, not a shelf of discards — the **More tools** card lists what hides behind the more button, says so, and is never empty on a fresh install, with a roomy "Hide it here" target to drop a bar tool onto; the bar preview draws the same button the real bar draws
- Drawing: the spotlight joins the tools (`D`) — drag a region and everything outside it dims in the capture, fading away from the region's edge in one soft gradient whose width scales with the region, so the light reads as light rather than a pasted shape; while you are still dragging it previews as a plain ellipse outline (the ellipse tool's own look, no dim anywhere) and the dim paints once the mark is committed, so a capture always carries the full dim; it is a mark like any other, so undo, redo, the eraser, moving and the editor all treat it as one, it works on the whiteboard and in the capture editor, and it carries no ink of its own — the ink keys keep working while it is selected
- Drawing: annotation depth — `9` toggles whether the next rectangle or ellipse is drawn filled or outline-only, and `0` cycles the next arrow's head between the plain open barbs and a solid one; the style is a property of the mark itself, so shapes keep whatever they were drawn with through undo, redo and every capture, and a rebound tool shortcut always wins over the plain keys. The next text mark starts with the style the last one was typed at (its size and ink); the memory is session-scoped, nothing persists
- Capture: downscaling on save, off by default — Settings → Capture can write a Retina capture at its logical size (1×) or scaled down to a maximum width instead of its full pixel size; the saved file only, the clipboard always gets the full image, and smaller captures are never upscaled
- Capture: new `⌥⇧O` — drag an area anywhere (no drawing session needed) and the text it holds, plus a QR code if that is what you framed, lands on the clipboard as plain text; recognition runs on-device with Vision and nothing is uploaded, and the same gesture works from the menu bar's "Recognise Text"
- Capture: the OCR gesture answers every dead end plainly instead of clobbering your clipboard: pressing `⌥⇧O` immediately dims the display with "Drag over text to copy it · Esc to cancel", so the gesture is visible before you drag, the pointer becomes the crosshair the capture area drag shows for the whole gesture and puts the normal cursor back however it ends (commit, `Esc`, or a second press), a magnifier follows the drag showing the display as the gesture opened so the exact pixel edge is visible, and a second press cancels it; without Screen Recording it points at System Settings (never a prompt mid-gesture), an empty selection or a failed read shows "No text found" / "Text recognition failed", and `Esc` cancels the drag with everything left as it was
- Capture: pin an image with its own action, distinct from pinning your marks — the capture card's pin button (and the menu's Pin Image for the latest capture) floats the captured picture as a borderless always-on-top window beside the capture card in the same screen corner, never in the middle of the display: drag it anywhere, scroll to resize, ⌥-scroll to change its opacity, and its 📌, ✕ and 🔒 stay visible without hovering — 📌 and ✕ close it, 🔒 makes it click-through so you can work underneath it; several pinned images coexist, and they stay on screen no matter what you open or close in Stare — all in memory, nothing written to disk
- Capture: the pinned image closes the way you press toward it — Pin Image is a toggle (a second press takes the frontmost pin down, the card's pin button keeps its deliberate multi-pin path), the 📌 badge, ✕ and 🔒 stay drawn and clickable in every state (hovering no longer decides whether you can close), and a pin shortcut that cannot act right now (`⌥⇧I` with nothing captured yet) says so on screen — no more silently stacking pins, no more clicks landing in the app underneath when you meant to close one, no more dead keys; the lock has no keyboard shortcut, the 🔒 on the pin is the affordance
- Capture: the session's captures stay reachable in Settings → Capture → History — reopen any of the last captures of this session in the editor with one click, even after its card has faded away; the history lives in memory and clears when Stare quits
- Settings: "Draw on" defaults to the active display instead of every display, so a second monitor is never covered by a sheet nobody asked for
- Capture: the `⇧S` area drag follows the pointer with a magnifier over the frozen frame, so the exact pixel edge you are choosing is visible, and it stays clear of the pixel it magnifies — near a display edge it flips to the other side; without Screen Recording the drag runs live as before and the magnifier stays away
- Capture: the last `⇧S` area is remembered for the session — press `⇧S` again and it is already framed: `Return` captures it with no dragging, dragging replaces it, and leaving the overlay forgets it
- Capture: the `⇧S` area drag runs on a frame taken when drawing mode opened and refreshed after each capture, so the frozen frame already exists before you press `⇧S` — hover states and tooltips cannot vanish while you choose the area, existing blur marks blur the frozen content, and the captured pixels are exactly the frame you framed; the frame is as fresh as your last capture (without Screen Recording the drag runs live as before and the magnifier stays away), and `Esc` or a stray click brings the live screen back
- Capture: `⌥S` captures just the front window, with your marks composited onto it
- Capture: dragging an area is clamped to the display so it can never reach outside it, and holding `⇧` while dragging forces a square
- Capture: name templates for folder saves — write file names from the tokens `{date}`, `{time}`, `{app}` and `{display}` (for example `{app}-{date}_{time}`); an empty template keeps the prefix name as today, and a template with an unknown token, unsafe characters, or an app or display name that isn't there falls back to it, so a template can rename a capture inside the destination folder but never move it out
- Capture: a backdrop on folder saves, off by default — optional padding, rounded corners and a fixed soft shadow around the capture in Settings → Capture; the backdrop is composed before any downscale so the padding is never resampled on its own, sizes are clamped so a silly value can neither blank the capture nor grow the file enormous, and the clipboard always carries the capture exactly as it was
- Settings: regrouped into Capture, Draw, Pointer, Board and System, with the bar, the overlay and the laser on panes of their own instead of inside General
- Settings: the pointer highlight and the bar are previewed in a fixed stage above the controls, so a change is visible while you make it
- Settings: the pointer preview is shorter, and the bar's Placement card fills the pane instead of stopping short of its right edge
- Drawing: `⌘Z` brings back everything `Escape` cleared, and `⇧⌘Z` clears it again
- Drawing: every tool shows its own cursor
- Drawing: a blur mark can pixelate instead — one Redaction choice in Settings → Tools, and everything the mark touches saves exactly what it shows
- Pointer tool: drag a box to select everything under it, `⇧`-click to add or remove a mark, and move the whole selection as one undoable step
- Toolbar: a `⠇⠇` grip moves the bar and right-click puts it back
- Toolbar: a vertical bar sits as far from the side edge as a horizontal one does from the top or bottom
- Pointer Highlight: a fresh install starts on the rhombus with a dashed border, a fixed purple and 100 pt
- Marks and board pages now survive quitting Stare and leaving the modes, until the machine restarts, with a Settings switch for the old ephemeral behaviour
- Capture editor: choosing the crop only stages a rectangle — move or resize it as long as you like, then `↵` cuts it; `Esc` drops it and `⌘Z` returns the previous crop
- Capture editor: zoom and pan to annotate a fine detail — `⌘+`/`⌘−`/`⌘0`, `⌘` + scroll or pinch zoom about the pointer, plain scroll or space-drag pans, and a zoomed or panned stroke still saves exactly the pixels the fit drawing would save; the tool keys never change
- Capture editor: drop an image on the window to stack it over the capture — hold `⌥` to move, resize or select it, `⌫` deletes it and `[`/`]` restack it, saving exactly what the canvas shows
- Capture editor: `⌘V` pastes an image from the clipboard onto the canvas, centred in the view and clamped exactly like a dropped image, and one `⌘Z` takes it back
- Bar: Settings now organises the toolbar the way Bartender does — a live preview of the bar next to a pool of tools and separators, arranged by dragging, with the bar following every drop
- Settings now chooses the bar's orientation and the edge it docks to (top or bottom when horizontal, left or right when vertical), which tools it shows, and in which order
- Board: `⌘` + scroll zooms in one smooth gesture — no contrary kicks, no momentum overshoot — and the pointer turns into a hand while you pan and a magnifier while you zoom
- Editor: the copy you save puts your marks exactly where you drew them, letterboxed windows included

- Bar: the inks fold into two columns when the bar stands vertical, so the column loses 170 pt of height — and the fold is paid for with the dot, never with width, so the bar keeps exactly the width it always had; the dots shrank to 10 pt with the same air around them in both directions
- Bar: the more button is a real toggle — one press opens the hidden tools, the next closes them
- Bar: the extras panel opens where there is room instead of where the bar is docked, so a bar dragged to the far edge still opens its panel toward the middle of the screen
- Menu bar: the app's glyph now reads at the weight of the system items beside it, and leans the same way as the app icon
- Settings: the app mark shows the real artwork in colour, with no shadow padding around it
- Drawing: every tool has its own cursor — a filled dot for the pen, a filled beam for the highlighter, an empty ring for the eraser, two rings for the numbered step, and the crosshair for line, arrow, rectangle and ellipse — and the capture editor finally shows the armed tool's cursor instead of always an arrow
- Capture: the file name is built by a template you can see, and the field shows exactly the name it will write — the shipped default renders `Stare-2026-11-21-at-14-05-33.png`, a preference stored before this build is upgraded to it, the template now subsumes the old prefix setting, and `{app}` and `{display}` finally name the app and the screen the capture came from
- Capture: area capture shows faint dotted guides that follow the pointer from the moment you arm it, and a magnifier beside it, so you can follow a line to the edge before committing; the pointer is always a crosshair while it is armed, both can be turned off in Settings → Capture → Area drag, and both are on by default
- Capture: a fresh install writes captures to ~/Downloads
- History: the capture history is a full-width shelf that rises from the bottom edge at a fixed height, instead of a floating window you had to place
- Capture: a new blur mark redacts by pixelation — a randomized mosaic with a floor on the block size — and the blur is still there as a choice in Settings → Tools
- Editor: the capture editor's palette looks like your bar — same materials, same items plus the select tool — always as one row across the top, and every save, copy and history delivery from it now carries the background; the background itself moved into the editor, where the image is, with Settings keeping only the default
- Editor: the crop draws a frame you can grab — corner brackets and edge handles, dimmed outside, edge or corner to resize, inside to move, Shift to keep the shape
- Editor: the spotlight is no longer only round — ellipse or rounded rectangle, picked from a right-click menu on the spotlight's own button, and the shape rides the mark so a saved drawing restores the one it was drawn with
- Capture card: the card after a capture is a small command surface — copy, save, pin and discard, one per corner — a click on the picture opens it in the editor, and the image can be dragged straight out of it into another app

## 0.3.0

- First run: the Setup Guide is redesigned — one card per state with a single primary action, the app's real logo, Return to continue and Escape to leave
- Screen Recording: the permission probe targets the display of the frontmost window, never asks for a degenerate capture size, bounds its wait, and the pending-restart message names re-authorizing in System Settings
- Screen Recording: a probe that stalls recovers on its own within seconds instead of reporting "cannot capture" until Stare restarts
- First run: a setup guide opens System Settings at the Screen Recording pane, notices the grant when you come back, and continues into Settings
- Rebuilt Settings window: a resizable sidebar of sections — General, Tools, Shortcuts, Pointer Highlight, Capture, Whiteboard, Permissions, About — with every change applied live
- Pointer highlight styles: five shapes (Ring, Squircle, Rhombus, Dot, Spotlight) with size, colour, band, glow, plus a live preview drawn by the overlay's own renderer
- Pointer highlight extras: a Solid or Dashed border, an adjustable opacity, and a Rotate click animation next to the existing Scale pulse
- Every global shortcut and tool key is rebindable from Settings, with conflict checks and a visible refusal
- Captures can go to a folder instead of the clipboard, saved as PNG or JPEG with a name prefix you choose
- The whiteboard can open with black pages and a chosen page count
- The board's blur diffuses the board's own content, not the screen behind it — the board never asks for Screen Recording
- The board opens on System (white in light mode, black in dark mode, resolved when the board opens), White or Black pages, and you choose its display scope (every display or only the active one) and its own border toggle in Settings
- The board zooms with the pan (pinch, `⌘+`/`⌘−`, `⌘0` resets both) under a Freeform-style dot grid
- Launch at login, with the login item's real status shown
- Update check that names the latest release and links to it — Stare is not notarized, so it never installs anything itself

## 0.2.0

- New logo: the open nib in the menu bar and as the app icon
- Whiteboard: endless white and black pages, `⌥⇧W` to open, `⌘←`/`⌘→` to flip, pan with space or middle-drag
- Whiteboard: with the board open, picking a capture in the history (`⌥⇧I`) pastes it onto the current page instead of copying — one image per page, it pans and zooms with the page, shows in captures and under blur marks, `⌥`-drag moves or resizes it and `⌫` removes it, and it lives for the session without ever being written to disk
- Pin: `⌥⇧P` keeps the marks on screen while clicks pass through to the apps underneath
- Redo: `⇧⌘Z` across displays, next to undo in the palette
- Blur tool: `B` blurs the captured pixels of the area under the marks (needs Screen Recording; on the whiteboard it shows a neutral fallback)
- The pointer highlight pulses when you click, so a click reads as a click on a shared screen
- Captures name the display of the real front window, found in the window list, not the frontmost app's first window
- The palette groups the tools by family and finally shows redo

## 0.1.0

- First working version: draw over the screen with pen, highlighter, shapes, text, numbered steps and a laser
- Eight inks, undo, and per-tool shortcuts
- Capture the screen or an area with the marks composed in, and paste it anywhere from the capture card
- Edit a capture in the built-in editor, with the same tools, inks and crop

- Capture card: smaller, with a pin that keeps it exactly where you left it — later captures stack next to it instead of pushing it, and the cap that closes old cards never touches a pinned one — and a close that takes it away
- Capture history: `⌥⇧I` opens a paste-style panel of your newest 50 captures — arrows to move, `↵` to copy one to the clipboard, Clear to empty it — and it stays on disk (Application Support) until you clear it, with the drawing mode yielding to the panel while the whiteboard keeps running under it