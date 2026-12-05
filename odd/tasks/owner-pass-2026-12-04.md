# Owner pass 2026-12-04: what testing build 19 turned up

Branch: `fix/owner-pass-2026-12-04`, off `feat/settings-ia-v2` (the head of the
five-branch chain). Every item below is the owner's own report after installing
build 19 in /Applications, in his words.

Backdrop refinement is deliberately NOT built here: he asked for it to be saved
and analysed later.

**State: T1-T7 are all landed and verified** on this branch, seven commits, with the
headless suite green and `--selftest` reporting 48 PASS lines. Only S11 (the Backdrop
refinement) is open, and it is open on purpose: it lives in the backlog as its own
analysis.

## Specs

**S1 — The permission banner tells the truth by itself.** When the grant exists,
General shows it granted without the owner pressing Refresh. The pane listens to
the permission's own change signal, so a grant proven by a capture, an activation
or another consumer lands in the banner and the sidebar dot immediately.
Owner: *"me salio el problema con el permiso (naranja) y tuve que darle refresh yo
mismo, quedaria mejor si se refrescara automatico porque no tuve que arreglar nada
en settings solo hacer el refresh."*

**S2 — The Setup Guide card is a development door.** It appears in the General
pane in a DEBUG build only, so the owner can reach the guide that is otherwise
lost after the first launch, and is not shipped to anyone else.
Owner: *"la seccion setup guide en general no debe de salir en prod pero esta bien
que se vea ahi en dev porque asi puedo ver esa guia que se pierde en el primer
launch."*

**S3 — The File card keeps its data while saving is off.** Turning "Save a file"
off must not take the card's format, name template, size or folder off the
screen: the card stays, its controls stay readable (disabled), with the one-line
note saying when they apply. Nothing is reset — verified: the values are only
hidden today.
Owner: *"al desactivar save a file switch se borra los datos de la card file. eso
no debe pasar aunque se desactive los datos deben permanecer en la card."*

**S4 — The board hides the menu bar and keeps the Dock.** While the whiteboard is
open the macOS menu bar is not visible over it; the Dock still is. On close the
menu bar returns exactly as before.
Owner: *"en el whiteboard se esta mostrando el menu dela mac arriba pero no quiero
que se muestre, si esta bien que se muestre el dock pero no el menu."*

**S5 — A keycap can record a combination the app already uses.** While a keycap is
recording, the app's live global shortcuts are suspended, so the press reaches the
recorder instead of firing its action; restoring happens on capture and on cancel.
The conflict refusal then speaks about the value that is already there, because it
can finally see it.
Owner: *"no puedo poner un shortcut que ya estaba como por ejemplo el de draw over
screen porque se ejecuta ese shortcut en vez de aplicarse."*

**S6 — The idle fade has an amount.** "Fade when idle" keeps its switch and gains
a strength control, stored with the pointer style, so the owner decides how far
the highlight drops instead of the fixed quarter it drops to today.
Owner: *"el fade when idle esta bien que tenga un switch pero tambien debe de tener
una opcion para configurar que tanto como que tanto opacidad es ese fade."*

**S7 — Recognise Text is a shortcut like the others.** ⇧⌘0 moves into the
rebindable map: its own action, registered through the same manager as the rest,
editable from its Shortcuts row through the keycap recorder, with ⇧⌘0 as its
default and the same refusals the others get. The menu item and the pane keep
reading the live value.
Owner: *"el shortcut de recognise text no se puede cambiar porque?"* — answered:
it was registered outside the map by an earlier decision, which this removes.

**S8 — Drawing happens on one display, and the owner picks which.** "Draw on"
stops offering "every display": the drawing overlay covers exactly one display,
chosen the way the capture card's display is — the main display, one of the
attached displays by name, the display of the focused app, or the display under
the pointer. Drawing on several displays at once goes away.
Owner: *"draw on no debe de decir on every display porque solo debe permitir
dibujar en 1 sola pantalla, pero eso si debe de poder seleccionarse como en
capture/display que dice main display, los nombres de los monitores, y ademas
focus display, display under the pointer."*

**S9 — "Palette opens" is gone.** With S8 the palette follows the display being
drawn on, so the choice has no meaning.
Owner: *"con el cambio anterior no tiene sentido que exista la opcion palette
opens."*

**S10 — The board's limits from block 6 are resolved.** Two holes the owner
accepted as limits and now wants closed:
1. A layer stops surviving once the capture history evicts its file (50 further
   captures) — the entries a board page names are pinned so eviction steps over
   them, and unpinned when the layer goes.
2. A machine restart starts the whiteboard fresh, because the archive is
   boot-scoped — the board's own stored form becomes durable, so pages, marks,
   order and images come back after a reboot as they do after a quit.
Owner: *"hay que resolver las limitaciones del bloque 6."*

**S11 — Saved for later, not built here: the Backdrop refinement.** The card and
every element inside it, the preview's wasted space at its right, the missing
preset editing from the pane, and the preview's aspect ratio — fixed width and
height so raising padding or inset shrinks the capture instead of growing the
background, with no jarring jumps. Goes to the backlog as its own analysis.
Owner: *"esto es un trabajo complejo y que lleva su propio analisis solo guarda y
que se haga el analisis despues"* and *"la preview debe tener un aspect radio con
un height y un width que al cambiar el pading el inset debe bajar el tamanno de la
captura no agregar tamanno del bg."*

## Tasks

| ID | Specs | Task | Status | Commit |
| --- | --- | --- | --- | --- |
| T1 | S1, S2, S3 | Attention signal on the permission, a DEBUG-only guide card, and the File card that stops disappearing | **done** | `d340819` |
| T2 | S4 | The board hides the menu bar while it is open, and the Dock stays | **done** | `c37697d` — junto con T3, mismo commit (comparten el app delegate) |
| T3 | S5 | Suspending the live global shortcuts while a keycap records | **done** | `c37697d` — junto con T2, mismo commit |
| T4 | S6 | The idle fade's strength, stored and offered next to its switch | **done** | `c4e8347` — junto con T5, mismo commit (comparten el panel) |
| T5 | S7 | Recognise Text becomes one of the rebindable actions | **done** | `c4e8347` — junto con T4, mismo commit |
| T6 | S8, S9 | One display for drawing, chosen four ways; "Palette opens" leaves | **done** | `c02202f` |
| T7 | S10 | Pinned history entries and a durable board | **done** | `98f069f` — incluye el arreglo del bloqueante que encontró el verificador |

## Log

- **L1 (owner, 2026-12-04, verbatim), Bloque 0:** "todo se ve bien pero me salio el
  problema con el permiso (naranja) y tuve que darle refresh yo mismo, quedaria
  mejor si se refrescara automatico porque no tuve que arreglar nada en settings
  solo hacer el refresh" · "la seccion setup guide en general no debe de salir en
  prod pero esta bien que se vea ahi en dev porque asi puedo ver esa guia que se
  pierde en el primer launch".
- **L2 (Bloque 1, verbatim):** "al desactivar save a file switch se borra los datos
  de la card file. eso no debe pasar aunque se desactive los datos deben permanecer
  en la card".
- **L3 (Bloque 2, verbatim):** "el backdrop necesita refinarse sobre soto la card
  backgound y cada uno de los elementos ahi dentro. tambien el preview ocupa mucho
  espacio y tiene espacio desaprobechado a la derecha. no hay forma de configurar
  presets desde ahi. esto es un trabajo complejo y que lleva su propio analisis
  solo guarda y que se haga el analisis despues" · "otro detalle es que la preview
  debe tener un aspect radio con un height y un width que al cambiar el pading el
  inset debe bajar el tamanno de la captura no agregar tamanno del bg para mantener
  una homogeneidad y que no se vean saltos raros".
- **L4 (Bloque 3, verbatim):** "draw on no debe de decir on every display porque
  solo debe permitir dibujar en 1 sola pantalla, pero eso si debe de poder
  seleccionarse como en capture/display que dice main display, los nombres de los
  monitores, y ademas focus display, display under the pointer" · "con el cambio
  anterior no tiene sentido que exista la opcion palette opens".
- **L5 (Bloque 4, verbatim):** "el fade when idle esta bien que tenga un switch pero
  tambien debe de tener una opcion para configurar que tanto como que tanto
  opacidad es ese fade" · "el shortcut de recognise text no se puede cambiar
  porque?" · "no puedo poner un shortcut que ya estaba como por ejemplo el de draw
  over screen porque se ejecuta ese shortcut en vez de aplicarse o lo que sea".
- **L6 (Bloque 6, verbatim):** "hay que resolver las limitaciones del bloque 6".
- **L7 (whiteboard, verbatim):** "en el whiteboard se esta mostrando el menu dela mac
  arriba pero no quiero que se muestre, si esta bien que se muestre el dock pero no
  el menu".
- **L8 (evidence, 2026-12-04):** the permission model already fires `onChange`
  (`ScreenRecordingPermission.swift:103`) and the settings probe deliberately never
  took it (`SettingsView.swift:87-89`); the File card's fold is a view decision, no
  value is reset (`SettingsView.swift:2527-2588`); a registered Carbon hotkey is
  consumed before the recorder's first responder sees it
  (`HotkeyManager.swift:16-18`, `:86`); the board sits at `.floating`
  (`SurfaceLevel.swift:37`) and the band's ceiling is one below the Dock
  (`:31-33`), so the menu bar needs `NSApp.presentationOptions` with
  `.autoHideMenuBar`, not a window level; Recognise Text is registered outside the
  action map (`StatusBarController.swift:107`) by an earlier decision (`:98-100`);
  the idle fade is a hardcoded drop to 25 % (`OverlayView.swift:2077-2084`).
- **L9 (verification, 2026-12-04):** the independent verifier held the whole adoption
  matrix (stable key only, legacy per-display only, both, neither), the crash-right-after-
  adoption case, the second open that must NOT re-adopt, the archive teardown that leaves
  the drawing overlay's marks intact, a corrupt durable payload healing from the archive,
  and the missing-pinned-file case. It found ONE blocker: a capture dropped onto the board
  (card drag or ⌘V) was never pinned, so the 50-capture cap still deleted its pixels and
  the next restart opened the page empty. Fixed by reconciling on the one seam every
  layer-creating door reports through, with the verifier's own scenario as the test; the
  × on a pinned history row is no longer offered, and the archive's board row is retired
  only after the durable write is read back and compared.
- **L10 (accepted, recorded not fixed):** two windows remain and are not regressions —
  an older build reading a durable-only board opens empty (inherent to moving the store),
  and a legacy board that is never opened before a machine restart is still lost, exactly
  as it was before this change.

## Round two — what re-testing build 20 turned up

**S12 — A row's text uses the row's width.** A long detail (the name template's token
list, the format note, the ink note) wraps inside a narrow column with an empty band
before the control. The row's text side takes the available width; the control keeps its
own compact width. Every pane inherits it, and the worst offenders shrink to one line the
way the copy pass intended. Owner: *"hay textos de ayuda como el de name template que
dice: 'Tokens: {date}...' que se ven mal y rompen la card porque no ocupan quizas todo el
ancho que pueden dejando espacios en blanco sin utilizar"* and *"lo que te comente en el
pto 3 pasa en mas lugares de los que pense y es un error grave"*.

**S13 — Every picker selects.** "Draw on" shows its options and writes the choice:
its tags carry the value's own type instead of a `String`, so the menu has a selected
item and a click lands. Every other picker is audited for the same mismatch. Owner:
*"no lo pude probar porque al hacer click no se selecciona nada y sigue teniendo el
comportamiento de antes al parecer"*.

**S14 — The permission state resolves itself when the owner comes back from System
Settings.** Pressing "Open System Settings…" marks the grant as unproven; the next
activation runs the real probe once, so a grant made in that trip lands without a
manual Refresh. Ordinary activations keep using the capture-free refresh, and the
banner carries its own Refresh for the case where the trip did not start there. Owner:
*"tuve que hacer el refresh manual otra vez asi que el auto no funciono"*.

**S15 — The idle fade is explained, not changed yet.** Its rule as it stands: it only
lives in pointer-highlight mode, it needs 1.2 s without the pointer moving, it ramps
over 0.8 s and it drops to `1 − amount` (default 25 %). The owner never saw it because
the mode was not on. He decides on a time control after reading the analysis.

**S16 — The reboot half of the board's durability is pending his own test.** He asked
for a half-green light, not a full one, until he restarts the Mac.

## Round three — what re-testing build 21 turned up

**S17 — The permission is checked whenever Settings opens.** "Draw on" is fixed and the
probe-on-return works, but the owner wants the state synced with reality every time he
opens Settings: refresh always, and run the real probe too whenever the system's own
preflight already allows a capture — in that state the probe cannot raise the macOS
dialog, so there is no reason to make him press anything. Owner: *"lo del permiso a
medias ... puede perfectamente darse el lujo de hacer un check cada que se abre settings
y asi se siente mas natural y sincronizado con la realidad."*

**S18 — No row keeps a dead band, and no caption is cut.** The row fix reached many
panes but NOT the Capture pane's File card, whose rows still wrap their detail in a
narrow column with an empty band before the control, and whose "Templates apply to
folder saves…" caption is truncated with an ellipsis. Every row in the eight panes is
measured; each one whose text does not use the row's width is fixed, and no caption is
left clipped. Owner, with a screenshot of the File card: *"aun veo el problema en algunos
como en este"*.

## Round four — the width math, with the screenshots counted

**S19 — A row whose control is wide puts the control BELOW the text.** The owner's
screenshots of build 23 mark empty boxes next to the detail text in the File card, the
Backdrop Frame card, "Where you draw" and "Starting ink". The rows are fine; the CONTROL
is eating the card: `pxSlider` is 130 + 54 = 192 pt inside a two-column card of ~300, so
the text gets ~90 pt; the swatch row and the long pickers do the same. The rule: a control
wider than the card can spare goes on its own line, under the label and detail, using the
full card width; a narrow control (a switch, a short picker) stays beside the text.

Measured rule to hold: for a row in a two-column card, `textWidth >= cardWidth − inlineControlWidth − spacing`
when the control stays inline, and `textWidth >= cardWidth` when it moves below. The owner
marked those boxes himself: "En la imagen puedes ver como no se esta aprovechando el
espacio, revisa donde pasa eso y solucionalo".
