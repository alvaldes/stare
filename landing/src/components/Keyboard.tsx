// "Every tool is one key away" as a Mac keyboard you can press. Stare's keys
// are buttons marked with their tool icon or ink; pressing them (on your own
// keyboard or here) draws a live sample in the panel that client/keyboard.tsx
// mounts into #key-preview. The rest of the keyboard is quiet decoration.
import { ACTION_SYMBOLS, symbolStyle, TOOL_SYMBOLS } from '../demo/icons'
import { INKS, TOOLS } from '../demo/model'
import { container, sectionTitle } from './sections'
import { Kbd } from './ui'

interface KeySpec {
  label: string
  /** Width in standard key units. */
  w?: number
  /** Value fed to the keymap when the key is clicked (KeyboardEvent.key). */
  press?: string
  meta?: boolean
  /** Name used by the page-wide shortcut highlighter (client/effects.ts). */
  flash?: string
  kind?: 'tool' | 'ink' | 'action' | 'modifier'
  /** SF Symbol name of a Stare key. */
  icon?: string
  color?: string
  hint?: string
}

const tool = (key: string): KeySpec => {
  const info = TOOLS.find((t) => t.key === key)!
  return { label: key, press: key.toLowerCase(), flash: key, kind: 'tool', icon: TOOL_SYMBOLS[info.id], hint: info.name }
}
const ink = (key: string): KeySpec => {
  const info = INKS.find((i) => i.key === key)!
  return { label: key, press: key, flash: key, kind: 'ink', color: info.hex, hint: info.name }
}
const plain = (label: string, w = 1): KeySpec => ({ label, w })

const esc: KeySpec = { label: 'esc', w: 1.5, press: 'Escape', flash: 'Esc', kind: 'action', hint: 'Clear' }
const fill: KeySpec = { label: '9', press: '9', flash: '9', kind: 'action', icon: ACTION_SYMBOLS.fill, hint: 'Fill' }
const arrowHead: KeySpec = { label: '0', press: '0', flash: '0', kind: 'action', icon: ACTION_SYMBOLS.arrowHead, hint: 'Arrow head' }
const smaller: KeySpec = { label: '[', press: '[', flash: '[', kind: 'action', hint: 'Smaller' }
const larger: KeySpec = { label: ']', press: ']', flash: ']', kind: 'action', hint: 'Larger' }
const capture: KeySpec = { label: 'S', press: 's', flash: 'S', kind: 'action', icon: ACTION_SYMBOLS.capture, hint: 'Capture' }
const undo: KeySpec = { label: 'Z', press: 'z', meta: true, flash: '⌘Z', kind: 'action', icon: ACTION_SYMBOLS.undo, hint: '⌘ Undo' }

const rows: KeySpec[][] = [
  [
    esc,
    ...['1', '2', '3', '4', '5', '6', '7', '8'].map(ink),
    fill,
    arrowHead,
    plain('-'),
    plain('='),
    plain('delete', 1.5),
  ],
  [
    plain('tab', 1.5),
    plain('Q'),
    plain('W'),
    tool('E'),
    tool('R'),
    tool('T'),
    plain('Y'),
    plain('U'),
    plain('I'),
    tool('O'),
    tool('P'),
    smaller,
    larger,
    plain('\\', 1.5),
  ],
  [
    plain('caps lock', 1.8),
    tool('A'),
    capture,
    tool('D'),
    tool('F'),
    plain('G'),
    tool('H'),
    plain('J'),
    plain('K'),
    tool('L'),
    plain(';'),
    plain("'"),
    plain('return', 2.2),
  ],
  [
    { label: '⇧ shift', w: 2.3, kind: 'modifier', hint: 'Start' },
    undo,
    plain('X'),
    plain('C'),
    plain('V'),
    tool('B'),
    tool('N'),
    plain('M'),
    plain(','),
    plain('.'),
    plain('/'),
    plain('⇧ shift', 2.7),
  ],
  [
    plain('fn'),
    plain('control'),
    { label: '⌥ option', kind: 'modifier', hint: 'Start' },
    { label: '⌘', w: 1.3, kind: 'modifier' },
    plain('', 5.4),
    plain('⌘', 1.3),
    plain('⌥'),
    plain('←'),
    plain('↑↓'),
    plain('→'),
  ],
]

/**
 * Phones get only Stare's keys, five to a row: the tools in the order the
 * toolbar shows them, the actions, then the inks. A full keyboard that narrow
 * would have keys too small to read or tap.
 */
const keypad: KeySpec[] = [
  ...TOOLS.map((t) => tool(t.key)),
  capture,
  undo,
  esc,
  ...['1', '2', '3', '4', '5', '6', '7', '8'].map(ink),
  fill,
  arrowHead,
]

function Key({ spec }: { spec: KeySpec }) {
  // Space-grey MacBook keys: quiet for most of the board, lit for Stare's.
  // Sizes are in --u: 1cqw on the keyboard, so it scales as one piece, and a
  // fixed size on the phone keypad.
  const base =
    'relative flex h-[calc(var(--u)*4.6)] min-w-0 flex-col justify-between rounded-[calc(var(--u)*0.7)] px-[calc(var(--u)*0.7)] py-[calc(var(--u)*0.55)] text-left font-mac text-[calc(var(--u)*1.25)] leading-none transition-[transform,box-shadow,background-color] duration-150'
  const style = { flex: `${spec.w ?? 1} 1 0` }

  if (!spec.kind) {
    return (
      <span aria-hidden="true" class={`${base} bg-key text-white/30 shadow-key`} style={style}>
        {spec.label}
      </span>
    )
  }

  if (spec.kind === 'modifier') {
    return (
      <span aria-hidden="true" class={`${base} bg-key text-white/75 shadow-key`} style={style}>
        <span>{spec.label}</span>
        {spec.hint && <span class="text-[calc(var(--u)*0.95)] font-semibold text-ink-sky">{spec.hint}</span>}
      </span>
    )
  }

  return (
    <button
      type="button"
      data-keycap
      data-key={spec.flash}
      data-press={spec.press}
      data-meta={spec.meta ? '' : undefined}
      aria-label={`${spec.label}: ${spec.hint}${spec.kind === 'ink' ? ' ink' : ''}`}
      class={`${base} cursor-pointer bg-key-lit text-white shadow-key ring-1 ring-ink-sky/25 hover:bg-key-hover hover:ring-ink-sky/60`}
      style={style}
    >
      <span class="flex items-center justify-between gap-1">
        <span class="font-semibold">{spec.label}</span>
        {spec.color && (
          <span
            class="size-[calc(var(--u)*1.3)] rounded-full ring-1 ring-white/25"
            style={{ backgroundColor: spec.color, boxShadow: `0 0 calc(var(--u) * 0.9) ${spec.color}` }}
          />
        )}
      </span>
      {spec.icon ? (
        // The symbol sits on a 26 pt canvas with room around it; the negative
        // margin lets the glyph, not the canvas, line up with the key's edge.
        <span
          aria-hidden="true"
          class="sf-symbol -m-[calc(var(--u)*0.55)] self-end text-ink-sky drop-shadow-[0_0_calc(var(--u)*0.5)_rgb(108_180_255/0.6)]"
          style={symbolStyle(spec.icon, 'calc(var(--u) * 3)')}
        />
      ) : (
        <span class="truncate text-[calc(var(--u)*0.95)] text-white/55">{spec.hint}</span>
      )}
    </button>
  )
}

/**
 * The app's key combinations, as it ships them, in three families: ⌥⇧ and a
 * letter opens something from any app, ⌘⇧ and a digit captures, and inside
 * drawing mode a key needs at most one modifier.
 */
const comboGroups: { title: string; combos: [string, string][] }[] = [
  {
    title: 'From any app',
    combos: [
      ['⌥⇧A', 'start drawing'],
      ['⌥⇧W', 'open the whiteboard'],
      ['⌥⇧M', 'highlight the pointer'],
      ['⌥⇧P', 'pin the drawing'],
      ['⌥⇧I', 'recent captures'],
    ],
  },
  {
    title: 'Capture',
    combos: [
      ['⌘⇧1', 'a whole display'],
      ['⌘⇧2', 'the window you click'],
      ['⌘⇧4', 'an area you drag'],
      ['⌘⇧0', 'text or a QR code'],
    ],
  },
  {
    title: 'While drawing',
    combos: [
      ['S', 'capture the screen'],
      ['⇧S', 'capture an area'],
      ['⌥S', 'capture a window'],
      ['⌘Z', 'undo the last mark'],
      ['⌘⇧Z', 'redo it'],
    ],
  },
]

const comboId = (title: string) => `combos-${title.toLowerCase().replace(/\s+/g, '-')}`

/** One chord as its keys, side by side, the way a Mac menu draws it. */
function Chord({ keys }: { keys: string }) {
  return (
    <span class="flex items-center gap-0.5">
      {[...keys].map((k) => (
        <Kbd>{k}</Kbd>
      ))}
    </span>
  )
}

export function Shortcuts() {
  return (
    <section id="shortcuts" aria-labelledby="shortcuts-title" class="relative scroll-mt-20 overflow-hidden bg-paper">
      <div aria-hidden="true" class="bg-dots pointer-events-none absolute inset-0 opacity-70" />
      <div class={`${container} relative py-20 md:py-28`}>
        <div data-reveal class="max-w-[38rem]">
          <h2 id="shortcuts-title" class={sectionTitle}>
            Every tool is one key away
          </h2>
          <p class="mt-3 text-[17px] leading-relaxed text-muted">
            Go ahead: press <Kbd>H</Kbd>, then <Kbd>3</Kbd>, then <Kbd>A</Kbd> on your keyboard, or tap the keys below.
            The panel draws what each one does.
          </p>
        </div>

        <div data-reveal style={{ '--delay': '120ms' }} class="mt-12 grid items-start gap-6 xl:grid-cols-[minmax(0,1fr)_340px]">
          {/* min-w-0: as a grid item this would otherwise grow to the keyboard's
              width and push the panel off its column. The panel sits beside
              the keyboard only from 1280px, where the keyboard keeps 800px. */}
          <div class="min-w-0">
            {/* Key sizes are in container units, so the keyboard scales as one
                piece to its column. */}
            <div id="keyboard" class="hidden @container [--u:1cqw] md:block">
              <div class="flex flex-col gap-[0.6cqw] rounded-[1.8cqw] bg-gradient-to-b from-board to-key p-[1.3cqw] shadow-window ring-1 ring-black/40">
                {rows.map((row) => (
                  <div class="flex gap-[0.55cqw]">
                    {row.map((spec) => (
                      <Key spec={spec} />
                    ))}
                  </div>
                ))}
              </div>
            </div>
            <div
              id="keypad"
              class="grid grid-cols-5 gap-1.5 rounded-3xl bg-gradient-to-b from-board to-key p-2.5 shadow-window ring-1 ring-black/40 [--u:9.5px] min-[400px]:[--u:11px] sm:max-w-[30rem] sm:[--u:12px] md:hidden"
            >
              {keypad.map((spec) => (
                <Key spec={spec} />
              ))}
            </div>
            {/* The app's key combinations, which a keyboard of single keys
                can't show on its own. */}
            <div class="mt-8 grid gap-8 text-[15px] text-muted sm:grid-cols-2 lg:grid-cols-3">
              {comboGroups.map((group) => (
                <section aria-labelledby={comboId(group.title)}>
                  <h3 id={comboId(group.title)} class="mb-3 text-[13px] font-semibold tracking-wide text-graphite uppercase">
                    {group.title}
                  </h3>
                  <ul class="grid grid-cols-[max-content_1fr] items-center gap-x-3 gap-y-2.5">
                    {group.combos.map(([keys, what]) => (
                      <li class="contents">
                        <Chord keys={keys} />
                        <span>{what}</span>
                      </li>
                    ))}
                  </ul>
                </section>
              ))}
            </div>
          </div>
          {/* Filled in by client/keyboard.tsx; without JavaScript the keys still list every shortcut. */}
          <div id="key-preview" class="min-h-[320px]" />
        </div>
      </div>
    </section>
  )
}
