# The capture card: corner, display, and following the focus

Feature branch: `feat/capture-card-placement`. Owner decision 2026-12-04 (item 2):
corner and display become settings, a display is identified by its UUID but shown
by its name, a disconnected display falls back to the Mac's own, and "follow focus"
is the focused app while "the display under the pointer" is a separate option.

## Specs

**S1 — Corner.** The card stacks in the bottom-right corner by default, as today,
and settings offer the bottom-left. Everything in the stack moves with it: the
second card sits above the first, `gap` apart, from whichever bottom edge is chosen.
Owner: *"la esquina inferior derech (por defecto) como está ahora, o en la esquina
inferior izquierda."*

**S2 — Display.** Settings offers where the stack first appears: the main display
(the default, as the owner describes today), the display being captured, or any
attached display by name. A chosen display is stored by its **UUID**, never by name
or index, so it survives reconnection, rearrangement and a rename; the name is only
what the list shows. Owner: *"que esa tarjeta aparezca inicialmente en el monitor
principal, como está por defecto ahora, o que aparezca en un monitor ya sea el
secundario o otro."*

**S3 — A display that left is a fallback, never an error.** If the chosen display is
not attached, the stack appears on the Mac's own main display, and the settings row
shows that it is falling back instead of pretending the choice still holds.

**S4 — Follow focus.** An optional behaviour moves the whole stack to the display of
the app the owner moves to, and back when he returns. The cards keep their order and
their corner; nothing is re-created. Owner: *"si yo muevo el foco a otro monitor, a
otra aplicación en otro monitor, se mueva la tarjeta también a ese monitor."*

**S5 — Follow the pointer is its own choice.** The setting has three values —
don't follow, follow the focused app, follow the display under the pointer — and the
last one is selected by moving the pointer across displays, with the same stack
behaviour. Owner: *"foco es app pero tambien debe haber otra opcion apra monitor
bajo el puntero que es diferente al foco."*

**S6 — Nothing else about the card moves.** One card per capture, its actions, its
cursor behaviour, its dismissal and its drag payload stay exactly as they are. The
stack's screen is still the thing `Pin to screen` reads.

**S7 — Tests and suite.** New tests pin the corner math for both edges, the stack
order from either edge, the display resolution order (chosen → attached → main),
the escape from a display whose UUID is gone, and that a follow change repacks
rather than re-creates. `Scripts/tests/serial-test.sh --headless` passes; a
window-showing class joins the skip list only through `Scripts/tests/screen-audit.sh`.

## Shape

- `Sources/StareCore/CardPreference.swift` — `CardPreference { corner, display,
  follow }`, `CardCorner { bottomRight, bottomLeft }`, `CardDisplay { main,
  captured, chosen(uuid: String) }`, `CardFollow { none, focus, pointer }`, all
  `Codable` with tolerant decoding (an unknown raw value falls back to the
  default), plus the pure layout rule `CaptureCardLayout.nextOrigin(visibleFrame:
  cardSize:stackedHeight:corner:)` living beside it or kept where it is.
- `AppPreferences` gains `card: CardPreference` decoded with a `.standard` fallback,
  exactly like `capture` — an older document without the field reads as today's
  behaviour.
- `PreferencesModel` mirrors it; Settings gets the three rows in the Capture pane.
- `CaptureCardController` resolves a card's screen from the preference instead of
  `card.screen ?? preferredScreen ?? NSScreen.main`, keys its stacking heights by
  `(screen, corner)`, and gains a `reposition(preference:)` the follow observer
  calls.
- Screen identity: `CGDisplayCreateUUIDFromDisplayID` for the UUID, `localizedName`
  for the list. No new persistence in raw UserDefaults — the blob owns it.

## Tasks

- T1 — S1, S6: the corner becomes a parameter of the layout rule and of `repack`;
  the height key carries the corner. Commit: `feat(card): the stack knows which corner it hangs from`.
- T2 — S2, S3: the preference model, the display resolution order and the
  fallback. Commit: `feat(card): the card's display is a setting, by uuid`.
- T3 — S4, S5: the follow behaviour and its observer. Commit: `feat(card): the stack follows the focus, or the pointer`.
- T4 — Settings rows. Commit rides with T2/T3.
- T5 — S7: the tests and the suite.

## Log

- **L1 (owner, 2026-12-04, verbatim):** "2. un monitor se identifica por su uuid pero se muestra su nombre en la lista, si se desconecta va al fallback que es el monitor por defecto que es el de la mac, foco es app pero tambien debe haber otra opcion apra monitor bajo el puntero que es diferente al foco."
- **L2 (backlog, owner's words as he approved them):** the three settings quoted in S1, S2 and S4 above.
- **L3 (decision, 2026-12-04):** S2 offers `captured` as a fourth choice because
  that is what the code does TODAY (`show(result, on: screen(for: displayID))`,
  `OverlayController.swift:2614` → `card.screen ?? preferredScreen ?? NSScreen.main`,
  `CaptureCard.swift:1107`). The owner describes the default as the main display;
  the setting defaults to main as he asked, and the display being captured stays
  available so nothing that works today is lost. He can flip it in one row.
- **L4 (evidence, 2026-12-04):** `CaptureCardLayout.nextOrigin` hard-codes
  `visibleFrame.maxX - cardSize.width - margin` / `visibleFrame.minY + margin + stackedHeight`
  (`CaptureCard.swift:970-977`); the only caller is `repack` (`:1112`); the stack is
  `cards: [CaptureCard]` in paste order (`:1001`, `:1066`) and every membership
  change repacks the whole stack (`:1068`, `:1079`, `:1045`).
- **L5 (decision, 2026-12-04):** follow observes app activation
  (`NSWorkspace.didActivateApplicationNotification`) for `focus` and the existing
  card cursor monitor for `pointer`; both repack, never rebuild, and a follow that
  resolves to the screen the stack is already on does nothing (no flicker).

## Log (cont.)

- **L6 (verification, 2026-12-04):** the independent verifier held S1/S2/S3/S6 and
  found two blockers plus one advisory, all fixed before the commit. (a) The
  pointer rule could never fire: it hung off the overlay's local monitor, which is
  removed when a capture deactivates the overlay — exactly when a card exists. The
  stack now owns a 0.25 s pointer clock, started and stopped by its own membership.
  (b) The follow guard was inverted: a straddling stack refused to move because one
  card was already on the target. (c) A dismissal could snap a followed stack back
  to the display choice for the instant the rule failed to resolve; it now stays put.
  Its measurement also corrected L3: today's cards already land on the main display
  (`preferredScreen` never won, because a fresh card's `screen` is never nil), so
  `.captured` is a NEW choice, not today's behaviour.
- **L7 (not verified):** focus follow was driven through `reposition` rather than a
  real `didActivateApplicationNotification`, the Settings picker was read but not
  rendered, and no live display detach was performed.
