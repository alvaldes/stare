import { describe, expect, it } from 'vitest'
import { Shortcuts } from './Keyboard'

const html = (<Shortcuts />).toString()

/** The keyboard comes first, then the phone keypad, then the key combinations. */
const sections = { keyboard: ['id="keyboard"', 'id="keypad"'], keypad: ['id="keypad"', 'id="combos-'] }

/** The data-key of every keycap in one of the two layouts, in order. */
function keycaps(layout: keyof typeof sections): string[] {
  const [from, to] = sections[layout]
  const start = html.indexOf(from)
  const end = html.indexOf(to)
  expect(start).toBeGreaterThan(-1)
  expect(end).toBeGreaterThan(start)
  return [...html.slice(start, end).matchAll(/data-keycap="true" data-key="([^"]+)"/g)].map(([, key]) => key)
}

describe('shortcuts keyboard', () => {
  it('fits the full keyboard to its column instead of scrolling sideways', () => {
    expect(html).not.toContain('min-w-[720px]')
    expect(html).not.toContain('overflow-x-auto')
  })

  it("puts the preview beside the keyboard only where the keyboard still fits (1280px and up)", () => {
    expect(html).toContain('xl:grid-cols-[minmax(0,1fr)_340px]')
    expect(html).not.toContain('lg:grid-cols-[minmax(0,1fr)_340px]')
  })

  it("shows phones only Stare's keys, five to a row, big enough to tap", () => {
    expect(keycaps('keypad')).toEqual([
      ...['P', 'H', 'A', 'L', 'R'],
      ...['O', 'T', 'N', 'F', 'E'],
      ...['B', 'D', 'S', '⌘Z', 'Esc'],
      ...['1', '2', '3', '4', '5'],
      ...['6', '7', '8', '9', '0'],
    ])
    expect(html).toMatch(/id="keypad" class="[^"]*grid-cols-5[^"]*md:hidden/)
  })

  it('keeps every Stare key on the full keyboard, from medium screens up', () => {
    const full = keycaps('keyboard')
    // The size keys [ and ] would leave the keypad's 5×5 grid a ragged row, so only the keyboard has them.
    expect(full).toHaveLength(27)
    expect(new Set(full)).toEqual(new Set([...keycaps('keypad'), '[', ']']))
    expect(html).toMatch(/id="keyboard" class="[^"]*hidden[^"]*md:block/)
  })
})
